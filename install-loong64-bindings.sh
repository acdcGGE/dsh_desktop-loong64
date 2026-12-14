#!/usr/bin/env bash
# 兼容入口: 实现在 install-loong64-bindings.py (Python 脚本, 历史命名沿用 .sh)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$HERE/install-loong64-bindings.py" "$@"
