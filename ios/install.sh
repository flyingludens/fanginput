#!/bin/bash
# 构建 + 安装 iOS 键盘到已配对的 iPhone。
# 前置：xcodegen（brew install xcodegen）、Xcode 已登录 Apple ID（免费团队即可）、
#       iPhone 开启开发者模式并与本机配对。
# 注意：免费团队签名 7 天过期，到期后重跑本脚本即可。
set -euo pipefail
cd "$(dirname "$0")"

# 设备词库没生成过就先组装：从 ~/Library/Rime 拷活配置 + 同源 deployer 预编译。
# 设备端不跑部署（那一步单进程要 +98MB，超键盘扩展内存上限会被系统杀掉），
# 所以 build/ 里的 prism/table 必须在这一步产好、随包发出去。
if [ ! -f Resources/rime-data/build/wanxiang.table.bin ]; then
  python3 ../tools/build_ios_rime_data.py --out ../build/ios-rime-data
  ../build/librime-ios/host/bin/rime_deployer --build ../build/ios-rime-data ../build/ios-rime-data
  rm -rf Resources/rime-data
  cp -R ../build/ios-rime-data Resources/rime-data
fi

xcodegen generate
xcodebuild -project BestInput.xcodeproj -scheme BestInput -configuration Debug \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates -jobs 2 build

APP=$(find "$TMPDIR/XcodeDerivedData" /tmp/XcodeDerivedData ~/Library/Developer/Xcode/DerivedData \
  -path "*Build/Products/Debug-iphoneos/BestInput.app" 2>/dev/null | xargs ls -dt 2>/dev/null | head -1)
[ -z "${APP:-}" ] && { echo "找不到构建产物"; exit 1; }

DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && /available/ {print $NF; exit}')
# 设备行最后一列是 (UDID)，格式 (xxxx)；取括号内
UDID=$(xcrun devicectl list devices 2>/dev/null | awk '/\(paired\)|available/ && /iPhone/ {for(i=1;i<=NF;i++) if ($i ~ /^\(/) {gsub(/[()]/,"",$i); print $i; exit}}')
if [ -z "${UDID:-}" ]; then
  echo "没找到已配对的 iPhone，用 xcrun devicectl list devices 检查"; exit 1
fi

xcrun devicectl device install app --device "$UDID" "$APP"
echo "已安装到 $UDID。启用：设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 小方输入法"
