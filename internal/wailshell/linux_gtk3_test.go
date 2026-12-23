//go:build linux && gtk3

package wailshell

import (
	"errors"
	"strings"
	"testing"
)

func TestExternalHTTPURLValidation(t *testing.T) {
	valid := map[string]string{
		"https://chat.deepseek.com/dsh/authorize?theme=dark": "https://chat.deepseek.com/dsh/authorize?theme=dark",
		"http://127.0.0.1:8080/callback?code=1":              "http://127.0.0.1:8080/callback?code=1",
		"  https://example.com/path  ":                       "https://example.com/path",
	}
	for input, want := range valid {
		got, ok := externalHTTPURL(input)
		if !ok || got != want {
			t.Fatalf("externalHTTPURL(%q) = (%q, %v), want (%q, true)", input, got, ok, want)
		}
	}
	rejected := []string{
		"",
		"about:blank",
		"javascript:alert(1)",
		"file:///etc/passwd",
		"data:text/html,hi",
		"https://",
		"//example.com/no-scheme",
		"/relative/path",
		"https://example.com/\r\nInjected: header",
		"https://example.com/\x00",
	}
	for _, input := range rejected {
		if got, ok := externalHTTPURL(input); ok {
			t.Fatalf("externalHTTPURL(%q) = %q, accepted; want rejected", input, got)
		}
	}
}

func TestOpenLinuxExternalURLUsesOpenerOnlyForHTTP(t *testing.T) {
	previous := openExternalURL
	t.Cleanup(func() { openExternalURL = previous })

	var opened []string
	openExternalURL = func(url string) error {
		opened = append(opened, url)
		return nil
	}
	if openLinuxExternalURL("https://chat.deepseek.com/dsh/authorize") != true {
		t.Fatal("valid https URL was not opened")
	}
	if openLinuxExternalURL("about:blank") {
		t.Fatal("about:blank must not be opened externally")
	}
	if len(opened) != 1 || opened[0] != "https://chat.deepseek.com/dsh/authorize" {
		t.Fatalf("opened = %v", opened)
	}

	openExternalURL = func(string) error { return errors.New("no handler") }
	if openLinuxExternalURL("https://example.com") {
		t.Fatal("open failure was reported as success")
	}
}

func TestLinuxShellPalettesMatchHostUI(t *testing.T) {
	dark := []string{"menubar", "menu menuitem", "#0f1115", "#2c2c2e", "#3a3a3d", "#e6e6e9"}
	for _, needle := range dark {
		if !strings.Contains(linuxShellDarkPaletteCSS, needle) {
			t.Fatalf("dark palette CSS is missing %q", needle)
		}
	}
	light := []string{"menubar", "menu menuitem", "#ffffff", "#1b1b1c", "#ebeef2", "#d5d9e0"}
	for _, needle := range light {
		if !strings.Contains(linuxShellLightPaletteCSS, needle) {
			t.Fatalf("light palette CSS is missing %q", needle)
		}
	}
	if strings.Contains(linuxShellLightPaletteCSS, "#0f1115") || strings.Contains(linuxShellDarkPaletteCSS, "#ebeef2") {
		t.Fatal("palette CSS constants appear to be swapped")
	}
}

func TestLinuxShellThemeBridgeWatchesHostThemeSignals(t *testing.T) {
	for _, needle := range []string{
		"data-ds-dark-theme",
		"data-ds-theme-source",
		"style.colorScheme",
		"MutationObserver",
		"messageHandlers.dshTheme",
	} {
		if !strings.Contains(linuxShellThemeBridgeJS, needle) {
			t.Fatalf("theme bridge script is missing %q", needle)
		}
	}
}
