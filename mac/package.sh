#!/bin/bash
# 构建 macOS 分发包：pkg（系统级 /Library/Input Methods）与 dmg（拖拽/脚本，用户级）。
# 签名策略：
#   · 有 Developer ID Application/Installer → 签名 + notarytool 公证（需 NOTARY_PROFILE）；
#   · 没有 → ad-hoc 签名，产物会被 Gatekeeper 拦截，README 里给出放行命令。
set -euo pipefail
cd "$(dirname "$0")"
export COPYFILE_DISABLE=1

MODE="${1:-all}"
APP_NAME="fanginput"
APP="build/$APP_NAME.app"
DIST="$PWD/dist"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)

say() { printf '\n== %s ==\n' "$*"; }

say "构建 app"
./build.sh

mkdir -p "$DIST"
# 只删本次要重建的产物：单独跑 zip 模式时不该把已有的 pkg/dmg 删掉
if [ "$MODE" = "all" ] || [ "$MODE" = "pkg" ]; then rm -f "$DIST/fanginput.pkg"; fi
if [ "$MODE" = "all" ] || [ "$MODE" = "dmg" ]; then rm -f "$DIST/fanginput.dmg"; fi
if [ "$MODE" = "all" ] || [ "$MODE" = "zip" ]; then rm -f "$DIST/fanginput-$VERSION.zip"; fi

APP_ID=$(security find-identity -v -p codesigning 2>/dev/null \
  | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1 || true)
PKG_ID=$(security find-identity -v 2>/dev/null \
  | sed -n 's/.*"\(Developer ID Installer:[^"]*\)".*/\1/p' | head -1 || true)
DEV_ID=$(security find-identity -v -p codesigning 2>/dev/null \
  | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1 || true)
NOTARY_PROFILE="${NOTARY_PROFILE:-fang-notary}"

if [ -n "$APP_ID" ]; then
  say "Developer ID 签名：$APP_ID"
  codesign --force --deep --options runtime --timestamp --sign "$APP_ID" "$APP"
elif [ -n "$DEV_ID" ]; then
  # Apple Development 不是 Developer ID，Gatekeeper 仍拒；但签名有效，
  # 系统提示是“未验证开发者”（可右键打开），不是 ad-hoc 常见的“已损坏”。
  say "未发现 Developer ID Application；用 Apple Development 签名：$DEV_ID"
  codesign --force --deep --sign "$DEV_ID" "$APP"
else
  say "未发现可用签名证书，使用 ad-hoc 签名（Gatekeeper 会报“已损坏”）"
  codesign --force --deep --sign - "$APP"
fi
codesign -v "$APP"

# ---------- zip（应用内自更新用） ----------
# 自更新下载的是 zip：解出来就是 .app，用户级安装（~/Library/Input Methods）不需要管理员。
# 名字固定带版本号，客户端按 asset 名里的 "fanginput" + ".zip" 挑。
if [ "$MODE" = "all" ] || [ "$MODE" = "zip" ]; then
  say "打包 zip（应用内自更新：dist/fanginput-$VERSION.zip）"
  ditto -c -k --keepParent --norsrc "$APP" "$DIST/fanginput-$VERSION.zip"
fi

# ---------- pkg ----------
if [ "$MODE" = "all" ] || [ "$MODE" = "pkg" ]; then
  say "打包 pkg（安装到 /Library/Input Methods）"
  ROOT=$(mktemp -d)
  SCRIPTS=$(mktemp -d)
  mkdir -p "$ROOT/Library/Input Methods"
  ditto --norsrc --noextattr --noacl "$APP" "$ROOT/Library/Input Methods/$APP_NAME.app"
  xattr -cr "$ROOT" 2>/dev/null || true
  find "$ROOT" -name "._*" -delete
  find "$ROOT" -name ".DS_Store" -delete

  cat > "$SCRIPTS/postinstall" <<'SH'
#!/bin/bash
set -e
APP="/Library/Input Methods/fanginput.app"
# 只保留一份：pkg 装系统级，就删掉当前登录用户的用户级副本
CONSOLE_USER="$(stat -f%Su /dev/console 2>/dev/null || true)"
if [ -n "$CONSOLE_USER" ] && [ "$CONSOLE_USER" != "root" ]; then
  USER_APP="/Users/$CONSOLE_USER/Library/Input Methods/fanginput.app"
  # 先结束还跑在这份用户级副本上的进程：不结束的话它们会一直指向被删掉的包，
  # 点「设置」时 Process 启动的是不存在的路径，表现就是设置打不开。
  pkill -f "$USER_APP/Contents/MacOS/fanginput" 2>/dev/null || true
  sleep 0.3
  rm -rf "$USER_APP"
