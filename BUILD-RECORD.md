# 构建溯源记录（Build Record）

> 本文件记录本仓库某次实际构建的环境与产物，便于复现与发布核对。
> 由构建主机在构建完成后填写产物 SHA256；本仓库不提交 `dist/` 本身（见 `.gitignore`），
> 产物请作为 GitHub Release 资产分发。

## 构建环境

| 项 | 值 |
| --- | --- |
| 构建日期 | 2026-11-04 |
| 架构 / 系统 | LoongArch64（loong64）/ Linux，glibc 2.38 |
| 上游版本 | `dsh-v0.2.1-rc.5` |
| 上游 commit | `b830ec950f`（tag: `dsh-v0.2.1-rc.5`） |
| Electron dist | `darkyzhou/electron-loong64` **v43.7.7**（`process.versions.electron = 43.7.7`） |
| npm `electron` | 锁文件 `44.7.0`（仅版本推断；实际二进制 43.7.7） |
| Node 工具链 | loong64 Node 24 + pnpm 11（`toolchain/node`） |
| npm 镜像 | `https://registry.loongnix.cn:5873` |
| Node 头文件镜像 | `https://npmmirror.com/mirrors/node`（`NODEJS_ORG_MIRROR`，供 node-gyp 编 node-pty） |

## 适配与补丁

- 适配补丁：`dsh_desktop-loong64/patches/`（builder-util、node-addon-native-custom-loader 等），
  由 `apply-adaption.sh` 幂等施加。
- 原生系统包：`build-node-addon.sh` 产出
  `@deepseek-ai/node-addon-system-linux-loong64`（含静态 `landlock-run` + `system.node`），
  经 `verify-launcher-binary.mjs` 校验为合法 **EM_LOONGARCH (0x102)** ELF。

## 补齐的 loong64 原生绑定（来自 loongnix 镜像）

| 包 | 版本 | 说明 |
| --- | --- | --- |
| `@rolldown/binding-linux-loong64-gnu` | 1.1.1 | rolldown@1.1.1 原生绑定（构建必需） |
| `@rolldown/binding-linux-loong64-gnu` | 1.2.7 | rolldown@1.2.7 原生绑定（构建必需） |
| `lightningcss-linux-loong64-gnu` | 1.33.0 | lightningcss 原生绑定（构建必需） |

> 由 `install-loong64-bindings.sh` 在 `pnpm install` 之后自动补齐并校验 shasum。
> 上游 `optionalDependencies` 未声明 loong64，故普通 install 不会拉取，必须手动补齐。

## 构建阶段结果

| 阶段 | 结果 |
| --- | --- |
| `apply-adaption.sh` | ✅ |
| `build-node-addon.sh` | ✅（含 `file` 命令缺失容错） |
| `update-runtime-lock.sh` | ✅ 写入 `linux-loong64` |
| `pnpm install` | ✅ |
| `install-loong64-bindings.sh` | ✅ |
| `pnpm run build:lib` | ✅ |
| `pnpm run build:desktop` | ✅ |
| `check-runtime-libs.py` | ✅ 16 个 Python 系统库 apt 包均已安装 |
| `package-desktop.sh` | ✅ `linux-loong64-unpacked`（node-pty 经镜像下载头文件后编译通过） |
| `make-deb.sh` / `make-dist.sh` / `make-pkg.sh` | 见下方产物 |

## 原生 Python wheel（本机从源码重编）

4 个 loong64 wheel 由 `build-wheels.sh` 在构建机用独立 CPython 从源码编译（不再使用外来预编译
wheel），链接构建机自己的系统库。`lock.json` 的 `targets.linux-loong64.wheels` 已更新为
`file://` 本地路径 + 下列 sha256：

| wheel | sha256 |
| --- | --- |
| `numpy-2.3.5-cp312-cp312-linux_loongarch64.whl` | `58c6990dc25cf9e21a0ddffbaaecfbfcd8ed1bd3abe5d2fc0b7437816839f2ed` |
| `pandas-3.0.1-cp312-cp312-linux_loongarch64.whl` | `3c6dd60bee14cd426838ddb1f4e5ca34b11d21180955349ae6247416b6941ba0` |
| `Pillow-12.3.0-cp312-cp312-linux_loongarch64.whl` | `db11c7b6c162c9260a65a6e2d37e042608809d97f650a98131de6cc80dab4980` |
| `lxml-6.1.3-cp312-cp312-linux_loongarch64.whl` | `29e9df97ebd4fdb5ef51976ebc59044738ff6265b200880d70891dffc3681c7a` |

> 编译依赖：本机需 `gfortran` / `libxslt1-dev` / `libfreetype6-dev` / `libjpeg-dev` / `zlib1g-dev`
> / `libtiff-dev` / `libwebp-dev` / `libimagequant-dev` / `libraqm-dev` / `patchelf` / `ninja-build`；
> 构建隔离关闭，预装 `meson` `meson-python` `Cython` `versioneer` `pybind11`（见 `build-wheels.sh` 头部）。

## 产物（SHA256）

