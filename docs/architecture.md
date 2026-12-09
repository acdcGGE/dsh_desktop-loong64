# dsh-mygo 架构

## 1. 目标与非目标

dsh-mygo 是 DeepSeek Harness 的桌面壳：用 Wails（Windows 上为 WebView2）托管 DSH 自己的 web 应用，窗口里就是完整界面。壳只做四件事：拉起 Host、接收它打印的 URL、显示窗口、关窗时停 Host。首发 Windows x64，macOS 随后。

不做的事：不自绘界面、不在 Go 里跑 Cordis/JS、不做多窗口/托盘/内嵌第三方网页、不做 Electron API 兼容或旧 Desktop 的更新迁移。

## 2. 系统上下文

```text
┌──────────────────────────────────────────────────────────────┐
│ 壳进程（Go + Wails）                                          │
│  startup：flag / CWD / $DSH_HOME / 状态根 / preflight         │
│  appdir：%APPDATA%\dsh-mygo、%LOCALAPPDATA%\dsh-mygo          │
│  wailshell.Run：Host 启动 → 窗口 → 关窗停 Host                │
│  HostSupervisor：spawn / stderr 尾 / 生命周期                 │
│  RuntimeManager：安装/校验/选择 runtime，解析 launch           │
└───────────────────────────────┬──────────────────────────────┘
                                │ spawn: node mygo-host.mjs [--patch <overlay>]
                                │ stderr: 日志与「dsh web: <url>」
┌───────────────────────────────▼──────────────────────────────┐
│ 选中的 DSH runtime（managed bundle 或 existing DSH）          │
│  dsh-base：llm / agent / session / tools / ...                │
│  dsh-web-app：web 服务与界面                                  │
│  @dsh-mygo/host：startup provider、approval/question answerer │
│  $DSH_HOME/profiles/mygo + 第三方插件（含各自 web 端）         │
└───────────────────────────────┬──────────────────────────────┘
                                │ HTTP：127.0.0.1:<port>/?<token>
┌───────────────────────────────▼──────────────────────────────┐
│ WebView2 窗口：Host 的 web 应用（唯一界面）                    │
└──────────────────────────────────────────────────────────────┘
```

```text
装好的 Windows 包（默认目录）：

%APPDATA%\dsh-mygo\
├─ logs\shell.log         Host pid、surface ready、退出原因
├─ web.patch.yml          传给 Host 的 --patch 覆盖
└─ webview\               WebView2 用户数据

%LOCALAPPDATA%\dsh-mygo\
├─ runtimes\              runtime store（导入/下载的 runtime）
└─ pnpm-bin\pnpm.cmd      Host PATH 最前，指向当前 runtime 的 Node

%USERPROFILE%\.dsh\       $DSH_HOME
├─ profiles\mygo\
└─ profiles\mygo-safe\    安全模式：只含基础 bundle
```

## 3. 进程与职责

| 进程 | 职责 |
| --- | --- |
| 壳（Go） | 窗口（loading 页 → Host surface，最小 560×420）；flag/目录解析；Host 监督（启动、stderr 尾、surface 识别、停止、崩溃关窗）；runtime 下载/导入/校验/选择；壳自有状态（日志、web overlay、WebView2 目录）；Job Object、单实例、窗口菜单 |
| Host（Node） | agent 生命周期与 turn；模型访问；工具执行；session log/settings/credentials；web 界面与插件 web 端；对壳只暴露 stderr 里的 `dsh web: <url>` |

Profile 是组合根，名为 `mygo`（历史名字，保持不变以免丢失已有会话）：

```json
{
  "name": "dsh-mygo-profile",
  "private": true,
  "dsh": {
    "profile": {
      "bundles": ["@deepseek-ai/dsh-base", "@dsh-mygo/host"]
    }
  }
}
```

细节见 [profile 与 bundle](subsystem/profile-bundle.md)。

## 4. 运行流程

- **启动**：`startup.Prepare` 解析 flag 与目录 → `wailshell.Run` 拉起 Host、等 surface 地址、开窗；细节见 [UI 壳层](subsystem/ui-shell.md)。

```sh
go run . -runtime-dir I:\runtime\dsh-0.2.2-rc.5-win32-x64   # 解压目录，仅本次会话
go run . -dsh-dir I:\Workspace\dsh                          # DSH checkout（node --import tsx apps/cli/src/bin.ts）
go run . -portable                                          # 数据全放 exe 旁 data\
```

- **一个回合**：用户在 web 界面输入 → Host 写 user message → agent loop 调模型与工具 → 流式事件更新界面 → 审批/提问在界面内完成 → idle。壳不参与任何一步，看不到会话内容。
- **关闭**：关窗先 `shutdown`，10 s 内停 Host、超时强杀；Host 先退出则壳记录并关窗；壳崩溃由 Job Object 连带结束 Host。

## 5. 传输与真相源

- 壳 ↔ Host：进程 spawn + stderr 文本（日志与 surface 行）。壳不解析会话协议，也不实现任何自定义协议。
- Web 界面 ↔ Host：本地 HTTP（`127.0.0.1:<port>/?<token>`），Host 自己服务；壳拿 URL 直接交给 WebView2，不代理、不注入。
- DSH session log 是唯一真相（Host 写入/恢复/投影）；壳只持久化壳自己的东西：runtime store、窗口状态、日志、WebView2 目录。

## 6. 安全与隐私

- Host 是本地可信进程；第三方插件以用户权限运行，与 Web 版相同。
- surface URL 带 token，只在进程内传递，不写日志；凭据不进 stdout/stderr/日志；web overlay 只含面板补丁。
- 权限策略由 base 的 sandbox/approval 决定，界面不能绕过。

## 7. 打包、更新与测试

安装器自带 runtime（Node + DSH + host bundle + manifest）与 pnpm，开箱即可启动；同一 runtime 也可作为独立 `.tgz` 分发，按 `protocolVersion`、host 版本与兼容范围校验。细节见 [打包与更新](subsystem/packaging-updates.md) 与 [运行时管理](subsystem/runtime-manager.md)。

测试分四层，对应用例：

```sh
go test ./...                        # 单元：flag/目录、launch 解析、Host 监督、runtime store
node scripts/smoke-packaged.mjs      # 壳集成：-runtime-dir 启动，检查 pid、surface、窗口、退出清理
DSH_MYGO_DSH_DIR=I:\Workspace\dsh go test ./...   # Host 集成：真实 dsh --profile mygo
node scripts/smoke-installer.mjs     # 发布：干净环境安装/卸载 + 签名校验
```

见 [测试](subsystem/testing.md)。

## 8. 关键决策

| 决策 | 选择 | 理由 |
| --- | --- | --- |
| UI 技术 | Wails + WebView2 托管 Host web 应用 | 一份界面、插件 web 端直接可用 |
| Profile | `dsh-base` + 自有 bundle | 复用 agent runtime |
| 产品协议 | 无自定义协议 | 壳与 Host 之间只有进程边界和一个 URL；界面协议归 DSH web 应用 |
| 传输 | 进程 spawn + 本地 HTTP | 壳拿 URL 直接交给 WebView2，不代理、不注入 |
| 会话真相 | DSH session log | 模型可见 ⟺ 已记录；界面不造第二份真相 |
| 打包 | 应用 + 随包 runtime + 可选独立 `.tgz` | 开箱可用；独立包留给要换 runtime 的人 |
| 命名 | 产品名与 `mygo` profile、数据目录保留；安装标识 `com.acdcgge.dshmygo` | 名称是已有身份，改名会丢 profile 绑定；安装标识换成自有域名，避免与上游安装器共用卸载键 |
