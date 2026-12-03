#!/bin/bash
# 安装到 ~/Library/Input Methods/ 并注册。
# 首次安装新的 bundle id 之后，必须重新登录一次，系统才会把输入法放进输入源列表。
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

DEST="$HOME/Library/Input Methods"
if [ -d "/Library/Input Methods/fanginput.app" ]; then
  echo "警告：/Library/Input Methods/fanginput.app 已存在，和用户级副本会重复；先删系统级那份。" >&2
fi
mkdir -p "$DEST"
rm -rf "$DEST/BestInput.app" "$DEST/fanginput.app"
cp -R build/fanginput.app "$DEST/"
xattr -cr "$DEST/fanginput.app"

# 引擎数据检查：librime 需要一套方案配置才会出候选（本项目按万象布局开发），
# 配置不随本仓库分发。缺它时：装完能注册、能切换，但打不出中文——先把话说明白。
if [ ! -f "$HOME/Library/Rime/default.yaml" ]; then
  cat <<'EOF'

警告：~/Library/Rime 里没有 default.yaml。
librime 需要一套方案配置（本项目按「万象」的布局开发与测试）才会出候选。
没有它，装完能注册、能切换，但打不出中文。装好方案后再跑一次 ./install.sh。
EOF
fi

BIN="$DEST/fanginput.app/Contents/MacOS/fanginput"
# 只在尚未注册/未启用时才注册并选中；已注册就不要每次 TISRegisterInputSource
# 重新注册（重复注册会把这个输入源从系统列表里摘掉，表现为需要重新登录才能恢复）。
set +e
"$BIN" --check-source >/dev/null 2>&1
NEEDS_REG=$?
set -e
if [ "$NEEDS_REG" -ne 0 ]; then
  "$BIN" --register
  "$BIN" --activate
else
  echo "输入源已注册启用，跳过重新注册（避免被摘掉、无需重登）"
fi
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

安装完成：$DEST/fanginput.app

下一步：
  1. 只有首次装一个全新的 bundle id 才需要注销重新登录。
     imklaunchagent 只在登录时建立 bundle 表，表里没有的 bundle 一律以
     "Refusing connection name" 拒绝，现象是切得过去、但按键全部漏给应用。
     同一个 bundle id 覆盖安装不用重登，本脚本已重新选中输入源。
  2. 系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → fanginput
  3. 用 Ctrl+空格 或输入法菜单切过去，就可以打字了

自查：$BIN --check-source   （0 已启用 / 2 去设置里加一次 / 1 需要重登）
EOF
