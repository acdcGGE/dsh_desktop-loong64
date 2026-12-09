# 宿主监督（Host Supervisor）

`internal/host.Supervisor` 是唯一拥有 Node Host 生命周期的组件：启动子进程、持有 stdin/stdout/stderr 管道、把 stderr 保留成有界尾部（默认 64 KiB）、停止 Host（先关 stdin，超时强杀；Windows 上用 Job Object 保证插件子进程一并回收）。它不解释会话，也不持有界面状态：界面是 Host 自己的 web 应用。

## 接口

| 方法 | 作用 |
| --- | --- |
| `Start(ctx, Config)` | 启动进程，建管道，加入 Job |
| `PID()` / `Done()` / `WaitError()` | 进程标识、退出信号与退出原因（壳用它把窗口切到失败页） |
| `StderrTail()` | 最后一段 stderr |
| `Stop(ctx)` | 关 stdin → 等待 → 强杀 |

`Config` 来自三处：`ResolveLaunch`（显式 `-host-command` / `-dsh-dir` / 打包 `host/`）、`RuntimeLaunch`（runtime store）、`ExternalLaunch`（PATH 上的 `dsh`）。

## 环境与工作目录

Host 继承启动环境，并显式设置 `DSH_HOME`（由 `-dsh-home` 决定）。API key 不进命令行、不进日志。Host 的 cwd 是应用目录，不是用户工作区；会话目录由 Host 侧管理。

## web 表面

Host 启动后把界面地址打到 stderr，一行 `dsh web: <url>`（`WebPanelURL` 解析）。壳收到后把窗口从加载页切到该 URL；超时显示失败页。`WriteWebPanelPatch` 把每次启动的 web 覆盖写进 `web.patch.yml`，只在私有 Host 入口时通过 `--patch` 传入。

## stdio

```text
Go ── stdin ──▶ Host    (壳不写协议帧，只保持管道；关闭即优雅停止信号)
Go ◀─ stderr ── Host    (日志、诊断、web surface 地址)
```

stdout 壳不消费。Host 日志必须走 stderr；stdout 出现日志视为 Host 侧缺陷。

## 失败处理

| 失败 | 处理 |
| --- | --- |
| 找不到 Host 入口 | 启动失败，窗口显示原因（提示传 `-runtime-dir`） |
| 90 s 内没有 web surface | 窗口改为「Host 没有就绪」失败页 |
| Host 中途退出 | 窗口改为「Host 已退出」失败页，不关窗 |
| 子进程杀不掉 / Job 创建失败 | 记录 PID 提示手动结束 / 拒绝运行无 Job 的 Host |

失败页都保留窗口与「界面 → 退出」菜单，原因写在页面上。

## 日志

壳日志（含 Host pid、surface ready、退出原因）写 `<log-dir>/shell.log` 并同时写 stderr；Host stderr 保留在 Supervisor 内存尾部，Host 自己也写日志文件。

## 测试

`host` 包：`WebPanelURL`、`EnsureWebBundle`、profile 播种/升级、`ResolveLaunch` 各分支、Stop 杀进程树。相关：[运行时管理](runtime-manager.md)、[profile 与 bundle](profile-bundle.md)、[架构](../architecture.md)。
