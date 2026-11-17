import Cocoa

/// Material 3 控件（AppKit 手写移植）。
///
/// 这些不是官方源码（官方是 Web Components），而是照 M3 规格在 AppKit 里重画的等价物：
/// 形状、状态层、字阶、色彩全部读 `M3` 令牌（与 Web 版同源）。对控件的外观负责：
///  - 等形状：按钮 pill、输入框 medium 圆角、卡片 large 圆角
///  - 状态层：hover 8% / pressed 10%（M3 state layer），叠在容器色上
///  - 字阶：标签用 label-large，正文用 body-large，均带行高
enum Material {
    /// 把 M3 state layer（当前墨色 @ 透明度）叠到基色上
    static func overlay(_ base: NSColor, _ tint: NSColor, _ opacity: CGFloat) -> NSColor {
        guard let b = base.usingColorSpace(.sRGB), let t = tint.usingColorSpace(.sRGB) else { return base }
        return NSColor(srgbRed: b.redComponent + (t.redComponent - b.redComponent) * opacity,
                       green: b.greenComponent + (t.greenComponent - b.greenComponent) * opacity,
                       blue: b.blueComponent + (t.blueComponent - b.blueComponent) * opacity,
                       alpha: 1)
    }
}

// MARK: - M3 按钮

/// M3 按钮变体。filled / tonal / outlined / text / elevated 对应 M3 五种。
enum M3ButtonVariant { case filled, tonal, outlined, text, elevated }

/// 照 M3 规格重画的按钮：pill 形状、40 高、state layer、字阶 label-large。
final class M3Button: NSControl {
    private let variant: M3ButtonVariant
    private let label: String
    private var tracking: NSTrackingArea?
    private var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    init(title: String, variant: M3ButtonVariant = .filled,
         target: AnyObject?, action: Selector?) {
        self.variant = variant
        self.label = title
        super.init(frame: .zero)
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: FangStyle.Metric.buttonHeight).isActive = true
        focusRingType = .none
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let ts = M3.Typescale.labelLarge
        let w = (label as NSString).size(withAttributes: [.font: FangStyle.font(ts)]).width
        // M3 按钮左右内边距 24，最小宽度 40（或 pill 两端圆弧需要的空间）
        return NSSize(width: max(FangStyle.Metric.buttonHeight, w + 48), height: FangStyle.Metric.buttonHeight)
    }

    /// 容器底色（hover/pressed 时为 state layer 上的色）与前景色
    private func colors() -> (fill: NSColor, ink: NSColor, border: NSColor?) {
        let c = M3.Color.self
        switch variant {
        case .filled:
            var fill = c.primary
            if hovered { fill = Material.overlay(fill, c.onPrimary, FangStyle.Metric.hoverOpacity) }
            if pressed { fill = Material.overlay(fill, c.onPrimary, FangStyle.Metric.pressedOpacity) }
            return (fill, c.onPrimary, nil)
        case .tonal:
            var fill = c.secondaryContainer
            if hovered { fill = Material.overlay(fill, c.onSecondaryContainer, FangStyle.Metric.hoverOpacity) }
            if pressed { fill = Material.overlay(fill, c.onSecondaryContainer, FangStyle.Metric.pressedOpacity) }
            return (fill, c.onSecondaryContainer, nil)
        case .elevated:
            var fill = c.surfaceContainerLow
            if hovered { fill = Material.overlay(fill, c.primary, FangStyle.Metric.hoverOpacity) }
            if pressed { fill = Material.overlay(fill, c.primary, FangStyle.Metric.pressedOpacity) }
            return (fill, c.primary, nil)
        case .outlined:
            var fill = NSColor.clear
            if hovered { fill = Material.overlay(c.surface, c.primary, FangStyle.Metric.hoverOpacity) }
            if pressed { fill = Material.overlay(c.surface, c.primary, FangStyle.Metric.pressedOpacity) }
            return (fill, c.primary, c.outline)
        case .text:
            var fill = NSColor.clear
            if hovered { fill = Material.overlay(c.surface, c.primary, FangStyle.Metric.hoverOpacity) }
            if pressed { fill = Material.overlay(c.surface, c.primary, FangStyle.Metric.pressedOpacity) }
            return (fill, c.primary, nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let (fill, ink, border) = colors()
        let path = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        fill.setFill()
        path.fill()
        if let border {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        let ts = M3.Typescale.labelLarge
        let attrs: [NSAttributedString.Key: Any] = [.font: FangStyle.font(ts), .foregroundColor: ink]
        let size = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2,
                                             y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(a); tracking = a
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false; pressed = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        let wasPressed = pressed
        pressed = false
        if wasPressed, bounds.contains(convert(event.locationInWindow, from: nil)) {
            sendAction(action, to: target)
        }
    }
}

// MARK: - M3 开关

/// M3 开关（复选语义）。轨道 52×32，选中填 primary，滑块 24。照 M3 switch 规格手写。
final class M3Switch: NSControl {
    var isOn = false { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: FangStyle.Metric.switchTrackWidth, height: FangStyle.Metric.switchTrackHeight) }
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let trackH = FangStyle.Metric.switchTrackHeight, trackW = FangStyle.Metric.switchTrackWidth
        let track = NSRect(x: 0, y: (bounds.height - trackH) / 2, width: trackW, height: trackH)
        let trackPath = NSBezierPath(roundedRect: track, xRadius: trackH / 2, yRadius: trackH / 2)
        // macOS 标准：on 轨道填强调色、off 轨道浅灰；滑块恒为白色（带轻微投影感的边）
        (isOn ? M3.Color.primary : M3.Color.surfaceContainerHighest).setFill()
        trackPath.fill()
        if !isOn {
            M3.Color.outline.setStroke(); trackPath.lineWidth = 1; trackPath.stroke()
        }
        let d: CGFloat = isOn ? FangStyle.Metric.switchHandleSelected : FangStyle.Metric.switchHandle
        let knobX = isOn ? track.maxX - d - FangStyle.Metric.switchInset : track.minX + FangStyle.Metric.switchInset
        let knob = NSRect(x: knobX, y: track.midY - d / 2, width: d, height: d)
        NSColor.white.setFill()
        let kp = NSBezierPath(ovalIn: knob); kp.fill()
        if !isOn {
            M3.Color.outline.withAlphaComponent(0.4).setStroke(); kp.lineWidth = 1; kp.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) { isOn.toggle(); sendAction(action, to: target) }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " { isOn.toggle(); sendAction(action, to: target) }
        else { super.keyDown(with: event) }
    }
}

