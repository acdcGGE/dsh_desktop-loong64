# 经验教训

> 重复踩到的坑。同一教训累计 3 次后固化到 [docs/code-standards.md](docs/code-standards.md)。
> 只在原生前端时期成立的条目已随代码删除，需要时查 git log。

## L-001 混淆设计文档的目标职责

- 出现次数：2 —— 固化：[D-001](docs/code-standards.md#d-001-设计文档描述目标态不描述实现进度)

## L-002 真实链路测试会静默跳过

- 出现次数：1
- 现象：`go test ./...` 全绿，但依赖真实环境的断言在缺变量时被 skip。
- 做法：报告结果时写明实际跑了什么；冒烟脚本要显式列出是否执行。

## L-003 构建产物存在不等于打包完成

- 出现次数：1
- 现象：`build/windows-amd64/` 有 exe 与安装器，但可能是旧的，或 runtime/`host/` 没跟着更新。
- 做法：以「干净环境装后能起 Host、`web surface ready`、退出无残留」为完成标准；提交里记产物大小与启动结果。

## L-005 精确版本绑定让升级变成事件

- 出现次数：1 —— Host 与 DSH 精确绑定，上游 rc 也可能拒绝启动。做法：DSH 升级作为独立任务，先跑 manifest 校验与冒烟再改 pin。

## L-006 同一事实写在多个文档

- 出现次数：1 —— 状态与路线只放 `docs/roadmap.md`；契约只放对应子系统文档；README/AGENTS 只保留定位与入口。

## L-007 测试的 defer 早于 t.Cleanup 执行

- 出现次数：1 —— `defer cancel()` 让 Host 在 `t.Cleanup` 前被杀。做法：先注册 `t.Cleanup(cancel)`，再注册进程清理。

## L-031 Host 资源不可复用，关闭与失败必须携带捕获实例

- 出现次数：1 —— 每次启动的 supervisor/pid 作为独立对象持有；关闭与失败只作用于捕获对象，迟到的失败不能影响新实例。

## L-037 图标有两条互相独立的链路

- 出现次数：2（12-09 两次返工）
- 现象：exe 图标已换，资源管理器仍显示旧图；换了 exe 图标，窗口/任务栏还是空白图标。
- 教训：① exe 图标走 PE 资源（`mygo build` 从 `resources/icon.png` 嵌入），Explorer 另有 `iconcache_*.db`；② 窗口/任务栏图标由 Wails 单独设置——先找资源 id 3，找不到才看 `application.Options.Icon`，而构建产物 id 不是 3，所以必须显式传 `Icon`。
- 做法：换图标后 `SHGetFileInfo` 验文件图标、`WM_GETICON` 验窗口图标；必要时清图标缓存并重启 explorer。

## L-038 推送目标仓库的对象库可能先坏掉

- 出现次数：1（12-09 推 `acdcGGE/dsh_desktop-loong64`）
- 现象：本地 `fsck` 干净、mirror clone 成功，但带历史 push 一直报 `did not receive expected object <sha>` / `index-pack failed`；空提交能推。
- 教训：错误里的 sha 既不在本地也不在远端可达对象里，说明服务端对象库/位图与 refs 不一致，客户端无法修复。
- 做法：确认是服务端问题后，推孤儿快照提交保证代码到位；完整历史需仓库 owner 重建仓库后再推。

## L-040 应用版本是 DSH 版本的视图

- 出现次数：1（12-09 把 `version` 改成等于 `dsh`）
- 现象：app/host 版本与 DSH 版本各写一份，每次升级要手改 6 处，容易漏一处被启动校验拒绝。
- 做法：`versions.json` 的 `version` 直接等于 `dsh`（含 `-rc.N`）；`node scripts/sync-identity.mjs` 同步其余副本，CI 用 `--check` 防止漂移。

## L-041 发布前先查同名 Release 属于哪个平台

- 出现次数：1（12-09 覆盖了 Linux 的 `v0.2.2-rc.5`）
- 现象：发布脚本按「同名就替换资产」，把 Linux 的 loong64/deb 包和 SHA256SUMS 删掉了。
- 做法：各平台用独立 tag（Windows `v<ver>-win64`）；发布前先 `GET releases/tags/<tag>` 看名称与资产，跨平台不复用 tag。

## L-039 换安装 identifier 会切断覆盖升级

- 出现次数：1（12-09 `com.denislov.dshmygo` → `com.acdcgge.dshmygo`）
- 现象：identifier 决定注册表卸载键与安装器身份；换掉后旧版安装器装出的版本无法被新包识别升级。
- 做法：换 identifier 时在路线图与 README/getting-started 声明「旧版需先卸载」，并同步 `smoke-installer.mjs` 的卸载键断言。
