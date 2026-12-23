// Package wailshell hosts the DeepSeek Harness web surface in a Wails (WebView2)
// window. It is the second front end: instead of the native MyGo renderer it
// loads the Host's own web application, so every plugin's web half is available
// without a separate panel window.
//
// The shell owns exactly four things: start the Host, take the URL and token it
// prints, show the window, and stop the Host when the window closes. Session
// state, models and plugins all live behind the web application, not here.
package wailshell

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"html"
	"image"
	"image/png"
	"log"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/wailsapp/wails/v3/pkg/application"
	"github.com/wailsapp/wails/v3/pkg/events"

	"dsh-mygo/internal/host"
	"dsh-mygo/internal/runtimes"
	"dsh-mygo/internal/version"
)

// Config describes one shell launch. Either Runtimes is set (device runtime
// store) or Launch is used directly (development and explicit CLI launches).
type Config struct {
	Title string

	Runtimes   *runtimes.Manager
	Launch     host.Config
	LaunchErr  error
	Profile    string
	CWD        string
	DSHHome    string
	ProfileDir string

	// PrepareProfile installs the Host bundle into the given profile. Safe mode
	// starts on a second profile, so the name is part of the request.
	PrepareProfile func(profile, bundleDir string) error
	// Preflight prepares the profile for direct launches.
	Preflight        func() error
	PreflightSummary string

	// PatchDir receives the per-launch web overlay; DataDir is the WebView2
	// browser data directory. Both belong in the app's own state so a portable
	// install never writes to the user profile.
	PatchDir string
	DataDir  string

	// Icon is the window and taskbar icon, as PNG bytes. Wails only falls back
	// to it when the executable has no icon resource under the id it looks for,
	// and the build's icon may land under a different id, so pass it always.
	Icon []byte
	// MenuIcon is a small (22px) PNG for the top-level menu entry. GTK renders
	// menu bitmaps at native size, so the full-resolution window icon is too
	// large and gets cropped; a dedicated small asset keeps the menubar tidy.
	MenuIcon []byte

	Width  int
	Height int

	// SafeMode starts the Host on "<profile>-safe", a profile with no user
	// plugins, so a broken plugin cannot keep the window from opening.
	SafeMode bool

	// StartupTimeout bounds how long the window waits for the Host to print its
	// URL before giving up.
	StartupTimeout time.Duration
	// StopTimeout bounds how long a closing window waits for the Host to exit.
	StopTimeout time.Duration

	Logf func(format string, args ...any)
}

func (c *Config) logf(format string, args ...any) {
	if c.Logf != nil {
		c.Logf(format, args...)
		return
	}
	log.Printf(format, args...)
}

func (c *Config) profileName() string {
	if c.Profile != "" {
		return c.Profile
	}
	return "mygo"
}

func (c *Config) profileDir(profile string) string {
	if c.ProfileDir != "" {
		return c.ProfileDir
	}
	return filepath.Join(c.DSHHome, "profiles", profile)
}

// safeProfileName is the profile safe mode runs on. It is a sibling of the
// normal profile, so sessions and other DSH state stay shared while its
// package.json lists only the base bundles.
func safeProfileName(profile string) string {
	return profile + "-safe"
}

// resolveLaunch picks the Host invocation, preparing the profile it needs.
func (c *Config) resolveLaunch(profile string) (host.Config, error) {
	launch := c.Launch
	if c.Runtimes != nil {
		// The store has to be read before it can name a runtime: the native
		// front end does this in Start, and the shell starts no view model.
		if err := c.Runtimes.Load(); err != nil {
			return host.Config{}, fmt.Errorf("wails shell: runtime store: %w", err)
		}
		if _, ok := c.Runtimes.Selected(); !ok {
			return host.Config{}, errors.New("wails shell: no DSH runtime is selected; pass -runtime-dir <dir> to use an extracted runtime")
		}
		config, bundleDir, _, err := c.Runtimes.Launch(profile, c.CWD, c.DSHHome)
		if err != nil {
			return host.Config{}, err
		}
		launch = config
		if bundleDir != "" && c.PrepareProfile != nil {
			if err := c.PrepareProfile(profile, bundleDir); err != nil {
				return host.Config{}, err
			}
		}
	} else {
		if c.Preflight != nil {
			if err := c.Preflight(); err != nil {
				if summary := c.PreflightSummary; summary != "" {
					return host.Config{}, fmt.Errorf("%s: %w", summary, err)
				}
				return host.Config{}, err
			}
		}
		if c.LaunchErr != nil {
			return host.Config{}, c.LaunchErr
		}
		if c.Launch.Command == "" {
			return host.Config{}, errors.New("wails shell: no host command")
		}
	}
	// The surface has to exist before it can be hosted: the shell always needs
	// the web bundle, whatever the profile was built for.
	if err := host.EnsureWebBundle(c.profileDir(profile)); err != nil {
		return host.Config{}, err
	}
	return launch, nil
}