> 产物见 `dist/`，各文件 SHA256 见 `dist/SHA256SUMS`。

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.2.1~rc.5-1_loong64.deb` | 329709022 B (≈314 MiB) | `222090083b952cb8a87f807fb02fc161e67c161c654f0adb1f1f68cfdc7d04f8` |
| `deepseek-harness-0.2.1-rc.5-linux-loong64.tar.gz` | 367853724 B (≈351 MiB) | `0a27a64c56f5e577d7d00dce2b0a89914d15929c316e06a9c6ed36191c159d83` |
| `deepseek-harness-0.2.1_rc.5-1-loongarch64.pkg.tar.zst` | 293270374 B (≈280 MiB) | `d45dd7c49cee41309a55c229bdc4d63ed430e7d6ab290c5799baa9235c9acc9a` |
| `deepseek-harness.desktop` | 288 B | `37557123e839fe7099495f4738dcac66478a2fcc5c555ca698f32632f56c43eb` |
| `install.sh` | 2035 B | `e0d73b2b9e3d140e64a83af9ee9c93a8b063f4b4f3890721a7cfe65cb3c7a2f7` |

> 本次 `.deb` 已反映**原生 wheel + 声明依赖**方案：`Installed-Size` 1080760 KB，
> `Depends` 写入 **31 个包**（15 个 Electron 运行时库 + 16 个 Python 系统库），
> 产物内 `python/lib/` 根部只有 `libpython3.12` / `libtcl*`，**无任何注入的 BLAS/XML 库**。
> 校验：包内 `numpy/_core/_multiarray_umath*.so` 的 NEEDED 为 `libblas.so.3`（对应 `Depends: libblas3`），
> `pandas/_libs/*.so` 不直链 BLAS。目标机 `dpkg -i` 后由 `apt` 自动补齐依赖；
> `.tar.gz` 安装路径需目标机手动 `apt install` 同名包（见 MISSING-RUNTIME-LIBS.md）。

### Arch 包（`pacman -U`）

同一份 `linux-loong64-unpacked` 由 `make-pkg.sh` 打成 `.pkg.tar.zst`，与 `.deb` 同源同版本，
仅依赖声明换成 **Arch 包名**（由同一份 SONAME 清单映射）：

| Debian/Deepin 包 | Arch 包 | 提供 |
| --- | --- | --- |
| `libblas3` | `blas` | `libblas.so.3`（并传递带入 `libgfortran`） |
| `liblapack3` | `lapack` | `liblapack.so.3` |
| `libxml2` | `libxml2` | `libxml2.so.2` |
| `libxslt1.1` | `libxslt` | `libxslt.so.1` + `libexslt.so.0` |
| `libfreetype6` | `freetype2` | `libfreetype.so.6` |
| `libjpeg62-turbo` | `libjpeg-turbo` | `libjpeg.so.62` |
| `libimagequant0` | `libimagequant` | `libimagequant.so.0` |
| `libraqm0` | `libraqm` | `libraqm.so.0` |
| `liblcms2-2` | `lcms2` | `liblcms2.so.2` |
| `libtiff6` | `libtiff` | `libtiff.so.6` |
| `libwebp7` / `libwebpdemux2` / `libwebpmux3` | `libwebp` | `libwebp.so.7` 等三个 |
| `libxcb1` | `libxcb` | `libxcb.so.1` |
| `zlib1g` | `zlib` | `libz.so.1` |

`.PKGINFO` 共 **28 个 `depend`**（15 个 Electron 运行时 + 13 个 Python 系统库）。
包结构校验：`zstd -t` 通过；`.PKGINFO` 为归档第一个成员、`.INSTALL` 第二；
`chrome-sandbox` 权限 `4755`；`/usr/bin/deepseek-harness` 符号链接、`.desktop`、图标齐全；
全包无组/其他可写条目；`python/lib/` 根部同样无注入库。
本机无 `pacman`，故未做安装实测（依赖名按 Arch 官方包名给出）。

## 避坑记录

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 打包阶段 `node-pty` 编译失败：`gyp ERR! ConnectTimeoutError` 下载 `node-v24.x-headers.tar.gz` | `prepare-dsh.ts` 把 `XDG_CACHE_HOME` 指向每次清空的构建临时目录，`node-gyp` 看不到 `~/.cache/node-gyp` 缓存；且 `npm_*` 环境变量被过滤；nodejs.org 不可达 | `build.sh` 导出 `NODEJS_ORG_MIRROR=https://npmmirror.com/mirrors/node`（node-gyp 原生识别，未被过滤） |
| `make-deb.sh` 在构建机自身 `Depends` 为空 | Deepin 25 `/etc/os-release` 仅 `ID=deepin`，无 `ID_LIKE=debian`，原 grep 漏判 | 改 `is_deb_family` 按 dpkg 家族判定（debian/ubuntu/deepin/raspbian/devuan/kali） |
| pandas 构建 `generate_version.py --print` 失败 | `--no-build-isolation` 下 `versioneer` 未自动安装 | `build-wheels.sh` 预装 `versioneer`（及 meson/meson-python/Cython/pybind11） |
| `make-pkg.sh` 在非 Arch 宿主上秒退（无任何输出） | `CARCH=$(grep /etc/makepkg.conf … \| cut …)`：Deepin 上该文件不存在，`pipefail` 使 grep 的退出码 1 直接终止脚本 | 取值处加 `{ … \|\| true; }` 容错，缺失时回落 `uname -m` |
| Arch 包内目录 775 / 文件 664 | 构建宿主 umask 002，`cp -a` 保留了组可写位 | 在所有文件生成之后 `chmod -R a+rX,go-w`（位于 `.desktop`/图标/symlink 创建之后，`chrome-sandbox` 的 4755 不受影响） |


## 复现命令

```bash
cd dsh_desktop-loong64
# 1) 本机重编 4 个原生 wheel (若尚未)
./build-wheels.sh
# 2) 完整构建 + 打包 (会自动 check-runtime-libs, 产出 deb/pkg.tar.zst/tar.gz 三套)
DSH_SRC_TREE=../dsh DSH_DESKTOP_ELECTRON_DIST=../electron-loong64/electron-43.7.7 \
  ./build.sh
sha256sum dist/* > dist/SHA256SUMS
```

---

## 2026-11-05：全量重建 `dsh-v0.2.2-rc.1`

上游 tag `dsh-v0.2.2-rc.1`（commit `66491b05e3f05ad35bcdd4f6cd7ed26041d9e3db`，2026-11-04），
适配补丁已由 `apply-adaption.sh --check` 预检全部命中（P1–P32 全部「已适配」）。
执行 `./build.sh` 全量构建，最终 `BUILD_EXIT=0`，三种分发包全部产出。

### 产物

| 文件 | 字节 | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.2.2~rc.1-1_loong64.deb` | 334915828 | `a3f017a705fdb979e767628a4a4843027167a16f355d1437d98af3ed51ff1a55` |
| `deepseek-harness-0.2.2_rc.1-1-loongarch64.pkg.tar.zst` | 297624958 | `f64069e7606c2ee9e503fe637f8b128f1938016ad861a5c927d85777e06aee33` |
| `deepseek-harness-0.2.2-rc.1-linux-loong64.tar.gz` | 374187683 | `231223e8c82aec0f7888ca670ecda5bed26115def01731614d81400987fbe853` |

`dist/SHA256SUMS` 已由 `make-dist.sh` 重新生成（含 rc.5 与 rc.1 共 7 项），`sha256sum -c` 全部通过。
本次发布地址：<https://github.com/acdcGGE/dsh_desktop-loong64/releases/tag/v0.2.2-rc.1>
（Release 附带的 `SHA256SUMS` 只列本次上传的 6 个资产，与本地含历史版本的清单不同）。

### 校验结果

- `.deb`：`Version: 0.2.2~rc.1-1`、`Architecture: loong64`、`Installed-Size: 1110124 KB`，
  **Depends 31 项**（15 Electron + 16 Python 系统库）；`python/lib/` 根部仅
  `libpython3.12.so*` / `libpython3.so` / `libtcl9*.so`，**无注入的 BLAS/XML 库**；
  `postinst` 会把 `chrome-sandbox` 设为 `4755`。
- `.pkg.tar.zst`：`zstd -t` 通过；归档前两个成员为 `.PKGINFO`、`.INSTALL`；
  **28 个 `depend`**（Arch 包名）；`chrome-sandbox` 为 `4755`；无组/其他可写条目。
- `.tar.gz`：`gzip -t` 通过，顶层目录 `deepseek-harness-0.2.2-rc.1-linux-loong64/`。
- 主程序 ELF：`ELF64 / LoongArch / DOUBLE-FLOAT, OBJ-v1`；`version` 文件为 Electron `43.7.7`。
- 端到端（产物内 Python 3.12.15）：`numpy 2.3.5`（`a@a` 正常，NEEDED 为 `libblas.so.3`）、
  `pandas 3.0.1`、`pillow 12.3.0`、`lxml 6.1.3` 全部导入并计算通过。
- rc.1 新增的 `prunePnpmForeignNativePackages` 正常：运行时 pnpm 的
  `dist/node_modules/@reflink` 只保留 `reflink` + `reflink-linux-loong64-gnu`，外来平台绑定已裁剪。
- `check-runtime-libs.py`：`✓ 全部系统库依赖已在构建机安装`。

### 本次新增的避坑记录

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `./build.sh` 直接执行报「权限不够」(126) | 仓库中 `build.sh` 文件模式为 100644 | `chmod +x build.sh`（已提交 mode change 100644→100755） |
| `build:lib` 崩在 `rolldown@1.1.1`：`Cannot find native binding` | `install-loong64-bindings.sh` 用 `TMP/<包名>.tgz` 作下载目标，而 scoped 包名含 `/`（如 `@rolldown/binding-…`），子目录不存在使 `curl -o` 全部失败；只有无 scope 的两个包能装上 | 临时文件名扁平化 `re.sub(r"[^A-Za-z0-9._-]", "_", name)`；元数据 URL 改标准 `%40scope%2fname` 编码 |
| `prepare:runtime` 抛 `ENOENT: …/@reflink/@reflink/package.json` | 宿主包本身带 scope（`@reflink/reflink`、`@napi-rs/canvas`）时，脚本算出的 `node_modules` 少上提一级，绑定被装成 `@scope/@scope/<binding>` 双层目录；rc.1 新增的 prune 遍历该目录读不到 `package.json` 即抛错 | 当 `basename(parent_nm).startswith("@")` 时再 `dirname` 一级；清理错位目录后重装 |

rc.1 依赖中镜像确实没有的 5 个可选绑定（不影响本次构建与打包）：
`@trycua/cua-driver-linux-loong64-gnu@0.28.0`、`jscpd-linux-loong64-gnu@5.1.2`、
`@anthropic-ai/claude-agent-sdk-linux-loong64-gnu@0.3.263`、
`@oxc-resolver/binding-linux-loong64-gnu@11.20.0`（镜像仅 11.24.2）、
`@ubjs/node-linux-loong64-gnu@0.31.0-3`。

---

## 2026-11-05 修订 `-2`：修复「升级后必须卸载重装才能打开」

### 现象与现场证据

`/var/log/apt/history.log`：

```
2026-11-05 23:24:35  Upgrade: deepseek-harness:loong64 (0.2.1~rc.5-1, 0.2.2~rc.1-1)   # 升级后打不开
2026-11-05 23:30:15  Remove: deepseek-harness:loong64 (0.2.2~rc.1-1)
2026-11-05 23:30:34  Install: deepseek-harness:loong64 (0.2.2~rc.1-1)                # 卸载重装后恢复
```

### 根因

`-1` 的 `DEBIAN/postrm` 无条件执行 `rm -rf /opt/deepseek-harness`。
而 dpkg 升级时**在解包新文件之后**调用的是**旧包的 postrm `upgrade`**，
于是刚解包好的新版本被旧脚本整个删掉，只剩 `/usr/bin` 链接指向空目录。

用隔离 root（`dpkg --root=... --force-not-root --force-script-chrootless`）实测 dpkg 1.22.6 序列：

```
v1-postinst configure
v1-prerm   upgrade
v2-preinst upgrade
v1-postrm  upgrade      <- 旧包脚本, 在解包之后
v2-postinst configure
RESULT: TARGET-LOST     <- 新版文件被删
```

第二组实验在新 `preinst upgrade` 里就地中和旧 postrm：
`PATCHED-old-postrm arg=upgrade` / `RESULT: TARGET-SURVIVED`。
说明**只修新包的 postrm 不够**：存量用户升级时跑的是已落地的坏脚本，
必须同时由新 `preinst` 在解包前把它中和掉。

### 修复（`make-deb.sh`）

- `postrm` 严格按 `$1` 分派，只有 `remove|purge` 才删 `/opt/deepseek-harness`；
  `upgrade` / `failed-upgrade` / `abort-*` 一律不动。
- `prerm` 同样分派，只在 `remove|purge` 时删 `/usr/bin/deepseek-harness`，
  避免升级窗口期命令链接消失。
- 新增 `preinst`：在 `upgrade` 时若检测到已安装的 postrm 是
  「无条件 `rm -rf` 且无 `case "$1" in` 分派」版本，就地替换为安全版（幂等），
  使已装 `-1` 的用户**直接升级即可恢复，无需先卸载**。
- 版本号必须递增到 `-2`（Debian revision / Arch pkgrel），否则同版本安装不会
  替换 `/var/lib/dpkg/info` 里已落地的坏脚本。
- Arch 包 `.INSTALL` 的 `post_upgrade` 只做权限修复、不删目录，**不受此缺陷影响**；
  仅为与 deb 修订号对齐也重建为 `-2`。

### 修订版产物

| 文件 | 字节 | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.2.2~rc.1-2_loong64.deb` | 338098398 | `74d8dedfd9a04599ea2e34c69bfe07f137ffea57bed0c6b02ca870436041395d` |
| `deepseek-harness-0.2.2_rc.1-2-loongarch64.pkg.tar.zst` | 300145490 | `f811a3e9f6f79777028a8ecc4ac6654055fc0dd458b8991ec1c69c80a427534c` |
| `deepseek-harness-0.2.2-rc.1-linux-loong64.tar.gz` | 378229736 | `97cf6e6874584a221529baa946e0a82f8dcaf32cd846a7dc1b75661427a1eb67` |

### 验证

- deb：`Version 0.2.2~rc.1-2`，Depends 仍 31 项，控制文件含 `preinst/postinst/prerm/postrm`。
- Arch 包：`zstd -t` 通过，`pkgver 0.2.2_rc.1-2`，28 个 depend。
- tar.gz：`gzip -t` 通过；`dist/SHA256SUMS` 9 项 `sha256sum -c` 全部通过。
- 用**真实 deb 内提取的维护脚本**做路径重定向沙箱测试（不改真实 `/opt`）：
  - 从坏 `-1` 升级 → `SURVIVED`；
  - 正常卸载 → `CLEANED`；
  - 装好后再升级（幂等）→ `SURVIVED`。整体 `PASS`。
- 构建机无免密 sudo，未做本机真实 `dpkg -i` 升级实测；升级序列与修补效果由上述
  隔离 dpkg 实验 + 真实脚本沙箱测试覆盖。

### 存量用户升级方式

```bash
sudo apt install ./deepseek-harness_0.2.2~rc.1-2_loong64.deb
```

`preinst` 会自动中和旧的破坏性 `postrm`；**不要再先 `apt remove`**。
升级后可检查 `/opt/deepseek-harness/deepseek-harness.bin` 是否存在且可执行。

发布状态：`v0.2.2-rc.1` Release 的资产已由 `-1` **替换为 `-2`**（删除旧 deb/pkg，
覆盖同名 tar.gz 与 `SHA256SUMS`，并改写 Release 说明）；tag 与下载链接不变。
Release 附带的 `SHA256SUMS` 只列 `-2` 的 5 个资产，与本地 `dist/SHA256SUMS`（含历史版本）
不同。

---

## 2026-11-12：全量重建 `dsh-v0.2.2-rc.2`

上游 tag `dsh-v0.2.2-rc.2`（commit `ddac96760b6edf8fa0fe17cbdcf0b512f4c12b2c`，发布
2026-11-11），本地源码工作树重建于 `/home/yuri/文档/dsh`（浅克隆该 tag 后 `fetch --tags`）。
`sync-upstream.sh --apply --yes` 最终成功；deb/pkg 均产出，未产 tar.gz（默认包格式）。

### 本次配方修正（均已回写脚本）

| 脚本 | 改动 | 证据 |
| --- | --- | --- |
| `apply-adaption.sh` | P23 目标改为 `client-metadata.ts`（rc.2 把两个函数从 `index.ts` 拆出，函数体不变）；P29 在 rc.2 上游已删除独立 CLI 检查时跳过；新增 **P33** 把 `desktop-publish-targets.ts` 的 `targetSchema` 扩到 `linux-loong64` | rc.1/rc.2 干净 tarball 的 `--check` 均退出 0；P33 修复 `retain-desktop-ci.ts(39,40) TS2345` |
| `sync-upstream.sh` | `pnpm install` 后补 `install-loong64-bindings.sh`；`SHA256SUMS` 的 deb glob 由 `deepseek-harness-*.deb` 改为 `deepseek-harness_*.deb` | 首次生成的 `SHA256SUMS` 只有 pkg，漏掉 deb |
| `build-node-addon.sh` | `toolchain/node/bin` 不存在时不再让 `cd` 报错，沿用当前 PATH | 日志出现 `cd: .../toolchain/node/bin: 没有那个文件或目录` |
| `package-desktop.sh` | Node 路径支持 `DSH_NODE_BIN` 或回退到 `command -v node` | 原硬编码路径在本机不存在，步骤 9 直接失败 |
| `update-runtime-lock.sh` | 非空 `artifacts/node-loong64.tar.xz` 时以归档内顶层目录反推 `nodeVersion` 并计算 sha；同步写回锁顶层 `nodeVersion` | unofficial-builds 实测 300 s 仅收 3.2/30.7 MB；版本不同步导致 prepare 解压路径与 smoke 双重失败 |
| `make-pkg.sh` | `CARCH`/`PKG_ARCH` 为 `loongarch64` 时归一为 `loong64`，包名与 `.PKGINFO` 的 `arch` 同步修正 | 龙芯 `uname -m` 是 `loongarch64`，Arch loong64 端口用 `loong64`，旧包名 pacman 不识别 |

### 构建环境与运行时偏差

- 构建工具链：Node **24.14.0** loong64（复用本机已有二进制）+ pnpm **11.28.5**（npm 镜像
  `registry.loongnix.cn:5873`）；Electron `darkyzhou/electron-loong64` **v43.7.7**（其内嵌 Node 24.21.0）。
- primary-runtime 的 Node 归档改用本机 `node-v24.14.0-linux-loong64.tar.xz`，因此运行时
  `manifest.node = 24.14.0`（上游锁为 24.21.0，但该源在本机带宽不可用）。归档内容目录名与锁版本
  已对齐，smoke 检查通过。Python 仍为本机分叉 `3.12.15+20261021`，4 个 wheel 复用 pip 缓存，
  sha256 与上次记录一致。
- `check-runtime-libs.py` 未单独重跑（沿用上次已装齐的 31 个包）；打包阶段的
  `prepare:runtime` 完整 smoke 通过：Node/pnpm/Office 转换/插件安装/pty 全部 OK。

### 产物（`dist/SHA256SUMS` 2 项，`sha256sum -c` 全部通过）

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.2.2~rc.2-1_loong64.deb` | 365 MiB | `46f42fbe529a49dd9463a8fdfa8e53a4640d22333a2fdbf8dab767ddfddb7afd` |
| `deepseek-harness-0.2.2_rc.2-1-loong64.pkg.tar.zst` | 324 MiB | `b7766bcfbd05708ffef854953ead17a51d78ca8f5c995748170c4948c8c565ec` |

校验：deb `Version: 0.2.2~rc.2-1`、`Architecture: loong64`、`Installed-Size: 1460096 KB`、
`Depends` 31 项，控制脚本含 `preinst/postinst/prerm/postrm`（升级修复版）；
pkg `zstd -t` 通过、`.PKGINFO` 28 个 `depend`、`arch = loong64`，归档首两项为
`.PKGINFO`/`.INSTALL`；unpacked 主程序为 LoongArch ELF。
本机免密 sudo 不可用，未做真实 `dpkg -i` 升级实测。

### 复现命令

```bash
export PATH=/path/to/node-v24.14.0-linux-loong64/bin:/path/to/pnpm/bin:$PATH
export DSH_DESKTOP_ELECTRON_DIST=/path/to/electron-43.7.7
export NODEJS_ORG_MIRROR=https://npmmirror.com/mirrors/node
export npm_config_registry=https://registry.loongnix.cn:5873
cd dsh_desktop-loong64-main
./sync-upstream.sh --apply --tag dsh-v0.2.2-rc.2 --yes
```

> 若 upstream Node 归档仍不可达，先备好 `artifacts/node-loong64.tar.xz`（顶层目录须为
> `node-v<version>-linux-loong64`），`update-runtime-lock.sh` 会自动按归档内容写锁。

---

## 2026-11-14 修订：修复「[5/11] `pnpm: 未找到命令`」并支持断点续跑

### 现象与现场证据

`sync-upstream.sh --apply` 跑到 `[5/11] build-node-addon.sh` 时：

```
(未找到 /home/yuri/文档/dsh_desktop-loong64-main/../toolchain/node/bin, 沿用当前 PATH 中的 node/pnpm)
build-node-addon.sh: 行 113: pnpm: 未找到命令
```

此时 `[1/11]~[4/11]`（fetch / checkout rc.3 / apply-adaption / update-runtime-lock）已全部完成，
从头重跑 `--apply` 会再 stash + checkout 一次，没必要且有风险。

### 根因

| 项 | 脚本假设 | 实际情况 |
| --- | --- | --- |
| 工具链 | `toolchain/node/bin` 内同时有 node 与 pnpm | 只有 `toolchain/pnpm/`；`toolchain/node/bin` 不存在 |
| PATH | 调用者已 export | 系统 PATH 仅 `/usr/bin/node` **v20.15.1**，无 pnpm |
| Node 版本 | `>= 24.9.0`（dsh `engines`） | Node 24.14.0 loong64 在 `~/WorkBuddy/2026-11-11-19-39-49/zcode-loong64-port/opt/node-v24.14.0-linux-loong64` |
| Electron | `/usr/lib/electron44` | 该目录不存在；真实在 `electron-loong64/electron-43.7.7` |

即使把 pnpm 加进 PATH 也跑不通：pnpm 11.28.5 内部 `require("node:sqlite")`，
在 node 20 下直接抛 `ERR_UNKNOWN_BUILTIN_MODULE`；它会打印
`This version of pnpm requires at least Node.js v22.13` 后崩溃。
所以"沿用当前 PATH"这条回退路径必然失败，不能只补一个 PATH。

### 修复清单

| 文件 | 改动 |
| --- | --- |
| `setup-toolchain.sh`（新增） | 幂等探测 Node24 / pnpm，用符号链接组装 `toolchain/node/bin/{node,npm,npx,pnpm,pnpx}` 与 `toolchain/node/include`（node-gyp 头文件缓存用），并自检 `node:sqlite`；不复制 128 MiB 二进制 |
| `sync-upstream.sh` | 新增 `--from 5` 断点续跑（跳过 1-4，不联网查 tag）；统一自举工具链 PATH、loongnix npm 镜像、`NODEJS_ORG_MIRROR`、`ELECTRON_SKIP_BINARY_DOWNLOAD`、NODE_OPTIONS、Electron dist；删除静默回退 |
| `build-node-addon.sh` | 工具链缺失时调用 `setup-toolchain.sh`，否则明确报错（不再静默沿用 PATH） |
| `package-desktop.sh` | Electron 默认路径改为探测 `electron-loong64/electron-43.7.7`，`/usr/lib/electron44` 作兜底 |
| `update-runtime-lock.sh` | 结尾提示里的 PATH / ELECTRON_DIST 改成实际可用路径 |

### 验证

```
node v24.14.0 / pnpm 11.28.5（同一 PATH 前缀）
[5/11] landlock-run  = ELF LoongArch statically linked, 663368 B
[5/11] system.node   = ELF LoongArch shared object, 70216 B
verify-launcher-binary: 2 binaries present with the right native format and architecture
[6/11] pnpm install: Already up to date / Done in 3.8s
[6b/11] 新装 6 个、已存在 10 个、镜像缺失 5 个（与 rc.1 记录的 5 个完全一致，非致命）
```

### 复现命令

```bash
cd dsh_desktop-loong64-main
./setup-toolchain.sh                 # 只需一次, 幂等
# 全流程:
./sync-upstream.sh --apply --tag dsh-v0.2.2-rc.3 --yes
# 若已跑完 1-4 步后中断, 从 5 继续:
./sync-upstream.sh --apply --from 5 --tag dsh-v0.2.2-rc.3 --yes
```

### 本次产物（`dsh-v0.2.2-rc.3`，`[5/11]~[11/11]` 全流程 EXIT=0）

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.2.2~rc.3-1_loong64.deb` | 365 MiB | `03c5609de3e3065fcb30d0c0a5a647373492edee30e198bdd44317e0bf15ac83` |
| `deepseek-harness-0.2.2_rc.3-1-loong64.pkg.tar.zst` | 324 MiB | `4284dd3bf0b4cd99e11d363a4aa13f5bbf66ce50693731d975ddbc7991bed54b` |

`dist/SHA256SUMS` 4 项 `sha256sum -c` 全部通过；deb `Version: 0.2.2~rc.3-1`、
`Architecture: loong64`、`Installed-Size: 1460016`；pkg `zstd -t` 通过；
unpacked 主程序为 264 MiB LoongArch ELF PIE。`upstream.conf` 已回写
`LOCAL_VERSION=0.2.2-rc.3` / `LOCAL_COMMIT=38a6a5c965aa`。

---

## 2026-12-15：构建 `dsh-v0.3.0-rc.2`（loong64）

上游 tag `dsh-v0.3.0-rc.2`（commit `3c8592f5417a5cb74e52832ac656260f3a3b58ee`，发布
2026-12-14 08:36 UTC）。仓库 main 在此前已带 0.3.x 适配与 rc.2 相关的 P33 兼容；
本次实测基础适配 + 0.3 增量 + 补充补丁均可干净落到 rc.2，无需重生成补丁。

### 与 rc.1 的差异 / 处理

- 上游 rc.2 声明 `engines.node ^24.22.3 || >=26.33.0`，本机构建工具链仍是
  Node 24.14.0（pnpm 11.28.5），`pnpm install` 与打包只有 engine 警告，`build:lib`
  / `build:desktop` 均 EXIT=0；运行时用本地 Node 24.21.0 归档
  （`update-runtime-lock.sh` 的 hardcoded sha `84b10844119d…` 与之匹配）。
- rc.2 重新组织了 `packages/computer-use/*` 下的 CUA helper 路径，补丁锚点仍有效。
- `install-loong64-bindings.py` 本次新装 6 个、已存在 6 个、镜像缺失 6 个
  （`@trycua/cua-driver` / `claude-agent-sdk` / `jscpd` / `reflink` / `oxc-resolver` /
  `ubjs`），非致命，未影响打包与 Office/CLI 冒烟。
- `prime-runtime-cache.py` 必须在 `update-runtime-lock.sh` 之后跑（README 顺序已修正）。
- 4 个 loong64 Python 轮子由已安装 rc.1 runtime 的 `site-packages/**/RECORD`
  无损重打包得到（版本与 rc.2 锁一致：numpy 2.3.5 / pandas 3.0.1 /
  Pillow 12.3.0 / lxml 6.1.3），避免再次源码编译；脚本见工作区 `repack-wheels.py`。

### 验证

- `apply-adaption.sh --check`：对干净 rc.2 报 39 项失配（历史补丁清单所致），
  实际 `apply-adaption.sh` 逐项跳过失配锚点后仍完成，`apply-adaption-0.3.sh`
  20/20 成功，补充补丁 `git apply --check` 在基础补丁之后退出 0。
- `check-runtime-libs.py`：78 个 `.so`、16 个外部 SONAME 全部已由 deb Depends 覆盖。
- `package-desktop.sh`：pty.node / WASM Office / sherpa-onnx 注入成功；
  Office DOCX/XLSX/PPTX → PDF、转图、重算通过；CLI 离线插件安装/移除通过。
- `sha256sum -c SHA256SUMS`：5/5 通过；deb `Version: 0.3.0.rc.2-1`、
  `Architecture: loong64`、`Installed-Size: 1140044`。

### 本次产物

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.3.0.rc.2-1_loong64.deb` | 339 MiB | `1b9fb95603ee5950dc3b68030b144bb09492548a1175d79918d2a41817107821` |
| `deepseek-harness-0.3.0_rc.2-1-loong64.pkg.tar.zst` | 300 MiB | `57cd2301a4f361e005432fffe99dc846fba560a3ded505e94269da7d99a208b9` |
| `deepseek-harness-0.3.0-rc.2-linux-loong64.tar.gz` | 379 MiB | `15daed1c0458416aefca633ebe54060c22af3d872a6703b2832a5425281b24cc` |

