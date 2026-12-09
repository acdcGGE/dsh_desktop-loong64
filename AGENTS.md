# AGENTS.md — dsh-mygo

dsh-mygo 是 DeepSeek Harness 的桌面壳：Wails（WebView2）托管 Host 自己的 web 应用，Node Host 用 `dsh-base` + 自有 bundle。壳只负责 Host 生命周期与窗口。

当前阶段：**唯一界面是 Host 的 web 应用；安装包自带 Node+DSH runtime 与 pnpm，应用版本跟随 DSH 版本。** 首发 Windows x64，macOS 随后。进度、缺口与里程碑只在 [docs/roadmap.md](docs/roadmap.md)。

## 文档路由

改代码前，先读对应文档：

| 你要改什么 | 先读 |
| --- | --- |
| 文档索引与阅读路线 | [docs/README.md](docs/README.md) |
| 当前进度、缺口与下一步 | [docs/roadmap.md](docs/roadmap.md) |
| 经验教训 / 固化规则 | [LESSONS.md](LESSONS.md) / [docs/code-standards.md](docs/code-standards.md) |
| 整体结构、进程边界、数据流 | [docs/architecture.md](docs/architecture.md) |
| Wails 壳、启动序列、窗口、失败模式 | [docs/subsystem/ui-shell.md](docs/subsystem/ui-shell.md) |
| Host 启动、stdio、web surface、退出 | [docs/subsystem/host-supervisor.md](docs/subsystem/host-supervisor.md) |
| profile / bundle / DSH 组合 | [docs/subsystem/profile-bundle.md](docs/subsystem/profile-bundle.md)、[research/dsh-composition.md](docs/research/dsh-composition.md) |
| runtime store、安装/下载/切换 | [docs/subsystem/runtime-manager.md](docs/subsystem/runtime-manager.md) |
| 审批、用户提问、权限模式 | [docs/subsystem/interaction.md](docs/subsystem/interaction.md) |
| 打包、签名、更新 | [docs/subsystem/packaging-updates.md](docs/subsystem/packaging-updates.md) |
| 测试 | [docs/subsystem/testing.md](docs/subsystem/testing.md) |
| 测试版安装与首次使用 | [docs/getting-started.md](docs/getting-started.md) |
| 会话展示、设置、模型、凭据 | 改 Host 侧的 web 应用；界面不在本仓库 |

## 硬规则

1. **单一 web 表面.** 窗口只托管 Host 的 web 应用（Wails/WebView2）；不自绘界面，不向页面注入脚本（外部页面没有 Wails runtime）。
2. **壳不管界面.** 会话、模型、插件、审批、设置的实现都在 Host；壳代码不出现会话状态、不解析会话协议。壳与 Host 之间只有进程边界和一个 URL。
3. **会话真相在 Host.** DSH session log 是唯一真相；界面只做投影，不把本地状态回写成历史。
4. **必须有 answerer.** 新增审批/提问能力时同时实现 Host 侧 answerer；没有 answerer 的调用会挂起或立即失败。
5. **stdout 不承载协议.** 壳读 stderr 里的日志与 `dsh web: <url>` 行；Host 日志必须走 stderr，stdout 保持干净。
6. **跨进程输入全部不可信.** 校验字段、类型、大小；id/路径按不可信处理。
7. **不记录 secret.** API key、token、cookie、附件内容、证书私钥/PFX 密码不进日志、崩溃报告、错误消息或版本库；surface URL 带 token，只走进程内。
8. **版本化 manifest.** 破坏性变更提升 `protocolVersion`；应用与 runtime 按兼容范围配对，不假设"碰巧能启动"。
9. **慢活不占主线程.** 下载、解压、进程等待放 goroutine；跨线程只碰 `window.SetURL` / `app.Quit`，不持有或重建窗口状态。
10. **profile 是组合根.** 不改 DSH core；通过 bundle patch 增加/覆盖/禁用行。行 id 是兼容接口。

## 仓库布局

```text
main.go              壳入口：flag、日志、wailshell.Run
mygo.json            MyGo 构建配置（identifier、图标、安装器）
versions.json        发布身份：identifier、repository、版本、DSH pin
internal/appdir/     目录解析（UserData / Cache / Logs / Resources）
internal/host/       Host 进程监督、launch 解析、profile 播种、web surface
internal/platform/   子进程 Job Object
internal/runtimes/   runtime store、manifest/catalog、安装、external
internal/startup/    flag 绑定与校验、Plan
internal/version/    版本号
internal/wailshell/  Wails 窗口与 Host 编排
cmd/metrics/         指标工具
scripts/             build-runtime、prepare-app-bundle、sync-identity、签名、smoke
resources/           icon.png、host/（随应用分发的 bundle）、runtime/ 与 pnpm/（脚本装配，gitignore）
docs/                架构、子系统、研究、路线图
```

## 命令

```sh
go tool mygo dev                    # 开发运行
go tool mygo build                  # 打包（exe + 安装器 + 复制 resources）
node scripts/build-runtime.mjs      # 构建独立 runtime（Node + DSH 闭包 + manifest + tgz）
node scripts/self-sign.mjs          # 生成/复用自签名证书
node scripts/verify-signatures.mjs  # 校验打包产物签名
node scripts/smoke-packaged.mjs     # 打包产物 smoke
node scripts/smoke-installer.mjs    # 安装/卸载 smoke（需干净环境）
go test ./...                       # 单元测试
go vet ./...                        # vet

go run . -runtime-dir <dir> -dsh-home <临时目录>   # 已解压 runtime
go run . -dsh-dir <checkout> -dsh-home <临时目录>  # DSH source checkout
go run . -host-command <cmd> -host-arg <arg> -dsh-home <临时目录>
```

打包后 store 无选择时直接用随包 runtime；`go run .`（没有 `resources/runtime`）在不传以下任一参数时报 `no DSH runtime is selected` 退出。

## 文档约定

- 设计文档描述目标态，不是现状快照；判据与正反例见 [D-001](docs/code-standards.md)。进度、缺口与"何时完成"只写路线图与 git log。
- 一个事实一个主页。重复 3 次的教训或项目所有者直接指定的规则固化到 [docs/code-standards.md](docs/code-standards.md)。
- 提交信息按 [D-002](docs/code-standards.md#d-002-任务完成后用-git-commit-记录影响子系统--实现功能) 写：标题 `type(scope): summary`，正文列影响子系统、实现功能、契约变化与实际跑过的检查。
- 任务开始前通读 `docs/`；未定事项只放路线图的"未决问题"；新增文档后在本文件的路由上加一行。

## 验证

```sh
go test ./internal/wailshell && go run . -runtime-dir <解压目录>   # 改壳：窗口→ web surface ready →退出无残留
go test ./internal/host ./internal/startup                         # 改 Host 边界
go test ./internal/runtimes ./internal/host                        # 改 runtime/profile
go tool mygo build && node scripts/smoke-installer.mjs              # 改打包：干净环境装/卸
```

改文档：核对链接、契约自洽；不写成进度口吻。

## 提交

- 每完成一个可验证的任务做一个提交，不混入无关改动；检查未通过不提交。
- 提交正文见 [D-002](docs/code-standards.md#d-002-任务完成后用-git-commit-记录影响子系统--实现功能)；禁止 `update`、`fix` 这类无信息提交。