// MARK: - M3 文本框

/// M3 outlined 文本框：surface 填充、outline 描边、聚焦时描边转 primary 并加粗。
/// 42 高、左右 16 内边距、圆角 small。
final class M3TextField: NSView, NSTextFieldDelegate {
    let field: NSTextField
    private let placeholder: String
    private var focused = false { didSet { needsDisplay = true } }
    private var hovered = false { didSet { needsDisplay = true } }

    init(placeholder: String = "", secure: Bool = false) {
        self.placeholder = placeholder
        field = secure ? NSSecureTextField() : NSTextField()
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = M3.Shape.extraSmall
        heightAnchor.constraint(equalToConstant: FangStyle.Metric.fieldHeight).isActive = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = FangStyle.font(M3.Typescale.bodyLarge)
        field.textColor = M3.Color.onSurface
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: FangStyle.font(M3.Typescale.bodyLarge), .foregroundColor: M3.Color.onSurfaceVariant,
        ])
        field.translatesAutoresizingMaskIntoConstraints = false
        field.delegate = self
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: FangStyle.Metric.fieldPaddingH),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -FangStyle.Metric.fieldPaddingH),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    var stringValue: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    func controlTextDidBeginEditing(_ obj: Notification) { focused = true }
    func controlTextDidEndEditing(_ obj: Notification) { focused = false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(a)
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        // 底色：surface-container-highest（M3 outlined 字段常用）
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                xRadius: M3.Shape.extraSmall, yRadius: M3.Shape.extraSmall)
        M3.Color.surfaceContainerHigh.setFill()
        path.fill()
        // 描边：未聚焦 outline，聚焦 primary 且更粗；hover 稍亮
        let borderColor = focused ? M3.Color.primary : (hovered ? M3.Color.onSurface : M3.Color.outline)
        borderColor.setStroke()
        path.lineWidth = focused ? FangStyle.Metric.outlineWidthFocused : FangStyle.Metric.outlineWidth
        path.stroke()
    }
}

// MARK: - M3 布局组合件（照 M3 规格：分组卡 = surface-container + large 圆角 + outline-variant 描边）