fi
# 系统级那份也在跑：pkg 已经把文件换掉了，但进程还映射着旧代码。
# 不结束它，用户看到的是「装完不能用了」——输入法要么还在跑旧逻辑，要么连接已断。
pkill -f "/Library/Input Methods/fanginput.app/Contents/MacOS/fanginput" 2>/dev/null || true
sleep 0.3
xattr -cr "$APP" 2>/dev/null || true
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
[ -x "$LSREG" ] && "$LSREG" -f "$APP" 2>/dev/null || true
# 重新登记输入源并选中它。
# 只做 lsregister 不够：装到 /Library 后，输入源指向的 bundle 变了，
# 系统会退回系统拼音，而 TISSelectInputSource 仍然返回成功、实际不生效。
# 必须 TISRegisterInputSource 一次，把输入源重新指到新 bundle，再选中。
"$APP/Contents/MacOS/fanginput" --register >/dev/null 2>&1 || true
"$APP/Contents/MacOS/fanginput" --activate >/dev/null 2>&1 || true
exit 0
SH
  chmod +x "$SCRIPTS/postinstall"

  UNSIGNED="$DIST/fanginput-unsigned.pkg"
  xattr -cr "$SCRIPTS" 2>/dev/null || true
  find "$SCRIPTS" -name "._*" -delete
  pkgbuild --root "$ROOT" --identifier "com.yg.inputmethod.fanginput.pkg" \
    --version "$VERSION" --install-location "/" --ownership recommended --scripts "$SCRIPTS" "$UNSIGNED"

  if [ -n "$PKG_ID" ]; then
    productsign --sign "$PKG_ID" "$UNSIGNED" "$DIST/fanginput.pkg"
    rm -f "$UNSIGNED"
  else
    mv "$UNSIGNED" "$DIST/fanginput.pkg"
  fi
  rm -rf "$ROOT" "$SCRIPTS"

  cat > "$DIST/安装-pkg.command" <<'SH'
#!/bin/bash
set -e
cd "$(dirname "$0")"
xattr -dr com.apple.quarantine fanginput.pkg 2>/dev/null || true
sudo installer -pkg fanginput.pkg -target /
echo "安装完成：/Library/Input Methods/fanginput.app"
read -n 1 -s -r -p "按任意键关闭"
SH
  chmod +x "$DIST/安装-pkg.command"
fi

# ---------- dmg ----------
if [ "$MODE" = "all" ] || [ "$MODE" = "dmg" ]; then
  say "打包 dmg（拖拽或运行安装脚本）"
  STAGE=$(mktemp -d)
  ditto --norsrc --noextattr --noacl "$APP" "$STAGE/$APP_NAME.app"
  xattr -cr "$STAGE" 2>/dev/null || true
  find "$STAGE" -name "._*" -delete
  find "$STAGE" -name ".DS_Store" -delete
  ln -s "/Library/Input Methods" "$STAGE/Input Methods"

  cat > "$STAGE/安装.command" <<'SH'
#!/bin/bash
set -e
cd "$(dirname "$0")"
if [ -d "/Library/Input Methods/fanginput.app" ]; then
  echo "检测到系统级副本 /Library/Input Methods/fanginput.app。"
  echo "两份会重复；请先用管理员删除系统级副本，或改用 fanginput.pkg。"
  read -n 1 -s -r -p "按任意键关闭"
  exit 1
fi
DEST="$HOME/Library/Input Methods"
mkdir -p "$DEST"
rm -rf "$DEST/fanginput.app"
cp -R "fanginput.app" "$DEST/"
xattr -cr "$DEST/fanginput.app"
BIN="$DEST/fanginput.app/Contents/MacOS/fanginput"
# 已注册就不要重复 register：重复注册会把这个输入源从系统列表里摘掉
if ! "$BIN" --check-source >/dev/null 2>&1; then
  "$BIN" --register || true
