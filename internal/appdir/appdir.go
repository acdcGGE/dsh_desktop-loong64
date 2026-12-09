// Package appdir resolves the directories the app reads and writes, without
// depending on a UI toolkit to name them.
//
// The names and layouts are the ones the app used while it had a MyGo window:
// %APPDATA%\dsh-mygo for state, %LOCALAPPDATA%\dsh-mygo for the runtime store,
// logs inside the state directory, and resources beside the executable. An
// existing install keeps its DSH home, runtime store and WebView2 data where
// they are; only the window changed.
package appdir

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime"
)

// Name is the directory name of the app, as before.
const Name = "dsh-mygo"

var (
	overrides = map[Kind]string{}
)

// Kind names one of the directories.
type Kind int

const (
	// Resources is where the app's shipped files are: the executable's
	// directory in a packaged app, the project's resources directory in a
	// development run.
	Resources Kind = iota
	// UserData is the app's state: %APPDATA%\dsh-mygo on Windows,
	// ~/Library/Application Support/dsh-mygo on macOS, ~/.config/dsh-mygo on
	// Linux.
	UserData
	// Cache is the app's cache, which may be discarded: %LOCALAPPDATA%\dsh-mygo
	// on Windows, ~/Library/Caches/dsh-mygo on macOS, ~/.cache/dsh-mygo on
	// Linux.
	Cache
	// Logs is where to write logs: the logs directory of UserData on Windows
	// and Linux, ~/Library/Logs/dsh-mygo on macOS.
	Logs
)

// Set overrides a directory, as -portable and the test flags do. An empty dir
// drops the override.
func Set(kind Kind, dir string) {
	if dir == "" {
		delete(overrides, kind)
		return
	}
	overrides[kind] = dir
}

// Path returns a directory, creating it when it is one of the app's own.
func Path(kind Kind) (string, error) {
	if dir, ok := overrides[kind]; ok {
		return dir, nil
	}
	dir, err := resolve(kind)
	if err != nil {
		return "", err
	}
	if kind != Resources {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return "", fmt.Errorf("create %s: %w", dir, err)
		}
	}
	return dir, nil
}

func resolve(kind Kind) (string, error) {
	switch kind {
	case Resources:
		return resourcesDir()
	case UserData:
		return userDataDir()
	case Cache:
		return cacheDir()
	case Logs:
		if runtime.GOOS == "darwin" {
			home, err := os.UserHomeDir()
			if err != nil {
				return "", fmt.Errorf("resolve logs: %w", err)
			}
			return filepath.Join(home, "Library", "Logs", Name), nil
		}
		userData, err := userDataDir()
		if err != nil {
			return "", err
		}
		return filepath.Join(userData, "logs"), nil
	}
	return "", fmt.Errorf("appdir: unknown kind %d", kind)
}

// resourcesDir is the executable's directory in a packaged app. A development
// run (no host bundle beside the executable) reads the project's resources
// directory instead, as `go run` does.
func resourcesDir() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", fmt.Errorf("resolve resources: %w", err)
	}
	dir := filepath.Dir(exe)
	if _, err := os.Stat(filepath.Join(dir, "host")); err == nil {
		return dir, nil
	}
	if cwd, err := os.Getwd(); err == nil {
		candidate := filepath.Join(cwd, "resources")
		if _, err := os.Stat(candidate); err == nil {
			return candidate, nil
		}
	}
	return dir, nil
}

func userDataDir() (string, error) {
	if runtime.GOOS == "windows" {
		if dir := os.Getenv("APPDATA"); dir != "" {
			return filepath.Join(dir, Name), nil
		}
		return "", fmt.Errorf("resolve user data: APPDATA is not set")
	}
	if runtime.GOOS == "darwin" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("resolve user data: %w", err)
		}
		return filepath.Join(home, "Library", "Application Support", Name), nil
	}
	if dir := os.Getenv("XDG_CONFIG_HOME"); dir != "" {
		return filepath.Join(dir, Name), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("resolve user data: %w", err)
	}
	return filepath.Join(home, ".config", Name), nil
}

func cacheDir() (string, error) {
	if runtime.GOOS == "windows" {
		if dir := os.Getenv("LOCALAPPDATA"); dir != "" {
			return filepath.Join(dir, Name), nil
		}
		return "", fmt.Errorf("resolve cache: LOCALAPPDATA is not set")
	}
	if runtime.GOOS == "darwin" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("resolve cache: %w", err)
		}
		return filepath.Join(home, "Library", "Caches", Name), nil
	}
	if dir := os.Getenv("XDG_CACHE_HOME"); dir != "" {
		return filepath.Join(dir, Name), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("resolve cache: %w", err)
	}
	return filepath.Join(home, ".cache", Name), nil
}

// Packaged reports whether this run is a built app, one with the host bundle
// beside the executable, rather than a development build.
func Packaged() bool {
	exe, err := os.Executable()
	if err != nil {
		return false
	}
	_, err = os.Stat(filepath.Join(filepath.Dir(exe), "host"))
	return err == nil
}
