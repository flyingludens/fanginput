import Cocoa

/// 输入法菜单（点菜单栏输入法图标展开的那两个条目）的图标。
///
/// 单独抽出来是为了能离线验：图标是画出来的位图，菜单本身要装进系统才看得到，
/// 抽出来后测试可以直接断言尺寸、模板标记与两态不同。
enum MenuIcons {
    /// 菜单图标的画布。所有图标统一 16×16 并按比例居中，
    /// 否则 SF Symbols 原生尺寸不一（gearshape 16×16、keyboard 19×13），两行文字会参差。
    static let box = NSSize(width: 16, height: 16)

    /// 「小方输入法 设置…」的齿轮
    static func settings() -> NSImage? {
        symbol("gearshape", description: "设置")
    }

    /// 中英切换：画的是「要去的那一边」——当前英文就画「中」，当前中文就画「英」。
    /// 不用 SF Symbols：符号库里 `character` 画出来是个 A，放在「切换到中文」上会误导。
    static func language(english: Bool) -> NSImage {
        letter(english ? "中" : "英")
    }

    // MARK: - 画

    private static func symbol(_ name: String, description: String) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: description) else {
            return nil
        }
        let scale = min(box.width / base.size.width, box.height / base.size.height)
        let image = NSImage(size: box, flipped: false) { rect in
            let size = NSSize(width: base.size.width * scale, height: base.size.height * scale)
            base.draw(in: NSRect(x: (rect.width - size.width) / 2,
                                 y: (rect.height - size.height) / 2,
                                 width: size.width, height: size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func letter(_ text: String) -> NSImage {
        let image = NSImage(size: box, flipped: false) { rect in
            let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            let attributed = NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: NSColor.black,
            ])
            let bounds = attributed.size()
            attributed.draw(at: NSPoint(x: (rect.width - bounds.width) / 2,
                                        y: (rect.height - bounds.height) / 2 + 0.5))
            return true
        }
        image.isTemplate = true
        return image
    }
}
