# 交互（审批与用户提问）

全部界面与协议都在 Host 的 web 应用里。壳不转发、不渲染、不缓存任何审批或问答消息。

DSH 的两类人机交互由 profile 里的 bundle 处理：

| 交互 | 触发 | 谁回答 |
| --- | --- | --- |
| 审批 | 工具执行前，权限层发 `approval/request` | `@dsh-mygo/host` 注册的 listener；界面是 web 表单 |
| 用户提问 | 模型调用 `ask_user_question` | 同一个 bundle 注册的 provider；界面是 web 表单 |

`@deepseek-ai/dsh-web-app` 提供表单；`@dsh-mygo/host` 只把请求接到自己拥有的 agent，其它请求委托给 `next()`。

## 对壳的要求

- 壳不实现 answerer：没有 bundle 时审批返回 `unavailable`、提问返回 `NO_PROVIDER`，而不是挂起。这是 Host 侧的事。
- 壳不把请求当会话状态；窗口刷新/重开只影响显示，未决请求由 Host 保持。
- token、命令参数、问题内容不写进 `shell.log`。

## 权限模式

由 DSH 的 `permissionPresets` 服务写入会话日志；`DSH_PERMISSION_MODE` 只提供新会话初值。sandbox/approval 的实际策略由 DSH 决定，界面不提供绕过入口。

## 失败模式

| 失败 | 处理（Host 侧） |
| --- | --- |
| 未注册 answerer | 立即返回 unavailable / NO_PROVIDER |
| 界面关闭 | 取消未决请求，工具收到 cancelled |
| 重复回答 | `stale-request`，不改变已决结果 |
| Host 退出 | 所有未决请求取消 |

## 测试

`host` 包的 profile 测试验证 bundle 被正确播种；审批与问答的端到端行为属于 DSH 侧。相关：[profile 与 bundle](profile-bundle.md)、[宿主监督](host-supervisor.md)。
