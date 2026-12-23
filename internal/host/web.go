package host

import (
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strings"
)

// WebPanelPrefix introduces the line the DSH web surface prints once its server
// is listening. The token in that URL is the only way in, and the Host writes it
// to stderr, which the parent process owns.
const WebPanelPrefix = "dsh web: "

// WebPanelPatchName is the per-launch overlay handed to the private Host entry.
const WebPanelPatchName = "web.patch.yml"

// ValidateWebPanelURL checks that a surface URL reported on the Host's stderr
// points at the local loopback server. The URL carries the session token, so a
// forged line must never navigate the window to an external host.
func ValidateWebPanelURL(raw string) error {
	parsed, err := url.Parse(raw)
	if err != nil {
		return fmt.Errorf("invalid web surface URL: %w", err)
	}
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return fmt.Errorf("web surface URL is not http or https")
	}
	if parsed.User != nil {
		return fmt.Errorf("web surface URL must not carry credentials")
	}
	hostname := parsed.Hostname()
	ip := net.ParseIP(hostname)
	if hostname != "localhost" && (ip == nil || !ip.IsLoopback()) {
		return fmt.Errorf("web surface URL is not on loopback")
	}
	return nil
}

// WebPanelURL extracts the first http URL from a Host stderr line, reporting
// whether the line was the web surface's startup notice at all. An URL outside
// loopback is rejected, since the URL carries the session token.
func WebPanelURL(line string) (string, bool) {
	if !strings.HasPrefix(line, WebPanelPrefix) {
		return "", false
	}
	for _, field := range strings.Fields(line[len(WebPanelPrefix):]) {
		if !strings.HasPrefix(field, "http://") && !strings.HasPrefix(field, "https://") {
			continue
		}
		if err := ValidateWebPanelURL(field); err != nil {
			return "", false
		}
		return field, true
	}
	return "", false
}

// WriteWebPanelPatch writes the overlay that decides what the web surface does
// for this launch. With the surface hosted in a window, the server must keep its
// URL but must not hand the session to the default browser; without it, a
// profile that still lists the web bundle stays quiet instead of serving on a
// fixed port.
func WriteWebPanelPatch(dir string, open bool) (string, error) {
	if dir == "" {
		return "", nil
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", fmt.Errorf("web panel: create %s: %w", dir, err)
	}
	body := "- id: web-runtime\n  disabled: true\n"
	if open {
		body = "- id: web-runtime\n  config:\n    openBrowser: false\n"
	}
	path := filepath.Join(dir, WebPanelPatchName)
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		return "", fmt.Errorf("web panel: write %s: %w", path, err)
	}
	return path, nil
}

// RunsPrivateHostEntry reports whether the launch command is the mygo-host
// entry, the only launcher that accepts the --patch overlay argument.
func RunsPrivateHostEntry(args []string) bool {
	for _, arg := range args {
		if strings.HasSuffix(arg, "mygo-host.mjs") {
			return true
		}
	}
	return false
}
