#!/usr/bin/env bash
# Make a staged loong64 runtime hold loong64 natives instead of x64 ones.
#
#   scripts/patch-loong64-runtime.sh [runtime-dir] [cache-dir]
#
# A runtime staged with `npm ci` on an x86_64 host gets the x64 optional
# dependencies: npm picks the platform packages of the machine that runs it,
# not of the machine the runtime is meant for. Those binaries cannot be loaded
# on loong64, and the packages that only ship x64 (the LibreOffice LOK engine,
# sherpa-onnx) leave the feature dead while still adding their size.
#
# This script swaps the platform packages for their loong64 counterparts from
# the Loongnix registry, installs the portable LibreOffice WASM engine in place
# of the native LOK engine, and sets aside the x64 leftovers that have no
# loong64 build at all. It is idempotent: running it twice changes nothing.
#
# Replaced packages are moved to <cache>/pruned/ instead of being deleted, so a
# mistake costs a `mv` back rather than a re-download.
set -euo pipefail

HERE=$(cd "$(dirname "$0")/.." && pwd)
RUNTIME=${1:-$HERE/resources/linux-loong64/runtime}
CACHE=${2:-$HERE/build/loong64-natives-cache}
NM="$RUNTIME/node_modules"
PRUNE="$CACHE/pruned"

[ -d "$NM" ] || { echo "no node_modules under $RUNTIME" >&2; exit 1; }

