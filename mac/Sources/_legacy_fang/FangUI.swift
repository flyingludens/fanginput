import Cocoa

/// 页面/表单的共享原语：分区标题、分组卡片、字段行、动作行、可点行、带内边距输入框、滚动容器。
/// 设置页与模型配置页都从这里取，样式只有一处定义。
enum FangUI {
    /// 分区标题：小号、较重、次级墨色，位于分组卡上方
    static func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Fang.font(Fang.Text.sm, Fang.Weight.strong)
        label.textColor = Fang.inkSecondary
        return label
    }

    /// 分组卡片：surface 填充 + 发丝描边 + 圆角，行间一根发丝线。相当于系统设置的“分组框”。
    static func groupCard(_ rows: [NSView]) -> NSView {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.backgroundColor = Fang.surface.cgColor
        card.layer?.borderColor = Fang.inkEdge.cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = Fang.radiusMD
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true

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
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        return card
    }

    /// 分组卡容器：外部自填内容（列表行是动态的，调用方自己排）
    static func groupCardContaining(_ content: NSView) -> NSView {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.backgroundColor = Fang.surface.cgColor
        card.layer?.borderColor = Fang.inkEdge.cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = Fang.radiusMD
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        return card
    }

    /// 动作行：等宽容器，按钮从左到右紧挨、整体贴右
    static func actionsRow(_ buttons: [NSButton]) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM + Fang.space8).isActive = true
        var previous: NSButton?
        for button in buttons {
            button.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(button)
            button.centerYAnchor.constraint(equalTo: row.centerYAnchor).isActive = true
            if let previous {
                button.leadingAnchor.constraint(equalTo: previous.trailingAnchor,
                                                constant: Fang.space12).isActive = true
            }
            previous = button
        }
        previous?.trailingAnchor.constraint(equalTo: row.trailingAnchor,
                                            constant: -Fang.space12).isActive = true
        return row
    }

    /// 竖向滚动：内容变多 / 窗口缩小时可滚，不裁切。
    static func scrollView(document: NSView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        return scroll
    }

    /// 容器 + 内嵌滚动：窗口 contentView 用这个容器，避免窗口被 Auto Layout 按内容拟合宽度缩窄。
    static func scrollContainer(document: NSView) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = Fang.bg.cgColor
        // 用 frame + autoresizing 把滚动视图铺满容器，别让容器的 Auto Layout 反过来驱动窗口尺寸
        container.translatesAutoresizingMaskIntoConstraints = true
        let scroll = scrollView(document: document)
        scroll.translatesAutoresizingMaskIntoConstraints = true
        scroll.frame = container.bounds
        scroll.autoresizingMask = [.width, .height]
        container.addSubview(scroll)
        return container
    }

    /// 表单行：标签在左，控件**左对齐到固定标签列**（同一表单内所有控件同一起始边，宽度收敛）。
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
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: Fang.space12),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: row.leadingAnchor,
                                            constant: Fang.labelColumnWidth),
            // 所有控件从同一条边开始
            control.leadingAnchor.constraint(equalTo: row.leadingAnchor,
                                             constant: Fang.labelColumnWidth + Fang.space12),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: width),
            control.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor,
                                               constant: -Fang.space12),
        ])
        return row
    }

    /// 可点行：标题在左，右侧可带箭头或标签；可表示导航行或列表选中行。
    static func navRow(_ title: String, target: AnyObject?, action: Selector) -> FangRow {
        FangRow(title: title, accessory: .chevron, selected: false, target: target, action: action)
    }

    static func selectRow(_ title: String, tag: String, selected: Bool,
                          target: AnyObject?, action: Selector) -> FangRow {
        FangRow(title: title, accessory: .text(tag), selected: selected, target: target, action: action)
    }
}

/// 通用可点行：自绘标题 + 右侧箭头/标签，支持悬停与选中填充。
final class FangRow: NSControl {
    enum Accessory { case chevron, text(String), none }

    private let title: String
    private let accessory: Accessory
    var selected: Bool { didSet { needsDisplay = true } }
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    init(title: String, accessory: Accessory, selected: Bool,
         target: AnyObject?, action: Selector?) {
        self.title = title
        self.accessory = accessory
        self.selected = selected
        super.init(frame: .zero)
        self.target = target
        self.action = action
        wantsLayer = true
        focusRingType = .none
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Fang.rowHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        if selected { Fang.selectedFill.setFill(); bounds.fill() }
        else if hovered { Fang.hoverFill.setFill(); bounds.fill() }

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: Fang.font(Fang.Text.md, Fang.Weight.normal),
            .foregroundColor: Fang.inkPrimary,
        ]
        let size = (title as NSString).size(withAttributes: labelAttrs)
        (title as NSString).draw(at: NSPoint(x: Fang.space12, y: (bounds.height - size.height) / 2),
                                 withAttributes: labelAttrs)

        switch accessory {
        case .chevron:
            let path = NSBezierPath()
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            let cx = bounds.maxX - Fang.space12 - 2
            let cy = bounds.midY
            path.move(to: NSPoint(x: cx - 2, y: cy + 4))
            path.line(to: NSPoint(x: cx + 2, y: cy))
            path.line(to: NSPoint(x: cx - 2, y: cy - 4))
            Fang.inkTertiary.setStroke()
            path.stroke()
        case .text(let tag):
            guard !tag.isEmpty else { return }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: Fang.font(Fang.Text.sm, Fang.Weight.normal),
                .foregroundColor: Fang.inkTertiary,
            ]
            let ts = (tag as NSString).size(withAttributes: attrs)
            (tag as NSString).draw(at: NSPoint(x: bounds.maxX - Fang.space12 - ts.width,
                                               y: (bounds.height - ts.height) / 2),
                                   withAttributes: attrs)
        case .none:
            break
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { sendAction(action, to: target) }
}

/// 带内边距的输入框：surface-high 填充 + 圆角，文本左右各留 8pt。
/// 内层 NSTextField 关掉系统焦点环，改由容器自绘一圈 accent 焦点边——系统环在本色板上
/// 常被设成透明，用户看不出哪个框在编辑。
final class FangField: NSView, NSTextFieldDelegate {
    let field: NSTextField
    private var focused = false

    init(secure: Bool) {
        field = secure ? NSSecureTextField() : NSTextField()
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Fang.surfaceHigh.cgColor
        layer?.cornerRadius = Fang.radiusSM
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0
        heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        field.textColor = Fang.inkPrimary
        field.translatesAutoresizingMaskIntoConstraints = false
        field.delegate = self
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

    /// 焦点环：编辑中描一圈 accent 边，离开撤掉
    func controlTextDidBeginEditing(_ obj: Notification) { setFocused(true) }
    func controlTextDidEndEditing(_ obj: Notification) { setFocused(false) }

    private func setFocused(_ on: Bool) {
        guard on != focused else { return }
        focused = on
        layer?.borderWidth = on ? 1 : 0
        layer?.borderColor = on ? Fang.accent.cgColor : NSColor.clear.cgColor
    }
}
