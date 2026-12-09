# 研究文档

本目录只留仍然成立的调研，回答"为什么这样选"，不描述实现；契约见 [架构](../architecture.md) 与 [子系统](../subsystem/README.md)。

| 文档 | 回答的问题 | 结论 |
| --- | --- | --- |
| [dsh-composition.md](dsh-composition.md) | DSH 的 profile / bundle 如何组合？ | profile 决定加载哪些 bundle；web 界面也是 bundle |

已删除的调研：通道协议方案、dsh-TUI 参考、重构工具取舍（对应代码已删除）。参考版本：DeepSeek Harness `0.2.2-rc.5`，以实际检出的源码为准。

## 结论摘要

1. surface 由 profile 决定；`dsh-base` 提供 agent runtime，界面由 `dsh-web-app` 提供。
2. 壳是 Wails/WebView2，只加载 Host 的 web 应用，不自绘 UI。
3. Host 与壳之间只剩进程边界和一个 URL：Host 把 `dsh web: <url>` 打到 stderr。
