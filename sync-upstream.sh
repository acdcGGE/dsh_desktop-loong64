#!/usr/bin/env bash
# ============================================================
# sync-upstream.sh —— 拉取上游更新并重新构建 loong64 桌面端
# ------------------------------------------------------------
# 默认行为 (dry-run): 仅检测上游是否有新版本, 打印将执行的步骤,
#                     不修改任何文件、不重新构建。
#
# 真正执行:  ./sync-upstream.sh --apply [--tag <tag>] [--yes] [--with-tarball]
#   --tag <tag>      指定要切换到的上游 tag (默认: 按语义化版本取上游最新, 含 rc/alpha 预发布)
#   --yes            跳过"确认"交互 (用于自动化/CI)
#   --with-tarball   额外产出 tar.gz 可分发包 (默认不产, 见下方说明)
#   --formats "deb pkg"  覆盖 upstream.conf 的 PACKAGE_FORMATS
#   --from 5              断点续跑: 跳过 [1/11]~[4/11], 从 build-node-addon 继续
#   --from 7              跳过 [1/11]~[6b/11], 从 build:lib 继续 (手工补过 loong64 绑定时用,
#                         避免再次 pnpm install 把手动放入的绑定剪掉)
#   两者都需配 --tag 或 HEAD 上有 tag, 不再 fetch/stash/checkout
#
# 环境自举 (无需调用者手工 export): Node 24 + pnpm 11 从 toolchain/node/bin 前置到 PATH,
#   缺失时自动调用 setup-toolchain.sh 组装; 同时设置 loongnix npm 镜像、
#   node-gyp 头文件镜像与 Electron dist。
#
# 执行流程 (--apply, 与 build.sh 的构建链保持同步):
#   1. git fetch --tags + 目标 tag 补丁兼容性只读预检
#   2. 切换到目标 tag (detached); 工作树脏时先 git stash (可恢复)
#   3. 重新运行 apply-adaption.sh  (施加 loong64 适配补丁)
#   3b. apply-adaption-0.3.sh     (0.3.x 增量适配: linux-loong64 目标登记)
#   3c. apply-adaption-extra.sh   (结构补丁: prepare-dsh 注入点 / 发布链 target 等)
#   4. update-runtime-lock.sh     (锁里写入 linux-loong64 目标, 决定 TS 类型)
#   4b. prime-runtime-cache.py    (预填 runtime 下载缓存; 失败不阻断)
#   4c. fetch-office-wasm.sh / build-sherpa-onnx.sh (原生依赖产物; 已存在则跳过)
#   5. build-node-addon.sh        (重建 loong64 原生平台包)
#   6. pnpm install --no-frozen-lockfile (新 tag 的依赖可能变化)
#   6b. install-loong64-bindings.py (补齐上游未声明的 loong64 原生绑定; 必须在 install 之后)
#   6c. build-node-pty.sh         (无 loong64 预编译包, 源码编译 pty.node)
#   7. pnpm run build:lib
#   8. pnpm run build:desktop
#   9. 重新运行 package-desktop.sh (打包 electron 目录)
#  10. 打包: make-deb.sh / make-pkg.sh (按 PACKAGE_FORMATS) + gen-sha256sums.sh
#  11. 回写 upstream.conf 的 LOCAL_VERSION / LOCAL_COMMIT
#
# 所有子脚本统一通过 DSH_SRC_TREE="$LOCAL_DIR" 指向同一棵源码树。
#
# 注意: build-wheels.sh / build-node-addon.sh 耗时很长(本机编译 numpy 等),
#       仅在 primary-runtime 锁版本变化时才有必要, 故不在本流程内自动执行;
#       若新版本的 python/numpy 版本有变化, 请先手动运行这两个脚本。
#
# 说明: 默认只产 deb + pkg.tar.zst (PACKAGE_FORMATS 控制);
#       需要 tar.gz 可分发包时加 --with-tarball (会调用 make-dist.sh)。
#       所有产物都落在同一个 dist/ 下, 互不清空。
#
# 安全: 该脚本只动上游源码工作树与构建产物, 不会删除 dist 历史包;
#       切换 tag 前的本地改动存入 git stash, 不会丢失。
# ============================================================
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$HERE/upstream.conf"
[[ -f "$CONF" ]] && source "$CONF"