`pkexec dpkg -i`（图形授权）已直接覆盖 rc.1 安装；`dpkg -l` 显示
`deepseek-harness 0.3.0.rc.2-1 loong64`，运行时 `desktopVersion=0.3.0-rc.2`、
`node=24.21.0`、`python=3.12.15`。同机 `dsh-mygo` 仍为 0.3.0~rc.1（独立 wails shell，
本仓库 rc.2 Release 尚未发布）。

## 2026-12-15 晚：对齐 Node 24.22.3 重建 rc.2（loong64）

首轮 rc.2 构建用旧工具链 Node 24.14.0，且 `update-runtime-lock.sh` 仍指向
24.21.0 运行时归档，rc.2 的 `engines.node ^24.22.3` 仅触发警告未真正对齐。
本轮把工具链与运行时统一到上游锁声明的 **24.22.3** 并完整重建。

### 变更

- `setup-toolchain.sh` 默认 `DSH_NODE_VERSION=24.22.3`；同时修复切换版本时
  `toolchain/node/include` 符号链接仍指向旧版头文件的缺陷（重指到新版本）。
- `update-runtime-lock.sh` 回退常量改为 `24.22.3` /
  `6ab0175dc29923e106e735f4ddf2fddd2dbfeec080f1cfa7907af86f6467e196`；
  `artifacts/node-loong64.tar.xz` 换为官方 24.22.3（SHA256 与
  `SHASUMS256.txt` 一致）→ `lock.json` 顶层 `nodeVersion=24.22.3`，
  与上游 rc.2 锁完全一致。
