//go:build !linux || !gtk3

package wailshell

import "github.com/wailsapp/wails/v3/pkg/application"

// installLinuxShellIntegration is a no-op outside the Linux GTK3 build.
func installLinuxShellIntegration(*application.WebviewWindow, func(string, ...any), bool) {}