// loadingPage is the placeholder shown while the Host starts. It is a data URL
// because no page can be served before the Host's own server is listening.
func loadingPage() string {
	const page = `<!doctype html><html><head><meta charset="utf-8"><title>dsh-mygo</title>
<style>html,body{margin:0;height:100%;background:#0f1115;color:#c9d1d9;
font:14px/1.6 "Segoe UI",system-ui,sans-serif}#b{height:100%;display:flex;align-items:center;
justify-content:center;flex-direction:column;gap:18px}#s{width:28px;height:28px;border-radius:50%;
border:2px solid #30363d;border-top-color:#58a6ff;animation:r 1s linear infinite}
@keyframes r{to{transform:rotate(360deg)}}#t{letter-spacing:.4px}#h{color:#6e7681;font-size:12px}</style>
</head><body><div id="b"><div id="s"></div><div id="t">正在启动 DeepSeek Harness…</div>
<div id="h">Host 就绪后这里会换成工作界面</div></div></body></html>`
	return dataURL(page)
}

// failurePage replaces the spinner with a readable reason. A window that stays
// blank while the Host is gone misleads more than one that says what happened.
func failurePage(title, detail string) string {
	page := `<!doctype html><html><head><meta charset="utf-8"><title>dsh-mygo</title>
<style>html,body{margin:0;height:100%;background:#0f1115;color:#c9d1d9;
font:14px/1.6 "Segoe UI",system-ui,sans-serif}#b{height:100%;display:flex;align-items:center;
justify-content:center;padding:32px;box-sizing:border-box}#m{max-width:640px}#t{font-size:16px;margin-bottom:12px}
#d{color:#8b949e;white-space:pre-wrap;word-break:break-word}#h{color:#6e7681;font-size:12px;margin-top:18px}</style>
</head><body><div id="b"><div id="m"><div id="t">` + htmlEscape(title) + `</div><div id="d">` +
		htmlEscape(detail) + `</div><div id="h">关闭窗口退出，或用「界面 → 退出」。</div></div></div></body></html>`
	return dataURL(page)
}

func dataURL(page string) string {
	return "data:text/html;base64," + base64.StdEncoding.EncodeToString([]byte(page))
}

func htmlEscape(value string) string {
	return html.EscapeString(value)
}

