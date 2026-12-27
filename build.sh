#!/usr/bin/env bash
# =============================================================================
# build.sh —— dsh 桌面端 loong64 一键构建 (适配层入口)
#
# 前置要求 (需用户自备, 本脚本不下载):
#   1) 同级 dsh/            : 已 git checkout 目标 tag 的上游源码
#   2) 同级 toolchain/node  : loong64 版 Node 24 + pnpm (加入 PATH)
#   3) 同级 electron-loong64/electron-43.7.7/ : darkyzhou/electron-loong64 v43.7.7 解压目录
#   4) dsh 已应用适配补丁 (本脚本会自动调用 apply-adaption.sh, 幂等)
#
# 关键顺序: pnpm install 必须在 install-loong64-bindings.py 之前,
#           否则 install 会把手动放入的 loong64 原生绑定剪除。
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$(cd "$HERE/.." && pwd)"
DSH="${DSH_SRC_TREE:-$BUILD/dsh}"
# 导出给所有子脚本 (apply-adaption-extra / build-node-pty / install-loong64-bindings /
# package-desktop / make-*.sh) 统一解析到同一棵源码树
export DSH_SRC_TREE="$DSH"
ELECTRON_DIST="${DSH_DESKTOP_ELECTRON_DIST:-$BUILD/electron-loong64/electron-43.7.7}"
REGISTRY="${DSH_DESKTOP_NPM_REGISTRY:-https://registry.loongnix.cn:5873}"

# 工具链目录缺失时自动组装 (Node 24 + pnpm 11 必须在同一 PATH 前缀)
[[ -x "$BUILD/toolchain/node/bin/node" && -x "$BUILD/toolchain/node/bin/pnpm" ]] \
  || "$HERE/setup-toolchain.sh"
export PATH="$BUILD/toolchain/node/bin:$PATH"
export DSH_DESKTOP_NPM_REGISTRY="$REGISTRY"
export npm_config_registry="$REGISTRY"
export DSH_DESKTOP_ELECTRON_DIST="$ELECTRON_DIST"
export ELECTRON_SKIP_BINARY_DOWNLOAD=1
export NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=3072}"
export DSH_DESKTOP_UNSIGNED=1
# node-gyp 编译 node-pty 等原生模块时需下载 Node 头文件; nodejs.org 在国内常不可达,
# 默认走 npmmirror 镜像 (node-gyp 原生识别 NODEJS_ORG_MIRROR)。
# 注意: prepare-dsh.ts 会把 XDG_CACHE_HOME 重定向到每次清空的构建临时目录,
#   故 ~/.cache/node-gyp 里已缓存的头文件用不上, 必须靠此镜像变量。
export NODEJS_ORG_MIRROR="${NODEJS_ORG_MIRROR:-https://npmmirror.com/mirrors/node}"

echo "==> 构建根:        $BUILD"
echo "==> 上游源码:      $DSH"
echo "==> Electron dist: $ELECTRON_DIST"
echo "==> npm 镜像:      $REGISTRY"
echo "==> Node 头文件源: $NODEJS_ORG_MIRROR"
[[ -d "$DSH/.git" || -e "$DSH/.git" ]] || { echo "错误: 未找到 dsh 源码工作树: $DSH" >&2; exit 1; }
[[ -x "$ELECTRON_DIST/electron" ]] || { echo "错误: 未找到 electron 二进制, 请先放置 darkyzhou/electron-loong64 v43.7.7 到 $ELECTRON_DIST" >&2; exit 1; }

# 1) loong64 适配补丁 (幂等)
"$HERE/apply-adaption.sh" "$DSH"
# 1b) 0.3.x 增量适配 (linux-loong64 目标)
if [[ -x "$HERE/apply-adaption-0.3.sh" ]]; then
  "$HERE/apply-adaption-0.3.sh" "$DSH"
fi
# 1c) 结构性补充适配 (prepare-dsh 注入点 / 发布链 target / pnpm 补丁版本)
"$HERE/apply-adaption-extra.sh" "$DSH"

