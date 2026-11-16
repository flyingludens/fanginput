/// iOS 键盘扩展入口 v2。
///
/// 视觉与交互对齐系统键盘：键用 UIButton.Configuration（isHighlighted 自动换底色，
/// 按压有视觉反馈），每次按键触发轻震动，空格键实时显示当前首选词。
/// 布局两种：全键 QWERTY 与九键 T9（容器 App 设置页切换，keychain 共享）。
/// 行内一律 fillEqually：键宽 = 行宽均分，没有跨视图比例约束（约束激活顺序
/// 与共同祖先是上一版闪退的教训，能用均分就不用比例）。
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let engine = PinyinEngine()
    private var settings = SharedSettings.load()

    private var composing = ""           // 全键=拼音字母；九键=数字
    private var candidates: [Candidate] = []
    private var chineseMode = true
    private var shiftOn = false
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
        engine.fuzzyEnabled = settings.fuzzyEnabled
        buildChrome()
        rebuildMainKeys()
        Task.detached(priority: .userInitiated) { [engine] in
            engine.loadLexicon()
            await MainActor.run { [weak self] in self?.refresh() }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let fresh = SharedSettings.load()
        let layoutChanged = fresh.t9Enabled != settings.t9Enabled
        settings = fresh
        engine.fuzzyEnabled = settings.fuzzyEnabled
        if layoutChanged { rebuildMainKeys() }
        refresh()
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

        // 候选栏：组合串 + 横向滚动候选
        let topBar = UIView()
        topBar.backgroundColor = .secondarySystemBackground
        topBar.layer.cornerRadius = 8
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.heightAnchor.constraint(equalToConstant: 42).isActive = true   // 自身约束，随时激活都安全

        mainStack = UIStackView()
        mainStack.axis = .vertical
        mainStack.spacing = 7
        mainStack.distribution = .fillEqually
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        compositionLabel.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        compositionLabel.textColor = .secondaryLabel
        compositionLabel.translatesAutoresizingMaskIntoConstraints = false

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false
        candidateStack.axis = .horizontal
        candidateStack.spacing = 2
        candidateStack.translatesAutoresizingMaskIntoConstraints = false

        // 1) 先把层级装配完：candidateStack → candidateScroll → topBar → root → view
        topBar.addSubview(compositionLabel)
        topBar.addSubview(candidateScroll)
        candidateScroll.addSubview(candidateStack)
        root.addArrangedSubview(topBar)

        // 2) 层级齐了再统一激活跨视图约束——上次闪退教训的通用化：
        //    共同祖先不存在时激活约束直接抛异常，与在哪个函数里无关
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
        root.addArrangedSubview(mainStack)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -5),
            view.heightAnchor.constraint(equalToConstant: 252),
        ])
    }

    // MARK: - 主键区（全键 / 九键）

    private func rebuildMainKeys() {
        mainStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if settings.t9Enabled { buildT9Keys() } else { buildQwertyKeys() }
        refresh()
    }

    private func buildQwertyKeys() {
        mainStack.addArrangedSubview(letterRow("qwertyuiop"))
        mainStack.addArrangedSubview(letterRow("asdfghjkl"))
        mainStack.addArrangedSubview(letterRow("zxcvbnm",
            leading: ("⇧", #selector(shiftTap), shiftStyle),
            trailing: ("⌫", #selector(backspace), functionStyle)))
        mainStack.addArrangedSubview(bottomRow([
            ("中", #selector(toggleMode)),
            ("，", #selector(insertComma)),
            ("空格", #selector(spaceKey)),
            ("。", #selector(insertPeriod)),
            ("回车", #selector(returnKey)),
        ]))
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
        mainStack.addArrangedSubview(bottomRow([
            ("中", #selector(toggleMode)),
            ("⌫", #selector(backspace)),
            ("空格", #selector(spaceKey)),
            ("回车", #selector(returnKey)),
        ]))
    }

    private var shiftStyle: KeyStyle { .function }
    private var functionStyle: KeyStyle { .function }

    private func letterRow(_ letters: String,
                           leading: (String, Selector, KeyStyle)? = nil,
                           trailing: (String, Selector, KeyStyle)? = nil) -> UIStackView {
        var keys: [(String, String?, Selector, KeyStyle)] = []
        if let leading { keys.append((leading.0, nil, leading.1, leading.2)) }
        for ch in letters { keys.append((String(ch), nil, #selector(letterTap), .letter)) }
        if let trailing { keys.append((trailing.0, nil, trailing.1, trailing.2)) }
        return uniformRow(keys)
    }

    private func t9Row(_ digits: [(String, String)]) -> UIStackView {
        uniformRow(digits.map { id, sub in
            (id, sub, #selector(digitTap), KeyStyle.letter)
        })
    }

    private func bottomRow(_ items: [(String, Selector)]) -> UIStackView {
        uniformRow(items.map { title, action in
            (title, nil, action, title == "空格" ? KeyStyle.space : KeyStyle.function)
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
        config.titleAlignment = .center
        config.cornerStyle = .medium
        let normal: UIColor = style == .function ? .tertiarySystemFill : .systemBackground
        config.background.backgroundColor = normal
        config.baseForegroundColor = .label
        config.titleLineBreakMode = .byTruncatingTail
        let titleSize: CGFloat = style == .letter ? 22 : (title == "空格" ? 14 : 13)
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
            self?.haptic.impactOccurred()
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

    // MARK: - 按键动作

    @objc private func letterTap(_ sender: UIButton) {
        guard chineseMode, let ch = sender.accessibilityIdentifier, ch.count == 1,
              ch.first?.isLetter == true, ch.first?.isASCII == true else { return }
        composing.append(shiftOn ? ch.uppercased() : ch)
        shiftOn = false
        refresh()
    }

    @objc private func digitTap(_ sender: UIButton) {
        guard chineseMode, let d = sender.accessibilityIdentifier, d.count == 1 else { return }
        if d == "1" { textDocumentProxy.insertText("，"); return }
        guard let scalar = d.unicodeScalars.first, scalar.value >= 0x32, scalar.value <= 0x39 else { return }
        composing.append(d)
        refresh()
    }

    @objc private func shiftTap() {
        shiftOn.toggle()
        haptic.impactOccurred()
    }

    @objc private func toggleMode() {
        chineseMode.toggle()
        if !chineseMode { composing = ""; candidates = [] }
        modeButton.setTitle(chineseMode ? "中" : "英", for: .normal)
        refresh()
    }

    @objc private func insertComma() { textDocumentProxy.insertText(chineseMode ? "，" : ",") }
    @objc private func insertPeriod() { textDocumentProxy.insertText(chineseMode ? "。" : ".") }

    @objc private func spaceKey() {
        guard chineseMode else { textDocumentProxy.insertText(" "); return }
        if let first = candidates.first {
            commit(first)
        } else {
            textDocumentProxy.insertText(" ")
        }
    }

    @objc private func backspace() {
        if chineseMode, !composing.isEmpty {
            composing.removeLast()
            refresh()
        } else {
            textDocumentProxy.deleteBackward()
        }
    }

    @objc private func returnKey() {
        if chineseMode, !composing.isEmpty {
            textDocumentProxy.insertText(composing)   // Rime 语义：回车 = 原文上屏
            composing = ""
            candidates = []
            refresh()
        } else {
            textDocumentProxy.insertText("\n")
        }
    }

    // MARK: - 组合与上屏

    private func commit(_ candidate: Candidate) {
        textDocumentProxy.insertText(candidate.word)
        engine.learn(pinyin: candidate.pinyin, word: candidate.word)
        composing = ""
        candidates = []
        refresh()
    }

    private func refresh() {
        if chineseMode {
            candidates = engine.isReady
                ? (settings.t9Enabled ? engine.candidatesT9(for: composing)
                                      : engine.candidates(for: composing))
                : []
        } else {
            candidates = []
        }
        compositionLabel.text = composing.isEmpty
            ? (engine.isReady ? "" : "词库加载中…")
            : composing

        // 空格键显示首选词：不打断视线就能确认要上屏什么
        if let spaceButton {
            spaceButton.configuration?.title = candidates.first?.word ?? "空格"
        }

        candidateStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (idx, cand) in candidates.enumerated() {
            var config = UIButton.Configuration.plain()
            config.title = cand.word
            config.cornerStyle = .medium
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
                self?.haptic.impactOccurred()
                self?.commit(cand)
            }, for: .touchUpInside)
            candidateStack.addArrangedSubview(button)
        }
    }
}
