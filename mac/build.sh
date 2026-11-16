#!/bin/bash
# 构建 BestInput.app（不依赖 Xcode 工程文件，直接 swiftc 出 bundle）
set -euo pipefail
cd "$(dirname "$0")"

APP="build/BestInput.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BREW=$(brew --prefix 2>/dev/null || echo /opt/homebrew)
# 自己编的 librime（带 octagram 语法模型插件），系统 brew 那份没有
RIMELIB="$PWD/vendor"

# librime 的 ObjC++ 桥接：切分/N-best/用户词典都在引擎里，这里只是转发
clang++ -std=c++17 -O2 -fobjc-arc -c Sources/RimeBridge.mm -o build/RimeBridge.o \
  -I"$BREW/include" -I Sources

swiftc -O -module-name BestInput \
  -target arm64-apple-macosx14.0 \
  -import-objc-header Sources/BestInput-Bridging-Header.h \
  -framework Cocoa -framework InputMethodKit \
  Sources/*.swift build/RimeBridge.o \
  "$RIMELIB/librime.dylib" -lc++ \
  -Xlinker -rpath -Xlinker "$RIMELIB" \
  -Xlinker -rpath -Xlinker "$BREW/lib" \
  -o "$APP/Contents/MacOS/BestInput"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/BestInput.icns "$APP/Contents/Resources/BestInput.icns"
cp Resources/InputMethodIcon.tiff "$APP/Contents/Resources/InputMethodIcon.tiff"
cp Resources/MenuBarIcon.tiff "$APP/Contents/Resources/MenuBarIcon.tiff"
if [ -f Resources/lexicon.bin ]; then
  cp Resources/lexicon.bin "$APP/Contents/Resources/lexicon.bin"
else
  echo "警告：缺 Resources/lexicon.bin，先跑 python3 tools/build_lexicon.py"
fi
# 输入法要注册全局 Mach 服务名（IMK 的连接名），新版 macOS 要求显式声明
codesign --force --deep --sign - --entitlements Resources/BestInput.entitlements "$APP" >/dev/null 2>&1 || \
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "built: $APP"
