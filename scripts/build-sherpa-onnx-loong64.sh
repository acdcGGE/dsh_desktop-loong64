#!/usr/bin/env bash
# Build a sherpa-onnx native platform package for loong64.
#
#   scripts/build-sherpa-onnx-loong64.sh [output-dir]
#
# sherpa-onnx publishes node bindings for x64/arm64 only, and its build system
# has no loongarch64 branch. This script supplies an onnxruntime from the
# LoongArch Arch repository, cross-compiles the C/C++ API and the N-API addon,
# and assembles the npm platform package that addon.js resolves by directory
# name: node_modules/sherpa-onnx-linux-loong64.
#
# Requires a loongarch64 cross toolchain and sysroot:
#   LOONGARCH_SYSROOT=/path/to/sysroot  (required)
#   CROSS_CC / CROSS_CXX               (default: loongarch64-linux-gnu-gcc/g++)
#   MIRROR                             (default: NJU LoongArch Arch mirror)
set -euo pipefail

HERE=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$HERE/build/sherpa-loong64-pkg}
WORK=${DSH_SHERPA_WORK:-$HERE/build/sherpa-loong64-work}
SHERPA_VERSION=1.13.8
ORT_VERSION=1.29.0-4
PROTOBUF_VERSION=36.2-1
ABSEIL_VERSION=${ABSEIL_VERSION:-20260817.0-2}
MIRROR=${MIRROR:-https://mirrors.nju.edu.cn/loongarch/archlinux/extra/os/loong64}
SYSROOT=${LOONGARCH_SYSROOT:-}
: "${SYSROOT:?set LOONGARCH_SYSROOT to a loongarch64 sysroot}"
CROSS_CC=${CROSS_CC:-loongarch64-linux-gnu-gcc}
CROSS_CXX=${CROSS_CXX:-loongarch64-linux-gnu-g++}

mkdir -p "$WORK" "$OUT"
cd "$WORK"

# Arch loong64 ships the pieces that have no upstream loongarch64 build. Its
# onnxruntime links protobuf-lite dynamically, which in turn pulls in
# utf8_validity and a long chain of Abseil shared libraries. All of them have
# to travel with the addon, so keep the extracted packages around and collect
# the exact dependency closure when assembling the platform package.
if [ ! -f ort/lib/libonnxruntime.so ]; then
  mkdir -p ort/lib ort/include
  curl -fL --retry 3 --max-time 600 -o ort-ort.pkg.tar.zst \
    "$MIRROR/onnxruntime-cpu-$ORT_VERSION-loong64.pkg.tar.zst"
  rm -rf ort-extract && mkdir ort-extract
  bsdtar -xf ort-ort.pkg.tar.zst -C ort-extract --no-same-owner 2>/dev/null || \
    tar -xf ort-ort.pkg.tar.zst -C ort-extract --touch --no-same-owner
  cp -r ort-extract/usr/include/onnxruntime ort/include/
  cp ort-extract/usr/lib/libonnxruntime.so.1.* ort/lib/libonnxruntime.so
fi
if [ ! -d pb-extract/usr/lib ]; then
  curl -fL --retry 3 --max-time 600 -o ort-protobuf.pkg.tar.zst \
    "$MIRROR/protobuf-$PROTOBUF_VERSION-loong64.pkg.tar.zst"
  rm -rf pb-extract && mkdir pb-extract
  bsdtar -xf ort-protobuf.pkg.tar.zst -C pb-extract --no-same-owner 2>/dev/null || \
    tar -xf ort-protobuf.pkg.tar.zst -C pb-extract --touch --no-same-owner
fi
if [ ! -d absl-extract/usr/lib ]; then
  curl -fL --retry 3 --max-time 600 -o ort-abseil.pkg.tar.zst \
    "$MIRROR/abseil-cpp-$ABSEIL_VERSION-loong64.pkg.tar.zst"
  rm -rf absl-extract && mkdir absl-extract
  bsdtar -xf ort-abseil.pkg.tar.zst -C absl-extract --no-same-owner 2>/dev/null || \
    tar -xf ort-abseil.pkg.tar.zst -C absl-extract --touch --no-same-owner
fi

# sherpa's CMake fetches 16 third-party source archives over HTTPS. CMake's
# built-in curl does not pick up this machine's CA bundle, so fetch them with
# curl (which does), verifying the SHA256 pinned in the cmake files.
if [ ! -f sherpa-onnx-$SHERPA_VERSION/CMakeLists.txt ]; then
  curl -fL --retry 3 --max-time 600 -o sherpa.tgz \
    "https://codeload.github.com/k2-fsa/sherpa-onnx/tar.gz/refs/tags/v$SHERPA_VERSION"
  tar xzf sherpa.tgz --touch --no-same-owner
fi
SRC="$WORK/sherpa-onnx-$SHERPA_VERSION"
mkdir -p dl
python3 - "$SRC" "$WORK/dl" <<'PY'
import hashlib, importlib.util, subprocess, sys
from pathlib import Path
src, out = Path(sys.argv[1]), Path(sys.argv[2])
spec = importlib.util.spec_from_file_location('dl', src / 'cmake/download-all-deps.py')
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
deps = m.get_hardcoded_deps() + m.discover_common_deps(m.get_cmake_dir())
for name, url, url2, sha in deps:
    dst = out / m.filename_from_url(url, name, m.get_cmake_dir())
    if dst.exists() and hashlib.sha256(dst.read_bytes()).hexdigest() == sha:
        continue
    for u in (url, url2):
        if not u:
            continue
        if subprocess.run(['curl', '-fL', '--retry', '2', '--max-time', '300',
                           '-o', str(dst), u], stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL).returncode == 0 and \
           hashlib.sha256(dst.read_bytes()).hexdigest() == sha:
            break
    else:
        raise SystemExit('cannot fetch ' + name)
# kissfft is fetched by kaldi-native-fbank, one level below the top-level list.
kiss = 'kissfft-febd4caeed32e33ad8b2e0bb5ea77542c40f18ec.zip'
khash = '497103e664168ebe39580b757adbe616f6cf85a16572af581ca7bc42d0ab13fd'
dst = out / kiss
if not dst.exists() or hashlib.sha256(dst.read_bytes()).hexdigest() != khash:
    subprocess.run(['curl', '-fL', '--retry', '2', '--max-time', '300',
                    '-o', str(dst),
                    'https://github.com/mborgerding/kissfft/archive/'
                    'febd4caeed32e33ad8b2e0bb5ea77542c40f18ec.zip'], check=True)
    assert hashlib.sha256(dst.read_bytes()).hexdigest() == khash
PY
mkdir -p build-core
cp -n dl/* build-core/ 2>/dev/null || true
# kissfft is looked up in /tmp by the nested FetchContent call.
cp -n dl/kissfft-*.zip /tmp/ 2>/dev/null || true

# The Arch loong64 libc.so linker script uses absolute /lib/... paths, which
# --sysroot alone does not rewrite; the wrappers add the matching -L/rpath-link.
cat > cc <<EOF
#!/bin/sh
exec $CROSS_CC --sysroot=$SYSROOT -L$SYSROOT/usr/lib -Wl,-rpath-link,$SYSROOT/usr/lib "\$@"
EOF
cat > cxx <<EOF
#!/bin/sh
exec $CROSS_CXX --sysroot=$SYSROOT -L$SYSROOT/usr/lib -Wl,-rpath-link,$SYSROOT/usr/lib "\$@"
EOF
chmod +x cc cxx
cat > toolchain.cmake <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR loongarch64)
set(CMAKE_C_COMPILER $WORK/cc)
set(CMAKE_CXX_COMPILER $WORK/cxx)
set(CMAKE_FIND_ROOT_PATH $SYSROOT)
set(CMAKE_C_FLAGS_INIT "-O2 -fPIC")
set(CMAKE_CXX_FLAGS_INIT "-O2 -fPIC")
# DT_RPATH, unlike RUNPATH, is inherited by transitive dependencies, so the
# bundled protobuf-lite is found from the platform package directory.
set(CMAKE_SHARED_LINKER_FLAGS_INIT "-Wl,--disable-new-dtags -Wl,-rpath,\$ORIGIN")
set(CMAKE_EXE_LINKER_FLAGS_INIT "-Wl,--disable-new-dtags -Wl,-rpath,\$ORIGIN")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF

echo "== building sherpa-onnx $SHERPA_VERSION C/C++ API"
SHERPA_ONNXRUNTIME_INCLUDE_DIR="$WORK/ort/include/onnxruntime" \
SHERPA_ONNXRUNTIME_LIB_DIR="$WORK/ort/lib" \
cmake -S "$SRC" -B build-core \
  -DCMAKE_TOOLCHAIN_FILE="$WORK/toolchain.cmake" \
  -DBUILD_SHARED_LIBS=ON -DCMAKE_INSTALL_PREFIX="$WORK/install" \
  -DSHERPA_ONNX_ENABLE_BINARY=OFF -DSHERPA_ONNX_ENABLE_PYTHON=OFF \
  -DSHERPA_ONNX_ENABLE_TESTS=OFF -DSHERPA_ONNX_ENABLE_CHECK=OFF \
  -DSHERPA_ONNX_ENABLE_WEBSOCKET=OFF -DSHERPA_ONNX_ENABLE_PORTAUDIO=OFF > configure.log 2>&1
cmake --build build-core -j"$(nproc)" > build.log 2>&1
cmake --install build-core > install.log 2>&1

echo "== building sherpa-onnx.node"
NODE_INC=${NODE_INC:-$(node -e "const p=require('path'),d=p.dirname(process.execPath);process.stdout.write(p.join(d,'..','include','node'))")}
NODE_MODULES=${NODE_MODULES:-$HERE/resources/linux-loong64/runtime/node_modules}
NODE_PATH="$NODE_MODULES" SHERPA_ONNX_INSTALL_DIR="$WORK/install" \
cmake -S "$SRC/scripts/node-addon-api" -B build-addon \
  -DCMAKE_TOOLCHAIN_FILE="$WORK/toolchain.cmake" -DCMAKE_JS_INC="$NODE_INC" \
  > addon-configure.log 2>&1
cmake --build build-addon -j"$(nproc)" > addon-build.log 2>&1

# Upstream forces CMAKE_INSTALL_RPATH_USE_LINK_PATH, which bakes the temporary
# build directory into the binaries. Blank those strings in place (same length,
# NUL padded) so the shipped .so/.node only carry $ORIGIN.
python3 - "$WORK" <<'PY'
import sys
from pathlib import Path
w = Path(sys.argv[1])
for p in list((w / 'install/lib').glob('libsherpa-onnx-*.so')) + [w / 'build-addon/sherpa-onnx.node']:
    d = p.read_bytes()
    for s in (str(w / 'ort/lib'), str(w / 'install/lib')):
        b = s.encode()
        while b in d:
            i = d.index(b)
            d = d[:i] + b'\0' * len(b) + d[i + len(b):]
    p.write_bytes(d)
PY

echo "== assembling package"
rm -rf "$OUT"
mkdir -p "$OUT"
cp "$WORK/install/lib/libsherpa-onnx-c-api.so" "$OUT/"
cp "$WORK/install/lib/libsherpa-onnx-cxx-api.so" "$OUT/"
cp "$WORK/install/lib/libonnxruntime.so" "$OUT/"
ln -s libonnxruntime.so "$OUT/libonnxruntime.so.1"
cp "$WORK/build-addon/sherpa-onnx.node" "$OUT/"

# Copy only the shared libraries actually reachable from libonnxruntime.so.
# All of them resolve through the addon's inherited DT_RPATH=$ORIGIN, so the
# platform package stays self-contained without touching the host system.
python3 - "$OUT" "$WORK/pb-extract/usr/lib" "$WORK/absl-extract/usr/lib" <<'PY'
import subprocess, shutil, sys
from pathlib import Path
out, *srcs = map(Path, sys.argv[1:])
libmap = {}
for d in [out] + list(srcs):
    if not d.is_dir():
        continue
    for p in d.glob('lib*.so*'):
        if p.is_symlink() or not p.is_file():
            continue
        info = subprocess.run(['readelf', '-d', str(p)], capture_output=True, text=True).stdout
        for line in info.splitlines():
            if 'SONAME' in line:
                libmap[line.split('[')[1].split(']')[0]] = p
                break

def needed(p):
    info = subprocess.run(['readelf', '-d', str(p)], capture_output=True, text=True).stdout
    return [l.split('[')[1].split(']')[0] for l in info.splitlines() if 'NEEDED' in l]

system = ('libstdc++', 'libm.', 'libgcc', 'libc.', 'ld-linux', 'libpthread', 'libdl')
todo, seen, missing = [out / 'libonnxruntime.so'], set(), []
while todo:
    for soname in needed(todo.pop()):
        if soname in seen:
            continue
        seen.add(soname)
        if soname in libmap:
            dst = out / soname
            if not dst.exists():
                shutil.copy2(libmap[soname], dst)
            todo.append(dst)
        elif not soname.startswith(system):
            missing.append(soname)
if missing:
    raise SystemExit('unresolved shared libraries: ' + ', '.join(missing))
print('  bundled shared libraries:', len([p for p in out.iterdir() if p.name.startswith('lib')]))
PY
printf "module.exports = require('./sherpa-onnx.node');\n" > "$OUT/index.js"
cat > "$OUT/package.json" <<EOF
{
  "name": "sherpa-onnx-linux-loong64",
  "version": "$SHERPA_VERSION",
  "description": "LoongArch64 native binding for sherpa-onnx-node",
  "license": "Apache-2.0",
  "main": "index.js",
  "os": ["linux"],
  "cpu": ["loong64"]
}
EOF
echo "  $OUT ($(du -sh "$OUT" | cut -f1))"
