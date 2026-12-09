# 子系统文档

| 文档 | 负责 | 关键契约 |
| --- | --- | --- |
| [ui-shell.md](ui-shell.md) | Wails/WebView2 壳层 | 启动序列、窗口、失败模式 |
| [host-supervisor.md](host-supervisor.md) | Node Host 的启动、stdio、web surface、停止 | 进程边界与生命周期 |
| [profile-bundle.md](profile-bundle.md) | DSH profile 与 `@dsh-mygo/host` bundle | 播种、web bundle、兼容性 |
| [runtime-manager.md](runtime-manager.md) | runtime store、安装/下载/选择 | 独立发布、manifest |
| [interaction.md](interaction.md) | 审批与用户提问 | answerer 装在哪、界面在 web 端 |
| [packaging-updates.md](packaging-updates.md) | 打包与更新 | 两个发布单元、便携包 |
| [testing.md](testing.md) | 测试策略 | 自动化范围、冒烟脚本 |

阅读顺序：新加入 `ui-shell` → `host-supervisor` → `interaction`；改 Host `profile-bundle` → `runtime-manager`；发布 `packaging-updates` → `testing`。

相关：[架构](../architecture.md) · [研究](../research/README.md) · [路线](../roadmap.md) · [AGENTS.md](../../AGENTS.md)
