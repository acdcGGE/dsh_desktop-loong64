# 运行时管理

应用与 DSH 后端是两个发布单元：应用是壳，runtime 是 Node + DSH + `mygo-host` 入口 + `host/` bundle。`internal/runtimes` 管 store、安装与选择。

## 存储

设备级，不跟 `DSH_HOME` 走。根 = `%LOCALAPPDATA%\dsh-mygo\runtimes`（`appdir.Cache`）；几百 MB 不进漫游目录。

```text
<runtime-home>/
├─ state.json          # 选中项与已装条目
├─ downloads/          # 临时 .part
├─ .staging-*/         # 解压中，启动时清理
└─ <runtime-id>/       # 解压后的 runtime
```

条目 `Kind`：`managed`（catalog 下载/压缩包）、`external`（本机 `dsh`，PATH 探测）、`legacy`。

## 安装与选择

| 途径 | 方法 |
| --- | --- |
| 目录包 | `InstallArchive(ctx, path, progress)` |
| 发布资产 | `FetchCatalog` → `DownloadRuntime` → `InstallDownload`（GitHub `repos/<repository>/releases`） |
| 本机 DSH | `ProbeExternal` → `AddExternal`（记版本，命令失效时按 PATH 修复） |

`state.json` 只允许一个 `selected`；`Select(id)` / `Remove(id)` 写状态；`CleanupStaging()` 启动时清残留。开发用 `-runtime-dir <dir>` 直接指向解压目录，**不写** store。

## 启动与身份

`Launch(profile, cwd, dshHome)` 返回 `host.Config`、Host bundle 目录、runtime 身份；store 无选中项时返回 "no DSH runtime is selected"。`manifest.json` 描述平台、Node、入口、DSH 版本、app 兼容范围；`ParseManifest` / `ValidateInstalled` 校验平台、路径逃逸、保留名。身份 = Host bundle 版本 + DSH 版本，与 profile 播种和兼容性检查共用。

## 失败模式与测试

`state.json` 损坏→记录并视为无选中项，不静默删条目；路径逃逸→拒绝安装；下载中断→删 `.part`；外部 `dsh` 消失→按 PATH 重探、版本一致才修复；manifest 不兼容→拒绝选择/安装。

`runtimes` 包：manifest 解析与 fuzz、目录包安装与路径校验、catalog 过滤、external 探测、staging 清理。相关：[宿主监督](host-supervisor.md)、[打包与更新](packaging-updates.md)。
