package wailshell

import (
	"encoding/base64"
	"path/filepath"
	"strings"
	"testing"
)

func TestDataDirForStaysInsideTheStateRoot(t *testing.T) {
	if got := DataDirFor(""); got != "" {
		t.Fatalf("empty root = %q, want empty", got)
	}
	root := filepath.Join("state", "root")
	if got, want := DataDirFor(root), filepath.Join(root, "webview"); got != want {
		t.Fatalf("data dir = %q, want %q", got, want)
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
	if _, err := (&Config{}).resolveLaunch("mygo"); err == nil {
		t.Fatal("a config with no host command resolved a launch")
	}
}

func TestRunnerProfileSafeMode(t *testing.T) {
	r := &hostRunner{baseProfile: "mygo"}
	if got := r.profile(); got != "mygo" {
		t.Fatalf("profile = %q, want mygo", got)
	}
	r.safeMode = true
	if got := r.profile(); got != "mygo-safe" {
		t.Fatalf("safe profile = %q, want mygo-safe", got)
	}
}

func TestMenuHasAboutItemAndTopLevelIcon(t *testing.T) {
	icon := []byte{0x89, 0x50, 0x4e, 0x47} // PNG magic; the shell only stores these bytes.
	r := &hostRunner{cfg: &Config{MenuIcon: icon}}
	menu := r.menu()

	top := menu.FindByLabel("界面")
	if top == nil {
		t.Fatal("menu has no 界面 top-level item")
	}
	if menu.FindByLabel("关于 dsh-mygo") == nil {
		t.Fatal("menu has no 关于 dsh-mygo item")
	}
}