- `build-node-addon.sh`：`$DSH` 先解析为绝对路径再 `cd`，修复相对路径调用时
  `ls "$PKG_DIR/bin"` 失败的问题（此前仅 `build.sh` 传绝对路径才未暴露）。
- 重编 `system.node` / `pty.node`（Node 24.22.3 头文件）；`sherpa-onnx.node`
  为纯 N-API 插件（ABI 稳定），沿用已构建产物。
- Electron 仍为 darkyzhou/electron-loong64 最新 43.7.7（dsh 声明 `^44.11.5`，
  loong64 无 44.x 发行），其内嵌 Node 24.21.0 记录在 `versions.json`；
  primary-runtime 的 Node 为 24.22.3（manifest 与 runtime 二进制一致）。

### 验证

- `package-desktop.sh`：Office 文档往返与 DOCX/XLSX/PPTX 转 PDF/渲染/重算通过、
  CLI 离线插件安装移除通过、pty/WASM/sherpa 注入成功；
  打包后 `runtime/primary-runtime/runtime.json` 的 `node=24.22.3`，
  `dependencies/node/bin/node --version` = `v24.22.3`。
- `sha256sum -c SHA256SUMS` 5/5 通过；deb `Version: 0.3.0.rc.2-1`、
  `Architecture: loong64`、`Installed-Size: 1140552`；包内 runtime Node `v24.22.3`。
