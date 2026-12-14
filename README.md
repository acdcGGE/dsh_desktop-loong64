# dsh-mygo

DeepSeek Harness 的桌面壳。窗口是 Wails（Windows 上为 WebView2）托管的 DSH web 应用；壳只负责 Host 进程和窗口本身。

## 下载与开始

Windows x64 测试版通过 [GitHub Releases](https://github.com/acdcGGE/dsh_desktop-loong64/releases) 分发。

1. 下载 `dsh-mygo-<版本>-windows-x64-setup.exe`，装完直接打开即可。
2. 安装包自带 Node、DSH runtime 与 pnpm（`<安装目录>\runtime`、`<安装目录>\pnpm`），首次启动不需要任何参数。
3. 窗口加载成功后，会话、模型、插件、审批与设置都在 web 应用里；想换 runtime 用「界面 → Runtime」。

使用自签名证书，Windows 可能提示 Unknown publisher 或 SmartScreen；用 `Get-FileHash <路径> -Algorithm SHA256` 与 `SHA256SUMS.txt` 核对。

## 命令行

| 参数 | 作用 |
| --- | --- |
| `-runtime-dir <目录>` | 用解压后的 runtime bundle 作为本次 runtime（会话内选择，不写入 store） |
| `-runtime-home <目录>` | 覆盖设备级 runtime store |
| `-dsh-dir <目录>` | 用 DSH 源码 checkout（`node --import tsx apps/cli/src/bin.ts`） |
| `-dsh-home <目录>` | 覆盖 `$DSH_HOME`（默认 `~/.dsh`） |
| `-host-command <exe>` `-host-arg <arg>` | 直接指定 Host 命令（开发/smoke） |
| `-cwd <目录>` | Host 与初始会话的工作目录 |
| `-portable` | 数据与 runtime 全部放到 exe 旁 `data/` |
| `-safe-mode` | 用 `<profile>-safe` 启动，不加载用户插件（插件冲突恢复） |
| `-log-dir` `-ui-state-dir` | 覆盖日志与状态目录（测试） |

`-shell`、`-sdk-protocol`、`-session` 已移除，会按名字报错。

## 便携模式与数据位置

exe 旁放空的 `portable` 或 `portable.txt`，或用 `-portable`：runtime store、`$DSH_HOME`、日志、状态与 WebView2 数据都落在 `data/`。显式参数与 `DSH_HOME` 环境变量优先；目录必须可写。

| 内容 | 位置 |
| --- | --- |
| 会话、设置、凭据 | `$DSH_HOME`（默认 `~/.dsh`） |
| 壳日志、WebView2 数据、窗口状态 | Windows `%APPDATA%\dsh-mygo` |
| 缓存与 runtime store | Windows `%LOCALAPPDATA%\dsh-mygo` |

## 内存占用

壳自身是 GTK 4 + WebKitGTK 进程组，内存大头是 WebKit 的 web process 与 GL 驱动。启动时按下列默认值收紧，用户显式设置优先：

| 环境变量 | 默认值 | 作用 |
| --- | --- | --- |
| `JSC_gcMaxHeapSize` | `67108864` | WebKit web process 的 JS 堆上限（64 MB） |
| `GSK_RENDERER` | `cairo` | GTK 不用 GL 上下文，省掉 llvmpipe/libLLVM 映射 |
| `MALLOC_MMAP_THRESHOLD_` | `131072` | 大块走 mmap，释放即归还系统 |
| `MALLOC_TRIM_THRESHOLD_` | `131072` | glibc 更积极回收堆顶空闲 |
| `MALLOC_TOP_PAD_` | `0` | 不预分配堆顶 |
| `NODE_OPTIONS` | 追加 `--max-old-space-size=256 --max-semi-space-size=16` | Host 的 V8 堆上限 |

实测（Linux x64，DSH web panel 冷启动后稳定态，3 轮均值）：进程组 RSS 约 1219 MB → 1051 MB，PSS 约 884 MB → 712 MB。

```sh
GSK_RENDERER=ngl dsh-mygo          # 恢复硬件加速
JSC_gcMaxHeapSize=134217728 dsh-mygo   # 放宽 JS 堆
```

## 开发

```sh
go tool mygo dev                  # 开发运行
go test ./...                     # Go 单元与集成
go tool mygo build                # 应用本体 + 安装器，自动签名
node scripts/build-runtime.mjs    # build/runtime/*.tgz + runtime-catalog.json
node scripts/smoke-packaged.mjs   # 打包 smoke（需 runtime）
node scripts/smoke-installer.mjs  # 安装/卸载 smoke（干净环境）
node --test resources/host/tests/*.test.mjs
```

真实 Host 集成测试需要 `DSH_MYGO_DSH_DIR` 指向 DSH checkout；未设置时自动 skip。`go tool mygo build` 在 `MYGO_GENERATE` 下运行前端生成步骤；本应用没有绑定，直接退出。

### Windows

Windows 用 WebView2 后端，无需构建标签。

```sh
go tool mygo build   # -> build/windows-amd64/dsh-mygo.exe + "dsh-mygo Setup <版本> amd64.exe"
```

产物就是安装目录的布局（`host/`、`runtime/`、`pnpm/` 由 `scripts/prepare-app-bundle.mjs` 装配，gitignore）：

```text
build/windows-amd64/
├─ dsh-mygo.exe
├─ icon.png
├─ host/                @dsh-mygo/host bundle
├─ runtime/             Node 24 + DSH 闭包
│  ├─ node/
│  ├─ node_modules/
│  ├─ host/
│  ├─ mygo-host.mjs
│  └─ manifest.json
└─ pnpm/                bin/pnpm.cjs、dist/
```

装完直接启动，runtime 与 pnpm 都在安装目录里；`pnpm.cmd` 生成在 `%LOCALAPPDATA%\dsh-mygo\pnpm-bin`，插件市场不依赖系统 pnpm。常用跑法：

```powershell
.\dsh-mygo.exe -runtime-dir I:\runtime\dsh-0.2.2-rc.5-win32-x64   # 本次会话换 runtime，不写 store
.\dsh-mygo.exe -portable                                          # 数据与 runtime store 放到 exe 旁 data\
.\dsh-mygo.exe -dsh-home I:\tmp\dsh-home -log-dir I:\tmp\logs -ui-state-dir I:\tmp\ui
```

菜单「界面 → Runtime」：切换、安装 `.tgz`、从 Releases 下载（按 `win32/x64` 过滤）、删除、临时选目录；插件冲突时勾「界面 → 安全模式」切到 `<profile>-safe`，首次启动失败会弹窗询问。

### Linux

GTK3 + WebKitGTK 4.1 后端，必须带 `gtk3` 标签（Arch：`gtk3`、`webkit2gtk-4.1`；Debian/Ubuntu：`libgtk-3-dev`、`libwebkit2gtk-4.1-dev`）。

```sh
go build -tags gtk3 -trimpath -ldflags "-s -w" -o build/dsh-mygo .
cp -r resources/host resources/icon.png build/   # 打包形态：host/ 与 icon.png 在 exe 旁
./build/dsh-mygo
```

自包含包安装后：

```text
/opt/dsh-mygo/
├─ dsh-mygo
├─ icon.png
├─ host/
├─ runtime/        Node + DSH + host/ + manifest.json
└─ pnpm/           启动时生成指向所选 runtime Node 的 shim，置于 PATH 最前
```

桌面入口 `com.acdcgge.dshmygo.desktop`；XDG 数据：状态与日志在 `~/.config/dsh-mygo`，缓存与 runtime store 在 `~/.cache/dsh-mygo`。菜单、`-runtime-dir`、`-safe-mode` 行为与 Windows 相同，菜单里的「检查在线版本」按当前平台过滤 runtime 目录。

交叉编译 loong64：

```sh
export GOOS=linux GOARCH=loong64 CGO_ENABLED=1
export CC=loongarch64-linux-gnu-gcc                      # 带 --sysroot 的包装脚本
export SYSROOT=/path/to/loong64/sysroot
export PKG_CONFIG_SYSROOT_DIR=$SYSROOT
export PKG_CONFIG_LIBDIR=$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig
export PKG_CONFIG_ALLOW_CROSS=1
go build -tags gtk3 -trimpath -ldflags "-s -w" -o build/linux-loong64/dsh-mygo .
```

loong64 的 runtime 原生包由 `scripts/patch-loong64-runtime.sh` 装配（幂等）：从 Loongnix 源换上同版本 `-loong64` 平台包，用交叉工具链编 sherpa-onnx，ripgrep/pty 用 `shims/` 里的真 loong64 二进制，Office 用 WASM 引擎。两点兼容性处理：

- `shims/node-pty-linux-loong64/pty.node` 在 glibc 2.38 主机上编译（只需 2.36），不用 npm 上要求 2.42 的预编译包。
- `runtime/lib/libstdc++.so.6` 来自工具链，补齐 CXXABI 1.3.15；host 启动时把它加到 `LD_LIBRARY_PATH`（保留用户原值），sharp/sherpa 才能加载。

## 签名

首次构建会在 `.signing/` 生成自签名证书（已忽略）；需要 OpenSSL 与 Windows SDK 的 `signtool.exe`。

```sh
node scripts/self-sign.mjs            # 生成或复用 .signing/dsh-mygo.pfx
node scripts/self-sign.mjs --trust    # 仅本机信任，便于无警告测试
node scripts/verify-signatures.mjs
```

`DSH_MYGO_SIGN=0` 跳过签名，`DSH_MYGO_REQUIRE_SIGNATURE=0` 跳过 smoke 的签名检查。自签名不建立 SmartScreen 信誉，发布时附证书指纹与校验和。

## 文档

| 文档 | 内容 |
| --- | --- |
| [docs/architecture.md](docs/architecture.md) | 进程边界、启动流程、决策 |
| [docs/roadmap.md](docs/roadmap.md) | 现状、缺口、路线 |
| [docs/subsystem/](docs/subsystem/) | 壳、Host 监督、profile、运行时、打包、测试 |
| [LESSONS.md](LESSONS.md) | 经验教训 |
| [AGENTS.md](AGENTS.md) | 文档路由与硬规则 |