REGISTRY=${DSH_LOONG64_REGISTRY:-https://registry.loongnix.cn:5873}
FALLBACK_REGISTRY=https://registry.npmjs.org

# fetch_pkg <name> <version> <dest>: unpack the tarball into <dest>. The cache
# keeps reruns off the network. Unpacking goes through a temporary directory
# because the tarball's root is "package/"; copying the tree instead of moving
# it also keeps the sandbox's utime refusal out of the way.
fetch_pkg() { # name version dest
  local name="$1" ver="$2" dest="$3" slug tgz tmp enc path
  slug=${name//\//__}
  tgz="$CACHE/$slug-$ver.tgz"
  mkdir -p "$CACHE"
  if [ ! -f "$tgz" ]; then
    enc=$(printf '%s' "$name" | sed 's|/|%2F|')
    path=${name##*/}
    echo "    fetch $name@$ver"
    if ! curl -fsSL --retry 3 --max-time 600 -o "$tgz.part" \
        "$REGISTRY/$enc/-/$path-$ver.tgz"; then
      curl -fsSL --retry 3 --max-time 600 -o "$tgz.part" \
        "$FALLBACK_REGISTRY/$enc/-/$path-$ver.tgz"
    fi
    mv "$tgz.part" "$tgz"
  fi
  tmp=$(mktemp -d)
  tar xzf "$tgz" -C "$tmp" --touch --strip-components=1 --no-same-owner 2>/dev/null
  mkdir -p "$dest"
  cp -r "$tmp"/. "$dest"/
  rm -rf "$tmp"
}

# prune_pkg <relative-path> [reason]: move a package set aside.
prune_pkg() { # rel reason
  local rel="$1" why="${2:-no loong64 build}" dest
  [ -e "$NM/$rel" ] || return 0
  dest="$PRUNE/$rel"
  mkdir -p "$(dirname "$dest")"
  rm -rf "$dest"
  mv "$NM/$rel" "$dest"
  echo "  - $rel ($(du -sh "$dest" | cut -f1), $why)"
}

# swap_platform_pkg <x64-name> <loong64-name> <version>: replace the x64
# platform package of a package family with its loong64 sibling.
swap_platform_pkg() { # x64name loongname version
  local x64="$1" loong="$2" ver="$3" dest
  dest="$NM/$loong"
  if [ -f "$dest/package.json" ]; then
    echo "  = $loong@$ver already present"
  else
    echo "  + $loong@$ver"
    fetch_pkg "$loong" "$ver" "$dest"
  fi
  prune_pkg "$x64" "replaced by $loong"
}

# ensure_loong64_branch <name> <version> <file>: the platform packages alone do
# not help when the package that loads them hard-codes a platform list. The
# registry builds of those packages carry the loong64 branch; the npmjs builds
# of the same version do not, so the package is replaced by the registry copy.
ensure_loong64_branch() { # name version file
  local name="$1" ver="$2" file="$3"
  if [ -f "$NM/$name/$file" ] && grep -q 'linux-loong64' "$NM/$name/$file"; then
    echo "  = $name carries the loong64 branch"
    return
  fi
  echo "  + $name@$ver from the registry (loong64 branch)"
  fetch_pkg "$name" "$ver" "$NM/$name"
}

echo "== runtime: $RUNTIME"
echo "== cache:   $CACHE"

echo "== loader packages"
ensure_loong64_branch sharp 0.35.5 dist/sharp.cjs

echo "== platform packages"
# Versions follow the x64 packages already staged, so the runtime stays a
# single dependency set rather than a mix of generations.
swap_platform_pkg @img/sharp-linux-x64            @img/sharp-linux-loong64              0.35.5
swap_platform_pkg @img/sharp-libvips-linux-x64    @img/sharp-libvips-linux-loong64      1.3.4
swap_platform_pkg @koromix/koffi-linux-x64        @koromix/koffi-linux-loong64          3.1.1
swap_platform_pkg node-addon-require-builtin-linux-x64-gnu \
                  node-addon-require-builtin-linux-loong64-gnu  0.1.10
swap_platform_pkg @deepseek-ai/node-addon-system-linux-x64 \
                  @deepseek-ai/node-addon-system-linux-loong64  0.1.2

# musl variants only matter on musl systems; the runtime targets glibc.
prune_pkg @img/sharp-linuxmusl-x64        "musl variant"
prune_pkg @img/sharp-libvips-linuxmusl-x64 "musl variant"
prune_pkg node-addon-require-builtin-linux-x64-musl "musl variant"

echo "== ripgrep"
# @vscode/ripgrep resolves "@vscode/ripgrep-<platform>-<arch>/bin/rg", and no
# such package is published for loong64. The shim carries a real loong64
# binary under that name, so the resolver finds it unchanged.
RG_SHIM="$HERE/shims/@vscode+ripgrep-linux-loong64"
[ -f "$RG_SHIM/bin/rg" ] || { echo "missing $RG_SHIM/bin/rg" >&2; exit 1; }
if [ -x "$NM/@vscode/ripgrep-linux-loong64/bin/rg" ]; then
  echo "  = @vscode/ripgrep-linux-loong64 already present"
else
  rm -rf "$NM/@vscode/ripgrep-linux-loong64"
  mkdir -p "$NM/@vscode/ripgrep-linux-loong64/bin"
  cp "$RG_SHIM/package.json" "$NM/@vscode/ripgrep-linux-loong64/package.json"
  cp "$RG_SHIM/bin/rg" "$NM/@vscode/ripgrep-linux-loong64/bin/rg"
  chmod 0755 "$NM/@vscode/ripgrep-linux-loong64/bin/rg"
  echo "  + @vscode/ripgrep-linux-loong64 (shim, $(du -h "$NM/@vscode/ripgrep-linux-loong64/bin/rg" | cut -f1))"
fi
prune_pkg @vscode/ripgrep-linux-x64 "ripgrep shim is loong64"

echo "== node-pty"
# The @lydell loong64 prebuild links against GLIBC_2.42, which is newer than
# Deepin 25 (2.38) and many other loong64 distributions ship, so it fails to
# load there. shims/node-pty-linux-loong64/pty.node is compiled natively on a
# glibc-2.38 loong64 host and only needs 2.36; use it in preference to the npm
# prebuild. Fall back to the npm package when the shim is unavailable.
PTY_PRE="$NM/node-pty/prebuilds/linux-loong64/pty.node"
PTY_SHIM="$HERE/shims/node-pty-linux-loong64/pty.node"
mkdir -p "$NM/node-pty/prebuilds/linux-loong64"
if [ -f "$PTY_SHIM" ]; then
  if ! cmp -s "$PTY_SHIM" "$PTY_PRE"; then
    cp "$PTY_SHIM" "$PTY_PRE"
    echo "  + prebuilds/linux-loong64/pty.node (native shim, glibc 2.36)"
  else
    echo "  = prebuilds/linux-loong64/pty.node (native shim already in place)"
  fi
  chmod 0755 "$PTY_PRE"
elif [ -f "$PTY_PRE" ]; then
  echo "  = prebuilds/linux-loong64/pty.node already present"
else
  pty_tmp=$(mktemp -d)
  fetch_pkg @lydell/node-pty-linux-loong64 1.2.0-beta.15 "$pty_tmp/pkg"
  cp "$pty_tmp/pkg/prebuilds/linux-loong64/pty.node" "$PTY_PRE"
  chmod 0755 "$PTY_PRE"
  rm -rf "$pty_tmp"
  echo "  + prebuilds/linux-loong64/pty.node (npm prebuild)"
fi
for other in "$NM"/node-pty/prebuilds/*; do
  [ -d "$other" ] || continue
  case "${other##*/}" in
    linux-loong64) ;;
    *)
      mkdir -p "$PRUNE/node-pty-prebuilds"
      mv "$other" "$PRUNE/node-pty-prebuilds/${other##*/}"
      echo "  - prebuilds/${other##*/}"
      ;;
  esac
done

