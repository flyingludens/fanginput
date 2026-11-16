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

clone() { # url dir —— github.com 的 archive 跳转会间歇 404/超时，直连 codeload 稳定
  if [ -d "$2" ] && [ -n "$(ls -A "$2" 2>/dev/null)" ]; then return 0; fi
  local base="${1#https://github.com/}"
  base="https://codeload.github.com/$base/tar.gz"
  local n=1 ok=0
  while [ "$n" -le 6 ] && [ "$ok" -eq 0 ]; do
    for ref in HEAD master main develop; do
      if curl -fsSL --max-time 180 -o /tmp/_rime_dep.tgz "$base/$ref" 2>/dev/null; then
        ok=1; break
      fi
    done
    if [ "$ok" -eq 0 ]; then
      n=$((n + 1))
      echo "下载重试 #$n: $1"; sleep 8
    fi
  done
  if [ "$ok" -eq 0 ]; then echo "下载失败: $1"; return 1; fi
  rm -rf "$2"
  mkdir -p "$2"
  tar xzf /tmp/_rime_dep.tgz -C "$2" --strip-components=1
  rm -f /tmp/_rime_dep.tgz
}

echo "== 1/6 依赖源码 =="
clone https://github.com/google/leveldb.git        "$ROOT/leveldb"
clone https://github.com/s-yata/marisa-trie.git    "$ROOT/marisa"      # marisa 上游（自带 CMake）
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
# 插件源码放进 librime/plugins/，经 RIME_PLUGINS 传给 CMake
mkdir -p "$ROOT/librime/plugins"
for p in librime-lua librime-octagram librime-emoji; do
  rm -rf "$ROOT/librime/plugins/$p"
  cp -R "$ROOT/$p" "$ROOT/librime/plugins/$p"
done

cmake -S "$ROOT/librime" -B "$ROOT/build-librime" "${IOS_FLAGS[@]}" \
  -DBUILD_TESTING=OFF -DENABLE_LOGGING=OFF \
  -DBoost_INCLUDE_DIR="$BOOST_INC" \
  -DLevelDB_ROOT="$ROOT/build-leveldb" -Dleveldb_DIR="$ROOT/build-leveldb" \
  -Dmarisa_DIR="$ROOT/build-marisa" \
  -Dyaml-cpp_DIR="$ROOT/build-yaml-cpp" \
  -DOpenCC_ROOT="$ROOT/build-opencc" \
  -DRIME_PLUGINS="$ROOT/librime/plugins/librime-lua;$ROOT/librime/plugins/librime-octagram;$ROOT/librime/plugins/librime-emoji"
cmake --build "$ROOT/build-librime" -j

echo "== 完成 =="
find "$ROOT/build-librime" -name "*.a" | head -5
