package host

import "testing"

func TestWebPanelURLRequiresLoopback(t *testing.T) {
	valid := []string{
		"dsh web: http://127.0.0.1:3080/?token=abc",
		"dsh web: http://localhost:3080/?token=abc",
		"dsh web: http://[::1]:3080/?token=abc",
	}
	for _, line := range valid {
		if _, ok := WebPanelURL(line); !ok {
			t.Errorf("WebPanelURL(%q) rejected a valid loopback URL", line)
		}
	}
	invalid := []string{
		"dsh web: http://evil.example/?token=abc",
		"dsh web: https://127.0.0.1.evil.example/?token=abc",
		"dsh web: http://user@127.0.0.1/?token=abc",
		"dsh web: ftp://127.0.0.1/?token=abc",
	}
	for _, line := range invalid {
		if got, ok := WebPanelURL(line); ok {
			t.Errorf("WebPanelURL(%q) accepted %q", line, got)
		}
	}
}
