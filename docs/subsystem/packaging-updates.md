# 打包与更新

## 两个发布单元

| 单元 | 内容 | 产物 |
| --- | --- | --- |
| 应用 | Go 二进制 + `host/` bundle + `icon.png` | `dsh-mygo.exe`、`dsh-mygo Setup <ver> amd64.exe` |
| runtime | Node + DSH + 私有入口 + `host/` + manifest | `.tgz` / `build/runtime/`（独立发布） |

安装器不含 Node、DSH 或 runtime。

## 应用布局

```text
build/windows-amd64/
├─ dsh-mygo.exe
├─ dsh-mygo Setup 0.1.2 amd64.exe
├─ icon.png
└─ host/                    # @dsh-mygo/host bundle
```

运行期：状态在 `%APPDATA%\dsh-mygo`，runtime 在 `%LOCALAPPDATA%\dsh-mygo`，`resources` 就是 exe 所在目录（有 `host/` 即视为打包）。便携包 = 同一目录 + 空文件 `portable`，数据落在 exe 旁 `data/`；`data/` 是真实用户数据，**不打包**。

## 构建

1. `node scripts/build-runtime.mjs`：下载固定 Node（SHA256 校验）、`npm ci --omit=dev` 装 pin 住的 `@deepseek-ai/dsh`、复制 `resources/host`、写 `manifest.json`、打成确定性 `.tgz` 与 catalog。
2. `go tool mygo build`：编译、签名、生成安装器、把 `icon.png` 与 `host/` 复制到 `build/windows-amd64/`。

构建可重现：Node 版本、lock、DSH 版本、bundle 版本都固定。

## 更新

- 应用升级：覆盖安装；`$DSH_HOME` 的会话、设置、凭据、插件不动，profile 里自有 Host bundle 按内容指纹同步。
- 换 identifier 的版本不能覆盖旧包（见 [getting-started](../getting-started.md)），需先卸载旧版。
- runtime 升级：store 新增条目并 `Select`，旧条目可留可删；不触碰 `$DSH_HOME`。
- 便携包：替换 exe 与 `host/`，保留 `data/`。

## 校验

Node 资产用 `SHASUMS256.txt`；`.tgz` 的 SHA256 + size 写进 catalog；manifest 校验平台、DSH 版本、app 兼容范围；安装后跑 `scripts/smoke-packaged.mjs` / `smoke-installer.mjs`。相关：[运行时管理](runtime-manager.md)、[宿主监督](host-supervisor.md)。
