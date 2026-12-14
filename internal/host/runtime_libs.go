package host

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

// Native addons in a bundled runtime may be built against a newer libstdc++
// than the target distribution ships. The bundle carries that library under
// runtime/lib; putting it first on the loader search path lets those addons
// resolve symbols such as CXXABI_1.3.15 without touching the system library.
// Only Linux uses LD_LIBRARY_PATH; macOS has SIP restrictions and Windows does
// not use it at all, so those platforms are left alone even if the file exists.
func withRuntimeLibraries(environment []string, runtimeDir string) []string {
	if runtime.GOOS != "linux" {
		return environment
	}
	libDir := filepath.Join(runtimeDir, "lib")
	info, err := os.Stat(filepath.Join(libDir, "libstdc++.so.6"))
	if err != nil || info.IsDir() {
		return environment
	}
	return prependLoaderPath(environment, "LD_LIBRARY_PATH", libDir)
}

// prependLoaderPath adds dir to a colon-separated loader path while keeping
// any value the caller set. LD_LIBRARY_PATH is always colon-separated on the
// platforms where withRuntimeLibraries applies, so no runtime.GOOS branch is
// needed here.
func prependLoaderPath(environment []string, key, dir string) []string {
	prefix := strings.ToUpper(key) + "="
	current := ""
	for _, entry := range environment {
		if strings.HasPrefix(strings.ToUpper(entry), prefix) {
			current = entry[len(prefix):]
			break
		}
	}
	value := dir
	if current != "" {
		value += ":" + current
	}
	return setEnv(environment, key, value)
}
