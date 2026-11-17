#!/bin/bash
# 构建 BestInput.app（不依赖 Xcode 工程文件，直接 swiftc 出 bundle）
set -euo pipefail
cd "$(dirname "$0")"

APP="build/BestInput.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

BREW=$(brew --prefix 2>/dev/null || echo /opt/homebrew)
# 自己编的 librime（带 octagram 语法模型插件），系统 brew 那份没有
RIMELIB="$PWD/vendor"
TARGET="arm64-apple-macosx14.0"

# librime 的 ObjC++ 桥接：切分/N-best/用户词典都在引擎里，这里只是转发
# -target 与 swiftc 对齐，否则每次构建都有一条「object file 更新」的链接警告
clang++ -std=c++17 -O2 -fobjc-arc -target "$TARGET" -c Sources/RimeBridge.mm -o build/RimeBridge.o \
  -I"$BREW/include" -I Sources

swiftc -O -module-name BestInput \
  -target "$TARGET" \
  -import-objc-header Sources/BestInput-Bridging-Header.h \
  -framework Cocoa -framework InputMethodKit -framework WebKit \
  Sources/*.swift Sources/Material/*.swift build/RimeBridge.o \
  "$RIMELIB/librime.dylib" -lc++ \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -Xlinker -rpath -Xlinker "$BREW/lib" \
  -o "$APP/Contents/MacOS/BestInput"

# librime 进包：装到 ~/Library/Input Methods 之后不再依赖源码目录。
# 此前 rpath 指向 vendor/ 的绝对路径，项目目录一改名/移动，输入法就起不来。
cp -L "$RIMELIB/librime.1.dylib" "$APP/Contents/Frameworks/librime.1.dylib"
# 兜底：install_name 若不是 @rpath 形式，改写并在主二进制里对齐
LIB_ID=$(otool -D "$RIMELIB/librime.1.dylib" | sed -n 2p)
if [ -n "$LIB_ID" ] && [ "$LIB_ID" != "@rpath/librime.1.dylib" ]; then
  install_name_tool -id "@rpath/librime.1.dylib" "$APP/Contents/Frameworks/librime.1.dylib"
  install_name_tool -change "$LIB_ID" "@rpath/librime.1.dylib" "$APP/Contents/MacOS/BestInput"
fi

# 设置页的 Web 资源：官方 @material/web 组件 bundle + 布局/逻辑。
# 由 fang-material-style 的 tools/build-web-bundle.mjs 生成，构建前必须已存在。
WEB_SRC="$HOME/Projects/fang-material-style/dist"
if [ -f "$WEB_SRC/fang-m3.js" ]; then
  mkdir -p "$APP/Contents/Resources/web"
  cp "$WEB_SRC/fang-m3.js" "$WEB_SRC/app.js" "$WEB_SRC/m3.css" "$APP/Contents/Resources/web/"
  cp "$WEB_SRC/index.html" "$APP/Contents/Resources/web/"
else
  echo "警告：找不到 $WEB_SRC/fang-m3.js，设置页会打不开。" >&2
  echo "      先在 fang-material-style 里跑：node tools/build-web-bundle.mjs" >&2
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/BestInput.icns "$APP/Contents/Resources/BestInput.icns"
cp Resources/InputMethodIcon.tiff "$APP/Contents/Resources/InputMethodIcon.tiff"
cp Resources/MenuBarIcon.tiff "$APP/Contents/Resources/MenuBarIcon.tiff"
# 输入法要注册全局 Mach 服务名（IMK 的连接名），新版 macOS 要求显式声明
codesign --force --deep --sign - --entitlements Resources/BestInput.entitlements "$APP" >/dev/null 2>&1 || \
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "built: $APP"