// Run starts the Host, opens the window and blocks until it closes. It returns
// the Wails run error; the Host is always stopped before returning.
func Run(cfg Config) error {
	applyProcessMemoryBudget()
	linuxPalette := applyLinuxThemeDefault()
	if cfg.StartupTimeout <= 0 {
		cfg.StartupTimeout = 90 * time.Second
	}
	if cfg.StopTimeout <= 0 {
		// The Host ignores stdin EOF while its web panel is mounted, so the
		// graceful phase is short and the process-group kill does the rest.
		cfg.StopTimeout = 2 * time.Second
	}
	if cfg.Width <= 0 {
		cfg.Width = 1280
	}
	if cfg.Height <= 0 {
		cfg.Height = 820
	}

	// The web overlay is written once; every (re)start appends it to the
	// private Host entry.
	patchPath, err := host.WriteWebPanelPatch(cfg.PatchDir, true)
	if err != nil {
		cfg.logf("wails shell: web overlay: %v", err)
	}

	initialProfile := cfg.profileName()
	if cfg.SafeMode {
		initialProfile = safeProfileName(initialProfile)
	}
	launch, launchErr := cfg.resolveLaunch(initialProfile)

	// WebView2 refuses a data directory that does not exist yet; on a first run
	// the state root itself may be new. WebKitGTK manages its own data location,
	// so the directory only exists on Windows.
	if cfg.DataDir != "" && runtime.GOOS == "windows" {
		if err := os.MkdirAll(cfg.DataDir, 0o755); err != nil {
			return fmt.Errorf("wails shell: webview data directory: %w", err)
		}
	}

	app := application.New(application.Options{
		Name:        "dsh-mygo",
		Description: "DeepSeek Harness desktop client",
		Icon:        cfg.Icon,
		Windows: application.WindowsOptions{
			// Without this, WebView2 writes its browser data to
			// %APPDATA%\<exe>, which a portable install must never do.
			WebviewUserDataPath: cfg.DataDir,
		},
		// GTK takes the Wayland surface app_id from the program name, so it has
		// to carry the release identifier or a .desktop file will not match.
		Linux: application.LinuxOptions{
			ProgramName:   "dsh-mygo",
			ApplicationID: version.Identifier,
		},
	})
	var once sync.Once
	quit := func() {
		once.Do(app.Quit)
	}

	runner := &hostRunner{
		cfg:         &cfg,
		app:         app,
		quit:        quit,
		patchPath:   patchPath,
		baseProfile: cfg.profileName(),
		safeMode:    cfg.SafeMode,
	}

	// The web surface is an external page, so no script of ours runs inside it;
	// the window menu carries what the shell itself offers.
	menu := runner.menu()

	title := cfg.Title
	if title == "" {
		title = "dsh-mygo"
	}

	// The surface URL is known before the window exists. WebKit treats a
	// navigation that starts from an opaque loading page as cross-site, which
	// withholds the Host's SameSite=Strict session cookie and leaves the window
	// on its 401 page. Opening straight at the authenticated URL avoids both the
	// error frame and the extra reload.
	initialURL := loadingPage()
	var initialGen int
	var initialExit <-chan error
	var startupErr string
	if launchErr != nil {
		startupErr = launchErr.Error()
		initialURL = failurePage("没有可用的 Runtime", startupErr)
	} else if surface, gen, exited, err := runner.boot(launch); err != nil {
		startupErr = err.Error()
		initialURL = failurePage("无法启动 Host", startupErr)
	} else {
		initialURL, initialGen, initialExit = surface, gen, exited
	}

	window := app.Window.NewWithOptions(application.WebviewWindowOptions{
		Title:            title,
		Width:            cfg.Width,
		Height:           cfg.Height,
		MinWidth:         560,
		MinHeight:        420,
		URL:              initialURL,
		BackgroundColour: application.NewRGB(15, 17, 21),
		Windows:          application.WindowsWindow{Menu: menu},
		Linux:            application.LinuxWindow{Menu: menu, Icon: cfg.Icon},
	})
	runner.window = window
	installLinuxShellIntegration(window, cfg.logf, linuxPalette)
	if initialExit != nil {
		runner.watchExit(initialGen, initialExit)
	}
	// A first start that never reaches the web surface is usually a plugin
	// crash. Offer the plugin-free profile once the application is running:
	// a dialog raised before Run owns the platform app is dropped. The window
	// show event is not emitted by the GTK back end, so application startup is
	// the cross-platform trigger.
	if startupErr != "" && !cfg.SafeMode && cfg.Runtimes != nil {
		app.Event.OnApplicationEvent(events.Common.ApplicationStarted, func(*application.ApplicationEvent) {
			go runner.offerSafeMode(startupErr)
		})
	}

	runErr := app.Run()
	runner.stop()
	return runErr
}

// hostRunner owns the current Host process so the menu can switch runtimes
// without closing the shell. Each start gets a generation; watchers from an
// older Host are ignored instead of overwriting the new surface.
type hostRunner struct {
	cfg       *Config
	app       *application.App
	quit      func()
	window    *application.WebviewWindow
	patchPath string

	mu            sync.Mutex
	gen           int
	current       *host.Supervisor
	authenticated bool
	catalog       *runtimes.CatalogRelease
	catalogNote   string
	about         *application.WebviewWindow

	baseProfile string
	safeMode    bool
	// safeAsk makes the first-start recovery prompt fire once, whatever the
	// window manager does with repeated show events.
	safeAsk sync.Once
}

// profile is the DSH profile the next Host start uses.
func (r *hostRunner) profile() string {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.safeMode {
		return safeProfileName(r.baseProfile)
	}
	return r.baseProfile
}

func (r *hostRunner) safeEnabled() bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.safeMode
}

// toggleSafeMode restarts the Host on the plugin-free profile, or back on the
// normal one. The unsafe branch of a broken plugin usually manifests only at
// startup, so the switch follows the same stop/start path as a runtime pick.
func (r *hostRunner) toggleSafeMode() {
	r.mu.Lock()
	r.safeMode = !r.safeMode
	r.mu.Unlock()
	go r.switchTo(func() error { return nil })
}

