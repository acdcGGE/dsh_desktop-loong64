package wailshell

import (
	"bytes"
	"encoding/base64"
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestProcessMemoryBudgetDefaultsAndOverride(t *testing.T) {
	keys := make([]string, 0, len(processMemoryDefaults))
	previous := map[string]string{}
	present := map[string]bool{}
	for _, entry := range processMemoryDefaults {
		keys = append(keys, entry.key)
		if value, ok := os.LookupEnv(entry.key); ok {
			previous[entry.key] = value
			present[entry.key] = true
		}
	}
	t.Cleanup(func() {
		for _, key := range keys {
			if present[key] {
				_ = os.Setenv(key, previous[key])
				continue
			}
			_ = os.Unsetenv(key)
		}
	})

	for _, key := range keys {
		if err := os.Unsetenv(key); err != nil {
			t.Fatal(err)
		}
	}
	applyProcessMemoryBudget()
	for _, entry := range processMemoryDefaults {
		if got := os.Getenv(entry.key); got != entry.value {
			t.Fatalf("%s = %q, want %q", entry.key, got, entry.value)
		}
	}

	if err := os.Setenv("JSC_gcMaxHeapSize", "33554432"); err != nil {
		t.Fatal(err)
	}
	if err := os.Setenv("GSK_RENDERER", "ngl"); err != nil {
		t.Fatal(err)
	}
	applyProcessMemoryBudget()
	if got := os.Getenv("JSC_gcMaxHeapSize"); got != "33554432" {
		t.Fatalf("explicit JSC_gcMaxHeapSize was overwritten: %q", got)
	}
	if got := os.Getenv("GSK_RENDERER"); got != "ngl" {
		t.Fatalf("explicit GSK_RENDERER was overwritten: %q", got)
	}
}

func TestLinuxShellOwnsThemeUnlessGTKThemeIsSet(t *testing.T) {
	previous, present := os.LookupEnv("GTK_THEME")
	t.Cleanup(func() {
		if present {
			_ = os.Setenv("GTK_THEME", previous)
		} else {
			_ = os.Unsetenv("GTK_THEME")
		}
	})

	_ = os.Unsetenv("GTK_THEME")
	if got := linuxShellOwnsTheme(); got != (runtime.GOOS == "linux") {
		t.Fatalf("linuxShellOwnsTheme() = %v on %s, want %v", got, runtime.GOOS, runtime.GOOS == "linux")
	}
	if got, ok := os.LookupEnv("GTK_THEME"); ok {
		t.Fatalf("linuxShellOwnsTheme set GTK_THEME = %q", got)
	}

	if err := os.Setenv("GTK_THEME", "Adwaita"); err != nil {
		t.Fatal(err)
	}
	if linuxShellOwnsTheme() {
		t.Fatal("explicit GTK_THEME must keep ownership of the native theme")
	}
	if got := os.Getenv("GTK_THEME"); got != "Adwaita" {
		t.Fatalf("explicit GTK_THEME was overwritten: %q", got)
	}
}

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

func TestAboutPageLeadsWithTheLogoAndCentresText(t *testing.T) {
	icon := []byte{0x89, 0x50, 0x4e, 0x47}
	html := aboutPage(icon, "0.3.0-rc.3", "DeepSeek Harness 桌面客户端",
		[][2]string{{"应用版本", "0.3.0-rc.3"}, {"DSH 版本", "0.3.0-rc.3"}}, "项目：acdcGGE/dsh_desktop-loong64")
	logo := "data:image/png;base64," + base64.StdEncoding.EncodeToString(icon)
	if !strings.Contains(html, logo) {
		t.Fatal("about page carries no logo")
	}
	if strings.Index(html, logo) > strings.Index(html, "<div id=\"name\">") {
		t.Fatal("about page logo is not the first body line")
	}
	if !strings.Contains(html, "text-align:center") {
		t.Fatal("about page text is not centred")
	}
	for _, want := range []string{"dsh-mygo 0.3.0-rc.3", "应用版本：0.3.0-rc.3", "DSH 版本：0.3.0-rc.3", "项目：acdcGGE/dsh_desktop-loong64"} {
		if !strings.Contains(html, want) {
			t.Fatalf("about page is missing %q", want)
		}
	}
}

func TestAboutLogoShrinksUnderWebViewLimit(t *testing.T) {
	src := image.NewRGBA(image.Rect(0, 0, 1024, 1024))
	for y := 0; y < 1024; y++ {
		for x := 0; x < 1024; x++ {
			src.Set(x, y, color.RGBA{200, 60, 40, 255})
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, src); err != nil {
		t.Fatal(err)
	}
	small, err := png.Decode(bytes.NewReader(aboutLogo(buf.Bytes())))
	if err != nil {
		t.Fatal(err)
	}
	if b := small.Bounds(); b.Dx() != aboutLogoSize || b.Dy() != aboutLogoSize {
		t.Fatalf("about logo is %dx%d, want %d square", b.Dx(), b.Dy(), aboutLogoSize)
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
