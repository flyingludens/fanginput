#!/bin/bash
# 打不出中文时先跑这个，把输出整段贴出来。
set -u
BIN="$HOME/Library/Input Methods/BestInput.app/Contents/MacOS/BestInput"
echo "=== 1. 输入法进程 ==="
pgrep -fl "Input Methods/BestInput" || echo "没有进程（切到它时系统会拉起）"

echo
echo "=== 2. 输入源状态 ==="
"$BIN" --check-source || true

echo
echo "=== 3. 当前正在用的输入源 ==="
cat > /tmp/_bi_cur.swift <<'EOF'
import Carbon
import Foundation
func ident(_ s: TISInputSource?) -> String {
    guard let s, let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "nil" }
    return (Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? String) ?? "?"
}
print("当前输入源: \(ident(TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()))")
let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
for s in all where ident(s) == "com.yg.inputmethod.BestInput" {
    func flag(_ k: CFString) -> String {
        guard let v = TISGetInputSourceProperty(s, k) else { return "nil" }
        return "\((Unmanaged<AnyObject>.fromOpaque(v).takeUnretainedValue() as? NSNumber)?.boolValue ?? false)"
    }
    print("BestInput: enabled=\(flag(kTISPropertyInputSourceIsEnabled)) selectable=\(flag(kTISPropertyInputSourceIsSelectCapable))")
}
EOF
swiftc -O /tmp/_bi_cur.swift -o /tmp/_bi_cur 2>/dev/null && /tmp/_bi_cur

echo
echo "=== 4. imklaunchagent 最近是否拒绝连接 ==="
log show --last 5m --predicate 'process == "imklaunchagent"' --style compact 2>/dev/null \
  | grep -iE "refus|invalid" | tail -5 || echo "无相关错误"

echo
echo "=== 5. 输入法日志（最后 20 行）==="
tail -20 "$HOME/Library/Logs/BestInput.log" 2>/dev/null || echo "无日志"
