# dsh_desktop-loong64

“main”为electron框架做壳，“wails-shell”为wails框架。实测wails比electron轻很多，用原生渲染非web能更省，但是插件就不是很兼容了，插件需要web。

-- 以下为main仓库的readme，wails另附专属readme

把 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) 桌面端适配到 **Linux / LoongArch64（loong64）** 的构建配方：可复现地打补丁、编译、打包成 `.deb` / `.pkg.tar.zst`。

本仓库只含脚本、补丁和文档，不含上游源码（构建时拉取）与构建产物（走 Release）。脚本与文档采用 MIT，上游代码许可依上游。

## 安装

```bash
# Debian / Deepin / UOS（GitHub 会把包名里的 ~ 规范成 .）
sudo apt install ./deepseek-harness_0.3.0.rc.3-1_loong64.deb
# Arch Linux
sudo pacman -U deepseek-harness-0.3.0_rc.3-1-loong64.pkg.tar.zst
```

从旧版升级**直接装新版即可，不要先卸载**（rc.1 -2 起已修复升级后打不开的 `postrm` 缺陷）。用 `sha256sum -c SHA256SUMS` 校验。

## 环境

- 龙芯 LoongArch64，glibc ≥ 2.38；`gcc` / `make` / python3 / cargo
- Node 24（≥ 24.9.0）+ pnpm 11.28.5，须在同一 PATH 前缀：`setup-toolchain.sh` 组装，缺件时自动联网拉取并缓存到 `toolchain/`
- Electron 43.7.7（`darkyzhou/electron-loong64`，官方 44.x 要 glibc 2.42 不可用）
- 龙芯 npm 镜像 `https://registry.loongnix.cn:5873`（脚本默认）
- 打包：`.deb` 需 `dpkg-deb` + `fakeroot`；`.pkg` 需 `bsdtar` + `zstd`

## 构建

同级目录布局：

```
<build-root>/
├── dsh_desktop-loong64/   # 本仓库
├── dsh/                   # 上游源码（默认 ../dsh，DSH_SRC_TREE 可覆盖）
├── toolchain/             # setup-toolchain.sh 生成
└── electron-loong64/electron-43.7.7/
```

```bash
git clone https://github.com/acdcGGE/dsh_desktop-loong64.git
git clone https://github.com/deepseek-ai/deepseek-harness.git dsh
cd dsh && git checkout dsh-v0.3.0-rc.3 && cd ..

cd dsh_desktop-loong64
./setup-toolchain.sh                 # Node 24 + pnpm 11，幂等
./build.sh                           # 全流程（含打补丁与写入 linux-loong64 运行时锁）
# build.sh 中断在锁写入之后时，可补跑缓存预填再续跑：
python3 prime-runtime-cache.py
```

关键脚本：

| 脚本 | 作用 |
|---|---|
| `build.sh` | 一键全流程（补丁 → 原生包 → 运行时锁 → install → 绑定/pty → 编译 → 打包） |
| `setup-toolchain.sh` | 组装 Node 24 + pnpm 11，缺件自动联网拉取 |
| `prime-runtime-cache.py` | 预填 SHA-256 下载缓存（本地产物 + 通用 wheel）；`--offline` 仅本地 |
| `sync-upstream.sh` | 跟踪上游、预检补丁、按 build.sh 同序构建打包；`--from N` 断点续跑（1/5/7） |
| `check-upstream.sh` | 按语义化版本检查上游更新（`--quiet` / `--json` / `--sync`） |
| `apply-adaption-extra.sh` | 结构性补充补丁；按源码版本（git tag / package.json）自动匹配 `patches/dsh-<version>-loong64-extra.patch` |
| `build-node-pty.sh` | 用工具链 node 源码编译 node-pty 的 loong64 `pty.node` |
| `gen-sha256sums.sh` | 生成 `dist/SHA256SUMS`，只收录当前版本产物（make-dist 与 sync-upstream 共用） |
| `install-loong64-bindings.py` | 补齐 loong64 原生绑定；默认缺失只警告，`--strict` 时缺失返回非零 |

顺序陷阱：`pnpm install` 会剪除手动补入的 loong64 绑定，故 `install-loong64-bindings.py` 必须在每次 install 之后。`DSH_DESKTOP_ELECTRON_DIST` 必须指向**干净的 Electron 运行时目录**（只含二进制 / `.pak` / `.so` / `locales` / `default_app.asar`）；若混入旧应用的 `app.asar` / `resources/runtime`，打包会报 `python3` 符号链接 `EEXIST`。

## 产物

`dist/` 下生成 `.deb`、`.pkg.tar.zst`（可选 `--with-tarball` 生成 `.tar.gz`），安装到 `/opt/deepseek-harness/`，附 `SHA256SUMS`。

## 常见问题

- `GLIBC_2.42 not found` — 误用官方 Electron 44.x，改用 43.7.7。
- `binding-linux-loong64-gnu` 找不到 — 绑定被 `pnpm install` 剪掉，重跑 `install-loong64-bindings.py`。
- `prepare-runtime` 卡 300 秒超时 — 下载缓存为空，先跑 `prime-runtime-cache.py`。
- `symlink python3.12 -> python3` EEXIST — Electron dist 混入旧应用的 `resources/runtime`，换用干净的 Electron 运行时目录。
- `ImportError: libxxx.so.N` — 缺系统原生库，见 `MISSING-RUNTIME-LIBS.md`。
- `ELECTRON_RUN_AS_NODE=1`（部分沙箱会置位）— 启动器已 `unset`。
- `pnpm` 报 `@vscode/ripgrep-linux-loong64` 缺失 — 该包无此平台构建，`apply-adaption.sh` 会从系统 `/usr/bin/rg` 生成 `shims/`（不入库，需先 `apt install ripgrep`）。

