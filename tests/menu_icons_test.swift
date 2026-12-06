// 输入法菜单图标：尺寸、模板标记、两态不同。图标是画出来的位图，
// 菜单要装进系统才看得到，所以把可断言的部分放在这里。
import Cocoa

let app = NSApplication.shared

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

// ① 齿轮：SF Symbol 画进 16×16 画布，模板渲染
if let gear = MenuIcons.settings() {
    check(gear.size == NSSize(width: 16, height: 16), "设置图标是 16×16（实际 \(gear.size)）")
    check(gear.isTemplate, "设置图标是模板图（菜单深浅色自动对色）")
    check(gear.tiffRepresentation?.isEmpty == false, "设置图标画得出像素")
} else {
    failed.append("设置图标为 nil（gearshape 符号不可用）")
}

// ② 语言：两种状态各自 16×16、模板、且画面不同
let toEnglish = MenuIcons.language(english: false)   // 当前中文 → 画「英」
let toChinese = MenuIcons.language(english: true)    // 当前英文 → 画「中」
check(toEnglish.size == NSSize(width: 16, height: 16), "「英」图标是 16×16")
check(toChinese.size == NSSize(width: 16, height: 16), "「中」图标是 16×16")
check(toEnglish.isTemplate && toChinese.isTemplate, "语言图标是模板图")
check(toEnglish.tiffRepresentation != toChinese.tiffRepresentation, "「英」与「中」不是同一张图")

// ③ 两个图标不同宽高比也不能被拉伸：画布尺寸固定，内容等比居中
let gearBox = MenuIcons.settings()?.size ?? .zero
check(gearBox == MenuIcons.box, "画布尺寸取自 MenuIcons.box，两行文字才不会参差")

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("menu icons: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("menu icons: \(passed)/\(passed) pass")