enum M3UI {
    /// 分区标题：M3 title-small，on-surface-variant
    static func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        let ts = M3.Typescale.titleSmall
        label.font = FangStyle.font(ts)
        label.textColor = M3.Color.onSurfaceVariant
        return label
    }

    /// 分组卡：M3 surface-container + outline-variant 描边 + large 圆角，行间 1px 分隔线
    static func groupCard(_ rows: [NSView]) -> NSView {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.backgroundColor = M3.Color.surfaceContainer.cgColor
        card.layer?.borderColor = M3.Color.outlineVariant.withAlphaComponent(0.6).cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = M3.Shape.large
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = NSView()
                line.wantsLayer = true
                line.layer?.backgroundColor = M3.Color.outlineVariant.withAlphaComponent(0.5).cgColor
                line.translatesAutoresizingMaskIntoConstraints = false
                line.heightAnchor.constraint(equalToConstant: FangStyle.Metric.outlineWidth).isActive = true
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

    /// 可点行：M3 list-item 规格——56 高、标题左、尾部可带箭头/标签、hover 状态层。
    static func listRow(_ title: String, trailing: String? = nil, chevron: Bool = false,
                        target: AnyObject?, action: Selector) -> M3ListRow {
        M3ListRow(title: title, trailing: trailing, chevron: chevron, target: target, action: action)
    }
}

/// M3 列表行（自绘 hover 状态层）。
final class M3ListRow: NSControl {
    private let title: String
    private let trailing: String?
    private let chevron: Bool
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    init(title: String, trailing: String?, chevron: Bool, target: AnyObject?, action: Selector?) {
        self.title = title
        self.trailing = trailing
        self.chevron = chevron
        super.init(frame: .zero)
        self.target = target
        self.action = action
        wantsLayer = true
        focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: FangStyle.Metric.settingsRowHeight) }

    override func draw(_ dirtyRect: NSRect) {
        if hovered {
            M3.Color.onSurface.withAlphaComponent(FangStyle.Metric.hoverOpacity).setFill()
            bounds.fill()
        }
        let ts = M3.Typescale.bodyLarge
        let attrs: [NSAttributedString.Key: Any] = [.font: FangStyle.font(ts), .foregroundColor: M3.Color.onSurface]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: FangStyle.Metric.fieldPaddingH, y: (bounds.height - size.height) / 2), withAttributes: attrs)

        var rightX = bounds.maxX - FangStyle.Metric.fieldPaddingH
        if chevron {
            let p = NSBezierPath()
            p.lineWidth = 1.5; p.lineCapStyle = .round
            let cx = rightX - 2, cy = bounds.midY
            p.move(to: NSPoint(x: cx - 4, y: cy + 5))
            p.line(to: NSPoint(x: cx + 2, y: cy))
            p.line(to: NSPoint(x: cx - 4, y: cy - 5))
            M3.Color.onSurfaceVariant.setStroke(); p.stroke()
            rightX -= FangStyle.Metric.settingsIconSize
        }
        if let trailing, !trailing.isEmpty {
            let tsAttrs: [NSAttributedString.Key: Any] = [
                .font: FangStyle.font(M3.Typescale.labelMedium), .foregroundColor: M3.Color.onSurfaceVariant,
            ]
            let tsize = (trailing as NSString).size(withAttributes: tsAttrs)
            (trailing as NSString).draw(at: NSPoint(x: rightX - tsize.width, y: (bounds.height - tsize.height) / 2),
                                        withAttributes: tsAttrs)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(a); tracking = a
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { sendAction(action, to: target) }
}

// MARK: - M3 下拉（exposed dropdown，照 M3 outlined select 手写：surface 底 + outline 描边 + 尾部箭头 + NSMenu 选项）

final class M3Dropdown: NSView {
    var items: [String] = [] { didSet { rebuildMenu(); needsDisplay = true } }
    var placeholder: String = "未配置"
    var selectedIndex: Int = 0 { didSet { needsDisplay = true } }
    var onSelect: ((Int) -> Void)?

    private let button = NSButton()
    private let popup = NSMenu()
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = M3.Shape.extraSmall
        heightAnchor.constraint(equalToConstant: FangStyle.Metric.fieldHeight).isActive = true

