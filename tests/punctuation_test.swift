// 英文模式半角标点回归测试：直接测生产函数 Punctuation.halfWidth。
// 守的约束：英文模式上屏的标点必须是半角——键盘布局是拼音布局时，, 键给的 characters
// 直接是全角「，」，不转就成了中英混排。
// 跑法见 run-tests.sh。
import Foundation

func check(_ cond: Bool, _ msg: String) {
    if !cond { FileHandle.standardError.write("FAIL: \(msg)\n".data(using: .utf8)!); exit(1) }
}

let cases: [(String, String)] = [
    // 每个全角标点都必须转成对应的半角
    ("，", ","), ("。", "."), ("、", ","), ("；", ";"), ("：", ":"),
    ("？", "?"), ("！", "!"),
    ("“", "\""), ("”", "\""), ("「", "\""), ("」", "\""),
    ("‘", "'"), ("’", "'"),
    ("（", "("), ("）", ")"), ("【", "["), ("】", "]"),
    ("《", "<"), ("》", ">"),
]

for (full, half) in cases {
    let got = Punctuation.halfWidth(full)
    check(got == half, "「\(full)」应转成「\(half)」，实际「\(got)」")
}

// 已经是半角的原样保留（幂等）
for s in [",", ".", ";", ":", "?", "!", "(", ")", "[", "]", "<", ">", "\"", "'"] {
    let got = Punctuation.halfWidth(s)
    check(got == s, "半角「\(s)」不应被改动，实际「\(got)」")
}

// 汉字与字母不动，只动标点
check(Punctuation.halfWidth("你好，world。") == "你好,world.",
      "混排：只转标点，汉字与字母不动")
check(Punctuation.halfWidth("测试；abc！") == "测试;abc!",
      "混排：分号与感叹号")

// 空串与纯字母
check(Punctuation.halfWidth("") == "", "空串保持空串")
check(Punctuation.halfWidth("hello") == "hello", "纯字母不变")

// 数字与常见英文标点组合（英文模式的实际输入形态）
check(Punctuation.halfWidth("a，b、c；d：e") == "a,b,c;d:e",
      "多个全角标点连续出现")

print("punctuation: \(cases.count + 14 + 6) pass")