- `pkexec dpkg -i` 覆盖安装成功；本机 `/opt/deepseek-harness/.../dependencies/node/bin/node`
  为 `v24.22.3`，`runtime.json` 的 `node=24.22.3`、`python=3.12.15`。

### 本次产物（替换 18:2x 首轮产物）

| 文件 | 大小 (B) | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.3.0.rc.2-1_loong64.deb` | 355,317,950 | `857eeff77c03c160bc88a61dc6c58692db7f47b28c3c2ebb6d7c7badc29c56af` |
| `deepseek-harness-0.3.0_rc.2-1-loong64.pkg.tar.zst` | 313,805,528 | `2e6554e9552b492e10b1567c0480695ba05c87c2f14141ff61f621948d6aab62` |
| `deepseek-harness-0.3.0-rc.2-linux-loong64.tar.gz` | 397,172,395 | `0f688c3abdad119e8b8d04d806e0d578e11c015ab1a64204060044c5887dc919` |

## 2026-12-16：构建 `dsh-v0.3.0-rc.3`（loong64）

上游 `deepseek-ai/deepseek-harness` tag `dsh-v0.3.0-rc.3`（`181d6850adc0`），
实机 Deepin 25 / loongarch64 / glibc 2.38，工具链 Node 24.22.3 + pnpm 11.28.5，
Electron 43.7.7。

### 本次配方修正

- `patches/dsh-0.3.0-rc.3-loong64-extra.patch`：与 rc.2 版逐字节相同，
  rc.2→rc.3 未触及 extra 补丁的 13 个目标文件，完整补丁链 3/3 干净应用。
- 修复 `set -euo pipefail` 下的 SIGPIPE（退出 141 导致脚本静默中断）：
  `build-sherpa-onnx.sh` / `build-node-pty.sh` / `make-dist.sh` /
  `sync-upstream.sh` / `apply-adaption-extra.sh` 中 `awk exit` / `grep -m1` /
  `head -1` 改为完整读取输入后再输出。
- `build-sherpa-onnx.sh` 增加幂等短路：`sherpa-onnx.node`、
  `libsherpa-onnx-c-api.so`、`libonnxruntime.so.1.21` 均存在时直接跳过重编。
- `check-runtime-libs.py`：`ldconfig` 走 `PATH` 查找并回退 `/sbin`、`/usr/sbin`
  （Deepin 普通用户 PATH 不含 sbin，原脚本 `FileNotFoundError`）。
- 实机环境复用：Node 24.22.3/pnpm 工具链、Electron 43.7.7；
  `artifacts/` 下补齐 sherpa 源码构建依赖、cpython-loong64.tar.gz（3.12.15）、
  node-loong64.tar.xz（24.22.3）、libreoffice-kit-wasm 与 4 个 loong64 wheel。

### 验证

- `apply-adaption.sh` / `apply-adaption-0.3.sh` / `apply-adaption-extra.sh`：✅
- `build-node-addon.sh` / `build-node-pty.sh`：✅（pty.node 78,472 字节）
- `check-runtime-libs.py`：78 个 `.so`、16 个外部 SONAME 均已在构建机安装
- `package-desktop.sh`：pty.node / WASM Office / sherpa-onnx 注入成功；
  CLI 离线插件安装与移除、Office 技能加载、DOCX/XLSX/PPTX → PDF /
  渲染 / 转换 / 重算全部通过（prepare-runtime 与 afterPack 两次冒烟均通过）
- `sha256sum -c SHA256SUMS`：5/5 通过；deb `Version: 0.3.0.rc.3-1`、
  `Architecture: loong64`、`Installed-Size: 1489308`；
  `runtime.json`：`desktopVersion=0.3.0-rc.3`、`node=24.22.3`、
  `python=3.12.15`、`pnpm=11.28.5`。

### 本次产物

| 文件 | 大小 (B) | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.3.0.rc.3-1_loong64.deb` | 396,963,250 | `695efc3faccdc5129d54e10d3bd33b6be5392280afc81c5217c80beb8ae6e935` |
| `deepseek-harness-0.3.0_rc.3-1-loong64.pkg.tar.zst` | 350,928,596 | `f4c1b4ec7e06f44bfc090d3a50b9ab73f4e554127e298bec561ff938eee9b1be` |
| `deepseek-harness-0.3.0-rc.3-linux-loong64.tar.gz` | 445,381,335 | `ecdd76d82a67e04ab7879310415611c5d34e9521a8de23e526b98934e3186287` |
| `deepseek-harness.desktop` | 288 | `37557123e839fe7099495f4738dcac66478a2fcc5c555ca698f32632f56c43eb` |
| `install.sh` | 2,046 | `40e2bf471e8730f62fa3731ef3789f16a35de36beb97a119bbef8c72e772a816` |

