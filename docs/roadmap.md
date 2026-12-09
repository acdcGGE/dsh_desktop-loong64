# 开发进度与路线图

> 2026-12-09 起只有一种前端：Wails（WebView2）托管 Host 的 web 应用。本页只记录壳相关的进度、缺口、路线与决策；原生 MyGo UI 的历史已随实现移除，需要时查 git log。

## 1. 结论

当前是**单一 Wails 壳 + 独立 Node/DSH runtime** 的形态：壳约 12.5 MB、安装器 168.9 MB（自带 runtime 与 pnpm）；窗口只托管 Host 的 web 应用，会话/模型/插件/审批全部在 web 端。

一句话：**壳已经收干净，剩下的都是"装得上、用得顺"的工程问题——干净机器验收、更新链路、WebView2 依赖与 macOS。**

## 2. 事实快照

| 项 | 值 |
| --- | --- |
| 版本 | identifier `com.acdcgge.dshmygo`；repository `acdcGGE/dsh_desktop-loong64`；app/host `0.2.2-rc.5`（与 DSH 同版本）；`protocolVersion 1`；DSH `0.2.2-rc.5`；Node 24+ |
| 壳 | Go + Wails v3.1.0 + WebView2（158.x）；`go tool mygo build` 约 8 分钟（runtime 逐个签名 + NSIS 压缩） |
| 产物 | `dsh-mygo.exe` 约 12.5 MB；安装器 168.9 MB（含 `runtime/` 与 `pnpm/`）；便携 zip 约 5 MB（exe + `host/` + `icon.png` + `portable`） |
| 数据目录 | 状态 `%APPDATA%\dsh-mygo`（`logs`、`webview`、`editing-*.json`、`window-state.json`）；缓存/runtime store `%LOCALAPPDATA%\dsh-mygo` |
| profile | `$DSH_HOME/profiles/mygo`（历史名字，保持不变以免丢会话） |
| 端到端验收 | `-runtime-dir` 启动：Host pid 存活、3080 两条 ESTABLISHED、WebView2 5 进程、日志 `web surface ready`；退出后归零 |
| 测试 | `go test ./...` 通过；真实 Host 组合需 `DSH_MYGO_DSH_DIR` |

## 3. 关键变更记录

- **应用版本跟随 DSH（2026-12-09）**：`versions.json` 的 `version` 等于 `dsh`（含 `-rc.N`），兼容区间为 `[version, 下一个 patch)`；`scripts/sync-identity.mjs` 一处同步到 `mygo.json`、Go 常量与 host 包（`--check` 供 CI）。版本比较改为 semver：`0.2.2-rc.5 < 0.2.2`，预发布段数字先于字母。
- **安装包自带 runtime 与 pnpm（2026-12-09）**：`prepare-app-bundle.mjs` 把 `runtime/`（Node 24.21.0 + DSH 0.2.2-rc.5 + host + manifest）与 pnpm 10.15.0 装进 `resources/runtime`、`resources/pnpm`（gitignore），安装器 5.9 MB → **168.9 MB**，首启无需参数。`prepare-release` 强制校验随包清单与 `versions.json` 一致、必须有 `pnpm/bin/pnpm.cjs`；smoke 与 `release.test` 改为断言"必须带、且能用"。
- **Windows 合并 Linux 分支改造（2026-12-09）**：Linux 那批提交（runtime 选择/安装/下载/删除、安全模式与首启失败弹窗、先等 surface 再建窗直接打开鉴权 URL、退出等待缩到 2 s、随包 runtime 作为默认、`-runtime-dir` 降级为会话内选择）本身是跨平台实现，Windows 端同步后 `go build ./...`、`go vet ./...`、`go test ./...` 与 Node 脚本测试（11 项）全部通过。Windows 侧补齐的差异：`pnpm` shim 在 Windows 写成 `pnpm.cmd`（CRLF + `%*`，路径不转义），PATH 前缀在 Windows 下大小写不敏感（环境里常写作 `Path`）；`shell_test` 与 `pnpm_test` 去掉 Unix 假设（可执行位只在 Unix 断言）。
- **Linux 支持（2026-12-09）**：窗口走 Wails 的 GTK3 + WebKitGTK 4.1 后端（`-tags gtk3`），应用标识 `com.acdcgge.dshmygo`、Linux 窗口图标与「界面 → 退出」菜单；数据目录沿用 XDG（`~/.config/dsh-mygo`、`~/.cache/dsh-mygo`）。已交叉编译 loong64（`build/linux-loong64/dsh-mygo`，12 MB），qemu 下动态库全部可解析、`-h` 正常；未在 loong64 真机跑窗口。插件冲突时，「界面 → 安全模式」或 `-safe-mode` 会切到 `<profile>-safe`（仅 base/host/web bundle），Host 在同一 `DSH_HOME` 上重启，插件不再加载；取消勾选切回原 profile。首次启动失败（Host 未发布 web surface）会自动弹窗提供「以安全模式重启」，避免窗口只停在失败页。