REPO="${UPSTREAM_REPO:-deepseek-ai/deepseek-harness}"
LOCAL_VER="${LOCAL_VERSION:-未知}"
LOCAL_COMMIT="${LOCAL_COMMIT:-}"
LOCAL_DIR="${UPSTREAM_LOCAL_DIR:-../dsh}"
FORMATS="${PACKAGE_FORMATS:-deb pkg}"
# 解析为绝对路径: 相对路径基于脚本所在目录, 而非调用者的 CWD
if [[ "$LOCAL_DIR" != /* ]]; then
  LOCAL_DIR="$(cd "$HERE/$LOCAL_DIR" 2>/dev/null && pwd)" || LOCAL_DIR="$HERE/$LOCAL_DIR"
fi
# 导出给所有子脚本 (package-desktop / make-* / build-node-pty / install-loong64-bindings
# / gen-sha256sums 都按它解析源码树), 避免构建与打包作用于不同源码树
export DSH_SRC_TREE="$LOCAL_DIR"

APPLY=0
TARGET_TAG=""
YES=0
WITH_TARBALL=0
# 断点续跑: 1 = 全流程; 5 = 跳过 [1/11]~[4/11] (stash/checkout/适配/运行时锁)
FROM=1
args=("$@")
for ((i=0;i<${#args[@]};i++)); do
  case "${args[i]}" in
    --apply) APPLY=1 ;;
    --yes)   YES=1 ;;
    --with-tarball) WITH_TARBALL=1 ;;
    --tag)     i=$((i+1)); TARGET_TAG="${args[i]}" ;;
    --formats) i=$((i+1)); FORMATS="${args[i]}" ;;
    --from)    i=$((i+1)); FROM="${args[i]}" ;;
  esac
done
if ! [[ "$FROM" =~ ^[0-9]+$ ]] || (( FROM < 1 || FROM > 7 )); then
  echo "错误: --from 支持 1(全流程)、2-6(跳过对应前序)、7(从 build:lib 开始)" >&2
  exit 1
fi

echo "=================================================="
echo " dsh_desktop-loong64 —— 上游同步"
echo "=================================================="
echo "[本地] 已构建版本: $LOCAL_VER (${LOCAL_COMMIT:0:12})"
echo "[上游] 仓库: $REPO"
echo "[本地] 源码树: $LOCAL_DIR"
echo "[产出] 包格式: ${FORMATS:-（无）}$([[ "$WITH_TARBALL" == 1 ]] && echo ' + tarball')"
echo

# ---- 确定目标 tag ----
# 上游以预发布(rc/alpha)为主, releases/latest 会返回空, 而 tags?per_page=1 按提交时间排序,
# 遇到 rc.6 / rc.10 这种会取错。故统一走 check-upstream.sh 的语义化版本排序结果。
# 断点续跑(--from 5)时工作树已经在目标 tag 上, 不再联网查询, 直接读 HEAD 上的 tag。
API="https://api.github.com"
UA="dsh-desktop-loong64-updater"
if (( FROM > 1 )) && [[ -z "$TARGET_TAG" ]]; then
  TARGET_TAG="$(git -C "$LOCAL_DIR" tag --points-at HEAD 2>/dev/null | awk 'NR==1{print}')"
  if [[ -z "$TARGET_TAG" ]]; then
    echo "错误: --from 续跑请显式传 --tag <tag> (当前 HEAD 无 tag)" >&2
    exit 1
  fi
fi
if (( FROM == 1 )) && [[ -z "$TARGET_TAG" ]]; then
  if [[ -x "$HERE/check-upstream.sh" ]]; then
    echo "==> 按语义化版本查询上游最新(含预发布) ..."
    TARGET_TAG="$("$HERE/check-upstream.sh" --json 2>/dev/null \
      | python3 -c 'import sys,json;print(json.load(sys.stdin).get("latest",""))' 2>/dev/null)"
    [[ -n "$TARGET_TAG" ]] && echo "    上游最新: $TARGET_TAG"
  fi
  # 兜底: check-upstream.sh 不可用时走原来的接口 (结果可能不含预发布)
  if [[ -z "$TARGET_TAG" ]]; then
    echo "==> 查询最新 Release ..."
    rel_json="$(curl -fsSL --max-time 30 -H "Accept: application/vnd.github+json" \
      -H "User-Agent: $UA" "$API/repos/$REPO/releases/latest" 2>/dev/null)"
    TARGET_TAG="$(printf '%s' "$rel_json" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("tag_name",""))' 2>/dev/null)"
    if [[ -z "$TARGET_TAG" ]]; then
      echo "    无 Latest Release（多为预发布），改用最新 tag ..."
      tags_json="$(curl -fsSL --max-time 30 -H "Accept: application/vnd.github+json" \
        -H "User-Agent: $UA" "$API/repos/$REPO/tags?per_page=1" 2>/dev/null)"
      TARGET_TAG="$(printf '%s' "$tags_json" | python3 -c 'import sys,json;print(json.load(sys.stdin)[0].get("name",""))' 2>/dev/null)"
    fi
  fi
  if [[ -z "$TARGET_TAG" ]]; then
    echo "错误: 无法获取最新 Release/Tag (GitHub API 不可达或限流)" >&2
    exit 1
  fi
fi
echo "==> 目标 tag: $TARGET_TAG"
echo

if [[ "$APPLY" == 0 ]]; then
  echo "---- DRY-RUN: 以下是将要执行的步骤 (加 --apply 才真正执行) ----"
  if (( FROM > 1 )); then
    echo "  (--from $FROM: 实际运行会跳过编号 < $FROM 的步骤)"
  fi
  cat <<PLAN
  1. git -C "$LOCAL_DIR" fetch --tags origin  (+ 目标 tag 补丁预检)
  2. git -C "$LOCAL_DIR" stash (若有本地适配改动) && checkout "$TARGET_TAG"  (detached HEAD)
  3. "$HERE/apply-adaption.sh" "$LOCAL_DIR"
  3b. "$HERE/apply-adaption-0.3.sh" "$LOCAL_DIR"
  3c. "$HERE/apply-adaption-extra.sh" "$LOCAL_DIR"
  4. "$HERE/update-runtime-lock.sh" "$LOCAL_DIR"
  4b. python3 "$HERE/prime-runtime-cache.py" --dsh "$LOCAL_DIR"
  4c. "$HERE/fetch-office-wasm.sh" && "$HERE/build-sherpa-onnx.sh"
  5. "$HERE/build-node-addon.sh" "$LOCAL_DIR"
  6. (cd "$LOCAL_DIR" && pnpm install --no-frozen-lockfile)
  6b. python3 "$HERE/install-loong64-bindings.py"
  6c. "$HERE/build-node-pty.sh"
  7. (cd "$LOCAL_DIR" && pnpm run build:lib)
  8. (cd "$LOCAL_DIR" && pnpm run build:desktop)
  9. "$HERE/package-desktop.sh"
 10. 打包: $FORMATS$([[ "$WITH_TARBALL" == 1 ]] && echo ' + tarball') + gen-sha256sums.sh
 11. 更新 upstream.conf:
       LOCAL_VERSION=$TARGET_TAG (去掉 dsh-v/ 前缀)
       LOCAL_COMMIT=<切换后的 HEAD>
PLAN
  echo
  FROM_HINT=""; (( FROM > 1 )) && FROM_HINT="--from $FROM "
  echo "确认要执行真实同步? 运行: ./sync-upstream.sh --apply ${FROM_HINT}--tag $TARGET_TAG"
  exit 0
fi

# =================== 真正执行 ===================
if [[ "$YES" == 0 ]]; then
  read -r -p "将对 $LOCAL_DIR 切换到 $TARGET_TAG 并重新构建, 确认? [y/N] " ans
  case "$ans" in y|Y|yes|YES) ;; *) echo "已取消"; exit 1 ;; esac
fi

if [[ ! -e "$LOCAL_DIR/.git" ]]; then
  echo "错误: 未找到本地上游 git 工作树: $LOCAL_DIR" >&2
  exit 1
fi

# ---- 构建环境自举 (以前散落在调用者的 shell 里, 缺失即静默失败) ----
# pnpm 11 内部 require("node:sqlite"), 系统 node 20 会直接抛
# ERR_UNKNOWN_BUILTIN_MODULE; dsh 的 engines 更要求 node >= 24.9.0。
NODE_BIN="${DSH_NODE_BIN:-$HERE/../toolchain/node/bin}"
if [[ ! -x "$NODE_BIN/node" || ! -x "$NODE_BIN/pnpm" ]]; then
  echo "==> 工具链缺失, 调用 setup-toolchain.sh 组装 Node 24 + pnpm 11"
  "$HERE/setup-toolchain.sh" || { echo "工具链组装失败" >&2; exit 1; }
fi
export PATH="$NODE_BIN:$PATH"
if ! node -e 'require("node:sqlite")' >/dev/null 2>&1; then
  echo "错误: PATH 中的 node ($(node --version)) 不支持 node:sqlite, 需要 Node 24" >&2
  exit 1
fi
if ! command -v pnpm >/dev/null 2>&1; then
  echo "错误: pnpm 不在 PATH: $NODE_BIN" >&2
  exit 1
fi
echo "==> 工具链: node $(node --version) / pnpm $(pnpm --version)"

# loong64 原生包只在龙芯镜像; node-gyp 头文件走 npmmirror (nodejs.org 常不可达)
export DSH_DESKTOP_NPM_REGISTRY="${DSH_DESKTOP_NPM_REGISTRY:-https://registry.loongnix.cn:5873}"
export npm_config_registry="$DSH_DESKTOP_NPM_REGISTRY"
export NODEJS_ORG_MIRROR="${NODEJS_ORG_MIRROR:-https://npmmirror.com/mirrors/node}"
export ELECTRON_SKIP_BINARY_DOWNLOAD="${ELECTRON_SKIP_BINARY_DOWNLOAD:-1}"
export NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=3072}"
export DSH_DESKTOP_UNSIGNED=1

# package-desktop.sh 的默认 /usr/lib/electron44 在本机并不存在
if [[ ! -x "${DSH_DESKTOP_ELECTRON_DIST:-}/electron" ]]; then
  for d in "$HERE/../electron-loong64/electron-43.7.7" /usr/lib/electron44; do
    [[ -x "$d/electron" ]] || continue
    export DSH_DESKTOP_ELECTRON_DIST="$d"
    break
  done
fi
if [[ ! -x "${DSH_DESKTOP_ELECTRON_DIST:-}/electron" ]]; then
  echo "错误: 未找到 electron, 请设置 DSH_DESKTOP_ELECTRON_DIST=/path/to/electron-dist" >&2
  exit 1
fi
echo "==> Electron: $DSH_DESKTOP_ELECTRON_DIST"
echo "==> npm 镜像: $DSH_DESKTOP_NPM_REGISTRY"

if (( FROM <= 4 )); then
# 只有 FROM=1 才联网 fetch 并做只读预检; 断点续跑(tag 已在本地)不能卡在 fetch 上
if (( FROM == 1 )); then
echo "==> [1/11] git fetch --tags"
git -C "$LOCAL_DIR" fetch --tags origin || { echo "fetch 失败"; exit 1; }

# 在动工作树之前做只读兼容性预检: 上游每个 rc 都可能重构代码块, 以前要等
# [3/11] apply-adaption 才报锚点失配, 那时工作树已经 checkout + stash, 处于半适配
# 状态。这里用 git archive 把目标 tag 导出到临时目录, 验证失败就直接退出,
# 工作树和 stash 保持原样。
echo "    补丁兼容性预检 ($TARGET_TAG, 只读, 不改工作树)"
PRECHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$PRECHECK_DIR"' EXIT
git -C "$LOCAL_DIR" archive "$TARGET_TAG" | tar -x -C "$PRECHECK_DIR" \
  || { echo "错误: 无法导出 $TARGET_TAG 源码用于预检" >&2; exit 1; }
if ! "$HERE/apply-adaption.sh" --check "$PRECHECK_DIR" > /tmp/dsh-adaption-check.log 2>&1; then
  cat /tmp/dsh-adaption-check.log >&2
  echo "错误: 适配补丁与 $TARGET_TAG 不兼容, 已中止; 工作树未做任何改动。" >&2
  echo "      按上面的清单更新 apply-adaption.sh 的锚点后重试。" >&2
  exit 1
fi
tail -1 /tmp/dsh-adaption-check.log
# 0.3 增量适配与结构补丁的锚点依赖 base 补丁的结果, 在"base 已施加"的副本上预检,
# 避免切完 tag、装完依赖才在 [3b]/[3c] 暴露失配
PRECHECK_APPLIED="${PRECHECK_DIR}.applied"
rm -rf "$PRECHECK_APPLIED"
cp -a "$PRECHECK_DIR" "$PRECHECK_APPLIED"
if "$HERE/apply-adaption.sh" "$PRECHECK_APPLIED" > /tmp/dsh-adaption-apply.log 2>&1 \
  && { [[ ! -x "$HERE/apply-adaption-0.3.sh" ]] \
       || "$HERE/apply-adaption-0.3.sh" --check "$PRECHECK_APPLIED" > /tmp/dsh-adaption-03-check.log 2>&1; } \
  && "$HERE/apply-adaption-extra.sh" "$PRECHECK_APPLIED" > /tmp/dsh-adaption-extra.log 2>&1; then
  [[ -f /tmp/dsh-adaption-03-check.log ]] && tail -1 /tmp/dsh-adaption-03-check.log
else
  cat /tmp/dsh-adaption-03-check.log /tmp/dsh-adaption-extra.log >&2 2>/dev/null || true
  echo "错误: 0.3/补充补丁与 $TARGET_TAG 不兼容, 已中止; 工作树未做任何改动。" >&2
  rm -rf "$PRECHECK_APPLIED"
  exit 1
fi
rm -rf "$PRECHECK_APPLIED"
if [[ "${DSH_SYNC_PRECHECK_ONLY:-0}" == 1 ]]; then
  echo "==> 仅预检模式: 工作树/stash 均未改动, 退出"
  exit 0
fi
rm -rf "$PRECHECK_DIR"
fi

echo "==> [2/11] checkout $TARGET_TAG"
# 工作树上有 loong64 适配补丁造成的本地修改, 直接 checkout 会被 git 拒绝。
# 适配补丁在 [3/6] 会重新施加, 因此这里先把改动存进 stash (可恢复, 非破坏性)。
STASH_MSG="dsh-loong64-adaption-$(date +%Y%m%d-%H%M%S)"
STASHED=0
DIRTY=0
if ! git -C "$LOCAL_DIR" diff --quiet || ! git -C "$LOCAL_DIR" diff --cached --quiet; then
  DIRTY=1
fi
if [[ "$DIRTY" == 1 ]]; then
  echo "    检测到本地修改(loong64 适配), 先存入 stash: $STASH_MSG"
  # 只 stash 已跟踪文件的改动, 不带 -u:
  # 未跟踪的正是我们的适配产物(patches/*.patch、native/system/packages/linux-loong64),
  # 一并卷走会让后续 pnpm install 报 "stale workspace patch decision"。
  if git -C "$LOCAL_DIR" stash push -m "$STASH_MSG"; then
    STASHED=1
    echo "    已暂存, 可恢复: git -C \"$LOCAL_DIR\" stash pop"
  else
    echo "    错误: stash 失败, 请手动处理工作树后重试 (git -C \"$LOCAL_DIR\" status)" >&2
    exit 1
  fi
fi
git -C "$LOCAL_DIR" checkout -q "$TARGET_TAG" 2>&1 || { echo "checkout 失败"; exit 1; }
NEW_COMMIT="$(git -C "$LOCAL_DIR" rev-parse HEAD)"
NEW_VER="$TARGET_TAG"
# 归一化版本号 (去掉 dsh-v / v 前缀)
NEW_VER="$(printf '%s' "$NEW_VER" | sed -E 's/^dsh-v//; s/^v//')"
echo "    新 commit: ${NEW_COMMIT:0:12}  新版本: $NEW_VER"

echo "==> [3/11] apply-adaption.sh"
"$HERE/apply-adaption.sh" "$LOCAL_DIR" || { echo "apply-adaption 失败"; exit 1; }

# 与 build.sh 同序: 0.3.x 增量适配 (linux-loong64 目标登记) + 结构补充补丁
echo "==> [3b/11] apply-adaption-0.3.sh"
"$HERE/apply-adaption-0.3.sh" "$LOCAL_DIR" || { echo "apply-adaption-0.3 失败"; exit 1; }

echo "==> [3c/11] apply-adaption-extra.sh"
"$HERE/apply-adaption-extra.sh" "$LOCAL_DIR" || { echo "apply-adaption-extra 失败"; exit 1; }

# 换 tag 后依赖与构建产物都会变, 必须重装并重新编译, 否则会打包到旧产物

# 必做: primary-runtime 锁的 targets 决定 PrimaryRuntimeTarget 类型
# (prepare.ts: `export type PrimaryRuntimeTarget = keyof typeof lock.targets`),
# 缺 linux-loong64 会让 build:lib 的 tsc 直接报类型不匹配。
echo "==> [4/11] update-runtime-lock.sh"
"$HERE/update-runtime-lock.sh" "$LOCAL_DIR" || { echo "update-runtime-lock 失败"; exit 1; }
else
  # 断点续跑: 工作树已在目标 tag 且适配/运行时锁已就位, 只推导版本信息
  NEW_COMMIT="$(git -C "$LOCAL_DIR" rev-parse HEAD)"
  NEW_VER="${TARGET_TAG#dsh-v}"; NEW_VER="${NEW_VER#v}"
  STASHED=0
  STASH_MSG=""
  echo "==> 断点续跑: 跳过 [1/11]~[4/11], HEAD ${NEW_COMMIT:0:12} ($NEW_VER)"
fi

# 4b) 预填 runtime 下载缓存 (避免 prepare:runtime 逐个联网卡超时; 失败不阻断)
echo "==> [4b/11] prime-runtime-cache.py"
python3 "$HERE/prime-runtime-cache.py" --dsh "$LOCAL_DIR" \
  || echo "    [警告] 缓存预填未完全成功, 构建时将联网下载缺失资产"

# 4c) 原生依赖产物: Office WASM 引擎 + sherpa-onnx (脚本内部对已有产物跳过)
#     设 DSH_SKIP_NATIVE_ASSETS=1 可跳过
if [[ "${DSH_SKIP_NATIVE_ASSETS:-0}" != 1 ]] && (( FROM <= 5 )); then
  echo "==> [4c/11] fetch-office-wasm.sh + build-sherpa-onnx.sh"
  "$HERE/fetch-office-wasm.sh" || { echo "fetch-office-wasm 失败"; exit 1; }
  "$HERE/build-sherpa-onnx.sh" || { echo "build-sherpa-onnx 失败"; exit 1; }
fi

# 必做: native/system/packages/linux-loong64 是未跟踪目录, checkout 前的 stash
# 可能带走其中的 package.json/LICENSE, 这里重建平台包与原生二进制。
if (( FROM <= 5 )); then
echo "==> [5/11] build-node-addon.sh"
"$HERE/build-node-addon.sh" "$LOCAL_DIR" || { echo "build-node-addon 失败"; exit 1; }
fi

if (( FROM <= 6 )); then
echo "==> [6/11] pnpm install"
# 必须带 --no-frozen-lockfile: 上游 tag 的 lockfile 与 loong64 适配刚从 stash/补丁恢复,
# frozen 模式在 CI 或 lock 变更时会直接拒装。
( cd "$LOCAL_DIR" && pnpm install --no-frozen-lockfile ) || { echo "pnpm install 失败"; exit 1; }

# 上游 optionalDependencies 从不声明 loong64; 不补绑定会在 build:lib 报
# "Cannot find native binding" (rc.1 构建时的实际故障)。必须与 build.sh 同序。
echo "==> [6b/11] install-loong64-bindings.py"
python3 "$HERE/install-loong64-bindings.py" || { echo "install-loong64-bindings 失败"; exit 1; }

# node-pty 无 loong64 预编译包, 必须源码编译 pty.node; 换 tag 时强制重编避免沿用旧版二进制
echo "==> [6c/11] build-node-pty.sh"
DSH_FORCE_PTY="${DSH_FORCE_PTY:-1}" "$HERE/build-node-pty.sh" || { echo "build-node-pty 失败"; exit 1; }
fi

# 与 build.sh 一致: typescript7 的 linux-loong64 平台包可用则用它, 否则回退 TypeScript 6
if [[ -z "${DSH_TYPESCRIPT_COMPILER:-}" && -z "${DSH_LEGACY_TYPESCRIPT_COMPILER:-}" ]]; then
  if ( cd "$LOCAL_DIR" && DSH_TYPESCRIPT_COMPILER=typescript7 node scripts/tsc-compat/bin.ts --version >/dev/null 2>&1 ); then
    export DSH_TYPESCRIPT_COMPILER=typescript7
  else
    export DSH_LEGACY_TYPESCRIPT_COMPILER=1
  fi
fi
echo "==> [7/11] pnpm run build:lib (编译器: ${DSH_TYPESCRIPT_COMPILER:-typescript6})"
( cd "$LOCAL_DIR" && pnpm run build:lib ) || { echo "build:lib 失败"; exit 1; }

echo "==> [8/11] pnpm run build:desktop"
( cd "$LOCAL_DIR" && pnpm run build:desktop ) || { echo "build:desktop 失败"; exit 1; }

echo "==> [9/11] package-desktop.sh"
"$HERE/package-desktop.sh" || { echo "package-desktop 失败"; exit 1; }

# 自动定位新构建的 unpacked 目录
UNPACKED="$LOCAL_DIR/apps/desktop/.desktop-build/targets/linux-loong64/unsigned-artifacts/linux-loong64-unpacked"
if [[ ! -x "$UNPACKED/deepseek-harness" ]]; then
  echo "错误: 未找到新构建产物: $UNPACKED" >&2
  exit 1
fi

echo "==> [10/11] 打包 ($FORMATS$([[ "$WITH_TARBALL" == 1 ]] && echo ' + tarball'))"
for f in $FORMATS; do
  case "$f" in
    deb) "$HERE/make-deb.sh" "$UNPACKED" || { echo "make-deb 失败"; exit 1; } ;;
    pkg) "$HERE/make-pkg.sh" "$UNPACKED" || { echo "make-pkg 失败"; exit 1; } ;;
    tarball|tar|dist) "$HERE/make-dist.sh" "$UNPACKED" || { echo "make-dist 失败"; exit 1; } ;;
    *) echo "    忽略未知包格式: $f" ;;
  esac
done
if [[ "$WITH_TARBALL" == 1 ]]; then
  "$HERE/make-dist.sh" "$UNPACKED" || { echo "make-dist 失败"; exit 1; }
fi
# 校验值: 与 make-dist.sh 同口径 (gen-sha256sums.sh 只收录当前版本产物)
"$HERE/gen-sha256sums.sh" "$HERE/dist" || { echo "生成 SHA256SUMS 失败"; exit 1; }

echo "==> [11/11] 回写 upstream.conf"
sed -i "s|^LOCAL_VERSION=.*|LOCAL_VERSION=\"$NEW_VER\"|" "$CONF"
sed -i "s|^LOCAL_COMMIT=.*|LOCAL_COMMIT=\"$NEW_COMMIT\"|" "$CONF"
sed -i "s|^LOCAL_COMMIT_DATE=.*|LOCAL_COMMIT_DATE=\"$(date '+%Y-%m-%d')\"|" "$CONF"
grep -q '^LAST_UPSTREAM_VERSION=' "$CONF" && \
  sed -i "s|^LAST_UPSTREAM_VERSION=.*|LAST_UPSTREAM_VERSION=\"$TARGET_TAG\"|" "$CONF" || \
  printf 'LAST_UPSTREAM_VERSION="%s"\n' "$TARGET_TAG" >> "$CONF"

echo
echo "=================================================="
echo " 同步完成!"
echo " 新版本: $NEW_VER (${NEW_COMMIT:0:12})"
echo " 可分发包: $HERE/dist/"
echo "=================================================="
if [[ "$STASHED" == 1 ]]; then
  echo
  echo "提示: 切换前的 loong64 适配改动已保存在 git stash: $STASH_MSG"
  echo "      本次已基于新 tag 重新施加适配, 通常无需还原。如需清理:"
  echo "        git -C \"$LOCAL_DIR\" stash drop      # 丢弃"
  echo "        git -C \"$LOCAL_DIR\" stash pop       # 还原(会与新 tag 冲突, 慎用)"
fi
exit 0
