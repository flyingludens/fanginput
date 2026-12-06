#!/bin/bash
# 跑两层基准：引擎（librime）与候选窗（AppKit）。
# 用法：./bench/run.sh [每趟轮数]     默认 80
#
# 为什么交替跑：绝对值随机器负载浮动（窗口服务器、后台编译、别的基准都会拉高
# 尾部延迟）。同一趟里先跑完改前再跑改后，等于把负载差算进了结论。这里改前/改后
# 交替跑 3 趟，取各趟 p50 的中位数再比。
#
# 数据：引擎基准用 clonefile（cp -Rc）克隆 ~/Library/Rime，秒级、不占空间；
# 直接用真实目录会和正在运行的输入法抢 userdb 的 leveldb 锁。
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
ROUNDS="${1:-80}"
PASSES=3
RIME_DATA="${RIME_DATA:-$HOME/Library/Rime}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ---- 引擎层
DATA="$TMP/rime-data"
cp -Rc "$RIME_DATA" "$DATA" 2>/dev/null || cp -R "$RIME_DATA" "$DATA"
clang++ -std=c++17 -O2 -o "$TMP/engine" bench/engine/main.cc \
  -I"$ROOT/build/librime-ios/librime/src" -L"$ROOT/mac/vendor" -lrime \
  -Wl,-rpath,"$ROOT/mac/vendor" || exit 1
echo "===== 引擎层（librime，逐键）"
"$TMP/engine" "$DATA" "$((ROUNDS / 4))"

# ---- 候选窗层：改前（HEAD）与改后各编一份
PANEL_SRC=(mac/Sources/CandidatePanelPlacement.swift mac/Sources/Material/MdTokens.swift
           mac/Sources/Material/FdLayout.swift mac/Sources/Material/AppKitTheme.swift
           mac/Sources/Material/SwiftUIThemeFonts.swift
           bench/stub.swift)
# 改前的候选窗还依赖 MdUI.hairline()（本次改动后成死代码已删），要从 HEAD 一并取出来
git show HEAD:mac/Sources/CandidatePanel.swift > "$TMP/CandidatePanel-head.swift"
git show HEAD:mac/Sources/Material/MaterialControls.swift > "$TMP/MaterialControls-head.swift"
swiftc -O -o "$TMP/panel-head" bench/panel/main.swift "$TMP/CandidatePanel-head.swift" \
  "$TMP/MaterialControls-head.swift" "${PANEL_SRC[@]}" || exit 1
swiftc -O -o "$TMP/panel-now"  bench/panel/main.swift mac/Sources/CandidatePanel.swift   "${PANEL_SRC[@]}" || exit 1

echo
echo "===== 候选窗层（交替 $PASSES 趟，每趟 $ROUNDS 次）"
for p in $(seq 1 "$PASSES"); do
  "$TMP/panel-head" "$ROUNDS" > "$TMP/head-$p.txt"
  "$TMP/panel-now"  "$ROUNDS" > "$TMP/now-$p.txt"
  printf "第 %d 趟完成\n" "$p"
done

python3 - "$TMP" <<'PYEOF'
import glob, re, sys
tmp = sys.argv[1]
def medians(prefix):
    rows = {}
    for f in glob.glob(f"{tmp}/{prefix}-*.txt"):
        for line in open(f, encoding="utf-8"):
            m = re.match(r"(.+?) cpu n=\s*\d+ p50=([\d.]+)µs", line)
            if m:
                rows.setdefault(m.group(1), []).append(float(m.group(2)))
    return {k: sorted(v)[len(v)//2] for k, v in rows.items()}
b, a = medians("head"), medians("now")
print(f"{'场景（CPU 时间 p50，µs）':<24}{'改前':>12}{'改后':>12}{'倍数':>9}")
for k in b:
    if k not in a: continue
    print(f"{k:<24}{b[k]:>12.0f}{a[k]:>12.0f}{b[k]/a[k]:>8.1f}×")
PYEOF
