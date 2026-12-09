// Package startup resolves one CLI invocation into a launch composition, before
// any window exists.
//
// There is one front end now: dsh-mygo hosts the Host's own web application in
// a Wails (WebView2) window. The flags still name the paths that launch needs -
// the runtime store, DSH_HOME, the profile, the state directory - and -portable
// keeps them beside the executable, exactly as they always were.
package startup

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"dsh-mygo/internal/appdir"
	"dsh-mygo/internal/host"
	"dsh-mygo/internal/runtimes"
	"dsh-mygo/internal/version"
)

// StringList collects repeated flags such as -host-arg.
type StringList []string

func (s *StringList) String() string { return strings.Join(*s, " ") }

func (s *StringList) Set(value string) error {
	*s = append(*s, value)
	return nil
}

// Options is the parsed command line. Fields named "removed" only exist so an
// old shortcut fails with a reason; nothing downstream reads them.
type Options struct {
	HostArgs    StringList
	DshDir      string
	Profile     string
	SDKProtocol bool
	CWD         string
	SessionID   string
	DSHHome     string
	HostCommand string
	RuntimeHome string
	RuntimeDir  string
	SafeMode    bool
	LogDir      string
	StateDir    string
	Portable    bool
	Shell       string
}

func BindFlags(fs *flag.FlagSet, opts *Options) {
	fs.Var(&opts.HostArgs, "host-arg", "argument for -host-command (repeatable)")
	fs.StringVar(&opts.DshDir, "dsh-dir", os.Getenv("DSH_MYGO_DSH_DIR"), "DeepSeek Harness checkout; runs apps/cli/src/bin.ts through tsx")
	fs.StringVar(&opts.Profile, "profile", "mygo", "DSH profile")
	fs.BoolVar(&opts.SDKProtocol, "sdk-protocol", false, "removed: the native front end that drove the legacy SDK protocol is gone")
	fs.StringVar(&opts.CWD, "cwd", "", "session working directory (default: current directory)")
	fs.StringVar(&opts.SessionID, "session", "", "removed: session ids are assigned by the Host")
	fs.StringVar(&opts.DSHHome, "dsh-home", "", "optional DSH_HOME override")
	fs.StringVar(&opts.HostCommand, "host-command", "", "override the host executable")
	fs.StringVar(&opts.RuntimeHome, "runtime-home", "", "override the device-local runtime store (testing)")
	fs.StringVar(&opts.RuntimeDir, "runtime-dir", "", "use an extracted runtime bundle directly (development/smoke)")
	fs.StringVar(&opts.LogDir, "log-dir", "", "override the logs directory (testing)")
	fs.StringVar(&opts.StateDir, "ui-state-dir", "", "override the device-local state directory")
	fs.BoolVar(&opts.Portable, "portable", false, "keep the runtime, DSH home, logs and state in data beside the executable")
	fs.BoolVar(&opts.SafeMode, "safe-mode", false, "start with no user plugins (broken plugin recovery)")
	fs.StringVar(&opts.Shell, "shell", "", "removed: the web surface front end is the only one")
}

// Validate rejects the flags of the front ends this app no longer has, by name,
// so an old shortcut fails with a reason instead of doing something surprising.
func Validate(opts Options) error {
	switch {
	case opts.SDKProtocol:
		return fmt.Errorf("-sdk-protocol is gone: the native front end that drove the legacy SDK protocol was removed; the window is the Host's web application")
	case opts.SessionID != "":
		return fmt.Errorf("-session is gone: the native front end was removed, and the Host assigns session ids")
	case opts.Shell != "":
		return fmt.Errorf("-shell is gone: the web surface is the only front end now")
	}
	return nil
}

// portableMarker names the file beside the executable that turns portable mode
// on without the flag, as portable markers do: with it, everything the app
// writes stays in data beside the executable, on whatever drive that is.
const portableMarker = "portable"

