#!/bin/bash
# 跑全部测试。用法：./run-tests.sh
#
# 两个 Swift 测试都是「单文件 main + 被测源文件」的编译方式，
# 顶层代码必须在名为 main.swift 的文件里，所以先拷到临时目录再编。
set -uo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAILED=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }

# 1) 架构测试：静态写法与产物一致性
if node --test --test-force-exit tests/architecture.test.js > "$TMP/arch.log" 2>&1; then
  pass "architecture"
else
  fail "architecture"
  tail -25 "$TMP/arch.log"
fi

# 2) 候选窗定位
mkdir -p "$TMP/cand"
cp tests/candidate_placement_test.swift "$TMP/cand/main.swift"
cp mac/Sources/CandidatePanelPlacement.swift "$TMP/cand/"
if swiftc -o "$TMP/candidate" "$TMP/cand/main.swift" "$TMP/cand/CandidatePanelPlacement.swift" \
     -framework AppKit > "$TMP/cand.log" 2>&1; then
  if "$TMP/candidate" > "$TMP/cand-run.log" 2>&1; then
    pass "candidate placement"
  else
    fail "candidate placement"; tail -10 "$TMP/cand-run.log"
  fi
else
  fail "candidate placement (编译失败)"; tail -15 "$TMP/cand.log"
fi

# 3) 版本检查：版本比较与响应解析
mkdir -p "$TMP/upd"
cp tests/update_check_test.swift "$TMP/upd/main.swift"
cp mac/Sources/UpdateCheck.swift "$TMP/upd/"
if swiftc -o "$TMP/update" "$TMP/upd/main.swift" "$TMP/upd/UpdateCheck.swift" > "$TMP/upd.log" 2>&1; then
  if "$TMP/update" > "$TMP/upd-run.log" 2>&1; then
    pass "update check"
  else
    fail "update check"; tail -10 "$TMP/upd-run.log"
  fi
else
  fail "update check (编译失败)"; tail -15 "$TMP/upd.log"
fi

# 4) 英文模式半角标点
mkdir -p "$TMP/punct"
cp tests/punctuation_test.swift "$TMP/punct/main.swift"
cp mac/Sources/Punctuation.swift "$TMP/punct/"
if swiftc -o "$TMP/punct_bin" "$TMP/punct/main.swift" "$TMP/punct/Punctuation.swift" > "$TMP/punct.log" 2>&1; then
  if "$TMP/punct_bin" > "$TMP/punct-run.log" 2>&1; then
    pass "punctuation"
  else
    fail "punctuation"; tail -10 "$TMP/punct-run.log"
  fi
else
  fail "punctuation (编译失败)"; tail -15 "$TMP/punct.log"
fi

echo
if [ "$FAILED" -eq 0 ]; then echo "全部通过"; else echo "有失败项"; fi
exit "$FAILED"
