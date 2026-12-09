package startup

import (
	"flag"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPackagedStartupUsesUserFolderAndHonorsExplicitDirectory(t *testing.T) {
	got, required, err := ResolveStartupCWD("", true)
	want, _ := os.UserHomeDir()
	if err != nil || got != want || !required {
		t.Fatalf("packaged startup: %q %v %v", got, required, err)
	}
	explicit := t.TempDir()
	got, required, err = ResolveStartupCWD(explicit, true)
	if err != nil || got != explicit || required {
		t.Fatal("explicit folder overridden")
	}
	got, required, err = ResolveStartupCWD("", false)
	want, _ = os.Getwd()
	if err != nil || got != want || required {
		t.Fatal("development directory changed")
	}
}

func TestResolveDSHHome(t *testing.T) {
	dir := t.TempDir()
	got, err := ResolveDSHHome(dir)
	if err != nil {
		t.Fatal(err)
	}
	if want, _ := filepath.Abs(dir); got != want {
		t.Fatalf("explicit home = %q, want %q", got, want)
	}

	t.Setenv("DSH_HOME", dir)
	got, err = ResolveDSHHome("")
	if err != nil {
		t.Fatal(err)
	}
	if want, _ := filepath.Abs(dir); got != want {
		t.Fatalf("environment home = %q, want %q", got, want)
	}
}

// The flags of the removed native front end fail by name, so an old shortcut
// says why instead of silently doing something else.
func TestValidateRejectsRemovedFrontEndFlags(t *testing.T) {
	for _, scenario := range []struct {
		name string
		opts Options
		want string
	}{
		{"plain launch", Options{Profile: "mygo"}, ""},
		{"sdk protocol", Options{Profile: "mygo", SDKProtocol: true}, "-sdk-protocol"},
		{"session id", Options{Profile: "mygo", SessionID: "id"}, "-session"},
		{"shell name", Options{Profile: "mygo", Shell: "wails"}, "-shell"},
	} {
		err := Validate(scenario.opts)
		if scenario.want == "" {
			if err != nil {
				t.Fatalf("%s: %v", scenario.name, err)
			}
			continue
		}
		if err == nil {
			t.Fatalf("%s was accepted", scenario.name)
		}
		if got := err.Error(); !strings.Contains(got, scenario.want) {
			t.Fatalf("%s: error %q does not name %q", scenario.name, got, scenario.want)
		}
	}
}

func TestPortableDataDirFollowsMarkerBesideTheExecutable(t *testing.T) {
	dir := t.TempDir()
	exe := filepath.Join(dir, "dsh-mygo.exe")
	if _, ok := PortableDataDir(exe, false); ok {
		t.Fatal("portable mode without a marker or -portable")
	}
	if _, ok := PortableDataDir(exe, true); !ok {
		t.Fatal("-portable did not enable portable mode")
	}
	if got, _ := PortableDataDir(exe, true); got != filepath.Join(dir, "data") {
		t.Fatalf("portable data = %q", got)
	}
	for _, name := range []string{"portable", "portable.txt"} {
		if err := os.WriteFile(filepath.Join(dir, name), nil, 0o644); err != nil {
			t.Fatal(err)
		}
		if got, ok := PortableDataDir(exe, false); !ok || got != filepath.Join(dir, "data") {
			t.Fatalf("%s marker: %q %v", name, got, ok)
		}
		if err := os.Remove(filepath.Join(dir, name)); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Mkdir(filepath.Join(dir, "portable"), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, ok := PortableDataDir(exe, false); ok {
		t.Fatal("a directory named portable enabled portable mode")
	}
}

func TestPortableKeepsRuntimeHomeAndStateBesideTheExecutable(t *testing.T) {
	root := filepath.Join(t.TempDir(), "data")
	opts := Options{}
	PortableOptions(&opts, root)
	if opts.RuntimeHome != filepath.Join(root, "runtimes") || opts.StateDir != root ||
		opts.LogDir != filepath.Join(root, "logs") || opts.DSHHome != filepath.Join(root, "dsh") {
		t.Fatalf("portable options = %+v", opts)
	}
	explicit := Options{RuntimeHome: "I:/rt", StateDir: "I:/state", LogDir: "I:/logs", DSHHome: "I:/dsh"}
	PortableOptions(&explicit, root)
	if explicit.RuntimeHome != "I:/rt" || explicit.StateDir != "I:/state" || explicit.LogDir != "I:/logs" || explicit.DSHHome != "I:/dsh" {
		t.Fatalf("explicit directories overridden: %+v", explicit)
	}
	t.Setenv("DSH_HOME", "I:/env-dsh")
	env := Options{}
	PortableOptions(&env, root)
	if env.DSHHome != "" {
		t.Fatalf("DSH_HOME overridden: %q", env.DSHHome)
	}
}

func TestStartupFlagsKeepRepeatedArgs(t *testing.T) {
	for _, args := range [][]string{
		{"-host-arg", "one", "-host-arg", "two"},
		{"-host-arg=one", "-host-arg=two"},
	} {
		var opts Options
		flags := flag.NewFlagSet("test", flag.ContinueOnError)
		BindFlags(flags, &opts)
		if err := flags.Parse(args); err != nil {
			t.Fatal(err)
		}
		if len(opts.HostArgs) != 2 || opts.HostArgs[0] != "one" || opts.HostArgs[1] != "two" {
			t.Fatalf("host args = %v", opts.HostArgs)
		}
	}
}
