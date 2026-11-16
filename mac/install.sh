#!/bin/bash
# 安装到 ~/Library/Input Methods/ 并注册。
# 首次安装新的 bundle id 之后，必须重新登录一次，系统才会把输入法放进输入源列表。
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

DEST="$HOME/Library/Input Methods"
mkdir -p "$DEST"
killall BestInput 2>/dev/null || true
rm -rf "$DEST/BestInput.app"
cp -R build/BestInput.app "$DEST/"
xattr -cr "$DEST/BestInput.app"

BIN="$DEST/BestInput.app/Contents/MacOS/BestInput"
"$BIN" --register
set +e
"$BIN" --check-source
CODE=$?
set -e

if [ "$CODE" -eq 1 ]; then
  NEED_LOGIN=1
else
  NEED_LOGIN=0
fi

cat <<EOF

安装完成：$DEST/BestInput.app

下一步：
  1. 注销并重新登录。
     不是"进不进列表"的问题：imklaunchagent 只在登录时建立 bundle 表，
     表里没有的 bundle 一律以 "Refusing connection name" 拒绝，
     现象就是切得过去、但按键全部漏给应用。
  2. 系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → BestInput
  3. 用 Ctrl+空格 或输入法菜单切过去，就可以打字了

自查：$BIN --check-source   （0 已启用 / 2 去设置里加一次 / 1 需要重登）
EOF