// offerSafeMode asks, once, whether to restart on the plugin-free profile after
// the first Host start failed. Declining leaves the failure page in place, so
// the menu still offers the same switch by hand.
func (r *hostRunner) offerSafeMode(detail string) {
	r.safeAsk.Do(func() {
		dialog := r.app.Dialog.Question().
			SetTitle("启动失败").
			SetMessage("DeepSeek Harness 没能启动，可能是插件冲突。\n是否以安全模式（不加载插件）重启？\n\n" + detail)
		dialog.AddButton("以安全模式重启").SetAsDefault().OnClick(r.restartInSafeMode)
		dialog.AddButton("取消").SetAsCancel()
		dialog.Show()
	})
}

// restartInSafeMode switches to the plugin-free profile and boots the Host
// again on it.
func (r *hostRunner) restartInSafeMode() {
	r.mu.Lock()
	r.safeMode = true
	r.mu.Unlock()
	go r.switchTo(func() error { return nil })
}

func (r *hostRunner) showFailure(title, detail string) {
	r.mu.Lock()
	r.authenticated = false
	r.mu.Unlock()
	r.window.SetURL(failurePage(title, detail))
}

// boot starts the Host and waits for its authenticated surface URL. The window
// is created afterwards, so the first document is never the opaque loading
// page that makes WebKit drop the Host's SameSite=Strict session cookie. The
// returned channel carries the Host's wait error for the caller to watch once
// the window exists.
func (r *hostRunner) boot(launch host.Config) (string, int, <-chan error, error) {
	if r.patchPath != "" && host.RunsPrivateHostEntry(launch.Args) {
		launch.Args = append(append([]string{}, launch.Args...), "--patch", r.patchPath)
	}
	launch = useBundledPnpm(launch)

	r.mu.Lock()
	r.gen++
	gen := r.gen
	r.mu.Unlock()

	urls := make(chan string, 1)
	launch.OnStderr = func(line string) {
		if surface, ok := host.WebPanelURL(line); ok {
			r.cfg.logf("wails shell: web surface ready")
			select {
			case urls <- surface:
			default:
			}
		}
	}

	supervisor, err := host.Start(context.Background(), launch)
	if err != nil {
		return "", gen, nil, fmt.Errorf("wails shell: start host: %w", err)
	}
	r.cfg.logf("wails shell: host started pid=%d", supervisor.PID())
	r.mu.Lock()
	r.current = supervisor
	r.mu.Unlock()

	exited := make(chan error, 1)
	go func() { exited <- supervisor.WaitError() }()

	wait := r.cfg.StartupTimeout
	select {
	case surface := <-urls:
		if err := host.ValidateWebPanelURL(surface); err != nil {
			r.stop()
			return "", gen, nil, fmt.Errorf("无法打开 Host 界面: %v", err)
		}
		r.mu.Lock()
		r.authenticated = true
		r.mu.Unlock()
		return surface, gen, exited, nil
	case err := <-exited:
		r.mu.Lock()
		r.current = nil
		r.mu.Unlock()
		return "", gen, nil, fmt.Errorf("Host 已退出: %v", err)
	case <-time.After(wait):
		r.cfg.logf("wails shell: host did not publish its web surface in %s", wait)
		r.stop()
		return "", gen, nil, fmt.Errorf("在 %s 内没有收到 web surface 地址。检查日志目录，确认运行时可用后重启", wait)
	}
}

func (r *hostRunner) watchExit(gen int, exited <-chan error) {
	go func() {
		err := <-exited
		if !r.live(gen) {
			return
		}
		r.cfg.logf("wails shell: host exited: %v", err)
		r.showFailure("Host 已退出", fmt.Sprint(err))
	}()
}

// navigate loads a surface chosen from the menu. A window that has already
// authenticated at this origin needs a single navigation; one showing a failure
// page needs the same-site second pass to get past the 401 landing.
func (r *hostRunner) navigate(surface string, gen int, reauthenticate bool) {
	r.window.SetURL(surface)
	if !reauthenticate {
		return
	}
	time.AfterFunc(1800*time.Millisecond, func() {
		if !r.live(gen) {
			return
		}
		r.window.SetURL(surface)
	})
}

func (r *hostRunner) live(gen int) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.gen == gen
}