        button.isBordered = false
        button.title = ""
        button.target = self
        button.action = #selector(showMenu)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let font = FangStyle.font(M3.Typescale.bodyLarge)
        let texts = items.isEmpty ? [placeholder] : items
        let w = texts.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return NSSize(width: max(FangStyle.Metric.controlWidth, w + FangStyle.Metric.spacing24 * 2 + FangStyle.Metric.spacing8), height: FangStyle.Metric.fieldHeight)
    }

    private func rebuildMenu() {
        popup.removeAllItems()
        for (i, title) in items.enumerated() {
            let mi = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            mi.target = self
            mi.tag = i
            mi.state = (i == selectedIndex) ? .on : .off
            popup.addItem(mi)
        }
    }

    @objc private func showMenu() {
        rebuildMenu()
        popup.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }
    @objc private func pick(_ sender: NSMenuItem) {
        selectedIndex = sender.tag
        onSelect?(sender.tag)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(a); tracking = a
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                xRadius: M3.Shape.extraSmall, yRadius: M3.Shape.extraSmall)
        M3.Color.surfaceContainerHigh.setFill(); path.fill()
        (hovered ? M3.Color.onSurface : M3.Color.outline).setStroke(); path.lineWidth = 1; path.stroke()

        let text = items.isEmpty ? placeholder : items[min(selectedIndex, max(0, items.count - 1))]
        let ts = M3.Typescale.bodyLarge
        let attrs: [NSAttributedString.Key: Any] = [
            .font: FangStyle.font(ts),
            .foregroundColor: items.isEmpty ? M3.Color.onSurfaceVariant : M3.Color.onSurface,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: FangStyle.Metric.fieldPaddingH, y: (bounds.height - size.height) / 2), withAttributes: attrs)
        // 尾部下拉箭头
        let p = NSBezierPath()
        p.lineWidth = 1.5; p.lineCapStyle = .round
        let cx = bounds.maxX - FangStyle.Metric.fieldPaddingH, cy = bounds.midY
        p.move(to: NSPoint(x: cx - 5, y: cy + 2))
        p.line(to: NSPoint(x: cx, y: cy - 3))
        p.line(to: NSPoint(x: cx + 5, y: cy + 2))
        M3.Color.onSurfaceVariant.setStroke(); p.stroke()
    }
}

// MARK: - M3UI 补充：供 ModelConfigWindow 等复用的布局原语

extension M3UI {
    /// 发丝分隔线（outline-variant 低透明，1px）
    static func hairline() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = M3.Color.outlineVariant.withAlphaComponent(0.5).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: FangStyle.Metric.outlineWidth).isActive = true
        return v
    }

    /// 外部自填内容的分组卡（列表行动态排时用）
    static func groupCardContaining(_ content: NSView) -> NSView {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.backgroundColor = M3.Color.surfaceContainer.cgColor
        card.layer?.borderColor = M3.Color.outlineVariant.withAlphaComponent(0.6).cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = M3.Shape.large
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

    /// 选择行（列表里一条，可带状态标签）
    static func selectRow(_ title: String, tag: String, selected: Bool,
                          target: AnyObject?, action: Selector) -> M3ListRow {
        M3ListRow(title: title, trailing: tag.isEmpty ? nil : tag, chevron: false,
                  target: target, action: action)
    }

    /// 动作行：M3 排布——按钮贴右、间距 8
    static func actionsRow(_ buttons: [NSControl]) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: FangStyle.Metric.touchTarget).isActive = true
        var previous: NSControl?
        for button in buttons {
            button.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(button)
            button.centerYAnchor.constraint(equalTo: row.centerYAnchor).isActive = true
            if let previous {
                button.leadingAnchor.constraint(equalTo: previous.trailingAnchor,
                                                constant: FangStyle.Metric.spacing8).isActive = true
            }
            previous = button
        }
        previous?.trailingAnchor.constraint(equalTo: row.trailingAnchor).isActive = true
        return row
    }

    /// 表单字段行：标签左（固定列）、控件跟随其后左对齐。M3 表单密度。
    static func fieldRow(_ title: String, control: NSView, width: CGFloat = FangStyle.Metric.fieldWidth) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: title)
        label.font = FangStyle.font(M3.Typescale.bodyLarge)
        label.textColor = M3.Color.onSurfaceVariant
        label.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)
        row.addSubview(control)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: FangStyle.Metric.fieldHeight + FangStyle.Metric.spacing8 * 2),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: FangStyle.Metric.spacing16),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.widthAnchor.constraint(equalToConstant: FangStyle.Metric.labelColumnWidth),
            control.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: FangStyle.Metric.spacing8),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: width),
        ])
        return row
    }
}
