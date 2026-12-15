#!/usr/bin/env bash
# =============================================================================
# gen-sha256sums.sh —— 生成 dist/SHA256SUMS (仅当前版本产物)
#
# 统一 make-dist.sh 与 sync-upstream.sh 的校验值口径:
#   - 只收录当前 apps/desktop/package.json 版本对应的 deb / pkg / tar.gz,
#     不把 dist/ 里残留的旧版本包混进来
#   - 同时包含 deepseek-harness.desktop / install.sh (存在时)
#
# 用法: ./gen-sha256sums.sh [dist 目录]   (默认本目录 dist/)
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 源码树探测: 与 make-deb.sh / make-pkg.sh / make-dist.sh / package-desktop.sh 一致
detect_src_tree() {
  if [[ -n "${DSH_SRC_TREE:-}" ]]; then echo "$DSH_SRC_TREE"; return; fi
  local base suffix
  base="$(basename "$HERE")"
  suffix="${base#dsh_desktop-loong64}"; suffix="${suffix#-}"
  if [[ -n "$suffix" && -d "$HERE/../dsh-$suffix" ]]; then echo "$HERE/../dsh-$suffix"; return; fi
  if [[ -d "$HERE/../dsh" ]]; then echo "$HERE/../dsh"; return; fi
  echo "$HERE/../dsh"
}
SRC_TREE="$(detect_src_tree)"
OUT="${1:-$HERE/dist}"
PKGJSON="$SRC_TREE/apps/desktop/package.json"
[[ -d "$OUT" ]] || { echo "错误: dist 目录不存在: $OUT" >&2; exit 1; }
[[ -f "$PKGJSON" ]] || { echo "错误: 找不到 $PKGJSON (源码树: $SRC_TREE)" >&2; exit 1; }

VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["version"])' "$PKGJSON")"
DOT_VER="${VERSION//-/.}"   # deb:     0.3.0.rc.2
US_VER="${VERSION//-/_}"    # pkg:     0.3.0_rc.2

# 只用当前版本前缀匹配, 避免把历史版本产物算进校验值
files=()
while IFS= read -r f; do
  [[ -n "$f" ]] && files+=("$f")
done < <(cd "$OUT" && find . -maxdepth 1 -type f \( \
  -name "deepseek-harness_${DOT_VER}*.deb" -o \
  -name "deepseek-harness-${US_VER}*.pkg.tar.zst" -o \
  -name "deepseek-harness-${VERSION}-linux-loong64.tar.gz" -o \
  -name "deepseek-harness.desktop" -o -name "install.sh" \) -printf '%P\n' | sort)

[[ ${#files[@]} -gt 0 ]] || {
  echo "错误: $OUT 下没有当前版本 ($VERSION) 的产物, 无法生成 SHA256SUMS" >&2
  exit 1
}

( cd "$OUT" && sha256sum "${files[@]}" > SHA256SUMS )
echo "==> SHA256SUMS ($VERSION, ${#files[@]} 个文件):"
sed 's/^/    /' "$OUT/SHA256SUMS"