func (r *hostRunner) stop() {
	r.mu.Lock()
	r.gen++
	r.authenticated = false
	supervisor := r.current
	r.current = nil
	r.mu.Unlock()
	if supervisor == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), r.cfg.StopTimeout)
	defer cancel()
	if err := supervisor.Stop(ctx); err != nil {
		r.cfg.logf("wails shell: stop host: %v", err)
	}
}

func (r *hostRunner) switchTo(change func() error) {
	if err := change(); err != nil {
		r.showFailure("无法切换 Runtime", err.Error())
		r.window.SetMenu(r.menu())
		return
	}
	r.mu.Lock()
	wasAuthenticated := r.authenticated
	r.mu.Unlock()
	r.stop()

	launch, err := r.cfg.resolveLaunch(r.profile())
	if err != nil {
		r.showFailure("没有可用的 Runtime", err.Error())
		r.window.SetMenu(r.menu())
		return
	}
	surface, gen, exited, err := r.boot(launch)
	if err != nil {
		r.showFailure("无法启动 Host", err.Error())
		r.window.SetMenu(r.menu())
		return
	}
	r.watchExit(gen, exited)
	r.navigate(surface, gen, !wasAuthenticated)
	r.window.SetMenu(r.menu())
}

func (r *hostRunner) menu() *application.Menu {
	menu := application.NewMenu()
	ui := menu.AddSubmenu("界面")
	if len(r.cfg.MenuIcon) > 0 {
		if top := menu.FindByLabel("界面"); top != nil {
			top.SetBitmap(r.cfg.MenuIcon)
		}
	}
	choice := ui.AddSubmenu("Runtime")
	if r.cfg.Runtimes == nil {
		choice.Add("由启动参数指定").SetEnabled(false)
	} else {
		selected, hasSelected, list := r.cfg.Runtimes.Snapshot()
		if len(list) == 0 {
			choice.Add("（没有可用的 Runtime）").SetEnabled(false)
		}
		for _, item := range list {
			checked := hasSelected && item.ID == selected.ID
			choice.AddRadio(runtimeLabel(item), checked).OnClick(func(*application.Context) {
				r.switchTo(func() error { return r.cfg.Runtimes.Select(item.ID) })
			})
		}

		var removable []runtimes.Runtime
		for _, item := range list {
			if item.Kind == runtimes.KindManaged {
				removable = append(removable, item)
			}
		}
		if len(removable) > 0 {
			remove := choice.AddSubmenu("删除 Runtime")
			for _, item := range removable {
				remove.Add(runtimeLabel(item)).OnClick(func(*application.Context) {
					r.confirmRemove(item)
				})
			}
		}

		choice.AddSeparator()
		choice.Add("安装 Runtime 文件…").OnClick(func(*application.Context) {
			path, err := r.app.Dialog.OpenFile().
				CanChooseFiles(true).
				CanChooseDirectories(false).
				AddFilter("Runtime 包", "*.tgz;*.tar.gz").
				PromptForSingleSelection()
			if err != nil || path == "" {
				return
			}
			go r.switchTo(func() error {
				installed, err := r.cfg.Runtimes.InstallArchive(context.Background(), path, nil)
				if err != nil {
					return err
				}
				return r.cfg.Runtimes.Select(installed.ID)
			})
		})

		r.mu.Lock()
		catalog := r.catalog
		catalogNote := r.catalogNote
		r.mu.Unlock()
		if catalog != nil {
			expected := runtimes.CurrentExpected()
			var entries []runtimes.CatalogEntry
			for _, entry := range catalog.Catalog.Runtimes {
				if entry.Platform == expected.Platform && entry.Arch == expected.Arch {
					entries = append(entries, entry)
				}
			}
			if len(entries) > 0 {
				download := choice.AddSubmenu("下载 Runtime 版本")
				for _, entry := range entries {
					value := entry
					download.Add("DSH " + value.DSH + " · Node " + value.Node).OnClick(func(*application.Context) {
						go r.switchTo(func() error {
							installed, err := r.cfg.Runtimes.InstallDownload(context.Background(), *catalog, value, nil)
							if err != nil {
								return err
							}
							return r.cfg.Runtimes.Select(installed.ID)
						})
					})
				}
			}
			choice.Add("刷新在线版本（" + catalog.Tag + "）").OnClick(func(*application.Context) {
				r.refreshCatalog()
			})
		} else {
			label := "检查在线版本…"
			if catalogNote != "" {
				label = catalogNote
			}
			item := choice.Add(label)
			item.OnClick(func(*application.Context) { r.refreshCatalog() })
		}
		choice.AddSeparator()
		choice.Add("选择 Runtime 目录…").OnClick(func(*application.Context) {
			dir, err := r.app.Dialog.OpenFile().
				CanChooseFiles(false).
				CanChooseDirectories(true).
				PromptForSingleSelection()
			if err != nil || dir == "" {
				return
			}
			r.switchTo(func() error { return r.cfg.Runtimes.SetDirectDir(dir) })
		})
	}
	ui.AddSeparator()
	ui.AddCheckbox("安全模式（不加载插件）", r.safeEnabled()).OnClick(func(*application.Context) {
		r.toggleSafeMode()
	})
	ui.Add("退出").OnClick(func(*application.Context) { r.quit() })
	ui.AddSeparator()
	ui.Add("关于 dsh-mygo").OnClick(func(*application.Context) { r.showAbout() })
	return menu
}

