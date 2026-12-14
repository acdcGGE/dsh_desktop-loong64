#!/bin/bash
# 拉取跨平台 LibreOffice WASM 引擎(loong64 无原生 LOK 引擎，用它兜底)
# 产物: artifacts/libreoffice-kit-wasm/  (由 package-desktop.sh 通过 DSH_LOONG64_OFFICE_WASM 注入)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VER="${WASM_VERSION:-0.2.4}"
DST="${DSH_LOONG64_OFFICE_WASM:-$HERE/artifacts/libreoffice-kit-wasm}"
REG="${DSH_DESKTOP_NPM_REGISTRY:-https://registry.loongnix.cn:5873}"
PKG="@deepseek-ai/libreoffice-kit-wasm"
TMP="$(mktemp -d)"

if [[ -f "$DST/prebuilds.json" ]]; then
  echo "==> 已存在: $DST"
  exit 0
fi

PKG_ENC="${PKG/@/%40}"
URL="$REG/${PKG_ENC/\//%2F}/-/${PKG##*/}-${VER}.tgz"
echo "==> 下载 $URL"
if ! curl -fsSL --retry 3 --max-time 900 -o "$TMP/p.tgz" "$URL"; then
  echo "==> 回退 npmjs"
  curl -fsSL --retry 3 --max-time 900 -o "$TMP/p.tgz" \
    "https://registry.npmjs.org/${PKG_ENC/\//%2F}/-/${PKG##*/}-${VER}.tgz"
fi
tar -xzf "$TMP/p.tgz" -C "$TMP"
rm -rf "$DST"; mkdir -p "$(dirname "$DST")"
mv "$TMP/package" "$DST"
rm -rf "$TMP"
echo "==> 完成: $DST ($(du -sh "$DST" | cut -f1))"
