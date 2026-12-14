package wailshell

import (
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"

	"dsh-mygo/internal/host"
)

// pnpmEntry is where the bundled pnpm lands in a packaged install:
// <exe dir>/pnpm/bin/pnpm.cjs. The directory is shipped next to the binary so
// every runtime, including installed store runtimes, gets the same pnpm.
const pnpmEntry = "pnpm/bin/pnpm.cjs"

// pnpmShimName is the file the Host's PATH resolves. Unix runs a bare
// executable script; Windows needs a .cmd batch, because cmd.exe only looks up
// names that carry an executable extension.
func pnpmShimName() string {
	if runtime.GOOS == "windows" {
		return "pnpm.cmd"
	}
	return "pnpm"
}

// useBundledPnpm puts a thin shim for the bundled pnpm at the front of the
// Host PATH. The shim must name the Node binary, so it is generated in the
// user cache instead of shipping a static script. Without the assets (a plain
// `go build` tree) the launch is returned unchanged and the Host falls back to
// whatever pnpm the system provides.
func useBundledPnpm(launch host.Config) host.Config {
	exe, err := os.Executable()
	if err != nil {
		return launch
	}
	entry := filepath.Join(filepath.Dir(exe), pnpmEntry)
	if _, err := os.Stat(entry); err != nil {
		// A package that ships no pnpm leaves the Host on the system one. Drop
		// the shim an earlier install wrote: it names the Node binary and the
		// pnpm entry of that install, so keeping it would shadow a working
		// system pnpm with a script that fails on every run.
		dropPnpmShim()
		return launch
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return launch
	}
	dir := filepath.Join(cache, "dsh-mygo", "pnpm-bin")
	shim, err := writePnpmShim(dir, launch.Command, entry)
	if err != nil {
		return launch
	}
	return withPathPrefix(launch, shim)
}

// dropPnpmShim removes the shim directory's executable, if any. The directory
// itself stays so the next install can reuse it.
func dropPnpmShim() {
	cache, err := os.UserCacheDir()
	if err != nil {
		return
	}
	dropPnpmShimAt(filepath.Join(cache, "dsh-mygo", "pnpm-bin"))
}

// dropPnpmShimAt is dropPnpmShim without the cache lookup, so a test can name
// the directory.
func dropPnpmShimAt(dir string) {
	_ = os.Remove(filepath.Join(dir, pnpmShimName()))
}

// writePnpmShim writes <dir>/pnpm (or <dir>/pnpm.cmd on Windows) and returns
// that directory. Node may be an absolute path from the selected runtime; a
// custom host command that is not absolute relies on "node" resolving through
// PATH.
func writePnpmShim(dir, node, entry string) (string, error) {
	if node == "" || !filepath.IsAbs(node) {
		node = "node"
	}
	script := shimScript(node, entry)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	file := filepath.Join(dir, pnpmShimName())
	if current, err := os.ReadFile(file); err != nil || string(current) != script {
		if err := os.WriteFile(file, []byte(script), 0o755); err != nil {
			return "", err
		}
	}
	return dir, nil
}

// shimScript is the body for the current platform. The batch file uses CRLF,
// the only line ending cmd.exe reads reliably, quotes the raw Windows paths
// (Go escaping would double the separators), and forwards every argument with
// %*.
func shimScript(node, entry string) string {
	if runtime.GOOS == "windows" {
		return "@echo off\r\n\"" + node + "\" \"" + entry + "\" %*\r\n"
	}
	return "#!/bin/sh\nexec " + strconv.Quote(node) + " " + strconv.Quote(entry) + " \"$@\"\n"
}

// withPathPrefix prepends dir to the Host PATH, keeping every other variable.
// A nil Env means "inherit"; the effective PATH is copied out so the caller's
// environment is not mutated. Windows spells the variable any of PATH/Path/path,
// so the match is case-insensitive there.
func withPathPrefix(launch host.Config, dir string) host.Config {
	env := launch.Env
	if env == nil {
		env = os.Environ()
	} else {
		env = append([]string{}, env...)
	}
	found := false
	for i, kv := range env {
		eq := strings.IndexByte(kv, '=')
		if eq < 0 {
			continue
		}
		if !pathKeyEqual(kv[:eq]) {
			continue
		}
		env[i] = kv[:eq+1] + dir + string(os.PathListSeparator) + kv[eq+1:]
		found = true
		break
	}
	if !found {
		env = append(env, "PATH="+dir)
	}
	launch.Env = env
	return launch
}

func pathKeyEqual(name string) bool {
	if runtime.GOOS == "windows" {
		return strings.EqualFold(name, "PATH")
	}
	return name == "PATH"
}
