# dsh-mygo 文档

dsh-mygo 是 DeepSeek Harness 的桌面壳：Wails（Windows 上为 WebView2）托管 DSH 自己的 web 应用，Node 进程负责 DSH agent runtime。壳只负责启动/停止 Host 与窗口。

## 阅读路线

| 目标 | 顺序 |
| --- | --- |
| 查当前进度与下一步 | [开发进度与路线图](roadmap.md) |
| 查经验教训 / 固化规范 | [LESSONS.md](../LESSONS.md) / [编码与文档规范](code-standards.md) |
| 第一次了解项目 | 本页 → [架构](architecture.md) → [研究：DSH 组合](research/dsh-composition.md) |
| 开始写代码 | [架构](architecture.md) → [UI 壳层](subsystem/ui-shell.md) → [宿主监督](subsystem/host-supervisor.md) |
| 改 Host 侧 | [profile 与 bundle](subsystem/profile-bundle.md) → [交互](subsystem/interaction.md) |
| 改会话展示或设置 | 改 Host 侧 web 应用；壳只负责窗口与 [UI 壳层](subsystem/ui-shell.md) |
| 改 runtime 安装/下载/切换 | [运行时管理](subsystem/runtime-manager.md) → [宿主监督](subsystem/host-supervisor.md) |
| 打包发布 | [打包与更新](subsystem/packaging-updates.md) → [运行时管理](subsystem/runtime-manager.md) |
| 测试版安装与首次使用 | [开始使用](getting-started.md) |
| 查子系统索引 / 取舍原因 | [subsystem/README.md](subsystem/README.md) / [research/README.md](research/README.md) |

## 文档分层

- [roadmap.md](roadmap.md)：状态、缺口、里程碑与验收的唯一主页。
- [code-standards.md](code-standards.md)：重复 3 次后固化、或项目所有者直接指定的硬规则。
- [../LESSONS.md](../LESSONS.md)：开发过程中的经验教训与出现次数。
- `docs/research/`：立项时的事实调研，回答"为什么这样选"，不描述实现契约。
- `docs/architecture.md`：跨子系统结构、进程边界、数据流、关键决策。
- `docs/subsystem/`：一个子系统一份文档：职责、接口、失败模式与测试。
- `AGENTS.md`：给协作 agent 的路由与硬规则，改代码前先读。

## 文档约定

- 一个事实只有一个主页，其他文档链接过去，不复制。
- 设计文档描述目标态契约，不写实现进度；未实现的目标保留，进度与缺口放路线图。
- 代码路径、方法名、协议字段名保持英文原文；每份文档末尾列相关文档。
