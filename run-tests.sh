#!/bin/bash
# 跑全部测试。用法：./run-tests.sh
#
# Swift 测试都是「单文件 main + 被测源文件」的编译方式，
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

# 3b) 版本检查的网络路径：URLProtocol 桩，不联网
mkdir -p "$TMP/updhttp"
cp tests/update_check_http_test.swift "$TMP/updhttp/main.swift"
cp mac/Sources/UpdateCheck.swift "$TMP/updhttp/"
if swiftc -o "$TMP/upd_http" "$TMP/updhttp/main.swift" "$TMP/updhttp/UpdateCheck.swift" > "$TMP/updhttp.log" 2>&1; then
  if "$TMP/upd_http" > "$TMP/updhttp-run.log" 2>&1; then
    pass "update check (http)"
  else
    fail "update check (http)"; tail -10 "$TMP/updhttp-run.log"
  fi
else
  fail "update check (http) (编译失败)"; tail -15 "$TMP/updhttp.log"
fi

# 3c) 自更新：助手脚本真跑一遍（替换 / 回滚）+ 安装位置解析
mkdir -p "$TMP/selfupd"
cp tests/self_update_script_test.swift "$TMP/selfupd/main.swift"
cp mac/Sources/UpdateCheck.swift mac/Sources/SelfUpdater.swift "$TMP/selfupd/"
if swiftc -o "$TMP/selfupd_bin" "$TMP/selfupd/main.swift" \
     "$TMP/selfupd/UpdateCheck.swift" "$TMP/selfupd/SelfUpdater.swift" > "$TMP/selfupd.log" 2>&1; then
  if tests/self_update_install_test.sh "$TMP/selfupd_bin" > "$TMP/selfupd-run.log" 2>&1; then
    pass "self update install"
  else
    fail "self update install"; tail -10 "$TMP/selfupd-run.log"
  fi
else
  fail "self update install (编译失败)"; tail -15 "$TMP/selfupd.log"
fi

# 3d) 自更新：下载进度与取消（URLProtocol 桩，不联网）
mkdir -p "$TMP/selfdl"
cp tests/self_update_download_test.swift "$TMP/selfdl/main.swift"
cp mac/Sources/UpdateCheck.swift mac/Sources/SelfUpdater.swift "$TMP/selfdl/"
if swiftc -o "$TMP/selfdl_bin" "$TMP/selfdl/main.swift" \
     "$TMP/selfdl/UpdateCheck.swift" "$TMP/selfdl/SelfUpdater.swift" > "$TMP/selfdl.log" 2>&1; then
  if "$TMP/selfdl_bin" > "$TMP/selfdl-run.log" 2>&1; then
    pass "self update download"
  else
    fail "self update download"; tail -10 "$TMP/selfdl-run.log"
  fi
else
  fail "self update download (编译失败)"; tail -15 "$TMP/selfdl.log"
fi

# 3f) 自更新签名策略：哪些「当前包 → 新包」组合允许替换
mkdir -p "$TMP/sig"
cp tests/self_update_signature_test.swift "$TMP/sig/main.swift"
cp mac/Sources/UpdateCheck.swift mac/Sources/SelfUpdater.swift "$TMP/sig/"
if swiftc -o "$TMP/sig_bin" "$TMP/sig/main.swift" \
     "$TMP/sig/UpdateCheck.swift" "$TMP/sig/SelfUpdater.swift" > "$TMP/sig.log" 2>&1; then
  if "$TMP/sig_bin" > "$TMP/sig-run.log" 2>&1; then
    pass "self update signature"
  else
    fail "self update signature"; tail -10 "$TMP/sig-run.log"
  fi
else
  fail "self update signature (编译失败)"; tail -15 "$TMP/sig.log"
fi

# 3g) 设置启动与更新目标：包被换掉/删掉后仍能找到该跑的那份
mkdir -p "$TMP/launch"
cp tests/settings_launch_test.swift "$TMP/launch/main.swift"
cp mac/Sources/SettingsLaunch.swift mac/Sources/UpdateCheck.swift mac/Sources/SelfUpdater.swift "$TMP/launch/"
if swiftc -o "$TMP/launch_bin" "$TMP/launch/main.swift" "$TMP/launch/SettingsLaunch.swift" \
     "$TMP/launch/UpdateCheck.swift" "$TMP/launch/SelfUpdater.swift" > "$TMP/launch.log" 2>&1; then
  if "$TMP/launch_bin" > "$TMP/launch-run.log" 2>&1; then
    pass "settings launch"
  else
    fail "settings launch"; tail -10 "$TMP/launch-run.log"
  fi
else
  fail "settings launch (编译失败)"; tail -15 "$TMP/launch.log"
fi

# 3e) 输入法菜单图标：尺寸/模板/两态不同
mkdir -p "$TMP/menuicons"
cp tests/menu_icons_test.swift "$TMP/menuicons/main.swift"
cp mac/Sources/MenuIcons.swift "$TMP/menuicons/"
if swiftc -o "$TMP/menuicons_bin" "$TMP/menuicons/main.swift" "$TMP/menuicons/MenuIcons.swift" \
     -framework AppKit > "$TMP/menuicons.log" 2>&1; then
  if "$TMP/menuicons_bin" > "$TMP/menuicons-run.log" 2>&1; then
    pass "menu icons"
  else
    fail "menu icons"; tail -10 "$TMP/menuicons-run.log"
  fi
else
  fail "menu icons (编译失败)"; tail -15 "$TMP/menuicons.log"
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

# 5) 润色结果区分：请求失败 vs 这句已经够好
mkdir -p "$TMP/polish"
cp tests/polish_outcome_test.swift "$TMP/polish/main.swift"
cp mac/Sources/PolishEngine.swift "$TMP/polish/"
cat > "$TMP/polish/stub.swift" <<'STUB'
import Foundation
// 测试只构造 LLMPolisher，不走 fromDefaults()，这里给最小桩让文件能编过。
struct ModelProfile { let id = ""; let endpoint = ""; let model = "" }
enum Prefs {
    static var selectedProfile: ModelProfile? { nil }
    static func apiKey(for id: String) -> String { "" }
}
enum Log {
    static var verbose = false
    static func write(_ msg: String) { }
}
STUB
if swiftc -o "$TMP/polish_bin" "$TMP/polish/main.swift" "$TMP/polish/PolishEngine.swift" \
     "$TMP/polish/stub.swift" > "$TMP/polish.log" 2>&1; then
  if "$TMP/polish_bin" > "$TMP/polish-run.log" 2>&1; then
    pass "polish outcome"
  else
    fail "polish outcome"; tail -10 "$TMP/polish-run.log"
  fi
else
  fail "polish outcome (编译失败)"; tail -15 "$TMP/polish.log"
fi

echo
if [ "$FAILED" -eq 0 ]; then echo "全部通过"; else echo "有失败项"; fi
exit "$FAILED"
