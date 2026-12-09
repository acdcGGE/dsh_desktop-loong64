# dsh-mygo 测试版：开始使用

此测试版面向 Windows x64，通过 GitHub Releases 分发。安装包自带壳、Node、DeepSeek Harness runtime 与 pnpm（setup 约 169 MB），装完即可用，无需再单独下载运行时，也不需要 Go、Git 或命令行工具。

## 安装与启动

1. 从 Release Assets 下载 `dsh-mygo-<版本>-windows-x64-setup.exe` 即可，不需要另下 runtime。
2. 运行安装器，从开始菜单打开 **dsh-mygo**。安装面向当前 Windows 用户。
3. 首次启动直接用安装目录里的 `runtime\`（Node + DSH + host bundle）与 `pnpm\`；想换版本就用窗口菜单「界面 → Runtime」安装 `.tgz`、从在线目录下载或临时选目录。
4. 启动成功后，窗口就是 Host 的 web 应用，会话、模型、插件、审批、设置都在里面。

测试包用自签名证书，Windows 可能提示 Unknown publisher 或 SmartScreen。确认安装包来自维护者的 Release，用 `Get-FileHash <安装包路径> -Algorithm SHA256` 与 `SHA256SUMS.txt` 核对。随包的 `dsh-mygo-signing.cer` 只含公开证书，不需要导入系统信任。

## 完成第一轮对话

1. 在界面里选择项目文件夹；不同目录会新建会话，原会话与草稿保留。
2. 在连接/设置页填写 API key；凭据只写入本机 DSH、不回显，已配置不代表认证通过。环境里已有凭据可直接使用。
3. 发送一条消息（如「介绍一下这个项目的结构」）。在线对话需要有效的 DeepSeek API key、余额与网络，按账户计费。
4. 审批请求出现时检查内容后选择；需要中断时点停止。权限遵循当前会话设置。

## 日常使用

- 切换模型、推理强度、主题与语言：都在 web 界面的设置里。
- 找回对话：会话列表；重开后恢复最近会话。
- Host 异常：窗口显示错误页（带原因）；日志在状态目录的 `logs/shell.log`。
- runtime 管理在窗口菜单「界面 → Runtime」：切换、安装 `.tgz`、从在线目录下载、删除、临时选目录；命令行仍可用 `-runtime-dir`（解压目录，仅本次会话）、`-runtime-home`（store 根）、`-dsh-dir`（DSH checkout）、`-dsh-home`（会话与 profile 根）。

## 数据、更新与卸载

- 会话、设置、凭据默认在 `$DSH_HOME`（`~/.dsh`）；壳状态在 `%APPDATA%\dsh-mygo`，缓存与 runtime store 在 `%LOCALAPPDATA%\dsh-mygo`。
- API key 由 DSH 本地管理，不是系统密钥库；这些目录不要作为反馈附件或复制到公共位置。
- 没有自动更新：退出应用后运行新安装器覆盖安装；已装 runtime 与 `~/.dsh` 数据不被覆盖，卸载也不删除它们。
- 安装标识为 `com.acdcgge.dshmygo`：**从上游 `com.denislov.dshmygo` 版本升级前需先卸载旧版**，两者不能覆盖安装。

首发范围 Windows x64；macOS、自动更新与 web 侧首启引导在后续迭代。
