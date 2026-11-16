/// iOS 键盘扩展入口：候选栏 + QWERTY + 组合串交互。
/// 引擎在 Shared/（与容器 App 无共享容器需求：学习数据存键盘自己的 UserDefaults）。
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let engine = PinyinEngine()

    private var composing = ""           // 原始拼音字母
    private var candidates: [Candidate] = []
    private var chineseMode = true

    // MARK: - 视图

    private let candidateScrollView = UIScrollView()
    private let candidateStack = UIStackView()
    private let compositionLabel = UILabel()
    private var modeButton: UIButton!

    // MARK: - 视图

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        // 词库加载放后台，加载完成前候选栏显示「加载中」
        Task.detached(priority: .userInitiated) { [engine] in
            engine.loadLexicon()
            await MainActor.run { [weak self] in
                self?.refresh()
            }
        }
    }

    private func buildUI() {
        view.backgroundColor = .systemBackground
        view.layer.cornerRadius = 0

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        // 候选栏：组合串 + 横向滚动候选
        let topBar = UIStackView()
        topBar.axis = .horizontal
        topBar.alignment = .center
        topBar.spacing = 8
        compositionLabel.font = .systemFont(ofSize: 15, weight: .medium)
        compositionLabel.textColor = .secondaryLabel
        compositionLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        topBar.addArrangedSubview(compositionLabel)

        candidateScrollView.showsHorizontalScrollIndicator = false
        candidateScrollView.translatesAutoresizingMaskIntoConstraints = false
        candidateStack.axis = .horizontal
        candidateStack.spacing = 4
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScrollView.addSubview(candidateStack)
        NSLayoutConstraint.activate([
            candidateStack.topAnchor.constraint(equalTo: candidateScrollView.topAnchor, constant: 2),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScrollView.bottomAnchor, constant: -2),
            candidateStack.leadingAnchor.constraint(equalTo: candidateScrollView.contentLayoutGuide.leadingAnchor, constant: 4),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScrollView.contentLayoutGuide.trailingAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScrollView.heightAnchor, constant: -4),
        ])
        topBar.addArrangedSubview(candidateScrollView)

        let topBarContainer = UIView()
        topBarContainer.translatesAutoresizingMaskIntoConstraints = false
        topBarContainer.addSubview(topBar)
        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: topBarContainer.leadingAnchor, constant: 8),
            topBar.trailingAnchor.constraint(equalTo: topBarContainer.trailingAnchor, constant: -8),
            topBar.topAnchor.constraint(equalTo: topBarContainer.topAnchor),
            topBar.bottomAnchor.constraint(equalTo: topBarContainer.bottomAnchor),
        ])
        topBarContainer.heightAnchor.constraint(equalToConstant: 42).isActive = true
        topBarContainer.backgroundColor = .secondarySystemBackground
        topBarContainer.layer.cornerRadius = 8
        stack.addArrangedSubview(topBarContainer)

        // QWERTY 三行
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        for row in rows {
            stack.addArrangedSubview(makeLetterRow(row))
        }

        // 底部功能行
        let bottom = UIStackView()
        bottom.axis = .horizontal
        bottom.spacing = 6
        bottom.distribution = .fill
        modeButton = makeKey("中", width: nil, action: #selector(toggleMode), style: .function)
        bottom.addArrangedSubview(modeButton)
        bottom.addArrangedSubview(makeKey("，", width: nil, action: #selector(insertComma), style: .letter))
        let space = makeKey("空格", width: nil, action: #selector(spaceKey), style: .letter)
        bottom.addArrangedSubview(space)
        // 先入层级再激活跨视图约束：space 与 bottom 没有共同祖先时激活会抛异常
        // （2026-11-16 闪退：顺序反了，每次切键盘 viewDidLoad 必崩）
        space.widthAnchor.constraint(equalTo: bottom.widthAnchor, multiplier: 0.35).isActive = true
        bottom.addArrangedSubview(makeKey("。", width: nil, action: #selector(insertPeriod), style: .letter))
        bottom.addArrangedSubview(makeKey("⌫", width: nil, action: #selector(backspace), style: .function))
        bottom.addArrangedSubview(makeKey("回车", width: nil, action: #selector(returnKey), style: .function))
        stack.addArrangedSubview(bottom)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            view.heightAnchor.constraint(equalToConstant: 252),
        ])
    }

    private enum KeyStyle { case letter, function }

    private func makeKey(_ title: String, width: CGFloat?, action: Selector, style: KeyStyle) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: style == .letter ? 22 : 13)
        button.backgroundColor = style == .letter ? .secondarySystemBackground : .tertiarySystemFill
        button.tintColor = .label
        button.layer.cornerRadius = 6
        button.addTarget(self, action: action, for: .touchUpInside)
        if let width {
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }

    private func makeLetterRow(_ letters: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fillEqually
        for ch in letters {
            let button = makeKey(String(ch), width: nil, action: #selector(letterTap(_:)), style: .letter)
            button.accessibilityIdentifier = String(ch)
            row.addArrangedSubview(button)
        }
        return row
    }

    // MARK: - 按键

    @objc private func letterTap(_ sender: UIButton) {
        guard let ch = sender.accessibilityIdentifier else { return }
        if chineseMode {
            composing.append(ch)
            refresh()
        } else {
            textDocumentProxy.insertText(ch)
        }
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
            // Rime 语义：回车 = 原文上屏
            textDocumentProxy.insertText(composing)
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
            candidates = engine.isReady ? engine.candidates(for: composing) : []
            compositionLabel.text = composing.isEmpty ? (engine.isReady ? "" : "词库加载中…") : composing
        } else {
            compositionLabel.text = "英文模式"
            candidates = []
        }

        candidateStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if chineseMode, !candidates.isEmpty {
            for (idx, cand) in candidates.enumerated() {
                let button = UIButton(type: .system)
                button.setTitle(cand.word, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: idx == 0 ? 20 : 17,
                                                     weight: idx == 0 ? .semibold : .regular)
                button.tintColor = idx == 0 ? .label : .secondaryLabel
                button.backgroundColor = idx == 0 ? .secondarySystemBackground : .clear
                button.layer.cornerRadius = 6
                button.contentEdgeInsets = UIEdgeInsets(top: 2, left: 10, bottom: 2, right: 10)
                button.addAction(UIAction { [weak self] _ in
                    self?.commit(cand)
                }, for: .touchUpInside)
                candidateStack.addArrangedSubview(button)
            }
        }
    }
}
