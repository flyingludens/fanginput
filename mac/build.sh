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
# 样式库产物目录（单一真源）：Web 运行时/样式 + 生成 Swift 都在这里。
FANG_DIST="${FANG_DIST:-$HOME/Projects/fang-material-style/dist}"

# librime 的 ObjC++ 桥接：切分/N-best/用户词典都在引擎里，这里只是转发
# -target 与 swiftc 对齐，否则每次构建都有一条「object file 更新」的链接警告
clang++ -std=c++17 -O2 -fobjc-arc -target "$TARGET" -c Sources/RimeBridge.mm -o build/RimeBridge.o \
  -I"$BREW/include" -I Sources

# 生成物（MdTokens/FangLayout/SwiftUIThemeFonts）单一真源在样式库 dist/swift，构建时拉取，本仓不手维护。
if [ -d "$FANG_DIST/swift" ]; then
  for g in MdTokens.swift FangLayout.swift SwiftUIThemeFonts.swift; do cp "$FANG_DIST/swift/$g" Sources/Material/; done
else
  echo "错误：缺少 $FANG_DIST/swift（先 node tools/build-web-bundle.mjs 或 node tools/gen:tokens）" >&2; exit 1
fi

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

# Web 资源：单一真源在样式库 dist——
#  · 库产物(md-runtime/fang-runtime/两个 CSS/两个 styles) 从 $FANG_DIST 拉取；
#  · app 自有(fang-app.js/fang-icon.png/index.html) 取自本仓 mac/web。
# 因此本仓不再存样式/运行时副本，避免“两份逐字节一致”的漂移。
WEB_SRC="$PWD/web"
LIB_WEB="md-runtime.js fang-runtime.js fang-theme.css fang-layout.css md-styles.css fang-styles.css"
APP_WEB="fang-app.js fang-icon.png index.html"
if [ -d "$FANG_DIST" ]; then
  mkdir -p "$APP/Contents/Resources/web"
  for f in $LIB_WEB; do cp "$FANG_DIST/$f" "$APP/Contents/Resources/web/"; done
  for f in $APP_WEB; do cp "$WEB_SRC/$f" "$APP/Contents/Resources/web/"; done
else
  echo "错误：找不到样式库产物 $FANG_DIST" >&2
  echo "      先 (cd fang-material-style && node tools/build-web-bundle.mjs)，或用 FANG_DIST 指定。" >&2
  exit 1
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/BestInput.icns "$APP/Contents/Resources/BestInput.icns"
cp Resources/InputMethodIcon.tiff "$APP/Contents/Resources/InputMethodIcon.tiff"
cp Resources/MenuBarIcon.tiff "$APP/Contents/Resources/MenuBarIcon.tiff"
# 输入法要注册全局 Mach 服务名（IMK 的连接名），新版 macOS 要求显式声明
codesign --force --deep --sign - --entitlements Resources/BestInput.entitlements "$APP" >/dev/null 2>&1 || \
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "built: $APP"
