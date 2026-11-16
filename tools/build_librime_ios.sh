#!/bin/bash
# 为 iOS 交叉编译 librime（含 lua / octagram 插件），与 mac 端同一引擎。
# 产物：build/librime-ios/librime.a（静态库）+ 头文件。
# 依赖全部静态编进包：leveldb / marisa / opencc / yaml-cpp（lua 随 librime-lua）。
# Boost 用 brew 的头文件（header-only 部分，平台无关）。
#
# 运行：./tools/build_librime_ios.sh   （日志：tools/librime-ios-build.log）
# 长任务：克隆 + 五个依赖 + 主库，全程几十分钟；失败会停在出错步骤，日志看尾部。
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT="$PWD/build/librime-ios"
LOG="$PWD/tools/librime-ios-build.log"
mkdir -p "$ROOT"
rm -f "$LOG"
exec > >(tee -a "$LOG") 2>&1

IOS_FLAGS=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF)
BOOST_INC="$(brew --prefix)/include"

clone() { # url dir —— GitHub 对 HTTP2 偶发 framing 错误，固定 HTTP/1.1 + 三次重试
  if [ -d "$2/.git" ]; then return 0; fi
  local n=1
  until git -c http.version=HTTP/1.1 clone --depth 1 "$1" "$2"; do
    n=$((n + 1))
    if [ "$n" -gt 3 ]; then echo "clone 失败三次: $1"; exit 1; fi
    echo "clone 重试 #$n: $1"; sleep 8
  done
}

echo "== 1/6 依赖源码 =="
clone https://github.com/google/leveldb.git        "$ROOT/leveldb"
clone https://github.com/rime/marisa               "$ROOT/marisa"      # rime 维护的分叉，带 cmake
clone https://github.com/BYVoid/OpenCC.git         "$ROOT/opencc"
clone https://github.com/yaml-cpp/yaml-cpp.git     "$ROOT/yaml-cpp"
clone https://github.com/rime/librime.git          "$ROOT/librime"
clone https://github.com/rime/librime-lua.git      "$ROOT/librime-lua"
clone https://github.com/rime/librime-octagram.git "$ROOT/librime-octagram"
clone https://github.com/rime/librime-emoji.git    "$ROOT/librime-emoji" || true

echo "== 2/6 leveldb =="
cmake -S "$ROOT/leveldb" -B "$ROOT/build-leveldb" "${IOS_FLAGS[@]}" -DLEVELDB_BUILD_TESTS=OFF -DLEVELDB_BUILD_BENCHMARKS=OFF
cmake --build "$ROOT/build-leveldb" -j

echo "== 3/6 marisa =="
cmake -S "$ROOT/marisa" -B "$ROOT/build-marisa" "${IOS_FLAGS[@]}"
cmake --build "$ROOT/build-marisa" -j

echo "== 4/6 yaml-cpp =="
cmake -S "$ROOT/yaml-cpp" -B "$ROOT/build-yaml-cpp" "${IOS_FLAGS[@]}" -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF
cmake --build "$ROOT/build-yaml-cpp" -j

echo "== 5/6 opencc =="
cmake -S "$ROOT/opencc" -B "$ROOT/build-opencc" "${IOS_FLAGS[@]}" -DBUILD_SHARED_LIBS=OFF -DENABLE_BENCHMARK=OFF
cmake --build "$ROOT/build-opencc" -j

echo "== 6/6 librime + 插件 =="
# 插件源码放进 librime/plugins/，librime 会一并编译（sample 插件的惯例）
mkdir -p "$ROOT/librime/plugins"
for p in librime-lua librime-octagram librime-emoji; do
  rm -rf "$ROOT/librime/plugins/$p"
  cp -R "$ROOT/$p" "$ROOT/librime/plugins/$p"
done

LUA_INC="$ROOT/librime-lua/deps/lua-5.4.6/src"   # librime-lua 自带 lua 源码
cmake -S "$ROOT/librime" -B "$ROOT/build-librime" "${IOS_FLAGS[@]}" \
  -DBUILD_TESTING=OFF -DENABLE_LOGGING=OFF \
  -DBoost_INCLUDE_DIR="$BOOST_INC" \
  -DLevelDB_ROOT="$ROOT/build-leveldb" -Dleveldb_DIR="$ROOT/build-leveldb" \
  -Dmarisa_DIR="$ROOT/build-marisa" \
  -Dyaml-cpp_DIR="$ROOT/build-yaml-cpp" \
  -DOpenCC_ROOT="$ROOT/build-opencc" \
  -DRIME_PLUGINS="$ROOT/librime/plugins"
cmake --build "$ROOT/build-librime" -j

echo "== 完成 =="
find "$ROOT/build-librime" -name "*.a" | head -5
