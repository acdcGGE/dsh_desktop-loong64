package wailshell

import (
	"os"
	"runtime"
)

// The shell paints its window background #0f1115 (BackgroundColour in
// shell.go) and styles the Linux GTK chrome (menu bar, menus, dialogs) to match
// the Host UI. An explicit GTK_THEME from the caller owns the GTK colors, so
// the shell then leaves the native theme alone and reports false.
//
// The theme is deliberately not pinned through GTK_THEME: that variable freezes
// the GTK theme for the whole process, so the menubar could not follow the app
// when the user switches between light and dark at runtime. Instead the GTK
// integration starts on Adwaita's dark variant and switches the variant and
// the matching palette whenever the Host page publishes its resolved scheme.
func linuxShellOwnsTheme() bool {
	if runtime.GOOS != "linux" {
		return false
	}
	_, override := os.LookupEnv("GTK_THEME")
	return !override
}