未签名构建（`DSH_DESKTOP_UNSIGNED=1`），适合本地/内部分发。

## loong64 原生依赖补齐

上游运行时里两个包没有 loong64 构建，本仓库给出可用方案（均由本仓库脚本产出，`artifacts/` 不入库）：

| 上游包 | 问题 | 方案 | 复现 |
| --- | --- | --- | --- |
| `@deepseek-ai/libreoffice-kit` | 只发布 x64/arm64 原生 LOK 引擎 | 用官方跨平台 WASM 引擎 `@deepseek-ai/libreoffice-kit-wasm`，kit 自身会在无原生引擎时回退到它 | `./fetch-office-wasm.sh` |
| `sherpa-onnx-node` | 仅 JS 外壳，原生库来自不存在的 loong64 平台包 | 源码编译 `sherpa-onnx` + 系统 `onnxruntime`，产出 `sherpa-onnx-linux-loong64` | `./build-sherpa-onnx.sh` |

两个脚本的产物路径分别是 `artifacts/libreoffice-kit-wasm/`、`artifacts/sherpa-onnx-linux-loong64/`，
`package-desktop.sh` 通过 `DSH_LOONG64_OFFICE_WASM` / `DSH_LOONG64_SHERPA_DIR` 注入到 runtime。

说明：
- WASM 引擎比原生 LOK 慢一些，但能让 DOCX/XLSX/PPTX → PDF、转图、重算在 loong64 上真正可用（打包冒烟已验证）。
- WASM 引擎在 loong64 的 Node 24 下会抛 `LibreOfficeKit raised an unknown C++ exception`，但**在 Electron 运行时正常**，应用实际就跑在后者里。
- `sherpa-onnx` 语言模型（ASR/TTS/VAD）体积大，不随包分发，需自行下载放置。


## 补充补丁

`apply-adaption.sh`（类型/目标登记）与 `apply-adaption-0.3.sh`（0.3.x 增量）无法覆盖的部分，
放在 `patches/dsh-0.3.0-rc.{1,2,3}-loong64-extra.patch`（内容相同，分别在对应 tag 上验证可干净应用），
`rc.5` 的 `patches/dsh-0.3.0-rc.5-loong64-extra.patch` 在 rc.3 基础上额外并入 wails-shell 的**文案补丁**。
由 `apply-adaption-extra.sh` 按源码版本自动匹配并应用（`git apply`，已应用自动跳过；找不到对应版本补丁会报错退出，可用 `DSH_EXTRA_PATCH` 显式指定）：

| 文件 | 作用 |
| --- | --- |
| `apps/desktop/scripts/prepare-dsh.ts` | loong64 注入 `pty.node` / WASM Office 引擎 / sherpa-onnx，runtime 依赖条件写入 |
| `apps/desktop/scripts/desktop-build-paths.mjs` | `linux-<arch>-unpacked` 产物目录自适应 |
| `apps/desktop/scripts/smoke-runtime.ts` | `DSH_SKIP_OFFICE_SMOKE` 开关 |
| `scripts/libreoffice-packages.mjs` | loong64 无原生引擎时短路，不打包 Office 运行时 |
| `apps/desktop/scripts/package-target.ts` | loong64 构建主机不要求 x86_64 |
| `apps/desktop-publisher/*`、`retain-desktop-ci.ts` | 发布/回滚/摘要的 target 联合类型与 AppImage 命名 |
| `runtime-patch-policy.ts`、`pnpm-workspace.yaml` | `node-addon-native-custom-loader` 0.1.10 |
| `python/sdk-runtime/platforms.json` | `linux-loong64` 运行时标签 |
| `packages/client/ui-chat/src/client/locale.ts` | wails-shell 文案补丁：`深度求索中` → `少女祈祷中`，`Deep diving` → `Girl praying`（rc.5 起） |

上游换 tag 后补丁会失配，重新生成：

```bash
cd ../dsh && git checkout <tag> && git clean -fd
bash ../dsh_desktop-loong64/apply-adaption.sh ../dsh
bash ../dsh_desktop-loong64/apply-adaption-0.3.sh ../dsh
# 手工改完后
git diff -- <files> > ../dsh_desktop-loong64/patches/dsh-<tag>-loong64-extra.patch
```

## 已验证

上游 `dsh-v0.3.0-rc.5`（`42235f1263a2`）· Electron 43.7.7（内嵌 Node 24.21.0）· 构建工具链 Node 24.22.3 + pnpm 11.28.5 · 运行时 Node 24.22.3 · Python 3.12.15（numpy / pandas / Pillow / lxml loong64 wheel）· glibc ≥ 2.38。deb / pkg / tar.gz 全流程 EXIT=0，`package-desktop.sh` 的 Office 往返与 CLI 插件冒烟通过；`app.asar` 内文案已为「少女祈祷中 / Girl praying」。历史记录见 `BUILD-RECORD.md`。

参考：[上游](https://github.com/deepseek-ai/deepseek-harness) · [loong64 Electron](https://github.com/darkyzhou/electron-loong64) · [龙芯 npm 镜像](https://registry.loongnix.cn:5873) · [loong64 Node](https://unofficial-builds.nodejs.org)
