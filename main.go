// Command dsh-mygo is the desktop client for DeepSeek Harness. Its window is
// the Host's own web application, hosted in a Wails (WebView2) surface: every
// plugin's web half, the settings pages and the chat itself run in the page,
// and the shell owns only the Host process and the window around it.
//
// There is one front end. The native MyGo window and its JSON-RPC client are
// gone; flags that named them are rejected by name in startup.Validate.
package main

import (
	"flag"
	"io"
	"log"
	"os"
	"path/filepath"

	"dsh-mygo/internal/appdir"
	"dsh-mygo/internal/platform"
	"dsh-mygo/internal/startup"
	"dsh-mygo/internal/wailshell"
)

func main() {
	// `mygo build` runs the app in generate mode to write a TypeScript client.
	// This app binds nothing for a frontend - the page is the Host's own - so it
	// has no client to write and exits before opening anything.
	if os.Getenv("MYGO_GENERATE") != "" {
		return
	}
	opts := startup.Options{}
	startup.BindFlags(flag.CommandLine, &opts)
	flag.Parse()
	if err := startup.Validate(opts); err != nil {
		log.Fatal(err)
	}
	// The Host is a child process: keep it inside a job so a quit - or a crash -
	// cannot strand Node in the task manager.
	if err := platform.KeepChildrenInJob(); err != nil {
		log.Printf("dsh-mygo: child process cleanup unavailable: %v", err)
	}
	plan, err := startup.Prepare(opts, true)
	if err != nil {
		log.Fatal(err)
	}
	// An installed app has no console, so stderr alone would lose every line
	// after the window opens. Mirror it into the log directory.
	if f, err := openLogFile(plan.LogDir); err == nil {
		defer f.Close()
		log.SetOutput(io.MultiWriter(os.Stderr, f))
	}
	if err := wailshell.Run(wailshell.Config{
		Title:            "dsh-mygo",
		Runtimes:         plan.RuntimeManager,
		Launch:           plan.Launch,
		LaunchErr:        plan.LaunchErr,
		Profile:          opts.Profile,
		SafeMode:         opts.SafeMode,
		CWD:              plan.CWD,
		DSHHome:          plan.DSHHome,
		PrepareProfile:   plan.PrepareProfile,
		Preflight:        plan.Preflight,
		PreflightSummary: plan.PreflightSummary,
		PatchDir:         webPanelPatchDir(plan.StateRoot),
		DataDir:          wailshell.DataDirFor(plan.StateRoot),
		Icon:             loadIcon(),
		MenuIcon:         loadMenuIcon(),
	}); err != nil {
		log.Fatal(err)
	}
}

// loadIcon returns icon.png beside the executable (or in the project's
// resources directory in a development run). A missing icon is not fatal: the
// window then falls back to whatever the executable carries.
func loadIcon() []byte {
	dir, err := appdir.Path(appdir.Resources)
	if err != nil {
		return nil
	}
	icon, err := os.ReadFile(filepath.Join(dir, "icon.png"))
	if err != nil {
		return nil
	}
	return icon
}

// loadMenuIcon returns the small PNG used for the top-level menu entry. A
// missing icon simply leaves the menu without a bitmap.
func loadMenuIcon() []byte {
	dir, err := appdir.Path(appdir.Resources)
	if err != nil {
		return nil
	}
	icon, err := os.ReadFile(filepath.Join(dir, "menu-icon.png"))
	if err != nil {
		return nil
	}
	return icon
}

// openLogFile appends the shell's own log, shell.log, in the log directory.
func openLogFile(dir string) (*os.File, error) {
	if dir == "" {
		return nil, os.ErrNotExist
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	return os.OpenFile(filepath.Join(dir, "shell.log"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
}

// webPanelPatchDir is where the per-launch web overlay lives: beside the
// window's browser data, so both disappear together with the app's state.
func webPanelPatchDir(stateRoot string) string {
	if stateRoot == "" {
		return ""
	}
	return filepath.Join(stateRoot, "webpanel")
}
