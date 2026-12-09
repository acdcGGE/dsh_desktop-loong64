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

Windows 用 WebView2 后端，无需构建标签；`go tool mygo build` 直接产出 `build/windows-amd64/dsh-mygo.exe` 与安装器，并把 `resources/{host,icon.png,runtime,pnpm}` 复制到 exe 旁。

安装包自带 runtime 与 pnpm，装完即可启动：`<安装目录>\runtime` 是 Node + DSH + `host/` + `manifest.json` 组成的完整 bundle，store 里没有已保存选择时壳直接用它；用户显式选过其他 runtime 后以 store 为准。`<安装目录>\pnpm` 是完整的 pnpm 包，启动时在 `%LOCALAPPDATA%\dsh-mygo\pnpm-bin` 生成指向当前 runtime Node 的 `pnpm.cmd` 并放到 Host PATH 最前，插件市场不再依赖系统里的 pnpm。

这两个目录由 `scripts/prepare-app-bundle.mjs` 从 `runtime/` 与 npm 上的 pnpm 装配进 `resources/`（已 gitignore），`go tool mygo build` 会把它们打进安装器；`scripts/prepare-release.mjs` 会校验随包 runtime 的 dsh/node/host 版本与 `versions.json` 一致。

窗口菜单「界面 → Runtime」在 Windows 上同样可用：切换、安装 `.tgz`、从 Releases 下载（按 `win32/x64` 过滤）、删除、临时选目录；「安全模式」可切到 `<profile>-safe`，首次启动失败会弹窗询问。`-runtime-dir` 与 Linux 一致，只作本次会话的选择，不写入 store。

### Linux

Linux 用 Wails 的 GTK3 + WebKitGTK 4.1 后端，必须带 `gtk3` 构建标签；缺失的开发包用发行版名安装（Arch：`gtk3`、`webkit2gtk-4.1`，Debian/Ubuntu：`libgtk-3-dev`、`libwebkit2gtk-4.1-dev`）。

```sh
go build -tags gtk3 -trimpath -ldflags "-s -w" -o build/dsh-mygo .
```

`dsh-mygo`、`resources/host/` 与 `resources/icon.png` 放在同一目录运行。Linux 的数据目录走 XDG：状态与日志在 `~/.config/dsh-mygo`，缓存与 runtime store 在 `~/.cache/dsh-mygo`。

自包含安装包把 runtime 放在可执行文件旁的 `runtime/`（Node + DSH + `host/` + 旧格式 `manifest.json`）。runtime store 里没有已保存的选择时，壳直接使用它；用户显式选过其他 runtime 后以 store 为准。安装到 `/opt/dsh-mygo`、桌面入口为 `com.acdcgge.dshmygo.desktop`。

自包含包还带一份 pnpm（`<exe>/pnpm`）：启动 Host 时会生成一个指向所选 runtime Node 的 shim 并放到 Host 的 PATH 最前面，插件市场不再依赖系统里是否有可用的 pnpm。

窗口菜单「界面 → Runtime」列出全部可用 runtime，点选即重启 Host 切换；「删除 Runtime」可删除已安装的 runtime（需确认，随包与目录 runtime 不可删）；「安装 Runtime 文件…」导入 `.tgz`/`.tar.gz` 并立即切换；「检查在线版本…」从 GitHub Releases 拉取 runtime 目录（按平台过滤，当前发布只有 win32 runtime）；「选择 Runtime 目录…」可临时使用任意已解压的 runtime。

插件导致无法启动时，首次启动失败会自动弹窗询问是否以安全模式重启；也可以勾选「界面 → 安全模式（不加载插件）」（或启动加 `-safe-mode`）。安全模式在 `<profile>-safe` 这个只含基础 bundle 的 profile 上重启，插件市场安装的插件不会加载；取消勾选即切回原 profile。两个 profile 共用 `DSH_HOME`，会话与设置不受影响。

交叉编译 loong64 需要 `loongarch64-linux-gnu-gcc` 与含 GTK3/WebKitGTK 4.1 的 sysroot：

```sh
export GOOS=linux GOARCH=loong64 CGO_ENABLED=1
export CC=loongarch64-linux-gnu-gcc                      # 带 --sysroot 的包装脚本
export SYSROOT=/path/to/loong64/sysroot
export PKG_CONFIG_SYSROOT_DIR=$SYSROOT
export PKG_CONFIG_LIBDIR=$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig
export PKG_CONFIG_ALLOW_CROSS=1
go build -tags gtk3 -trimpath -ldflags "-s -w" -o build/linux-loong64/dsh-mygo .
```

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
