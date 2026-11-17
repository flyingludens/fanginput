import Cocoa

/// 自绘下拉：不用 NSPopUpButton / NSMenu。
///
/// 控件本体画成一个固定宽的井（surface 填充 + 右侧小箭头），点开后在下方浮出一个
/// 自绘的选项列表面板（同一套 surface/描边/圆角，选项行自绘 hover/选中态）。对应
/// fang-style 的 `.fang-dropdown`：原生下拉的选项列表画在系统弹层里、不理会面板叠放
/// 次序、还会被裁切，所以自己画。
final class FangDropdown: NSView {
    /// 选项文案
    var items: [String] = [] { didSet { clampSelection(); invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// 没有选项时显示的占位
    var placeholder: String = "未配置"
    /// 当前选中项（越界自动收敛）
    var selectedIndex: Int = 0 { didSet { needsDisplay = true } }
    /// 选中回调（-1 表示无选项）
    var onSelect: ((Int) -> Void)?

    private let listPanel = NSPanel(contentRect: .zero,
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
    private let listBody = NSView()
    private let listStack = NSStackView()
    private var isOpen = false
    /// 键盘高亮所在行（打开面板时从当前选中项起算），↑↓ 移它、回车落它、Esc 撤离
    private var highlighted = 0
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Fang.radiusSM
        layer?.backgroundColor = Fang.surface.cgColor
        layer?.borderWidth = 0
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        setupPanel()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        // 宽度按内容收敛：最宽选项 + 左右内边距 + 箭头，夹在 [96, 320]；不拿长条显示几个字。
        let font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        let texts = items.isEmpty ? [placeholder] : items
        let maxText = texts.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let width = min(max(maxText + Fang.space12 * 2 + Fang.space16, Fang.space24 * 4), Fang.fieldWidthWide)
        return NSSize(width: width, height: Fang.btnHeightSM)
    }

    private func setupPanel() {
        listPanel.level = .popUpMenu
        listPanel.isOpaque = false
        listPanel.backgroundColor = .clear
        listPanel.hasShadow = true
        listPanel.hidesOnDeactivate = false
        listPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        listBody.wantsLayer = true
        listBody.layer?.backgroundColor = Fang.surfaceHigh.cgColor
        listBody.layer?.borderColor = Fang.inkEdge.cgColor
        listBody.layer?.borderWidth = 1
        listBody.layer?.cornerRadius = Fang.radiusMD
        listBody.layer?.cornerCurve = .continuous

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 0
        listStack.translatesAutoresizingMaskIntoConstraints = false
        listBody.addSubview(listStack)
        NSLayoutConstraint.activate([
            listStack.topAnchor.constraint(equalTo: listBody.topAnchor, constant: Fang.space4),
            listStack.bottomAnchor.constraint(equalTo: listBody.bottomAnchor, constant: -Fang.space4),
            listStack.leadingAnchor.constraint(equalTo: listBody.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: listBody.trailingAnchor),
        ])
        listPanel.contentView = listBody
    }

    private func clampSelection() {
        if items.isEmpty { selectedIndex = 0 }
        else { selectedIndex = min(max(selectedIndex, 0), items.count - 1) }
    }

    /// 供外部设置选中项并按需回调
    func select(_ index: Int, notify: Bool) {
        selectedIndex = index
        if notify { onSelect?(selectedIndex) }
    }

    // MARK: - 绘制控件本体

    override func draw(_ dirtyRect: NSRect) {
        let title = items.isEmpty ? placeholder : items[min(selectedIndex, items.count - 1)]
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Fang.font(Fang.Text.md, Fang.Weight.normal),
            .foregroundColor: items.isEmpty ? Fang.inkTertiary : Fang.inkPrimary,
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: Fang.space12, y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
        // 右侧小箭头（向下）
        let chevron = NSBezierPath()
        let cx = bounds.maxX - Fang.space12
        let cy = bounds.midY
        chevron.lineWidth = 1.5
        chevron.lineCapStyle = .round
        chevron.move(to: NSPoint(x: cx - 4, y: cy + 2))
        chevron.line(to: NSPoint(x: cx, y: cy - 2))
        chevron.line(to: NSPoint(x: cx + 4, y: cy + 2))
        Fang.inkTertiary.setStroke()
        chevron.stroke()
    }

    // MARK: - 打开 / 关闭

    override func mouseDown(with event: NSEvent) {
        isOpen ? close() : open()
    }

    private func open() {
        guard !items.isEmpty else { return }
        highlighted = min(max(selectedIndex, 0), items.count - 1)
        rebuildRows()
        positionPanel()
        listPanel.orderFrontRegardless()
        isOpen = true
        setRing(true)

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            guard let self, self.isOpen else { return event }
            if event.type == .keyDown {
                switch event.keyCode {
                case 53:                                     // Esc
                    self.close(); return nil
                case 125:                                    // ↓
                    self.moveHighlight(1); return nil
                case 126:                                    // ↑
                    self.moveHighlight(-1); return nil
                case 36, 76:                                 // Enter / 小键盘 Enter
                    self.commitHighlighted(); return nil
                default:
                    return event
                }
            }
            guard let win = event.window else { self.close(); return event }
            let point = win.convertPoint(toScreen: event.locationInWindow)
            if self.listPanel.frame.contains(point) { return event }       // 交给选项行
            if self.screenRect().contains(point) { self.close(); return nil } // 点控件本身
            self.close()
            return event
        }
        if let win = window {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: win, queue: .main) { [weak self] _ in
                self?.close()
            }
        }
    }

