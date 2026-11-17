import Cocoa

/// 页面/表单的共享原语：分区标题、行组、动作行、字段行、带内边距的输入框。
/// 设置页与模型配置页都用这一套，避免两处各写一份、样式漂移。
enum FangUI {
    /// 分区标题：sm / tertiary，位于行组上方（页面标题在窗口标题栏，正文不重复）
    static func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Fang.font(Fang.Text.sm, Fang.Weight.medium)
        label.textColor = Fang.inkTertiary
        return label
    }

    /// 行组：无外层卡片/表格，只在行间画发丝线
    static func rowsContainer(_ rows: [NSView]) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = Fang.hairline()
                stack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    /// 动作行：等宽容器，按钮从左到右紧挨、整体贴右
    static func actionsRow(_ buttons: [NSButton]) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        var previous: NSButton?
        for button in buttons {
            button.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(button)
            button.centerYAnchor.constraint(equalTo: row.centerYAnchor).isActive = true
            if let previous {
                button.leadingAnchor.constraint(equalTo: previous.trailingAnchor,
                                                constant: Fang.space8).isActive = true
            }
            previous = button
        }
        previous?.trailingAnchor.constraint(equalTo: row.trailingAnchor).isActive = true
        return row
    }

    /// 把页面内容放进竖向滚动视图：内容变多 / 窗口缩小时可滚动，不裁切。
    static func scrollView(document: NSView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        document.translatesAutoresizingMaskIntoConstraints = false
        // 先把 document 挂进滚动视图的层级，再加约束——否则锚点没有共同祖先会抛异常
        scroll.documentView = document
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        return scroll
    }

    /// 表单行：标签在左、控件靠右，控件固定宽（不撑满整行），行高固定
    static func fieldRow(_ title: String, control: NSView,
                         width: CGFloat = Fang.fieldWidth) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: title)
        label.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        label.textColor = Fang.inkSecondary
        label.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)
        row.addSubview(control)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: width),
        ])
        return row
    }
}

/// 带内边距的输入框：surface 填充 + 圆角，文本左右各留 8pt（原生无边框字段没有内边距，文字会贴边）。
final class FangField: NSView {
    let field: NSTextField

    init(secure: Bool) {
        field = secure ? NSSecureTextField() : NSTextField()
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Fang.surfaceHigh.cgColor
        layer?.cornerRadius = Fang.radiusSM
        layer?.cornerCurve = .continuous
        heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        field.textColor = Fang.inkPrimary
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Fang.space8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Fang.space8),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var stringValue: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }
}
