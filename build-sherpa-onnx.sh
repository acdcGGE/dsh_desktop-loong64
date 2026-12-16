#!/bin/bash
# 从源码构建 sherpa-onnx 原生包(loong64)，供 sherpa-onnx-node 使用
# 依赖: gcc/g++ cmake ninja libonnxruntime-dev libeigen3-dev
# 产物: artifacts/sherpa-onnx-linux-loong64/{sherpa-onnx.node,libsherpa-onnx-c-api.so,libonnxruntime.so.*}
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VER="${SHERPA_VERSION:-1.13.8}"
SRC="${SHERPA_SRC:-/tmp/sherpa-onnx-src}"
DST="${DSH_LOONG64_SHERPA_DIR:-$HERE/artifacts/sherpa-onnx-linux-loong64}"
NODE_BIN="${DSH_NODE_BIN:-$HERE/../toolchain/node/bin}"
NODE="$NODE_BIN/node"
NODE_HOME="$(cd "$NODE_BIN/.." && pwd)"

# 幂等: 产物已齐全则跳过整个编译 (重跑 build.sh 时不重复耗时编译)
if [[ -f "$DST/sherpa-onnx.node" && -f "$DST/libsherpa-onnx-c-api.so" && -f "$DST/libonnxruntime.so.1.21" ]]; then
  echo "==> 已存在 sherpa-onnx 产物: $DST (跳过编译)"
  exit 0
fi

echo "==> 检查依赖"
for c in cmake make g++ curl; do command -v "$c" >/dev/null || { echo "缺少 $c" >&2; exit 1; }; done
dpkg -s libonnxruntime-dev >/dev/null 2>&1 || { echo "缺少 libonnxruntime-dev: apt install libonnxruntime-dev" >&2; exit 1; }
dpkg -s libeigen3-dev >/dev/null 2>&1 || { echo "缺少 libeigen3-dev: apt install libeigen3-dev" >&2; exit 1; }

if [ ! -d "$SRC/sherpa-onnx" ]; then
  echo "==> 下载 sherpa-onnx v$VER"
  mkdir -p "$SRC"
  curl -fsSL --retry 3 --max-time 900 -o /tmp/sherpa-src.tgz \
    "https://codeload.github.com/k2-fsa/sherpa-onnx/tar.gz/refs/tags/v$VER"
  tar -xzf /tmp/sherpa-src.tgz -C "$SRC" --strip-components=1
fi

ORT_VER="$(apt-cache policy libonnxruntime-dev | awk '/候选|Candidate/{if(!p){print $2; p=1}}')"
ORT_LIBDIR="$(dirname "$(dpkg -L libonnxruntime-dev | awk '/libonnxruntime\.so$/{if(!p){print; p=1}}')")"
EXPECT="${ORT_VER%%+*}"   # 1.21.0+dfsg-3deepin3 -> 1.21.0
echo "==> onnxruntime $ORT_VER  lib=$ORT_LIBDIR"

# loong64 适配: eigen 用系统头文件(上游会去 gitlab 拉，国内常不可达)
for f in "$SRC/cmake/eigen.cmake"; do
  [[ -f "$f" ]] || continue
  cat > "$f" <<'EIGEN'
function(download_eigen)
  # loong64: 使用发行版 eigen3 头文件，不联网下载
  if(NOT TARGET Eigen3::Eigen)
    add_library(eigen_system INTERFACE)
    target_include_directories(eigen_system INTERFACE /usr/include/eigen3)
    add_library(Eigen3::Eigen ALIAS eigen_system)
  endif()
endfunction()

download_eigen()
EIGEN
done

export SHERPA_ONNXRUNTIME_INCLUDE_DIR=/usr/include/onnxruntime
export SHERPA_ONNXRUNTIME_LIB_DIR="$ORT_LIBDIR"

cd "$SRC"
rm -rf build && mkdir build && cd build
cmake -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_INSTALL_PREFIX="$SRC/install" \
  -DSHERPA_ONNX_ENABLE_PYTHON=OFF -DSHERPA_ONNX_ENABLE_BINARY=OFF \
  -DSHERPA_ONNX_ENABLE_PORTAUDIO=OFF -DSHERPA_ONNX_ENABLE_TESTS=OFF \
  -DSHERPA_ONNX_ENABLE_C_API=ON ..
make -j"$(nproc)" && make install

echo "==> 构建 Node 插件"
ADDON="$SRC/scripts/node-addon-api"
( cd "$ADDON" && npm install --no-audit --no-fund node-addon-api >/dev/null 2>&1 )
ADB="$SRC/build-addon"; rm -rf "$ADB"; mkdir -p "$ADB"
cat > "$ADB/CMakeLists.txt" <<CMAKE
cmake_minimum_required(VERSION 3.15)
project(sherpa-onnx-node CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
include_directories(
  $ADDON/node_modules/node-addon-api
  $ADDON/node_modules/node-addon-api/include
  $NODE_HOME/include/node
  $SRC/install/include)
file(GLOB SRCS $ADDON/src/*.cc)
add_library(sherpa-onnx SHARED \${SRCS})
set_target_properties(sherpa-onnx PROPERTIES PREFIX "" SUFFIX ".node" OUTPUT_NAME "sherpa-onnx")
target_link_libraries(sherpa-onnx
  $SRC/install/lib/libsherpa-onnx-c-api.so
  $SRC/install/lib/libonnxruntime.so)
set_target_properties(sherpa-onnx PROPERTIES
  INSTALL_RPATH "\$ORIGIN" BUILD_RPATH "\$ORIGIN" BUILD_WITH_INSTALL_RPATH TRUE)
CMAKE
cd "$ADB" && mkdir -p build && cd build
cmake -DCMAKE_BUILD_TYPE=Release .. && make -j"$(nproc)"

echo "==> 组装产物"
rm -rf "$DST"; mkdir -p "$DST"
cp -f "$ADB/build/sherpa-onnx.node" "$DST/"
cp -f "$SRC/install/lib/libsherpa-onnx-c-api.so" "$DST/"
cp -f "$SRC/install/lib/libonnxruntime.so.$EXPECT" "$DST/"
cp -f "$SRC/install/lib/libonnxruntime_providers_shared.so" "$DST/" 2>/dev/null || true
# 打包校验不接受符号链接: 只保留一个真实文件, 文件名直接用 ELF 里 NEEDED 的 soname
# (libonnxruntime.so.1.21), 不再额外复制一份 16MB 的同内容文件
BASE="${EXPECT%.*}"
if [[ "$BASE" != "$EXPECT" ]]; then
  mv -f "$DST/libonnxruntime.so.$EXPECT" "$DST/libonnxruntime.so.$BASE"
fi
echo "==> 完成: $DST ($(du -sh "$DST" | cut -f1))"
ls -l "$DST"
