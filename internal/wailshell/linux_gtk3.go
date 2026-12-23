//go:build linux && gtk3

package wailshell

/*
#cgo pkg-config: gtk+-3.0 webkit2gtk-4.1
#include <gtk/gtk.h>
int dshLinuxInstallShell(GtkWindow *window, const char *css, int apply_palette);
*/
import "C"

import (
	"fmt"
	"net/url"
	"strings"
	"sync"
	"time"
	"unsafe"

	"github.com/wailsapp/wails/v3/pkg/application"

	"dsh-mygo/internal/platform"
)

// linuxShellPaletteCSS matches the native GTK chrome (menu bar, menus, dialogs)
// to the application's neutral dark palette seen in the Host UI: window
// #0f1115, surfaces #2c2c2e, borders #3a3a3d, text #e6e6e9. GTK still uses
// Adwaita-dark as its base so widget behavior stays intact, but the colors no
// longer drift toward Adwaita's bluish dark grays.
const linuxShellPaletteCSS = `
menubar {
  background-color: #0f1115;
  background-image: none;
  border: none;
  box-shadow: none;
  padding: 0 6px;
  min-height: 30px;
}
menubar > menuitem {
  color: #e6e6e9;
  padding: 5px 10px;
  margin: 3px 1px;
  border-radius: 4px;
}
menubar > menuitem:hover {
  background-color: #2c2c2e;
  color: #ffffff;
}
menubar > menuitem:disabled {
  color: #6b6b70;
}
menu, .menu,
popover, popover.background {
  background-color: #242426;
  background-image: none;
  color: #e6e6e9;
  border: 1px solid #3a3a3d;
  border-radius: 6px;
  padding: 4px;
}
menu menuitem {
  color: #e6e6e9;
  padding: 6px 12px;
  border-radius: 4px;
}
menu menuitem:hover {
  background-color: #3a3a3d;
  color: #ffffff;
}
menu menuitem:disabled {
  color: #6b6b70;
}
menu menuitem accelerator {
  color: #9a9aa0;
}
menu separator {
  background-color: #3a3a3d;
  min-height: 1px;
  margin: 4px 6px;
}
popover modelbutton {
  color: #e6e6e9;
}
popover modelbutton:hover {
  background-color: #3a3a3d;
  color: #ffffff;
}
tooltip, tooltip.background {
  background-color: #242426;
  color: #e6e6e9;
  border: 1px solid #3a3a3d;
  border-radius: 4px;
}
dialog, dialog.background {
  background-color: #1c1c1e;
  color: #e6e6e9;
}
dialog headerbar, dialog .titlebar {
  background-color: #242426;
  background-image: none;
  border: none;
  box-shadow: none;
  color: #e6e6e9;
}
dialog button {
  background-image: none;
  background-color: #2c2c2e;
  color: #e6e6e9;
  border: 1px solid #3a3a3d;
  box-shadow: none;
}
dialog button:hover {
  background-color: #3a3a3d;
}
`

var (
	linuxShellLogMu sync.Mutex
	linuxShellLogf  = func(format string, args ...any) { _ = fmt.Sprintf(format, args...) }
	// openExternalURL launches the desktop's default handler for a validated
	// http(s) URL; tests replace it to observe launches without a browser.
	openExternalURL = platform.OpenURL
)

// externalHTTPURL accepts only absolute http(s) URLs with a host. The shell
// hands the result to the system browser, so everything else is rejected
// instead of being forwarded.
func externalHTTPURL(raw string) (string, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" || strings.ContainsAny(raw, "\r\n\t\x00") {
		return "", false
	}
	parsed, err := url.Parse(raw)
	if err != nil || parsed.Host == "" {
		return "", false
	}
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return "", false
	}
	return parsed.String(), true
}

func openLinuxExternalURL(raw string) bool {
	target, ok := externalHTTPURL(raw)
	if !ok {
		return false
	}
	if err := openExternalURL(target); err != nil {
		linuxShellLogf("wails shell: open external URL: %v", err)
		return false
	}
	return true
}

func logLinuxShell(format string, args ...any) {
	linuxShellLogMu.Lock()
	logf := linuxShellLogf
	linuxShellLogMu.Unlock()
	logf(format, args...)
}

//export dshLinuxOpenExternal
func dshLinuxOpenExternal(uri *C.char) {
	if uri == nil {
		return
	}
	_ = openLinuxExternalURL(C.GoString(uri))
}

// installLinuxShellIntegration attaches the shell's native integrations to the
// GTK window once Wails has created it: menu/popup colors that match the app
// palette, and new-window handling that opens links in the system browser.
// WebKitGTK has no built-in popup handler, so without this the Host login's
// window.open() target never appears and "登录" looks like a dead button.
func installLinuxShellIntegration(window *application.WebviewWindow, logf func(string, ...any), applyPalette bool) {
	if window == nil {
		return
	}
	linuxShellLogMu.Lock()
	if logf != nil {
		linuxShellLogf = logf
	}
	linuxShellLogMu.Unlock()

	go func() {
		deadline := time.Now().Add(30 * time.Second)
		native := window.NativeWindow()
		for native == nil && time.Now().Before(deadline) {
			time.Sleep(50 * time.Millisecond)
			native = window.NativeWindow()
		}
		if native == nil {
			logLinuxShell("wails shell: GTK integration: window not ready")
			return
		}
		application.InvokeSync(func() {
			css := C.CString(linuxShellPaletteCSS)
			defer C.free(unsafe.Pointer(css))
			apply := C.int(0)
			if applyPalette {
				apply = 1
			}
			if C.dshLinuxInstallShell((*C.GtkWindow)(native), css, apply) == 0 {
				logLinuxShell("wails shell: GTK integration: web view not found")
			}
		})
	}()
}
