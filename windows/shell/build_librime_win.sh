#!/usr/bin/env bash
# 在 macOS 上用 mingw-w64 交叉构建 Windows 版 librime 全套（leveldb/marisa/yaml-cpp/opencc/librime）。
# 结果：build/librime-win/prefix（头+静态库）、build/librime-win/build-librime/lib/librime.a、
#       rime_smoke.exe（引擎可链接性验证）。源码取自 build/librime-ios/（同源）。
set -euo pipefail
cd "$(dirname "$0")/../.."
export PATH=/opt/homebrew/bin:$PATH
SRC=build/librime-ios; OUT=build/librime-win; PREFIX=$OUT/prefix
TC=$PWD/windows/cmake/mingw-w64.cmake; BOOST=$(brew --prefix boost)
mkdir -p "$OUT" "$PREFIX"
COMMON=(-DCMAKE_TOOLCHAIN_FILE="$TC" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF)
b() { local n=$1 d=$2; shift 2; echo "== $n =="; cmake -S "$d" -B "$OUT/build-$n" "${COMMON[@]}" "$@"; cmake --build "$OUT/build-$n" -j "${JOBS:-4}"; cmake --install "$OUT/build-$n"; }

b leveldb  "$SRC/leveldb"  -DLEVELDB_BUILD_TESTS=OFF -DLEVELDB_BUILD_BENCHMARKS=OFF
b marisa   "$SRC/marisa"
b yaml-cpp "$SRC/yaml-cpp" -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF
b opencc   "$SRC/opencc"   -DBUILD_DOCUMENTATION=OFF -DBUILD_TESTING=OFF -DENABLE_GTEST=OFF -DOPENCC_BUILD_TOOLS=OFF

echo "== librime (core, no plugins, no logging, std::regex shim) =="
rm -rf "$OUT/build-librime"
cmake -S "$SRC/librime" -B "$OUT/build-librime" -DCMAKE_TOOLCHAIN_FILE="$TC" -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TEST=OFF -DENABLE_LOGGING=OFF -DBUILD_MERGED_PLUGINS=OFF -DBUILD_DATA=OFF -DBUILD_SAMPLE=OFF \
  -DBoost_INCLUDE_DIR="$BOOST/include" -DBoost_NO_SYSTEM_PATHS=ON \
  -DCMAKE_CXX_FLAGS="-I$PWD/windows/compat -I$BOOST/include -DYAML_CPP_STATIC_DEFINE -DOpencc_BUILT_AS_STATIC" \
  -DLevelDb_INCLUDE_PATH="$PREFIX/include" -DLevelDb_LIBRARY="$PREFIX/lib/libleveldb.a" \
  -DMarisa_INCLUDE_PATH="$PREFIX/include" -DMarisa_LIBRARY="$PREFIX/lib/libmarisa.a" \
  -DOpencc_INCLUDE_PATH="$PREFIX/include" -DOpencc_LIBRARY="$PREFIX/lib/libopencc.a" -DOpencc_DICT_DIR="$PREFIX/share/opencc" \
  -DYamlCpp_INCLUDE_PATH="$PREFIX/include" -DYamlCpp_NEW_API="$PREFIX/include" -DYamlCpp_LIBRARY="$PREFIX/lib/libyaml-cpp.a"
cmake --build "$OUT/build-librime" --target rime-static -j "${JOBS:-4}"
echo "librime.a -> $OUT/build-librime/lib/librime.a"
