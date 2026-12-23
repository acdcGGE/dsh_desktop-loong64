//go:build linux && gtk3

package wailshell

/*
#cgo pkg-config: gtk+-3.0 webkit2gtk-4.1
#include <gtk/gtk.h>
int dshLinuxInstallShell(GtkWindow *window, const char *dark_css, const char *light_css, const char *theme_js, int apply_palette);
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

// The shell styles GTK chrome with its own palette so the menu bar, menus and
// dialogs match the Host UI in both themes. Both palettes use the Host's
// neutral-bluish tokens: dark keeps the window's #0f1115 background with
// #e6e6e9 labels on #242426/#2c2c2e surfaces; light uses #ffffff surfaces,
// #1b1b1c labels and #ebeef2 hover fills. The base GTK theme is switched
// between Adwaita's light and dark variants alongside these colors so widgets
// the palette does not mention stay consistent too.
const linuxShellDarkPaletteCSS = `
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

const linuxShellLightPaletteCSS = `
menubar {
  background-color: #ffffff;
  background-image: none;
  border: none;
  box-shadow: none;
  padding: 0 6px;
  min-height: 30px;
}
menubar > menuitem {
  color: #1b1b1c;
  padding: 5px 10px;
  margin: 3px 1px;
  border-radius: 4px;
}
menubar > menuitem:hover {
  background-color: #ebeef2;
  color: #0f0f0f;
}
menubar > menuitem:disabled {
  color: #979da6;
}
menu, .menu,
popover, popover.background {
  background-color: #ffffff;
  background-image: none;
  color: #1b1b1c;
  border: 1px solid #d5d9e0;
  border-radius: 6px;
  padding: 4px;
}
menu menuitem {
  color: #1b1b1c;
  padding: 6px 12px;
  border-radius: 4px;
}
menu menuitem:hover {
  background-color: #ebeef2;
  color: #0f0f0f;
}
menu menuitem:disabled {
  color: #979da6;
}
menu menuitem accelerator {
  color: #6e7378;
}
menu separator {
  background-color: #e1e5ee;
  min-height: 1px;
  margin: 4px 6px;
}
popover modelbutton {
  color: #1b1b1c;
}
popover modelbutton:hover {
  background-color: #ebeef2;
  color: #0f0f0f;
}
tooltip, tooltip.background {
  background-color: #ffffff;
  color: #1b1b1c;
  border: 1px solid #d5d9e0;
  border-radius: 4px;
}
dialog, dialog.background {
  background-color: #f5f7fa;
  color: #1b1b1c;
}
dialog headerbar, dialog .titlebar {
  background-color: #ffffff;
  background-image: none;
  border: none;
  box-shadow: none;
  color: #1b1b1c;
}
dialog button {
  background-image: none;
  background-color: #ffffff;
  color: #1b1b1c;
  border: 1px solid #d5d9e0;
  box-shadow: none;
}
dialog button:hover {
  background-color: #ebeef2;
}
`

// linuxShellThemeBridgeJS runs inside the Host page (as a WebKit user script
// and once against the already-loaded document). The Host publishes its
// resolved scheme on <html> (inline color-scheme set by the theme presenter,
// plus data-ds-theme-source and body[data-ds-dark-theme]); watching those
// attributes lets the native GTK chrome follow light/dark switches without
// polling or touching Host state.
const linuxShellThemeBridgeJS = `(function () {
  if (window.__dshShellThemeBridge) {
    window.__dshShellThemeBridge.refresh();
    return;
  }
  var last = '';
  function readScheme() {
    var root = document.documentElement;
    if (!root) return '';
    var inline = (root.style.colorScheme || '').trim();
    if (inline === 'light' || inline === 'dark') return inline;
    var body = document.body;
    if (body && body.hasAttribute('data-ds-dark-theme')) return 'dark';
    var source = root.getAttribute('data-ds-theme-source');
    if (source === 'light' || source === 'dark') return source;
    var computed = '';
    try {
      computed = getComputedStyle(root).colorScheme || '';
    } catch (e) {}
    if (computed.indexOf('dark') >= 0 && computed.indexOf('light') < 0) return 'dark';
    if (computed.indexOf('light') >= 0 && computed.indexOf('dark') < 0) return 'light';
    try {
      if (window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches) return 'dark';
    } catch (e) {}
    return '';
  }
  function send() {
    var scheme = readScheme();
    if (!scheme || scheme === last) return;
    last = scheme;
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.dshTheme) {
        window.webkit.messageHandlers.dshTheme.postMessage(scheme);
      }
    } catch (e) {}
  }
  var root = document.documentElement;
  var observer = new MutationObserver(send);
  observer.observe(root, { attributes: true, attributeFilter: ['style', 'data-ds-theme-source'] });
  if (document.body) {
    observer.observe(document.body, { attributes: true, attributeFilter: ['data-ds-dark-theme'] });
  }
  try {
    if (window.matchMedia) {
      var media = matchMedia('(prefers-color-scheme: dark)');
      if (media.addEventListener) media.addEventListener('change', send);
      else if (media.addListener) media.addListener(send);
    }
  } catch (e) {}
  window.__dshShellThemeBridge = { refresh: send, observer: observer };
  send();
})();`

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

//export dshLinuxThemeChanged
func dshLinuxThemeChanged(scheme *C.char) {
	if scheme == nil {
		return
	}
	logLinuxShell("wails shell: GTK theme switched to %s", C.GoString(scheme))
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
			darkCSS := C.CString(linuxShellDarkPaletteCSS)
			defer C.free(unsafe.Pointer(darkCSS))
			lightCSS := C.CString(linuxShellLightPaletteCSS)
			defer C.free(unsafe.Pointer(lightCSS))
			themeJS := C.CString(linuxShellThemeBridgeJS)
			defer C.free(unsafe.Pointer(themeJS))
			apply := C.int(0)
			if applyPalette {
				apply = 1
			}
			if C.dshLinuxInstallShell((*C.GtkWindow)(native), darkCSS, lightCSS, themeJS, apply) == 0 {
				logLinuxShell("wails shell: GTK integration: web view not found")
			}
		})
	}()
}
