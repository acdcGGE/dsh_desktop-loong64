# 打包与更新

## 两个发布单元

| 单元 | 内容 | 产物 |
| --- | --- | --- |
| 应用 | Go 二进制 + `host/` bundle + `icon.png` + `runtime/` + `pnpm/` | `dsh-mygo.exe`、`dsh-mygo Setup <ver> amd64.exe` |
| runtime | Node + DSH + 私有入口 + `host/` + manifest | `.tgz` / `build/runtime/`（独立发布，可选） |

应用版本跟随 DSH 版本（`versions.json` 的 `version` 等于 `dsh`，含 `-rc.N`）；`node scripts/sync-identity.mjs` 把这一决定同步到 `mygo.json`、Go 常量与 host 包，`--check` 供 CI 校验。

安装器自带 runtime 与 pnpm：`<安装目录>\runtime`、`<安装目录>\pnpm`，store 无选择时直接用它。

## 应用布局

```text
build/windows-amd64/
├─ dsh-mygo.exe
├─ dsh-mygo Setup 0.2.2-rc.5 amd64.exe
├─ icon.png
├─ host/                    # @dsh-mygo/host bundle
├─ runtime/                 # Node + DSH + host + manifest.json
└─ pnpm/                    # pnpm 10.x，含 bin/pnpm.cjs
```

运行期：状态在 `%APPDATA%\dsh-mygo`，runtime 在 `%LOCALAPPDATA%\dsh-mygo`，`resources` 就是 exe 所在目录（有 `host/` 即视为打包）。便携包 = 同一目录 + 空文件 `portable`，数据落在 exe 旁 `data/`；`data/` 是真实用户数据，**不打包**。

## 构建

1. `node scripts/build-runtime.mjs`：下载固定 Node（SHA256 校验）、`npm ci --omit=dev` 装 pin 住的 `@deepseek-ai/dsh`、复制 `resources/host`、写 `manifest.json`、打成确定性 `.tgz` 与 catalog。
2. `node scripts/prepare-app-bundle.mjs`：把 `runtime/` 与 npm 上的 pnpm 装配进 `resources/runtime`、`resources/pnpm`（`--force` 重建；两个目录都 gitignore）。
3. `go tool mygo build`：编译、签名、生成安装器，把 `icon.png`、`host/`、`runtime/`、`pnpm/` 复制到 `build/windows-amd64/`。

构建可重现：Node 版本、lock、DSH 版本、bundle 版本都固定。

## 更新

- 应用升级：覆盖安装；`$DSH_HOME` 的会话、设置、凭据、插件不动，profile 里自有 Host bundle 按内容指纹同步。
- 换 identifier 的版本不能覆盖旧包（见 [getting-started](../getting-started.md)），需先卸载旧版。
- runtime 升级：store 新增条目并 `Select`，旧条目可留可删；不触碰 `$DSH_HOME`。
- 便携包：替换 exe 与 `host/`，保留 `data/`。

## 校验

Node 资产用 `SHASUMS256.txt`；`.tgz` 的 SHA256 + size 写进 catalog；manifest 校验平台、DSH 版本、app 兼容范围；安装后跑 `scripts/smoke-packaged.mjs` / `smoke-installer.mjs`。相关：[运行时管理](runtime-manager.md)、[宿主监督](host-supervisor.md)。