    private func close() {
        guard isOpen else { return }
        isOpen = false
        setRing(false)
        listPanel.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver); self.resignObserver = nil }
    }

    /// 打开时描一圈 accent 焦点边，关闭撤掉
    private func setRing(_ on: Bool) {
        layer?.borderWidth = on ? 1 : 0
        layer?.borderColor = on ? Fang.accent.cgColor : NSColor.clear.cgColor
    }

    private func screenRect() -> NSRect {
        guard let win = window else { return .zero }
        return win.convertToScreen(convert(bounds, to: nil))
    }

    private func rebuildRows() {
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, title) in items.enumerated() {
            let row = DropdownRow(title: title, index: i,
                                  selected: i == selectedIndex,
                                  highlighted: i == highlighted)
            row.onPick = { [weak self] idx in
                guard let self else { return }
                self.selectedIndex = idx
                self.onSelect?(idx)
                self.close()
            }
            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            row.heightAnchor.constraint(equalToConstant: Fang.btnHeightLG).isActive = true
        }
    }

    /// 键盘上下移动高亮行（不回绕，到顶/底停住）
    private func moveHighlight(_ delta: Int) {
        let next = min(max(highlighted + delta, 0), items.count - 1)
        guard next != highlighted else { return }
        highlighted = next
        rebuildRows()
    }

    /// 回车落到高亮行：选中并回调、关闭
    private func commitHighlighted() {
        guard highlighted >= 0, highlighted < items.count else { close(); return }
        selectedIndex = highlighted
        onSelect?(highlighted)
        close()
    }

    private func positionPanel() {
        let rowH = Fang.btnHeightLG
        let maxText = items.map { ($0 as NSString).size(withAttributes: [.font: Fang.font(Fang.Text.md, Fang.Weight.normal)]).width }.max() ?? 0
        let width = min(max(bounds.width, maxText + Fang.space12 * 2), Fang.fieldWidthWide)
        let height = CGFloat(items.count) * rowH + Fang.space4 * 2 + 2
        listPanel.setContentSize(NSSize(width: width, height: height))

        let anchor = screenRect()
        var x = anchor.minX
        var y = anchor.minY - height - 4
        let screen = window?.screen ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            if y < vf.minY { y = anchor.maxY + 4 }
            x = min(max(x, vf.minX + 4), vf.maxX - width - 4)
            y = min(max(y, vf.minY + 4), vf.maxY - height - 4)
        }
        listPanel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

/// 下拉里的一行选项：自绘 hover / 选中填充与文字；键盘高亮带一圈 accent 内边。
private final class DropdownRow: NSView {
    private let title: String
    private let index: Int
    private let selected: Bool
    private let highlighted: Bool
    private var hovered = false { didSet { needsDisplay = true } }
    var onPick: ((Int) -> Void)?
    private var tracking: NSTrackingArea?

    init(title: String, index: Int, selected: Bool, highlighted: Bool) {
        self.title = title
        self.index = index
        self.selected = selected
        self.highlighted = highlighted
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        if selected { Fang.selectedFill.setFill(); bounds.fill() }
        else if highlighted { Fang.selectedFill.setFill(); bounds.fill() }
        else if hovered { Fang.hoverFill.setFill(); bounds.fill() }

        if highlighted {
            let ring = bounds.insetBy(dx: 1, dy: 1)
            let p = NSBezierPath(roundedRect: ring, xRadius: Fang.radiusXS, yRadius: Fang.radiusXS)
            p.lineWidth = 1
            Fang.accent.setStroke()
            p.stroke()
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Fang.font(Fang.Text.md, selected ? Fang.Weight.strong : Fang.Weight.normal),
            .foregroundColor: selected ? Fang.inkPrimary : Fang.inkSecondary,
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: Fang.space12, y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDown(with event: NSEvent) { onPick?(index) }
}