---

## 2026-12-24：构建 `dsh-v0.3.0-rc.5`（loong64，含 wails-shell 文案补丁）

上游 `deepseek-ai/deepseek-harness` tag `dsh-v0.3.0-rc.5`（`42235f1263a2e7bd2e07617d27f498dcbb77a261`，
2026-12-23），实机 Deepin 25 / loongarch64 / glibc 2.38，工具链 Node 24.22.3 + pnpm 11.28.5，
Electron 43.7.7（内嵌 Node 24.21.0）。

### 适配与文案补丁

- `apply-adaption.sh`、`apply-adaption-0.3.sh` 对 rc.5 全部干净应用（0 项失配）。
- `patches/dsh-0.3.0-rc.5-loong64-extra.patch`：rc.3 版 extra 补丁 13 个文件锚点在 rc.5 未变，
  在 rc.3 内容基础上追加 **wails-shell 文案补丁**（移植自 wails-shell 分支
  `scripts/runtime-ui-patch.mjs` 的文案改动，Electron 版落在 `locale.ts` 源码层）：
  - `packages/client/ui-chat/src/client/locale.ts`：
    `深度求索中` → `少女祈祷中`（zh 2 处）、`Deep diving` → `Girl praying`（en 2 处）。
  - wails-shell 运行时补丁中另外两处（`dsh-orb` 的 `transcript-model.js`、`skins/verdandi/hooks.mjs`）
    在 Electron 版 runtime 中不存在，无需处理。
