#!/bin/bash
# 用与 iOS 库同一份 librime 源码编译 mac 端 rime_deployer（宿主工具）。
# 用途：编译设备词表数据——prism 格式与 iOS librime 严格一致
# （brew 的 1.17 deployer 产出 4.0，post-1.17 的 iOS 库要 5.0，曾因此全灭）。
# 运行：./tools/build_librime_host.sh   （产物 build/librime-ios/host/bin/rime_deployer）
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT="$PWD/build/librime-ios"
SRC="$ROOT/librime"
OUT="$ROOT/host"
mkdir -p "$OUT"

BREW_PREFIX=$(brew --prefix)
CMAKE_PREFIX_PATHS="$BREW_PREFIX/opt/leveldb;$BREW_PREFIX/opt/yaml-cpp;$BREW_PREFIX/opt/opencc"

# 插件源码同步到 librime/plugins/（与 iOS 脚本同一布局；lua 源码在插件的
# thirdparty/ 分支里，同步后 CMake 的 lua.h 检查才会通过）
mkdir -p "$SRC/plugins"
for p in librime-lua librime-octagram; do
  rm -rf "$SRC/plugins/$p"
  cp -R "$ROOT/$p" "$SRC/plugins/$p"
done

cmake -S "$SRC" -B "$OUT/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DBUILD_TEST=OFF -DENABLE_LOGGING=OFF \
  -DCMAKE_PREFIX_PATH="$CMAKE_PREFIX_PATHS" \
  -DBoost_INCLUDE_DIR="$BREW_PREFIX/include" \
  -DRIME_PLUGINS="$SRC/plugins/librime-lua;$SRC/plugins/librime-octagram"
cmake --build "$OUT/build" --target rime_deployer rime_dict_manager -j 4

mkdir -p "$OUT/bin"
cp "$OUT/build/bin/"* "$OUT/bin/" 2>/dev/null || find "$OUT/build" -name "rime_deployer" -exec cp {} "$OUT/bin/" \;
ls -la "$OUT/bin/"
echo "host rime_deployer 就绪：$OUT/bin/rime_deployer"