# 1d) 原生依赖产物: Office WASM 引擎 + sherpa-onnx (已存在则脚本内部跳过)
#     设 DSH_SKIP_NATIVE_ASSETS=1 可跳过 (产物不全时打包出的 runtime 会缺 Office/语音能力)
if [[ "${DSH_SKIP_NATIVE_ASSETS:-0}" != 1 ]]; then
  "$HERE/fetch-office-wasm.sh"
  "$HERE/build-sherpa-onnx.sh"
fi

# 2) 原生系统包骨架 + 编译 (landlock-run / system.node)
"$HERE/build-node-addon.sh" "$DSH"

# 3) 运行时锁写入 linux-loong64 源
"$HERE/update-runtime-lock.sh" "$DSH"

# 3b) 预填 runtime 下载缓存 (避免 prepare:runtime 逐个联网超时; 失败不阻断构建)
python3 "$HERE/prime-runtime-cache.py" --dsh "$DSH" \
  || echo "  [警告] 缓存预填未完全成功, 构建时将联网下载缺失资产"

# 4) 安装依赖
cd "$DSH"
pnpm install --no-frozen-lockfile

# 5) 补齐 loong64 原生绑定 (必须在 pnpm install 之后!)
python3 "$HERE/install-loong64-bindings.py"

# 5b) node-pty 无 loong64 预编译, 用工具链 node 源码编译 pty.node
"$HERE/build-node-pty.sh"

# 6) 编译 —— 先选 TypeScript 编译器。
#    上游 0.4 起 build:lib 走 tsc-compat: CI 环境选 typescript7(官方 native), 本地选 tsrs
#    (oxc-project 的 Rust 移植版)。tsrs 只发 8 个平台, 无 linux-loong64; 而官方 typescript7
#    自 7.1.2 起提供 @typescript/typescript-linux-loong64 (静态 Go 二进制), pnpm 会作为
#    optionalDependency 装入。探测可用则用 typescript7 (实测比 TypeScript 6 快一个数量级),
#    否则回退 TypeScript 6 (JS 版 tsc)。DSH_TYPESCRIPT_COMPILER / DSH_LEGACY_TYPESCRIPT_COMPILER
#    显式设置时尊重外部选择。
if [[ -z "${DSH_TYPESCRIPT_COMPILER:-}" && -z "${DSH_LEGACY_TYPESCRIPT_COMPILER:-}" ]]; then
  if ( cd "$DSH" && DSH_TYPESCRIPT_COMPILER=typescript7 node scripts/tsc-compat/bin.ts --version >/dev/null 2>&1 ); then
    export DSH_TYPESCRIPT_COMPILER=typescript7
  else
    export DSH_LEGACY_TYPESCRIPT_COMPILER=1
  fi
fi
if [[ "${DSH_TYPESCRIPT_COMPILER:-}" == typescript7 ]]; then
  echo "==> TypeScript 编译器: typescript7 (官方 native)"
elif [[ "${DSH_LEGACY_TYPESCRIPT_COMPILER:-}" == 1 ]]; then
  echo "==> TypeScript 编译器: typescript6 (JS tsc, 慢速回退)"
fi
pnpm run build:lib
pnpm run build:desktop

# 7) 校验构建机已安装 Python 运行时所需的系统库 (原生轮子链接本机库, 不再打包进产物)
#    这些包同时会被 make-deb.sh 写进 .deb 的 Depends, 目标机 dpkg -i 时由 apt 安装。
cd "$HERE"
python3 "$HERE/check-runtime-libs.py"

# 8) 打包: 原生轮子链接 /usr/lib 下的系统库, 构建机已装好, 无需 LD_LIBRARY_PATH 注入
./package-desktop.sh

# 9) 产出分发包 (.deb / .pkg.tar.zst 均自带依赖声明, 不再注入任何系统库)
./make-deb.sh
./make-pkg.sh
./make-dist.sh

echo
echo "==> 构建完成. 产物位于: $HERE/dist/"
