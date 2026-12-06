#!/bin/bash
# 自更新的安装助手：真跑一遍替换与回滚。
#
# 跑法（run-tests.sh 里会调）：tests/self_update_install_test.sh <helper 可执行文件>
# 助手脚本自己会 pkill 目标路径下的进程、刷 LaunchServices、试图 open——
# 这里的目标是临时目录，没有进程可杀，open 失败也无所谓（脚本里 || true）。
set -uo pipefail
HELPER_BIN="${1:?需要 helper 可执行文件}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $1" >&2; exit 1; }

make_app() { # make_app <目录> <版本>
  mkdir -p "$1/Contents/MacOS"
  cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.yg.inputmethod.fanginput</string>
  <key>CFBundleShortVersionString</key><string>$2</string>
</dict></plist>
PLIST
  printf '#!/bin/sh\n' > "$1/Contents/MacOS/fanginput"
  chmod +x "$1/Contents/MacOS/fanginput"
}

version_of() { /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1/Contents/Info.plist"; }

# ---- ① 正常替换
TARGET="$TMP/ime/fanginput.app"
NEW="$TMP/new/fanginput.app"
WORK="$TMP/work"
LOG="$TMP/update.log"
mkdir -p "$TMP/ime" "$WORK"
make_app "$TARGET" 0.1.0
make_app "$NEW" 0.2.0
"$HELPER_BIN" helper "$TARGET" "$NEW" "$WORK" "$LOG" > "$TMP/apply.sh" || fail "生成助手脚本失败"
chmod +x "$TMP/apply.sh"
bash "$TMP/apply.sh" || fail "助手脚本非零退出（正常替换场景）"
[ "$(version_of "$TARGET")" = "0.2.0" ] || fail "替换后版本应为 0.2.0，实际 $(version_of "$TARGET")"
[ ! -e "$TARGET.backup" ] || fail "成功后应当删掉备份"
[ ! -e "$WORK" ] || fail "装完应当清掉临时目录"
grep -q 'installed 0.2.0' "$LOG" || fail "日志里应记录 installed 0.2.0"

# ---- ② 复制失败时回滚（NEW 不存在 → ditto 失败）
TARGET2="$TMP/ime2/fanginput.app"
mkdir -p "$TMP/ime2" "$TMP/work2"
make_app "$TARGET2" 0.1.0
LOG2="$TMP/update2.log"
"$HELPER_BIN" helper "$TARGET2" "$TMP/nonexistent/fanginput.app" "$TMP/work2" "$LOG2" > "$TMP/apply2.sh" || fail "生成助手脚本失败(2)"
chmod +x "$TMP/apply2.sh"
if bash "$TMP/apply2.sh"; then fail "复制失败时助手应当非零退出"; fi
[ "$(version_of "$TARGET2")" = "0.1.0" ] || fail "回滚后应还是 0.1.0，实际 $(version_of "$TARGET2")"
grep -q '回滚' "$LOG2" || fail "日志里应记录回滚"

# ---- ③ 安装位置解析：FANGINPUT_INSTALL_DIR 覆盖 + 可写判断 + 已装版本
FAKE="$TMP/fake/fanginput.app"
mkdir -p "$TMP/fake"
make_app "$FAKE" 9.9.9
OUT="$(FANGINPUT_INSTALL_DIR="$FAKE" "$HELPER_BIN" where)" || fail "where 失败"
[ "$OUT" = "$FAKE|true|9.9.9" ] || fail "where 输出不符：$OUT"

# 目录不存在但上一级可写：能建出来，所以仍然可以装（首次用户级安装就是这种）
OUT="$(FANGINPUT_INSTALL_DIR="$TMP/nope/fanginput.app" "$HELPER_BIN" where)"
[ "$OUT" = "$TMP/nope/fanginput.app|true|-" ] || fail "不存在但可建的目录判断不符：$OUT"

# 目录不存在且上一级不可写：装不了（/System 是只读卷）
OUT="$(FANGINPUT_INSTALL_DIR="/System/nope/fanginput.app" "$HELPER_BIN" where)"
[ "$OUT" = "/System/nope/fanginput.app|false|-" ] || fail "只读上级的判断不符：$OUT"

echo "self update install: ok"
