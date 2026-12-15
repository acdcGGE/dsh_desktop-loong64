#!/usr/bin/env bash
# =============================================================================
# apply-adaption-extra.sh —— dsh-v0.3.0-rc.1/rc.2 的 loong64 补充适配 (结构补丁)
#
# apply-adaption.sh / apply-adaption-0.3.sh 只覆盖"把 linux-x64 扩成 linux-loong64"
# 的类型与目标登记; 本脚本补上余下必须手改的结构性差异:
#
#   patches/dsh-0.3.0-rc.2-loong64-extra.patch
#     - prepare-dsh.ts        loong64 注入 pty.node / WASM Office 引擎 / sherpa-onnx,
#                             runtime package.json 条件加入依赖, 跳过原生 Office 引擎校验
#     - desktop-build-paths.mjs  electron-builder 产物目录 linux-<arch>-unpacked 自适应
#     - smoke-runtime.ts      DSH_SKIP_OFFICE_SMOKE 开关
#     - libreoffice-packages.mjs loong64 无原生引擎时短路 (不打包 Office 运行时)
#     - package-target.ts     loong64 构建主机不要求 x64
#     - desktop-publisher/*   发布/回滚/摘要的 target 联合类型与 AppImage 命名
#     - retain-desktop-ci.ts  linux = target.startsWith('linux-')
#     - runtime-patch-policy.ts / pnpm-workspace.yaml  node-addon-native-custom-loader 0.1.10
#     - python/sdk-runtime/platforms.json  linux-loong64 运行时标签
#
# 幂等: 已应用时 `git apply --check -R` 成功, 直接跳过。
# 上游升级后 patch 会失配 —— 请重新生成 (见 README "生成补充补丁")。
#
# 用法: ./apply-adaption-extra.sh [dsh 仓库路径]
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${1:-$(cd "$HERE/.." && pwd)/dsh}"
# 优先按当前目标 tag 取补丁；rc.1 文件保留作为旧版回退。
PATCHFILE="$HERE/patches/dsh-0.3.0-rc.2-loong64-extra.patch"
[[ -f "$PATCHFILE" ]] || PATCHFILE="$HERE/patches/dsh-0.3.0-rc.1-loong64-extra.patch"

[[ -f "$REPO/package.json" ]] || { echo "错误: $REPO 不是 dsh 仓库根目录" >&2; exit 1; }
[[ -f "$PATCHFILE" ]] || { echo "错误: 缺少补丁 $PATCHFILE" >&2; exit 1; }
echo "==> 补充适配: $REPO"

cd "$REPO"
if git apply --check --reverse "$PATCHFILE" 2>/dev/null; then
  echo "  [跳过] 补充补丁已应用"
elif git apply --check "$PATCHFILE" 2>/dev/null; then
  git apply "$PATCHFILE"
  echo "  [打补丁] $(basename "$PATCHFILE")"
else
  # 非 git 工作树 / 部分已应用: 交给 patch(1), -N 跳过已应用的补丁块
  if patch -p1 -N --forward --batch < "$PATCHFILE" >/dev/null 2>&1; then
    echo "  [打补丁] $(basename "$PATCHFILE") (patch -N)"
  else
    echo "错误: 补充补丁失配, 上游结构已变, 需重新生成补丁" >&2
    git apply --check "$PATCHFILE" || true
    exit 2
  fi
fi

# 0.1.10 的 pnpm 补丁文件同样需要放到 dsh/patches (apply-adaption.sh 只回填自身目录下的文件,
# 顺序上先跑它, 故此处在补充补丁把版本号切到 0.1.10 之后补齐)
for pf in "$HERE"/patches/*.patch; do
  name="$(basename "$pf")"
  case "$name" in *extra.patch) continue ;; esac
  [[ -f "$REPO/patches/$name" ]] || { cp "$pf" "$REPO/patches/$name"; echo "  补齐: patches/$name"; }
done

echo
echo "==> 补充适配完成"
