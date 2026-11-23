#!/usr/bin/env bash
# 在 macOS 上用 mingw-w64 交叉构建 Windows 产物：
#   core_tests.exe（核心单测）、fang-input.dll（TSF 输入法，静态链 librime 引擎）、setup.exe（NSIS）
set -euo pipefail
cd "$(dirname "$0")/.."          # windows/
export PATH=/opt/homebrew/bin:$PATH
CXX="${CXX:-x86_64-w64-mingw32-g++}"
ROOT=$(cd .. && pwd)
BOOST=$(brew --prefix boost)
RP=$ROOT/build/librime-win/prefix; RL=$ROOT/build/librime-win/build-librime/lib
mkdir -p build

# 1) 核心单测（Windows PE，可在 Windows 运行）
"$CXX" -std=c++20 -O2 -I src src/core/Keysym.cpp src/core/TextUtil.cpp tests/core_tests.cpp -o build/core_tests.exe

# 2) TSF 输入法 DLL（静态链 librime + 依赖）
"$CXX" -shared -std=c++20 -O2 -D_WIN32_WINNT=0x0A00 -DUNICODE -D_UNICODE \
  -DYAML_CPP_STATIC_DEFINE -DOpencc_BUILT_AS_STATIC \
  -I src -I "$ROOT/build/librime-ios/librime/src" -I compat -I "$RP/include" -I "$BOOST/include" \
  src/tsf/TextService.cpp src/tsf/Guids.cpp src/tsf/Register.cpp \
  src/engine/RimeEngine.cpp src/core/Keysym.cpp src/core/TextUtil.cpp src/ui/CandidateWindow.cpp \
  src/tsf/fang-input.def \
  "$RL/librime.a" "$RP/lib/libopencc.a" "$RP/lib/libmarisa.a" "$RP/lib/libleveldb.a" "$RP/lib/libyaml-cpp.a" \
  -static -static-libgcc -static-libstdc++ \
  -lole32 -loleaut32 -luuid -lshlwapi -lws2_32 -lgdi32 -luser32 -ladvapi32 -lbcrypt -ldbghelp \
  -o build/fang-input.dll

# 3) 安装包
if command -v makensis >/dev/null 2>&1; then makensis installer.nsi >/dev/null && echo "built: build/fang-input-setup.exe"; fi
echo "built: build/fang-input.dll"
