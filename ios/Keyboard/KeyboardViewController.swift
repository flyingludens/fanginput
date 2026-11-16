/// iOS 键盘扩展入口 v4：输入层切到 librime（与 mac 端同一引擎）。
///
/// 交互模型与 mac/Sources/InputController.swift 完全同构：
///   按键 → processKey(keysym) → flushCommit（取上屏）→ refresh（取候选/预编辑）。
/// 未被 librime 消费的键回落到代理（原生删除/换行/字符）。
/// 九键 = wanxiang_t9 方案（librime select_schema），全键 = wanxiang。
/// 旧 Swift 引擎（PinyinEngine/Lexicon/Syllabary）已移除——用户明确要求与
/// 电脑端一致；词库数据由 tools/build_ios_rime_data.py 从同一份活配置组装。
import UIKit

final class KeyboardViewController: UIInputViewController {
    private var settings = SharedSettings.load()
    private let bridge = RimeBridge.shared()

    private var candidates: [String] = []
    private var chineseMode = true
    private var shiftOn = false
    private var symbolLayer = false
    private var markedActive = false   // mac 端教训：只清自己设过的 marked text
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    // MARK: - 视图

    private let compositionLabel = UILabel()
    private let candidateStack = UIStackView()
    private let candidateScroll = UIScrollView()
    private var modeButton: UIButton!
    private var spaceButton: UIButton!
    private var mainStack: UIStackView!

