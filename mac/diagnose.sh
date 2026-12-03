#!/bin/bash
# 打不出中文时先跑这个，把输出整段贴出来。
set -u
BIN="$HOME/Library/Input Methods/fanginput.app/Contents/MacOS/fanginput"
echo "=== 1. 输入法进程 ==="
pgrep -fl "Input Methods/fanginput" || echo "没有进程（切到它时系统会拉起）"

echo
echo "=== 2. 输入源状态 ==="
"$BIN" --check-source || true

echo
echo "=== 3. 当前正在用的输入源 ==="
TMPD=$(mktemp -d)
cat > "$TMPD/cur.swift" <<'EOF'
import Carbon
import Foundation
func ident(_ s: TISInputSource?) -> String {
    guard let s, let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "nil" }
    return (Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? String) ?? "?"
}
print("当前输入源: \(ident(TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()))")
let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
for s in all where ident(s).hasPrefix("com.yg.inputmethod.fanginput") {
    func flag(_ k: CFString) -> String {
        guard let v = TISGetInputSourceProperty(s, k) else { return "nil" }
        return "\((Unmanaged<AnyObject>.fromOpaque(v).takeUnretainedValue() as? NSNumber)?.boolValue ?? false)"
    }
    print("fanginput: enabled=\(flag(kTISPropertyInputSourceIsEnabled)) selectable=\(flag(kTISPropertyInputSourceIsSelectCapable))")
}
EOF
swiftc "$TMPD/cur.swift" -o "$TMPD/cur" 2>/dev/null && "$TMPD/cur"

rm -rf "$TMPD"

echo
echo "=== 4. imklaunchagent 最近是否拒绝连接 ==="
log show --last 5m --predicate 'process == "imklaunchagent"' --style compact 2>/dev/null \
  | grep -iE "refus|invalid" | tail -5 || echo "无相关错误"

echo
echo "=== 5. 输入法日志（最后 20 行）==="
tail -20 "$HOME/Library/Logs/fanginput.log" 2>/dev/null || echo "无日志"