fi
"$BIN" --activate || true
open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension" 2>/dev/null || \
  open -b com.apple.systempreferences 2>/dev/null || true
echo
echo "已安装到：$DEST/fanginput.app"
echo "系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → fanginput"
read -n 1 -s -r -p "按任意键关闭"
SH
  chmod +x "$STAGE/安装.command"

  cat > "$STAGE/README.txt" <<'TXT'
fanginput

安装方式（二选一）：
1) 双击「安装.command」→ 装到当前用户的 ~/Library/Input Methods（不需要管理员）。
2) 把 fanginput.app 拖到「Input Methods」文件夹 → 装到 /Library/Input Methods（需要管理员）。

Gatekeeper：本包没有 Developer ID 公证，macOS 首次会拦截。
放行办法：
  · 对「安装.command」右键 → 打开；或
  · 终端执行：
      xattr -dr com.apple.quarantine /Volumes/fanginput/安装.command
      bash /Volumes/fanginput/安装.command

装好后：
  系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → fanginput
TXT

  hdiutil create -volname "fanginput" -srcfolder "$STAGE" -ov -format UDZO \
    "$DIST/fanginput.dmg" >/dev/null
  # 不给 dmg 做 ad-hoc 签名：ad-hoc + 隔离会被系统判成“已损坏”；dmg 本身不签名反而能正常打开
  rm -rf "$STAGE"
fi

# ---------- 公证（仅 Developer ID 时） ----------
if [ -n "$APP_ID" ] && [ -n "$PKG_ID" ]; then
  if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    say "公证（$NOTARY_PROFILE）"
    for f in "$DIST/fanginput.pkg" "$DIST/fanginput.dmg"; do
      [ -f "$f" ] || continue
      xcrun notarytool submit "$f" --keychain-profile "$NOTARY_PROFILE" --wait
      xcrun stapler staple "$f" || true
    done
  else
    echo "提示：Developer ID 已签名，但未配置公证凭据（NOTARY_PROFILE=$NOTARY_PROFILE），跳过公证。"
  fi
fi

# ---------- 说明 ----------
cat > "$DIST/README.txt" <<'TXT'
fanginput macOS 分发包

产物
  fanginput.pkg         安装到 /Library/Input Methods（系统级，需要管理员）
  fanginput.dmg         内含 app、「安装.command」（用户级安装）和 Input Methods 快捷方式
  fanginput-<版本>.zip  应用内自更新用的资产：挂到 GitHub Release 上，「下载并安装」拉的就是它
  安装-pkg.command       清隔离并调用 installer 安装 pkg（终端或右键打开）

Gatekeeper 为什么弹
  本机没有 Developer ID 证书，pkg 无法做 Installer 签名与公证，系统会提示
  “无法验证”或“已损坏”。这是签名策略，不是包损坏；包内 app 的签名是有效的。

放行（任选）
  # pkg（推荐用附带命令）
  bash 安装-pkg.command
  # 或手动
  xattr -dr com.apple.quarantine fanginput.pkg
  sudo installer -pkg fanginput.pkg -target /

  # dmg：打开后对「安装.command」右键 → 打开；或
  xattr -dr com.apple.quarantine /Volumes/fanginput/安装.command
  bash /Volumes/fanginput/安装.command

彻底消除提示
  安装 Developer ID Application + Developer ID Installer 证书，配置公证凭据后重跑
  ./package.sh；脚本会自动签名并 notarytool 公证，spctl 即可通过。

装好后
  系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → fanginput
TXT

say "产物"
ls -lh "$DIST" | sed '1d'
echo
echo "校验："
if [ -f "$DIST/fanginput.pkg" ]; then
  pkgutil --check-signature "$DIST/fanginput.pkg" 2>&1 | sed -n '1,4p' || true
fi
if [ -f "$DIST/fanginput.dmg" ]; then
  hdiutil verify "$DIST/fanginput.dmg" >/dev/null 2>&1 && echo "dmg verify: ok" || echo "dmg verify: failed"
fi
if [ -f "$DIST/fanginput-$VERSION.zip" ]; then
  unzip -l "$DIST/fanginput-$VERSION.zip" | sed -n '4p' | sed 's/^/zip: /'
  codesign --verify --strict --deep "$APP" && echo "zip 内 app 签名: ok"
fi