    override func viewDidLoad() {
        super.viewDidLoad()
        buildChrome()
        rebuildMainKeys()
        // librime 初始化 + 首启数据拷贝放后台；就绪前按键直插兜底
        Task.detached(priority: .userInitiated) { [bridge] in
            bridge.setup()
            await MainActor.run { [weak self] in self?.syncEngineState(); self?.refresh() }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let fresh = SharedSettings.load()
        let layoutChanged = fresh.t9Enabled != settings.t9Enabled
        settings = fresh
        if bridge.isReady() {
            syncEngineState()
            if layoutChanged { rebuildMainKeys() }
            refresh()
        }
    }

    /// 把设置同步进 librime 会话：模糊音、九键方案、中英
    private func syncEngineState() {
        bridge.setOption("fuzzy_enabled" as String, value: settings.fuzzyEnabled)
        bridge.selectSchema(settings.t9Enabled ? "wanxiang_t9" : "wanxiang")
        bridge.setOption("ascii_mode", value: !chineseMode)
    }

    // MARK: - 骨架（候选栏 + 主键区容器，主键区随布局重建）

    private func buildChrome() {
        view.backgroundColor = .secondarySystemBackground

        let root = UIStackView()
        root.axis = .vertical
        root.spacing = 7
        root.distribution = .fill
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)

        let topBar = UIView()
        topBar.backgroundColor = .secondarySystemBackground
        topBar.layer.cornerRadius = 8
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.heightAnchor.constraint(equalToConstant: 42).isActive = true

        compositionLabel.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        compositionLabel.textColor = .secondaryLabel
        compositionLabel.translatesAutoresizingMaskIntoConstraints = false

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false
        candidateStack.axis = .horizontal
        candidateStack.spacing = 2
        candidateStack.translatesAutoresizingMaskIntoConstraints = false

        // 1) 先装配层级，2) 再激活跨视图约束（共同祖先缺失会抛异常——两次闪退的教训）
        topBar.addSubview(compositionLabel)
        topBar.addSubview(candidateScroll)
        candidateScroll.addSubview(candidateStack)
        root.addArrangedSubview(topBar)

        mainStack = UIStackView()
        mainStack.axis = .vertical
        mainStack.spacing = 7
        mainStack.distribution = .fillEqually
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(mainStack)

        // 2) 层级齐了再统一激活跨视图约束（两次闪退的教训）
        NSLayoutConstraint.activate([
            candidateStack.topAnchor.constraint(equalTo: candidateScroll.topAnchor),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScroll.bottomAnchor),
            candidateStack.leadingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.leadingAnchor, constant: 6),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.trailingAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScroll.heightAnchor),
            candidateScroll.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 3),
            candidateScroll.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -3),
            candidateScroll.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -6),
            compositionLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            compositionLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            candidateScroll.leadingAnchor.constraint(equalTo: compositionLabel.trailingAnchor, constant: 8),
        ])

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -5),
            view.heightAnchor.constraint(equalToConstant: 252),
        ])
    }

    // MARK: - 主键区（全键 / 九键 / 符号层）

    private func rebuildMainKeys() {
        mainStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if symbolLayer {
            buildSymbolKeys()
        } else if settings.t9Enabled {
            buildT9Keys()
        } else {
            buildQwertyKeys()
        }
        refresh()
    }

    private func buildQwertyKeys() {
        mainStack.addArrangedSubview(letterRow("qwertyuiop"))
        mainStack.addArrangedSubview(letterRow("asdfghjkl", inset: 16))
        mainStack.addArrangedSubview(letterRow("zxcvbnm",
            leading: ("⇧", #selector(shiftTap), .function),
            trailing: ("⌫", #selector(backspace), .function)))
        mainStack.addArrangedSubview(systemBottomRow())
    }

    /// 底行按系统键盘结构：123 / 九全 / 中英 / 空格 / 回车（空格自动撑满剩余）
    private func systemBottomRow() -> UIStackView {
        let rowStack = UIStackView()
        rowStack.axis = .horizontal
        rowStack.spacing = 5
        rowStack.distribution = .fill
        func add(_ title: String, action: Selector, width: CGFloat) {
            let button = makeKey(title: title, sub: nil, style: .function, action: action)
            button.accessibilityIdentifier = title
            if title == "中" { modeButton = button }
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
            rowStack.addArrangedSubview(button)
        }
        add("123", action: #selector(toggle123), width: 46)
        add(settings.t9Enabled ? "全" : "九", action: #selector(toggleLayout), width: 44)
        add(chineseMode ? "中" : "英", action: #selector(toggleMode), width: 44)
        spaceButton = makeKey(title: "空格", sub: nil, style: .space, action: #selector(spaceKey))
        spaceButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spaceButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        rowStack.addArrangedSubview(spaceButton)
        add("回车", action: #selector(returnKey), width: 52)
        return rowStack
    }

    private func buildT9Keys() {
        let digits: [(String, String)] = [
            ("1", "，"), ("2", "abc"), ("3", "def"),
            ("4", "ghi"), ("5", "jkl"), ("6", "mno"),
            ("7", "pqrs"), ("8", "tuv"), ("9", "wxyz"),
        ]
        for chunk in stride(from: 0, to: digits.count, by: 3) {
            mainStack.addArrangedSubview(t9Row(Array(digits[chunk ..< min(chunk + 3, digits.count)])))
        }
        mainStack.addArrangedSubview(uniformRow([
            ("123", nil, #selector(toggle123), .function),
            (settings.t9Enabled ? "全" : "九", nil, #selector(toggleLayout), .function),
            (chineseMode ? "中" : "英", nil, #selector(toggleMode), .function),
            ("⌫", nil, #selector(backspace), .function),
            ("空格", nil, #selector(spaceKey), .space),
            ("回车", nil, #selector(returnKey), .function),
        ]))
    }

    /// 符号层（123 进入）：直插字符，不打断中文组合
    private func buildSymbolKeys() {
        let rows: [[String]] = [
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
            ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
            [".", ",", "?", "!", "'", "#"],
        ]
        for chars in rows {
            mainStack.addArrangedSubview(uniformRow(
                chars.map { ($0, nil, #selector(insertLiteral), .letter) }
            ))
        }
        mainStack.addArrangedSubview(uniformRow([
            ("ABC", nil, #selector(toggle123), .function),
            (settings.t9Enabled ? "全" : "九", nil, #selector(toggleLayout), .function),
            (chineseMode ? "中" : "英", nil, #selector(toggleMode), .function),
            ("⌫", nil, #selector(backspace), .function),
            ("空格", nil, #selector(spaceKey), .space),
            ("回车", nil, #selector(returnKey), .function),
        ]))
    }


    private func letterRow(_ letters: String, inset: CGFloat = 0,
                           leading: (String, Selector, KeyStyle)? = nil,
                           trailing: (String, Selector, KeyStyle)? = nil) -> UIStackView {
        var keys: [(String, String?, Selector, KeyStyle)] = []
        if let leading { keys.append((leading.0, nil, leading.1, leading.2)) }
        for ch in letters { keys.append((String(ch), nil, #selector(letterTap), .letter)) }
        if let trailing { keys.append((trailing.0, nil, trailing.1, trailing.2)) }
        let rowStack = uniformRow(keys)
        if inset > 0 {
            rowStack.isLayoutMarginsRelativeArrangement = true
            rowStack.layoutMargins = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        }
        return rowStack
    }

    private func t9Row(_ digits: [(String, String)]) -> UIStackView {
        uniformRow(digits.map { id, sub in
            (id, sub, #selector(digitTap), KeyStyle.letter)
        })
    }

    /// 一行等宽按键。id 存 accessibilityIdentifier 供动作取值。
    private func uniformRow(_ keys: [(title: String, sub: String?, action: Selector, style: KeyStyle)]) -> UIStackView {
        let rowStack = UIStackView()
        rowStack.axis = .horizontal
        rowStack.spacing = 5
        rowStack.distribution = .fillEqually
        for key in keys {
            let button = makeKey(title: key.title, sub: key.sub, style: key.style, action: key.action)
            button.accessibilityIdentifier = key.title
            if key.title == "中" { modeButton = button }
            rowStack.addArrangedSubview(button)
        }
        return rowStack
    }

    // MARK: - 按键工厂（Configuration：按压高亮 + 触感）

    private enum KeyStyle { case letter, function, space }

    private func makeKey(title: String, sub: String?, style: KeyStyle, action: Selector) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.subtitle = sub
        let normal: UIColor = style == .function ? .tertiarySystemFill : .systemBackground
        // 显式清掉默认背景：Configuration.plain 在新系统上自带玻璃/模糊层
        config.background = .clear()
        config.background.backgroundColor = normal
        config.titleAlignment = .center
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0)
        config.titleLineBreakMode = .byClipping
        let titleSize: CGFloat = style == .letter ? 21 : (title == "空格" ? 14 : 13)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: titleSize,
                                         weight: style == .letter ? .regular : .medium)
            return out
        }
        if let sub {
            config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = UIFont.systemFont(ofSize: 9)
                out.foregroundColor = UIColor.secondaryLabel
                return out
            }
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            self?.buzz()
        })
        button.configurationUpdateHandler = { [normal] button in
            button.configuration?.background.backgroundColor =
                button.isHighlighted ? .systemBlue : normal
            button.configuration?.baseForegroundColor =
                button.isHighlighted ? .white : .label
        }
        button.addTarget(self, action: action, for: .touchUpInside)
        button.layer.cornerRadius = 8
        button.layer.masksToBounds = true
        return button
    }

    // MARK: - 按键动作（全部转 librime keysym，与 mac 端同构）

    private func buzz() {
        guard settings.hapticsEnabled else { return }
        haptic.impactOccurred()
    }

    /// 发键给 librime：消费则取上屏/刷新；未消费返回 false 由调用方回落
    @discardableResult
    private func send(_ keysym: UInt16) -> Bool {
        let consumed = bridge.processKey(keysym, modifiers: 0)
        flushCommit()
        refresh()
        return consumed
    }

    @objc private func letterTap(_ sender: UIButton) {
        guard let ch = sender.accessibilityIdentifier, ch.count == 1,
              ch.first?.isLetter == true, ch.first?.isASCII == true else { return }
        buzz()
        let keysym = (shiftOn && !chineseMode) ? (ch.uppercased().unicodeScalars.first!.value) : (ch.lowercased().unicodeScalars.first!.value)
        shiftOn = false
        if !send(UInt16(truncatingIfNeeded: keysym)), !chineseMode || !bridge.isReady() {
            // 英文模式或引擎未就绪：字母直插兜底
            textDocumentProxy.insertText(ch)
        }
    }

    @objc private func digitTap(_ sender: UIButton) {
        guard let d = sender.accessibilityIdentifier, d.count == 1,
              let scalar = d.unicodeScalars.first, scalar.value >= 0x32, scalar.value <= 0x39 else { return }
        buzz()
        if !send(UInt16(scalar.value)), chineseMode && settings.t9Enabled {
            textDocumentProxy.insertText(d)   // 九键未就绪时数字直插兜底
        }
    }

    @objc private func shiftTap() {
        shiftOn.toggle()
        buzz()
    }

    @objc private func toggleMode() {
        chineseMode.toggle()
        bridge.setOption("ascii_mode", value: !chineseMode)
        modeButton.setTitle(chineseMode ? "中" : "英", for: .normal)
        refresh()
    }

    /// 九键/全键切换：切 librime 方案（wanxiang_t9 / wanxiang），设置同步持久化
    @objc private func toggleLayout() {
        settings.t9Enabled.toggle()
        SharedSettings.save(settings)
        symbolLayer = false
        bridge.selectSchema(settings.t9Enabled ? "wanxiang_t9" : "wanxiang")
        rebuildMainKeys()
    }

    @objc private func toggle123() {
        symbolLayer.toggle()
        rebuildMainKeys()
    }

    @objc private func insertLiteral(_ sender: UIButton) {
        buzz()
        if let text = sender.accessibilityIdentifier {
            textDocumentProxy.insertText(text)
        }
    }

    @objc private func insertComma() { send(0x2C) }
    @objc private func insertPeriod() { send(0x2E) }

    @objc private func spaceKey() {
        buzz()
        if !send(0x20) {
            textDocumentProxy.insertText(" ")
        }
    }

    @objc private func backspace() {
        buzz()
        if !send(0xFF08) {
            textDocumentProxy.deleteBackward()
        }
    }

    @objc private func returnKey() {
        buzz()
        if !send(0xFF0D) {
            textDocumentProxy.insertText("\n")
        }
    }

    // MARK: - 上屏与刷新

    private func flushCommit() {
        if let text = bridge.takeCommit(), !text.isEmpty {
            textDocumentProxy.insertText(text)
        }
    }

    private func refresh() {
        let preedit = bridge.preedit()
        if preedit.isEmpty {
            if markedActive {
                textDocumentProxy.unmarkText()
                markedActive = false
            }
            candidates = []
        } else {
            markedActive = true
            candidates = bridge.candidates()
        }
        compositionLabel.text = bridge.isReady() ? preedit : "词库加载中…"

        if let spaceButton {
            spaceButton.configuration?.title = candidates.first ?? "空格"
        }

        candidateStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (idx, word) in candidates.enumerated() {
            var config = UIButton.Configuration.plain()
            config.title = word
            config.cornerStyle = .medium
            config.background = .clear()
            config.background.backgroundColor = idx == 0 ? .secondarySystemBackground : .clear
            config.baseForegroundColor = idx == 0 ? .label : .secondaryLabel
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = UIFont.systemFont(ofSize: idx == 0 ? 20 : 17,
                                             weight: idx == 0 ? .semibold : .regular)
                return out
            }
            let button = UIButton(configuration: config)
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                buzz()
                if bridge.selectCandidate(onCurrentPage: idx) {
                    flushCommit()
                }
                refresh()
            }, for: .touchUpInside)
            candidateStack.addArrangedSubview(button)
        }
    }
}