// showAbout opens the About window: the app logo in the title bar and as the
// first line of the body, with every line of text centred below it.
func (r *hostRunner) showAbout() {
	node := ""
	if r.cfg.Runtimes != nil {
		if selected, ok := r.cfg.Runtimes.Selected(); ok {
			node = selected.Node
		}
	}
	page := aboutPage(r.cfg.Icon, version.App, "DeepSeek Harness 桌面客户端", [][2]string{
		{"应用版本", version.App},
		{"DSH 版本", version.DSH},
		{"Node 版本", node},
		{"协议版本", fmt.Sprintf("%d", version.Protocol)},
	}, "项目："+version.Repository)
	r.mu.Lock()
	if about := r.about; about != nil {
		r.mu.Unlock()
		about.Show()
		about.Focus()
		return
	}
	r.mu.Unlock()
	about := r.app.Window.NewWithOptions(application.WebviewWindowOptions{
		Title:            "关于 dsh-mygo",
		Width:            420,
		Height:           400,
		DisableResize:    true,
		HTML:             page,
		BackgroundColour: application.NewRGB(15, 17, 21),
		Linux:            application.LinuxWindow{Icon: r.cfg.Icon},
	})
	about.OnWindowEvent(events.Common.WindowClosing, func(*application.WindowEvent) {
		r.mu.Lock()
		if r.about == about {
			r.about = nil
		}
		r.mu.Unlock()
	})
	r.mu.Lock()
	r.about = about
	r.mu.Unlock()
	about.Focus()
}

// aboutLogoSize is the pixel side of the logo embedded in the About page. The
// full app icon can exceed WebView2's 2 MB NavigateToString limit once base64
// encoded, so the page gets a small copy.
const aboutLogoSize = 192

// aboutLogo shrinks the app icon to aboutLogoSize square. Unreadable input is
// returned unchanged so the page still shows something.
func aboutLogo(icon []byte) []byte {
	src, _, err := image.Decode(bytes.NewReader(icon))
	if err != nil {
		return icon
	}
	b := src.Bounds()
	if b.Dx() <= aboutLogoSize && b.Dy() <= aboutLogoSize {
		return icon
	}
	dst := image.NewRGBA(image.Rect(0, 0, aboutLogoSize, aboutLogoSize))
	for y := 0; y < aboutLogoSize; y++ {
		sy := b.Min.Y + y*b.Dy()/aboutLogoSize
		for x := 0; x < aboutLogoSize; x++ {
			sx := b.Min.X + x*b.Dx()/aboutLogoSize
			dst.Set(x, y, src.At(sx, sy))
		}
	}
	var out bytes.Buffer
	if err := png.Encode(&out, dst); err != nil {
		return icon
	}
	return out.Bytes()
}

