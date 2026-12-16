#!/usr/bin/env bash
# =============================================================================
# build-node-pty.sh —— 为 loong64 源码编译 node-pty 的 pty.node
#
# 背景: @lydell/node-pty-linux-loong64 等预编译包不存在(或要求 GLIBC_2.42),
#       dsh 的 runtime 冒烟会在 require('node-pty') 时失败。
#       prepare-dsh.ts 的 loong64-adaption3 会把生成的 pty.node 复制进 runtime 的
#       node_modules/<pkg>/prebuilds/linux-loong64/。
#
# 前置: pnpm install 已执行 (需要 node_modules/.pnpm 里的 node-pty 源码与工具链 Node 头文件)
# 产出: artifacts/pty-linux-loong64.node
#
# 用法: ./build-node-pty.sh
#       DSH_FORCE_PTY=1   已存在也重新编译
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$(cd "$HERE/.." && pwd)"
DSH="${DSH_SRC_TREE:-$BUILD/dsh}"
NODE_BIN="${DSH_NODE_BIN:-$BUILD/toolchain/node/bin}"
OUT="${DSH_LOONG64_PTY_NODE:-$HERE/artifacts/pty-linux-loong64.node}"

[[ -x "$NODE_BIN/node" ]] || { echo "错误: 未找到工具链 node: $NODE_BIN/node" >&2; exit 1; }
[[ -d "$DSH/node_modules/.pnpm" ]] || { echo "错误: 未找到 pnpm store, 先执行 pnpm install" >&2; exit 1; }
[[ -f "$NODE_BIN/../include/node/node.h" ]] || { echo "错误: 缺少 Node 头文件 (先运行 setup-toolchain.sh)" >&2; exit 1; }

if [[ -f "$OUT" && "${DSH_FORCE_PTY:-0}" != 1 ]]; then
  echo "==> 已存在: $OUT ($(stat -c%s "$OUT") 字节), 跳过 (DSH_FORCE_PTY=1 强制重编)"
  exit 0
fi

NODE_HOME="$(cd "$NODE_BIN/.." && pwd)"
PTY="$(find "$DSH/node_modules/.pnpm" -maxdepth 4 -type d -name node-pty -path '*node_modules/node-pty' | awk 'NR==1{print}')"
[[ -n "$PTY" && -f "$PTY/binding.gyp" ]] || { echo "错误: pnpm store 中未找到 node-pty 源码" >&2; exit 1; }
echo "==> node-pty 源码: $PTY"

export PATH="$NODE_BIN:$PATH"
cd "$PTY"
# --nodedir 指向工具链自带头文件, 避免 node-gyp 去 nodejs.org 下载
npm exec --yes -- node-gyp rebuild --nodedir="$NODE_HOME" --arch=loong64

NODE_FILE="$PTY/build/Release/pty.node"
[[ -f "$NODE_FILE" ]] || { echo "错误: 编译产物缺失: $NODE_FILE" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"
cp -f "$NODE_FILE" "$OUT"
echo "==> 完成: $OUT ($(stat -c%s "$OUT") 字节)"