自包含 pacman 包（x86_64）把 Node/DSH runtime 放在 `runtime/` 旁，store 无选择时自动使用；Host 子进程带 `Pdeathsig`，壳被信号杀死也不会留下 Node。包内另带 pnpm（`pnpm/`），启动时生成指向当前 runtime Node 的 shim，并置于 Host PATH 最前，插件市场不再受系统 pnpm（包括旧版 Desktop 留下的坏 shim）影响。打包时去掉 104 MB source map、musl/其他平台的 sharp 与 node-pty 预编译件、`package-lock.json`，`strip` Node 二进制，zstd 用 `-19`，安装包 209 MB → 138 MB（安装后约 1.2 GB）。窗口菜单「界面 → Runtime」可列出并切换 runtime，「删除 Runtime」删除已安装条目及其文件（删除当前项时自动回落到随包 runtime），「安装 Runtime 文件…」导入本地包，「检查在线版本…」按平台过滤 GitHub Releases 目录（目前只有 win32 runtime），「选择 Runtime 目录…」支持临时目录。WebKit 会把从 data: 加载页发起的导航当作跨站，SameSite=Strict 会话 cookie 不随 token 重定向发送；启动时先等 Host 输出 surface 再创建窗口，直接打开鉴权 URL，只有从失败页切换时才二次导航。关闭窗口的优雅等待缩到 2 秒，随后杀掉整个进程组，避免长时间无响应。图标已裁掉白色外边并让圆角外透明。
- **单一前端（2026-12-09）**：主程序 = `startup.Prepare` → `wailshell.Run`。启动序列：解析 launch → `EnsureWebBundle` → 写 web overlay（`--patch`）→ `host.Start` → 读到 surface 行 → `window.SetURL`；90 s 未就绪退出。结束：`shutdown` 后 10 s 内 `Stop`；Host 中途死亡立即关窗；Job Object 保证壳崩则 Host 一起结束。窗口默认 1280×820、最小 560×420、loading 页；菜单只有「界面 → 退出」；不向页面注入脚本。
- **删除原生前端**：`internal/{view,app,channel,frontend,projection,protocol,interaction,attachment,preferences,i18n,ids,workspace,webpanel}`、`cmd/spike`、旧协议 fixtures 与 fake host；`resources/host` 里的 stdio 协议栈（channel/transport/server 及 12 个模块、10 个测试）与 `mygo-channel` 也一并删除。`-shell`/`-sdk-protocol`/`-session` 按名报错。
- **体积**：壳 22.3 MB → 16.4 MB（双壳）→ **12.5 MB**；安装器 7.75 MB → 4.2 MB（app-only）→ **168.9 MB**（自带 runtime 与 pnpm）。
- **安装标识**：`com.denislov.dshmygo` → `com.acdcgge.dshmygo`，repository 指向 `acdcGGE/dsh_desktop-loong64`。旧安装器不能覆盖升级新包，需先卸载旧版。
- **安装位置与便携模式（2026-12-08）**：安装器可换盘/换目录；`-portable` 或 exe 旁的 `portable`/`portable.txt` 把 runtime store、`DSH_HOME`、日志、状态与 WebView2 数据放到 exe 旁 `data/`；显式参数与 `DSH_HOME` 环境变量优先。
- **插件实测（2026-12-09）**：`dsh-our-free-model` 以 `--patch` 注入的面板能作为 web 端插件加载。

## 4. 缺口

**发布阻塞**

- **干净机器首启**：安装器已自带 runtime，store 无选择时直接使用；仍需在干净 Windows VM 上验收一次。
- **运行时发布验收**：独立 `.tgz` 的公开下载与 catalog 需随新版本重建（当前在线目录仍指向 host 0.1.2 的旧 runtime，会被新 app 过滤）。
- **签名**：自签名 Authenticode 已接入；无干净机器验收、无 macOS 签名/公证、无 detached signature/增量下载。

**壳层**

- 更新链路（Wails updater）未接入；应用/runtime 更新验证范围未重验。
- 单实例与深链（`dsh-mygo://`）未实现。
- WebView2 依赖系统运行时；缺失时的提示与安装引导未做。
- surface URL 带 token 只走进程内；未限制 Host 只监听回环（需与 Host 侧确认）。

**Host 侧**（web 应用承担，壳不介入）：会话删除/fork、运行中 attach、后台审批/提问、compaction、RPC 级取消、`settings/get|set`、大附件分片等。

**工程**：无三平台矩阵（Linux 已交叉编译 loong64，未真机验收）；CI 不含真实 Host 组合；smoke 脚本已改断言但未在干净机器跑过。

## 5. 推荐路线

- **M1 装得上**：web 侧首启页（选已装 DSH / 导入 `.tgz` / 下载）；安装器 smoke 改成"装完 → 首启 → 引导 → 一个 mock 回合"；干净 Windows VM 验收 + 签名校验。
- **M2 壳的完成度**：单实例 + 深链；启动失败的可读窗口；WebView2 缺失引导；更新器接入。
- **M3 发布工程**：CI 加真实 Host job 与产物一致性检查；macOS `.app`/`.dmg`、WebKit 壳、公证；干净机器跑通 smoke。

## 6. 未决问题

- 便携包是否随带 runtime（现状：不带，靠 `-runtime-dir`）。
- 是否需要为上游 `dsh-mygo` 保留兼容的 identifier 迁移（现状：不保留，旧安装需手工卸载）。