- 本次 `sync-upstream.sh --apply` 的 `[1/11] git fetch --tags` 经 `gh-proxy` 拉取全量 tag 超时，
  改为手工完成第 1~4 步（checkout rc.5、apply-adaption / 0.3 / extra、`update-runtime-lock.sh`），
  再以 `./sync-upstream.sh --apply --from 6 --tag dsh-v0.3.0-rc.5 --yes --with-tarball` 续跑；
  `build-node-addon.sh` 手动单独执行（landlock-run / system.node 均生成）。

### 验证

- `apply-adaption.sh` / `apply-adaption-0.3.sh` / `apply-adaption-extra.sh`：✅（extra 逆向检查通过）
- `build-node-addon.sh` / `build-node-pty.sh`：✅（pty.node 78,472 字节）
- `install-loong64-bindings.py`：新装 0、已存在 36、loongnix 缺失 6（非致命，清单同 rc.3）
- `package-desktop.sh`：prepare-runtime / afterPack 两次冒烟通过；
  pty/koffi/sharp/html/pnpm/grep/glob 均 true；CLI 离线插件安装移除、Office 技能加载通过
- 文案校验（`app.asar` 内计数）：`少女祈祷中` 4、`Girl praying` 4、`深度求索中` 0；
  残留 `Deep diving` 1 处为打包内的文档/规范文本，非界面文案
- `sha256sum -c SHA256SUMS`：5/5 通过；deb `Version: 0.3.0.rc.5-1`、`Architecture: loong64`、
  `Installed-Size: 1489488`；pkg `zstd -t` 通过；tar.gz `gzip -t` 通过；
  `runtime.json`：`desktopVersion=0.3.0-rc.5`、`node=24.22.3`、`python=3.12.15`、`pnpm=11.28.5`。

### 本次产物

| 文件 | 大小 (B) | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.3.0.rc.5-1_loong64.deb` | 396,975,674 | `b616297db3a290cfcdaa5a863837e5c77d3beb9e0d344ccfba42467f311e4e4d` |
| `deepseek-harness-0.3.0_rc.5-1-loong64.pkg.tar.zst` | 350,988,408 | `cf4c7711bac6ee1c7f6bfd571850b57a629d919632d2a481d57336c1f550e273` |
| `deepseek-harness-0.3.0-rc.5-linux-loong64.tar.gz` | 445,409,324 | `1a82a1bbc4f47d7a98d68b735d797e6d62b4a98a2726eadfc3ea4fa463327189` |
| `deepseek-harness.desktop` | 288 | `37557123e839fe7099495f4738dcac66478a2fcc5c555ca698f32632f56c43eb` |
| `install.sh` | 2,046 | `40e2bf471e8730f62fa3731ef3789f16a35de36beb97a119bbef8c72e772a816` |

## 2026-12-27：构建 `dsh-v0.4.0-rc.1`（loong64，Electron 打包链）

上游 `deepseek-ai/deepseek-harness` tag `dsh-v0.4.0-rc.1`（`a27af8b272`，2026-12-26），
实机 Deepin 25 / loongarch64 / glibc 2.38，工具链 Node 24.22.3 + pnpm 11.28.5，
Electron 43.7.7（上游 `apps/desktop` 声明 `^44.11.5`，沿用 rc.5 做法复用本地 43.7.7 发行版）。

### 0.4.0 上游结构变化与配方调整

- `apps/desktop/scripts/desktop-build-paths.mjs`：改为模块级 `TARGETS` 常量表 +
  `unpackedDesktopPaths` 查表，旧的 `SUPPORTED_TARGETS` / `target === 'linux-x64'` 锚点消失。
  → `apply-adaption.sh` 新增 0.4 候选锚点与 **P3c**（`${target}-unpacked`），`patch()` 支持
  `optional=`；干净 rc.5 树回归 `--check` 仍全部命中。
- `apps/desktop/scripts/package-target.ts`：新增 `win-arm64`、`builderArch` 支持空串（上游已带）。
- `apps/desktop/scripts/desktop-upload-plan.ts` 在 0.4.0 已删除；`prepare.ts` 的
  platform/arch 改为 `let platform` + `const [, arch] = target.split('-')`，`extractTar` 判定改成
  `target.startsWith('win-')`。
- `apply-adaption-0.3.sh` 重写为**跨版本容忍版**：每个改动点带候选锚点，上游结构已变（由
  `apply-adaption.sh` 的 P3b/P3c 负责）的条目标 `optional` 静默跳过，失配即 exit 1 以便 CI 发现；另支持 `--check` 只读预检，
  `audit-patches.sh` 与 `sync-upstream.sh` 的预检段已串成 base → 0.3 → extra 三段。
  新增 3 条 0.4 专属项：`UPDATE_TARGETS` 登记 loong64、`desktop-website-installer.ts` 的
  contentType 表、`resolveDesktopPackageTarget` 放行 loong64 构建主机。
- `patches/dsh-0.4.0-rc.1-loong64-extra.patch`（12 文件 / 315 行）按 rc.5 补丁语义逐文件移植后
  重新生成，并在干净基础态树上 `git apply --check` 验证通过；`apply-adaption-extra.sh` 按版本
  自动选中该文件。
- `update-runtime-lock.sh` 的一致性校验从 "targets == platforms" 改为 "platforms ⊆ targets"：
  0.4.0 上游 lock 新增 `win-arm64`，但 `python/sdk-runtime/platforms.json` 未登记该平台（上游
  自身就不一致），本机不产出该平台。
- **编译器回退（0.4 新增卡点）**：`build:lib` 默认按机器选 TypeScript 7 原生实现（`tsrs` / 
  `typescript7`），二者均无 linux-loong64 二进制。`build.sh` 现导出
  `DSH_LEGACY_TYPESCRIPT_COMPILER=1` 回退到 TypeScript 6（JS 版 tsc）。
- `apply-adaption.sh` 回填 pnpm 补丁时排除 `*-extra.patch`，并按目标树已有版本去重
  `node-addon-native-custom-loader@0.1.9/0.1.10`（0.4.0 上游自带 0.1.10）。

### 验证

- `apply-adaption.sh` / `apply-adaption-0.3.sh` / `apply-adaption-extra.sh`：干净 `dsh-v0.4.0-rc.1`
  树上 0 项失配，且与本次构建树逐文件比对**完全一致**（可复现）；重复执行幂等。
- 受管依赖缺失 6 项（`@trycua/cua-driver`、`@anthropic-ai/claude-agent-sdk`、`jscpd`、
  `@reflink/reflink`、`@oxc-resolver/binding`、`@ubjs/node` 的 linux-loong64-gnu），非致命。
- Office 冒烟：`DOCX, XLSX, PPTX to PDF, image rendering, conversion, and recalculation passed`
  （libreoffice-kit-wasm 0.2.4 注入生效）；sherpa-onnx / node-pty 复用既有 loong64 产物。
- 文案补丁（app.asar 内计数）：`少女祈祷中` 4、`Girl praying` 4、`深度求索中` 0；
  残留 `Deep diving` 1 处为文档文本，非界面文案。
- `sha256sum -c SHA256SUMS`：5/5 通过；deb `Version: 0.4.0.rc.1-1`、`Architecture: loong64`、
  `Installed-Size: 1492772`；pkg `zstd -t` 通过；tar.gz `gzip -t` 通过；
  `runtime.json`：`desktopVersion=0.4.0-rc.1`、`node=24.22.3`、`python=3.12.15`、`pnpm=11.28.5`。

### 本次产物

| 文件 | 大小 (B) | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.4.0.rc.1-1_loong64.deb` | 398,178,190 | `9af34e722b74206ad194a5925b4444a3c8b3a0ffee5a667cee0010a7cba9a904` |
| `deepseek-harness-0.4.0_rc.1-1-loong64.pkg.tar.zst` | 351,568,205 | `6f2d59214bcdc681f4151758f4df26cff16c2723a0efe629d6c2c210cadd9889` |
| `deepseek-harness-0.4.0-rc.1-linux-loong64.tar.gz` | 446,182,857 | `940a71ecd6dfbea76bf04a46d05608bb74a34354b5516f105c800dae950bcb9f` |

