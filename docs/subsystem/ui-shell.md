# UI 壳层（Wails Shell）

只有一个进程、一个窗口：Wails（Windows 上是 WebView2）托管 Host 自己的 web 应用。壳做四件事——启动 Host、接收它打印的 URL、显示窗口、关窗时停 Host。启动期间显示内联 loading 页（data URL）；原生部分只有窗口和「界面 → 退出」菜单。

## 文件

| 文件 | 责任 |
| --- | --- |
| `main.go` | 唯一入口：`MYGO_GENERATE` 早退 → `startup.BindFlags/Validate/Prepare` → `wailshell.Run`；`platform.KeepChildrenInJob()` 保证 Host 不成为孤儿 |
| `internal/startup/` | flag 解析、CWD/`$DSH_HOME`/日志/状态根解析、direct launch 判定、preflight；按名字拒绝已删除的 `-shell` / `-sdk-protocol` / `-session` |
| `internal/appdir/` | 状态 `%APPDATA%\dsh-mygo`、缓存/runtime store `%LOCALAPPDATA%\dsh-mygo`、`logs`、exe 旁 `resources` |
| `internal/wailshell/` | `Run(Config)`：解析 launch → 写 web overlay → `host.Start` → 等 `WebPanelURL` → 开窗 → 退出时 `Stop`；窗口配置含 `Icon` |
| `internal/host/` | Host 监督（`Start`/`Stop`/`Done`）、surface URL 识别、`EnsureWebBundle`、profile seed |
| `internal/runtimes/` | runtime store：选中项、下载/导入/校验、`Launch()` 解析出 `host.Config` |
| `internal/version/` | 版本与 bundle 常量 |

## 启动序列

1. `startup.Prepare` 解析 flag 与目录（portable、状态根、`$DSH_HOME`）。
2. 选 launch：runtime store 或显式 `-host-command` / `-dsh-dir` / `-runtime-dir`；`EnsureWebBundle` 补 profile 的 web 端，写 overlay，私有 Host 入口才追加 `--patch`。
3. 建 WebView2 数据目录 → `host.Start` 拉起 Node。
4. stderr 匹配到 surface 行即就绪，`window.SetURL(surface)`。
5. 90 s 未就绪、URL 非法或 Host 中途退出：窗口换成错误页，保留菜单退出。

## 窗口与系统集成

- web 页面没有 Wails runtime，`ExecJS` 只进 pending 队列，因此壳不向页面注入脚本。
- WebView2 数据目录固定为 `<状态根>/webview`；`webview-exe-name=dsh-mygo` 是排查窗格进程的依据。
- 关窗时关 stdin 等 Host 退出，10 s 超时强杀；子进程在 Job Object 里，壳被杀时 Host 一起结束。

## 失败模式

| 失败 | 处理 |
| --- | --- |
| 没有已选 runtime | 报 `no DSH runtime is selected` 并退出（提示用 `-runtime-dir`） |
| 选中 runtime 失效 / Host 启动失败 | 报错退出，stderr 尾部进日志 |
| 90 s 内没有 web surface / URL 非法 | 窗口换错误页，保留菜单退出 |
| Host 中途退出 | 窗口换错误页（带退出原因） |
| WebView2 缺失 | Wails 启动失败，错误原样上报 |

## 测试

`go test ./internal/wailshell ./internal/startup ./internal/host ./internal/runtimes`；端到端：`dsh-mygo.exe -runtime-dir <dir> -dsh-home <dir> -ui-state-dir <dir>`，验收点见 [测试](testing.md)。打包验收见 [打包与更新](packaging-updates.md)。
