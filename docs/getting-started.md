# dsh-mygo 测试版：开始使用

此测试版面向 Windows x64，通过 GitHub Releases 分发。安装器只含壳（约 12 MB）；Node 与 DeepSeek Harness 作为独立 runtime bundle 分发（约 212 MB），也可在已装 Node 24+ 与精确版本 DSH 的机器上复用。无需 Go、Git 或命令行工具。

## 安装与启动

1. 从 Release Assets 下载 `dsh-mygo-<版本>-windows-x64-setup.exe`，同时下载对应的 `dsh-mygo-runtime-*.tgz`。
2. 运行安装器，从开始菜单打开 **dsh-mygo**。安装面向当前 Windows 用户。
3. **当前没有首启引导**：窗口显示「正在启动 DeepSeek Harness…」，随后连到 Host 的 web 应用；没有可用 runtime 时日志报 `no DSH runtime is selected` 并退出。提供 runtime 的方式：
   - `dsh-mygo.exe -runtime-dir <解压后的 runtime 目录>`；
   - 复制一份已安装的 DSH 并配 `-dsh-dir <目录>`；
   - 便携包（exe 旁有 `portable` 标记）把数据与 runtime 放在 exe 旁 `data/`。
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
- runtime 切换/新增目前只有命令行：`-runtime-dir`（解压目录）、`-runtime-home`（store 根）、`-dsh-dir`（DSH checkout）、`-dsh-home`（会话与 profile 根）。图形化管理是主要缺口，见 [路线图](roadmap.md)。

## 数据、更新与卸载

- 会话、设置、凭据默认在 `$DSH_HOME`（`~/.dsh`）；壳状态在 `%APPDATA%\dsh-mygo`，缓存与 runtime store 在 `%LOCALAPPDATA%\dsh-mygo`。
- API key 由 DSH 本地管理，不是系统密钥库；这些目录不要作为反馈附件或复制到公共位置。
- 没有自动更新：退出应用后运行新安装器覆盖安装；已装 runtime 与 `~/.dsh` 数据不被覆盖，卸载也不删除它们。
- 安装标识为 `com.acdcgge.dshmygo`：**从上游 `com.denislov.dshmygo` 版本升级前需先卸载旧版**，两者不能覆盖安装。

首发范围 Windows x64；macOS、自动更新与 web 侧首启引导在后续迭代。