## 2026-12-27：TypeScript 编译器选型（typescript7 native 可用，不必移植）

上游 0.4 起 `tsc-compat` 按环境选编译器（`scripts/typescript-compiler.ts`）：
`CI` → `typescript7`（官方 native），其余（本地）→ `tsrs`（oxc-project 的 Rust 移植版）。

- `tsrs` 只发布 8 个平台（darwin/win32/linux × x64/arm64，gnu/musl），**没有 linux-loong64**，
  本地档在龙芯上直接报 `Cannot find the optional dependency @tsrs/linux-loong64-gnu`。
- `typescript7` 自 `7.1.2` 起提供 `@typescript/typescript-linux-loong64`：ELF LoongArch、
  静态链接的 Go 二进制（26.3 MB），pnpm 作为 optionalDependency 正常装入
  （`.pnpm/@typescript+typescript-linux-loong64@7.1.2`），无需手工补包。
- 实测 `tsc-compat -p tsconfig.host.json --noEmit`：`typescript7` 8.3 s 通过（rc=0，无诊断）；
  `typescript6` 到 83 s 仍未完成（终止）。
- `DSH_TYPESCRIPT_COMPILER=typescript7 pnpm run build:lib` 全链 284.8 s 通过，
  瓶颈在 rolldown/tsdown 打包（单包 17–27 s），不在编译阶段。

配方改动：`build.sh` 与 `sync-upstream.sh` 不再无条件设 `DSH_LEGACY_TYPESCRIPT_COMPILER=1`，
改为在 `build:lib`/`[7/11]` 之前探测 `typescript7` 是否可拉起，可用则选中、不可用才回退
TypeScript 6；外部显式设置 `DSH_TYPESCRIPT_COMPILER` 或 `DSH_LEGACY_TYPESCRIPT_COMPILER` 时尊重外部选择。

## 2026-12-30：构建 dsh-v0.4.0-rc.2

上游 tag `dsh-v0.4.0-rc.2` = `29eacede0b60be1d4943f53ab40854d55a207ffd`（2026-12-29，Merge PR #11439 `fix/turn-tail-fork-gate`）。
相对 rc.1 共 587 个文件改动（+2868 / −742），但**本配方补丁链触及的 12 个文件全部未变**，
`patches/dsh-0.4.0-rc.1-loong64-extra.patch` 在 rc.2 基础态树上 `git apply` 干净通过，
故按字节复制为 `patches/dsh-0.4.0-rc.2-loong64-extra.patch`（内容一致，仅版本定位不同），rc.1 版本保留供历史构建。

**本版首次由 TypeScript 7 原生编译器生成产物**：`build.sh` 的编译器探测命中 `typescript7`
（`@typescript/typescript-linux-loong64@7.1.2`，pnpm 作为 optionalDependency 自动装入），
未走 TypeScript 6 回退。rc.1 的产物是 TS6 生成的，两者产物差异主要来自编译器。

构建链（`build.sh`，全链约 24 分钟，10:05 → 10:29）：
适配三步 → 原生资源（Office WASM / sherpa-onnx）→ node-addon-system → runtime 锁 →
缓存预填 → `pnpm install` → 补 loong64 绑定 → node-pty → `build:lib`(TS7) → `build:desktop` →
`package-desktop` → `make-deb` / `make-pkg` / `make-dist`。`BUILD_EXIT=0`。

产物（`dist/`，`sha256sum -c` 5/5 通过，`zstd -t` / `gzip -t` 通过，
deb `Version: 0.4.0.rc.2-1` / `Architecture: loong64` / `Installed-Size: 1492824`）：

| 文件 | 大小 (B) | SHA256 |
| --- | --- | --- |
| `deepseek-harness_0.4.0.rc.2-1_loong64.deb` | 398,108,274 | `9a0e57cceecf1500977892e5e484276d8ffa7494f29b398569e3cb1422832c14` |
| `deepseek-harness-0.4.0_rc.2-1-loong64.pkg.tar.zst` | 351,552,805 | `f4736a1c5a19f0107c25e5ea426806172820899cbd9f77f1812dc44834463ee1` |
| `deepseek-harness-0.4.0-rc.2-linux-loong64.tar.gz` | 446,215,437 | `3e5653ecf6928d107eb045561100b7ab44fd3f305e83226eea0588290cf88d17` |
| `deepseek-harness.desktop` | 288 | `37557123e839fe7099495f4738dcac66478a2fcc5c555ca698f32632f56c43eb` |
| `install.sh` | 2,046 | `40e2bf471e8730f62fa3731ef3789f16a35de36beb97a119bbef8c72e772a816` |

包内 `resources/runtime/primary-runtime/runtime.json`：`desktopVersion=0.4.0-rc.2`、`platform=linux`、
`arch=loong64`、`node=24.22.3`、`python=3.12.15`、`pnpm=11.28.5`、
`payloadDigest=417586378a1e6295cecf81bee819c3153562c2e8627d747cc64c98e81d6295d8`（与 rc.1 相同，运行时负载未变）。

`app.asar` 文案计数：`少女祈祷中` 4、`Girl praying` 4、`深度求索中` 0、残留 `Deep diving` 1（文档文本）。

受管依赖缺失 6 项（非致命，与 rc.1 同清单）：`@trycua/cua-driver-linux-loong64-gnu@0.28.0`、
`@anthropic-ai/claude-agent-sdk-linux-loong64-gnu@0.3.263`、`jscpd-linux-loong64-gnu@5.1.2`、
`@reflink/reflink-linux-loong64-gnu@0.1.19`、`@oxc-resolver/binding-linux-loong64-gnu@11.20.0`
（镜像有 11.24.2/11.25.0/11.25.1，但 lock 钉 11.20.0）、`@ubjs/node-linux-loong64-gnu@0.31.0-3`。

已知落差：Electron 仍为 43.7.7（上游声明 `^44.11.5`，`darkyzhou/electron-loong64` 仍无 44.x）。