// PortableDataDir reports the data directory of a portable run, beside the
// executable, and whether the run is portable: -portable always, otherwise a
// marker file there.
func PortableDataDir(exe string, explicit bool) (string, bool) {
	dir := filepath.Dir(exe)
	if !explicit {
		marked := false
		for _, name := range []string{portableMarker, portableMarker + ".txt"} {
			if info, err := os.Stat(filepath.Join(dir, name)); err == nil && !info.IsDir() {
				marked = true
				break
			}
		}
		if !marked {
			return "", false
		}
	}
	return filepath.Join(dir, "data"), true
}

// ApplyPortable moves the directories the app writes into data beside the
// executable: the runtime store, DSH home, logs and state, unless a flag named
// one. Resources stay where the build put them, beside the executable.
func ApplyPortable(opts *Options) error {
	exe, err := os.Executable()
	if err != nil {
		if opts.Portable {
			return fmt.Errorf("resolve executable for portable mode: %w", err)
		}
		return nil
	}
	root, ok := PortableDataDir(exe, opts.Portable)
	if !ok {
		return nil
	}
	appdir.Set(appdir.Cache, filepath.Join(root, "cache"))
	appdir.Set(appdir.UserData, root)
	appdir.Set(appdir.Logs, filepath.Join(root, "logs"))
	PortableOptions(opts, root)
	return nil
}

// PortableOptions points the directories named by flags at root, unless the
// flag named one.
func PortableOptions(opts *Options, root string) {
	if opts.DSHHome == "" && os.Getenv("DSH_HOME") == "" {
		opts.DSHHome = filepath.Join(root, "dsh")
	}
	if opts.RuntimeHome == "" {
		opts.RuntimeHome = filepath.Join(root, "runtimes")
	}
	if opts.LogDir == "" {
		opts.LogDir = filepath.Join(root, "logs")
	}
	if opts.StateDir == "" {
		opts.StateDir = root
	}
}

// ProfileDir is the DSH profile directory for a home and profile name.
func ProfileDir(dshHome, profile string) string {
	return filepath.Join(dshHome, "profiles", profile)
}

// Plan is the resolved startup composition.
type Plan struct {
	CWD       string
	DSHHome   string
	LogDir    string
	StateRoot string
	StateErr  error

	Launch           host.Config
	LaunchErr        error
	Preflight        func() error
	PreflightSummary string
	RuntimeManager   *runtimes.Manager
	PrepareProfile   func(profile, bundleDir string) error
}

