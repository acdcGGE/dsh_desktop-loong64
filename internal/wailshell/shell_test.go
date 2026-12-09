package wailshell

import (
	"encoding/base64"
	"strings"
	"testing"
)

func TestDataDirForStaysInsideTheStateRoot(t *testing.T) {
	if got := DataDirFor(""); got != "" {
		t.Fatalf("empty root = %q, want empty", got)
	}
	if got := DataDirFor(`I:\state`); got != `I:\state\webview` {
		t.Fatalf("data dir = %q", got)
	}
}

func TestLoadingPageIsSelfContained(t *testing.T) {
	page := loadingPage()
	const prefix = "data:text/html;base64,"
	if !strings.HasPrefix(page, prefix) {
		t.Fatalf("loading page is not a base64 data URL: %.40q", page)
	}
	raw, err := base64.StdEncoding.DecodeString(page[len(prefix):])
	if err != nil {
		t.Fatal(err)
	}
	html := string(raw)
	if !strings.Contains(html, "<html>") || !strings.Contains(html, "正在启动") {
		t.Fatalf("loading page content = %q", html)
	}
	// It must not reach out for anything: no page is served before the Host is.
	if strings.Contains(html, "http://") || strings.Contains(html, "https://") {
		t.Fatal("loading page references an external URL")
	}
}

func TestResolveLaunchWithoutAHostCommandFails(t *testing.T) {
	if _, err := (&Config{}).resolveLaunch(); err == nil {
		t.Fatal("a config with no host command resolved a launch")
	}
}