echo "== office engine"
# libreoffice-kit asks for the native LOK engine of the host platform first and
# falls back to the portable WASM engine when the native one is absent. No
# loong64 native engine is published, so the x64 one is both unusable and
# 244 MB of dead weight; the WASM engine replaces it.
if [ -d "$NM/@deepseek-ai/libreoffice-kit-wasm" ]; then
  echo "  = @deepseek-ai/libreoffice-kit-wasm already present"
else
  fetch_pkg @deepseek-ai/libreoffice-kit-wasm 0.2.4 "$NM/@deepseek-ai/libreoffice-kit-wasm"
  echo "  + @deepseek-ai/libreoffice-kit-wasm ($(du -sh "$NM/@deepseek-ai/libreoffice-kit-wasm" | cut -f1))"
fi
prune_pkg @deepseek-ai/libreoffice-kit-linux-x64-glibc "no loong64 LOK engine; WASM engine used"

# libreoffice-kit also carries a frame-forwarding addon prebuilt for the
# desktop platforms only. There is no Linux build of it to keep, so the
# foreign prebuilds are dead weight.
for other in "$NM"/@deepseek-ai/libreoffice-kit/frame-forwarding/prebuilds/*; do
  [ -d "$other" ] || continue
  mkdir -p "$PRUNE/libreoffice-frame-forwarding"
  mv "$other" "$PRUNE/libreoffice-frame-forwarding/${other##*/}"
  echo "  - frame-forwarding/prebuilds/${other##*/}"
done

echo "== speech"
# sherpa-onnx publishes no loong64 native package. The JS shell resolves the
# addon by directory name, so a locally built sherpa-onnx-linux-loong64 with
# the loong64 onnxruntime bundled is all it needs. Building it requires a
# loongarch64 sysroot; without one the x64 package is simply set aside.
SPEECH_PKG="$NM/sherpa-onnx-linux-loong64"
if [ -f "$SPEECH_PKG/sherpa-onnx.node" ] && [ -f "$SPEECH_PKG/package.json" ]; then
  echo "  = sherpa-onnx-linux-loong64 already present"
elif [ -n "${LOONGARCH_SYSROOT:-}" ]; then
  "$HERE/scripts/build-sherpa-onnx-loong64.sh" "$CACHE/sherpa-onnx-linux-loong64"
  rm -rf "$SPEECH_PKG"
  mkdir -p "$(dirname "$SPEECH_PKG")"
  cp -r "$CACHE/sherpa-onnx-linux-loong64" "$SPEECH_PKG"
  echo "  + sherpa-onnx-linux-loong64 ($(du -sh "$SPEECH_PKG" | cut -f1))"
else
  echo "  ! no LOONGARCH_SYSROOT; speech stays unavailable"
fi
prune_pkg sherpa-onnx-linux-x64 "replaced by loong64 native package"

echo "== libstdc++"
# The cross toolchain (GCC 16) and the Loongnix platform packages are built
# against a newer libstdc++ than most loong64 desktops ship: sharp and the
# sherpa addon need CXXABI_1.3.15 while Deepin 25 only has 1.3.14. Carry the
# toolchain's library inside the bundle; the Go host prepends runtime/lib to
# LD_LIBRARY_PATH before starting Node, so every addon inherits it. A system
# library without these symbols is left untouched on other architectures.
LIBDIR="$RUNTIME/lib"
STDCPP_DST="$LIBDIR/libstdc++.so.6"
if [ -f "$STDCPP_DST" ]; then
  echo "  = libstdc++.so.6 already present"
elif [ -n "${LOONGARCH_SYSROOT:-}" ] && [ -f "$LOONGARCH_SYSROOT/usr/lib/libstdc++.so.6" ]; then
  mkdir -p "$LIBDIR"
  cp "$LOONGARCH_SYSROOT/usr/lib/libstdc++.so.6" "$STDCPP_DST"
  echo "  + libstdc++.so.6 ($(du -h "$STDCPP_DST" | cut -f1), from sysroot)"
else
  echo "  ! no libstdc++ source; newer native addons may fail to load" >&2
fi

echo "== check"
# A plain file instead of a process substitution: the sandbox here has no
# /dev/fd, and the list is short enough to land in /tmp.
nodelist=$(mktemp)
find "$NM" -name '*.node' > "$nodelist"
fail=0
while IFS= read -r nodepath; do
  arch=$(file -b "$nodepath" | cut -d, -f2)
  case "$arch" in
    *x86-64*|*ARM*|*80386*)
      echo "  x64 leftover: ${nodepath#"$NM"/} ($arch)"
      fail=1
      ;;
  esac
done < "$nodelist"
rm -f "$nodelist"
if [ "$fail" -ne 0 ]; then
  echo "some .node files still target another architecture" >&2
  exit 1
fi
echo "  every .node file is loong64 (or carries no machine code)"

echo "== runtime size: $(du -sh "$RUNTIME" | cut -f1)"