// Prepare resolves paths and the launch composition without creating a window
// or starting the Host. Slow I/O and process waits stay in the shell.
func Prepare(opts Options, useHostDefaults bool) (Plan, error) {
	if err := ApplyPortable(&opts); err != nil {
		return Plan{}, err
	}
	plan := Plan{}
	resourcesDir, err := appdir.Path(appdir.Resources)
	if err != nil {
		return Plan{}, fmt.Errorf("resolve resources: %w", err)
	}
	devOverrides := opts.HostCommand != "" || opts.DshDir != "" || opts.RuntimeDir != ""
	packaged := appdir.Packaged()
	plan.CWD, _, err = ResolveStartupCWD(opts.CWD, packaged && !devOverrides)
	if err != nil {
		return Plan{}, err
	}
	if opts.LogDir != "" {
		absolute, err := filepath.Abs(opts.LogDir)
		if err != nil {
			return Plan{}, fmt.Errorf("resolve log directory: %w", err)
		}
		appdir.Set(appdir.Logs, absolute)
	}
	plan.LogDir, _ = appdir.Path(appdir.Logs)
	plan.DSHHome, err = ResolveDSHHome(opts.DSHHome)
	if err != nil {
		return Plan{}, err
	}

	// The device runtime store is the default; an explicit source or host command
	// bypasses it for development and smoke tests. -runtime-dir does not: it is
	// an extracted bundle fed to the runtime manager as a session selection.
	direct := opts.HostCommand != "" || opts.DshDir != "" || opts.Profile != "mygo"
	if !direct {
		storeRoot := ""
		if opts.RuntimeHome != "" {
			storeRoot, err = filepath.Abs(opts.RuntimeHome)
			if err != nil {
				return Plan{}, fmt.Errorf("resolve runtime home: %w", err)
			}
		} else {
			cacheRoot, cacheErr := appdir.Path(appdir.Cache)
			if cacheErr != nil {
				return Plan{}, fmt.Errorf("resolve runtime cache: %w", cacheErr)
			}
			storeRoot = filepath.Join(cacheRoot, "runtimes")
		}
		plan.RuntimeManager = runtimes.NewManager(storeRoot, resourcesDir, version.Repository)
		if opts.RuntimeDir != "" {
			plan.RuntimeManager.DirectDir, err = filepath.Abs(opts.RuntimeDir)
			if err != nil {
				return Plan{}, fmt.Errorf("resolve runtime directory: %w", err)
			}
		}
		plan.PrepareProfile = func(profile, bundleDir string) error {
			return host.EnsureProfile(plan.DSHHome, bundleDir, profile)
		}
	} else {
		plan.Launch, plan.LaunchErr = host.ResolveLaunch(host.LaunchOptions{
			DshDir:       opts.DshDir,
			Profile:      opts.Profile,
			CWD:          plan.CWD,
			Command:      opts.HostCommand,
			Args:         opts.HostArgs,
			ResourcesDir: resourcesDir,
			RuntimeDir:   opts.RuntimeDir,
			DSHHome:      plan.DSHHome,
		})
		plan.Preflight = func() error {
			if plan.LaunchErr != nil {
				return plan.LaunchErr
			}
			if opts.HostCommand != "" || opts.Profile != "mygo" {
				return nil
			}
			return host.EnsureProfile(plan.DSHHome, filepath.Join(resourcesDir, "host"), opts.Profile)
		}
		plan.PreflightSummary = "Could not start the DeepSeek Harness host"
		if plan.LaunchErr == nil && opts.HostCommand == "" && opts.Profile == "mygo" {
			plan.PreflightSummary = "Could not prepare the DeepSeek Harness profile"
		}
	}

	if opts.StateDir != "" {
		absolute, err := filepath.Abs(opts.StateDir)
		if err != nil {
			plan.StateErr = err
		} else {
			plan.StateRoot, plan.StateErr = absolute, nil
			appdir.Set(appdir.UserData, absolute)
		}
	} else {
		plan.StateRoot, plan.StateErr = appdir.Path(appdir.UserData)
	}
	return plan, nil
}

func ResolveDSHHome(value string) (string, error) {
	if value == "" {
		value = os.Getenv("DSH_HOME")
	}
	if value == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("resolve DSH_HOME: %w", err)
		}
		value = filepath.Join(home, ".dsh")
	}
	absolute, err := filepath.Abs(value)
	if err != nil {
		return "", fmt.Errorf("resolve DSH_HOME: %w", err)
	}
	return absolute, nil
}

func ResolveCWD(value string) (string, error) {
	if value == "" {
		current, err := os.Getwd()
		if err != nil {
			return "", fmt.Errorf("resolve working directory: %w", err)
		}
		value = current
	}
	absolute, err := filepath.Abs(value)
	if err != nil {
		return "", fmt.Errorf("resolve working directory: %w", err)
	}
	return absolute, nil
}

// A Start Menu launch must not turn the installation directory into a project.
// Development and explicit CLI launches retain their existing directory rules.
func ResolveStartupCWD(value string, requireWorkspace bool) (string, bool, error) {
	required := requireWorkspace && value == ""
	if required {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", false, err
		}
		value = home
	}
	cwd, err := ResolveCWD(value)
	return cwd, required, err
}