// aboutPage is the self-contained document shown in the About window.
func aboutPage(icon []byte, name, subtitle string, rows [][2]string, footer string) string {
	logo := ""
	if len(icon) > 0 {
		logo = `<img id="logo" src="data:image/png;base64,` + base64.StdEncoding.EncodeToString(aboutLogo(icon)) + `" alt="dsh-mygo">`
	}
	var details strings.Builder
	for _, row := range rows {
		fmt.Fprintf(&details, `<div>%s：%s</div>`, htmlEscape(row[0]), htmlEscape(row[1]))
	}
	page := `<!doctype html><html><head><meta charset="utf-8"><title>关于 dsh-mygo</title>
<style>html,body{margin:0;height:100%;background:#0f1115;color:#c9d1d9;
font:14px/1.7 "Segoe UI",system-ui,sans-serif}#b{height:100%;display:flex;align-items:center;
justify-content:center;padding:24px;box-sizing:border-box;text-align:center}#m{display:flex;
flex-direction:column;align-items:center;gap:4px;max-width:100%}#logo{width:96px;height:96px;
border-radius:20px;margin-bottom:8px}#name{font-size:18px;font-weight:600;color:#e6edf3}
#sub{color:#8b949e}#info{margin-top:12px}#info div{white-space:nowrap}
#repo{margin-top:10px;color:#6e7681;font-size:12px}</style></head><body><div id="b"><div id="m">` +
		logo + `<div id="name">` + htmlEscape("dsh-mygo "+name) + `</div><div id="sub">` + htmlEscape(subtitle) +
		`</div><div id="info">` + details.String() + `</div><div id="repo">` + htmlEscape(footer) + `</div></div></div></body></html>`
	return page
}

// confirmRemove deletes an installed runtime after a confirmation, including
// its files under the runtime store.
func (r *hostRunner) confirmRemove(item runtimes.Runtime) {
	dialog := r.app.Dialog.Question().
		SetTitle("删除 Runtime").
		SetMessage("将删除 " + runtimeLabel(item) + " 及其文件，无法恢复。")
	dialog.AddButton("删除").OnClick(func() { r.removeRuntime(item) })
	dialog.AddButton("取消").SetAsCancel()
	dialog.Show()
}

func (r *hostRunner) removeRuntime(item runtimes.Runtime) {
	selected, ok := r.cfg.Runtimes.Selected()
	if ok && selected.ID == item.ID {
		// Removing the running runtime restarts the Host on whatever remains.
		go r.switchTo(func() error { return r.cfg.Runtimes.Remove(item.ID) })
		return
	}
	go func() {
		if err := r.cfg.Runtimes.Remove(item.ID); err != nil {
			r.showFailure("无法删除 Runtime", err.Error())
			return
		}
		r.window.SetMenu(r.menu())
	}()
}

// refreshCatalog fetches the release catalog in the background and rebuilds the
// menu with whichever runtimes match this platform. The running Host and the
// current page are untouched; the entry only becomes visible on the next menu
// open.
func (r *hostRunner) refreshCatalog() {
	if r.cfg.Runtimes == nil {
		return
	}
	go func() {
		release, err := r.cfg.Runtimes.FetchCatalog(context.Background(), true)
		expected := runtimes.CurrentExpected()
		r.mu.Lock()
		if err != nil {
			r.catalog = nil
			r.catalogNote = "在线版本不可用，点此重试"
		} else if !catalogHasPlatform(release.Catalog, expected) {
			r.catalog = nil
			r.catalogNote = "在线版本没有 " + expected.Platform + "/" + expected.Arch
		} else {
			r.catalog = &release
			r.catalogNote = ""
		}
		r.mu.Unlock()
		r.window.SetMenu(r.menu())
	}()
}

func catalogHasPlatform(catalog runtimes.Catalog, expected runtimes.Expected) bool {
	for _, entry := range catalog.Runtimes {
		if entry.Platform == expected.Platform && entry.Arch == expected.Arch {
			return true
		}
	}
	return false
}

func runtimeLabel(item runtimes.Runtime) string {
	switch item.Kind {
	case runtimes.KindDirect:
		return "目录 " + item.Dir
	case runtimes.KindLegacy:
		return "随包 Runtime（Node " + item.Node + "）"
	case runtimes.KindExternal:
		return "外部 DSH " + item.DSH + "（Node " + item.Node + "）"
	case runtimes.KindManaged:
		return "已安装 Runtime（Node " + item.Node + "）"
	default:
		return item.ID
	}
}

// DataDirFor resolves the WebView2 data directory inside the app's state root.
// An empty root falls back to the default Wails location, which the caller
// should avoid on a portable install. Linux does not use it: WebKitGTK keeps
// its data in the XDG directories, keyed by the application id.
func DataDirFor(stateRoot string) string {
	if stateRoot == "" {
		return ""
	}
	return filepath.Join(stateRoot, "webview")
}

// DefaultStopTimeout exposes the stop budget for callers that only log it.
const DefaultStopTimeout = 10 * time.Second
