# 测试

只证明两件事：壳能起、壳能停。界面由 Host 的 web 应用提供，不在本仓库测试范围内。

## 自动化

```sh
go test ./...
```

覆盖 6 个包：

- `startup`：flag 解析与按名拒绝（`-shell`、`-sdk-protocol`、`-session`）、`-runtime-dir` 直连。
- `wailshell`：启动超时、坏 URL、Host 中途退出时窗口留在失败页；`DataDirFor` 等纯函数。
- `host`：`WebPanelURL` 解析、`EnsureWebBundle`、patch 写入、profile 播种。
- `runtimes`：manifest 校验与 `Launch` 参数拼装。
- `appdir` / `version`：目录规则与版本常量的测试同步。

## 脚本

`node --check` 保证语法，实跑需要真实环境：

| 脚本 | 检查内容 |
| --- | --- |
| `scripts/smoke-packaged.mjs` | 打包目录启动：无 runtime 时退出原因正确；`-runtime-dir` 时出现 `web surface ready` |
| `scripts/smoke-installer.mjs` | 安装器安装后的同样两条路径（含 `com.acdcgge.dshmygo` 卸载键） |

脚本已改断言但未在干净机器实跑；发布前应各跑一次。

## 手工验收基线

启动后：Host 进程存活、`http://127.0.0.1:3080` 上至少两条 ESTABLISHED、`webview-exe-name=dsh-mygo` 的 msedgewebview2 进程若干、日志出现 `web surface ready`；退出后三者归零。

channel 协议 fixture、fake host、session 投影快照已随原生前端删除；不要重新引入按协议帧断言的测试。
