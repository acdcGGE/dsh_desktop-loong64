package wailshell

import (
	"os"
	"runtime"
)

// The shell paints its window background #0f1115 (BackgroundColour in
// shell.go), and its loading/failure pages use the same dark tone. On Linux the
// native GTK menu bar is transparent over that background and takes its label
// color from the system GTK theme. With a light theme (for example Adwaita)
// the labels render dark gray on near-black and disappear — the "界面" menu
// item becomes unreadable. Default GTK to its dark variant so menu labels stay
// legible against the dark window; an explicit GTK_THEME from the caller still
// wins.
//
// It reports whether the shell chose the default itself; only then does the
// Linux integration apply the app-matched dark palette, so an explicit user
// theme keeps its own colors.
func applyLinuxThemeDefault() bool {
	if runtime.GOOS != "linux" {
		return false
	}
	if _, ok := os.LookupEnv("GTK_THEME"); ok {
		return false
	}
	_ = os.Setenv("GTK_THEME", "Adwaita-dark")
	return true
}
