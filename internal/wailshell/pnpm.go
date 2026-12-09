package wailshell

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"dsh-mygo/internal/host"
)

// pnpmEntry is where the bundled pnpm lands in a packaged install:
// <exe dir>/pnpm/bin/pnpm.cjs. The directory is shipped next to the binary so
// every runtime, including installed store runtimes, gets the same pnpm.
const pnpmEntry = "pnpm/bin/pnpm.cjs"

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

// writePnpmShim writes <dir>/pnpm and returns that directory. Node may be an
// absolute path from the selected runtime; a custom host command that is not
// absolute relies on "node" resolving through PATH.
func writePnpmShim(dir, node, entry string) (string, error) {
	if node == "" || !filepath.IsAbs(node) {
		node = "node"
	}
	script := "#!/bin/sh\nexec " + strconv.Quote(node) + " " + strconv.Quote(entry) + " \"$@\"\n"
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	file := filepath.Join(dir, "pnpm")
	if current, err := os.ReadFile(file); err != nil || string(current) != script {
		if err := os.WriteFile(file, []byte(script), 0o755); err != nil {
			return "", err
		}
	}
	return dir, nil
}

// withPathPrefix prepends dir to the Host PATH, keeping every other variable.
// A nil Env means "inherit"; the effective PATH is copied out so the caller's
// environment is not mutated.
func withPathPrefix(launch host.Config, dir string) host.Config {
	env := launch.Env
	if env == nil {
		env = os.Environ()
	} else {
		env = append([]string{}, env...)
	}
	const key = "PATH="
	found := false
	for i, kv := range env {
		if strings.HasPrefix(kv, key) {
			env[i] = key + dir + string(os.PathListSeparator) + kv[len(key):]
			found = true
			break
		}
	}
	if !found {
		env = append(env, key+dir)
	}
	launch.Env = env
	return launch
}
