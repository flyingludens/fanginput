import Cocoa
import Security
import UniformTypeIdentifiers

/// Rime 配置的读写口。
///
/// 设置项全部落在 `~/Library/Rime/*.yaml` 里——那是 librime 自己的配置格式，
/// 不另造一份 JSON 副本，否则两边会分叉。改完调 rime_deployer 重新编译。
enum RimeConfig {
    static let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Rime")
    static var defaults: URL { dir.appendingPathComponent("default.yaml") }

    struct ImportError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func read(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    @discardableResult
    static func write(_ text: String, to url: URL) -> Bool {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// 在一段 yaml 文本里取第一个未注释的 `key: value` 的 value（截到空白为止）。
    private static func value(after key: String, in text: String) -> String? {
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.hasPrefix("#"), line.contains(key) else { continue }
            let rest = line.split(separator: ":", maxSplits: 1).last?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return rest.split(separator: " ").first.map(String.init)
        }
        return nil
    }

    /// 候选窗一行的列数，`pageSize` 必须是它的整数倍，否则界面画的行数和引擎一页不一样
    static let columns = 6

    static func setPageSize(_ n: Int) {
        var lines = read(defaults).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var replaced = false
        for (i, line) in lines.enumerated() {
            // 跳过被注释掉的示例（# page_size: 5）：命中注释行会把示例改成生效配置
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }
            guard let r = line.range(of: "page_size:") else { continue }
            let indent = String(line.prefix { $0 == " " })
            let rest = line[r.upperBound...]
            let comment: String
            if rest.contains("#") {
                let tail = rest.components(separatedBy: "#").dropFirst().joined(separator: "#")
                comment = "  #" + tail
            } else {
                comment = ""
            }
            lines[i] = "\(indent)page_size: \(n)\(comment)"
            replaced = true
        }
        // 真的替换过非注释行才写回并更新缓存
        if replaced, write(lines.joined(separator: "\n"), to: defaults) {
            cachedPageSize = n
        }
    }

    /// 每页候选数。`forward()` 每个按键都会问一次，读盘太慢，所以缓一份，写入时同步更新。
    private static var cachedPageSize: Int?

    static func pageSize() -> Int {
        if let cachedPageSize { return cachedPageSize }
        let n = parsedPageSize()
        cachedPageSize = n
        return n
    }

    private static func parsedPageSize() -> Int {
        // 只取 `page_size:` 后的第一个数字。之前用 filter(\.isNumber) 把整行的数字
        // 全吞了，注释里的「6 个」「7890」也算进去 → page_size: 24 被读成 2467890。
        for line in read(defaults).split(separator: "\n", omittingEmptySubsequences: false) {
            // 跳过被注释掉的示例行
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }
            guard let r = line.range(of: "page_size:") else { continue }
            let rest = line[r.upperBound...].drop { $0 == " " || $0 == "\t" }
            let digits = rest.prefix { $0.isNumber }
            if let n = Int(digits), n > 0 { return n }
        }
        return 24
    }

    /// 展开后一屏显示几行。固定 4 行，不做成设置项：行数和「一页几个候选」是同一件事，
    /// 摆两个入口只会让它们分叉（以前 page_size 是 18、界面画 4 行，第 4 行永远是空的）。
    static let rowsPerPage = 4

    /// 满页候选数，也就是声调键关闭时的 page_size：4 行 × 6 列 = 24。
    static var fullPageSize: Int { rowsPerPage * columns }

    // MARK: - 词库导入

    static let userDictDir = dir.appendingPathComponent("user_dicts")

    /// 把一个外来词库导入进来。
    /// - `.dict.yaml`：已经是 Rime 格式，原样放进 user_dicts/ 并在 import_tables 里挂上
    /// - 纯文本：每行「词 [Tab] 拼音 [Tab] 权重」，转成 dict.yaml
    /// 词条拼音留空也行，Rime 会按单字读音自动注音。
    static func importDictionary(from url: URL) throws -> String {
        let raw = try String(contentsOf: url, encoding: .utf8)
        let base = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: " ", with: "_")
        let name = "user_dicts/" + base
        let target = userDictDir.appendingPathComponent(base + ".dict.yaml")

        try FileManager.default.createDirectory(at: userDictDir, withIntermediateDirectories: true)

        let body: String
        if looksLikeRimeDict(raw) {
            body = raw                      // 已经是 Rime 词库
        } else {
            body = convertPlainText(raw, name: base)
        }
        try body.write(to: target, atomically: true, encoding: .utf8)

        // 挂进「活的」词典：跟随 default.yaml schema_list 的第一个方案。
        // 挂错文件部署会成功、导入却永远不生效——曾挂在 rime_ice.dict.yaml 上
        // 而实际跑 wanxiang，导入静默无效（2026-11-16 审查发现）。
        let dictURL = try activeDictYaml()
        guard attachToImportTables(name, in: dictURL) else {
            throw ImportError(message: "词库已写入 \(target.path)，但 \(dictURL.lastPathComponent) 里没有可挂接的 import_tables 段")
        }
        return name
    }

    /// 判据：文件头附近出现 `name:` 头字段才算 Rime 词库。纯文本可能含 "---"
    /// 分隔线，旧的 contains("\n---") 判据会把纯文本原样写成残缺 dict.yaml，
    /// 部署直接失败。
    private static func looksLikeRimeDict(_ raw: String) -> Bool {
        raw.split(separator: "\n", omittingEmptySubsequences: false)
            .prefix(30)
            .contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("name:") }
    }

    /// 活方案 = default.yaml schema_list 第一个未注释项；
    /// 其词典名取 schema 里的 translator/dictionary，取不到就退回 <方案>.dict.yaml。
    static func activeDictYaml() throws -> URL {
        guard let schema = value(after: "- schema:", in: read(defaults)) else {
            throw ImportError(message: "default.yaml 里找不到 schema_list，无法确定活方案；请先安装方案配置")
        }
        var names: [String] = []
        if let dictName = value(after: "dictionary:", in: read(dir.appendingPathComponent(schema + ".schema.yaml"))),
           !dictName.isEmpty {
            names.append(dictName + ".dict.yaml")
        }
        names.append(schema + ".dict.yaml")
        for n in names {
            let url = dir.appendingPathComponent(n)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        throw ImportError(message: "方案 \(schema) 的词典文件找不到（试过：\(names.joined(separator: "、"))）")
    }

    /// 纯文本 → dict.yaml。接受 Tab / 空格 / 逗号分隔，缺拼音就交给 Rime 自动注音。
    private static func convertPlainText(_ raw: String, name: String) -> String {
        var rows: [String] = []
        for line in raw.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { continue }
            let parts = t.split(whereSeparator: { $0 == "\t" || $0 == "," || $0 == " " })
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard let word = parts.first, !word.isEmpty else { continue }
            let pinyin = parts.count > 1 ? parts[1] : ""
            let weight = parts.count > 2 ? parts[2] : "100"
            rows.append(pinyin.isEmpty ? "\(word)\t\(weight)" : "\(word)\t\(pinyin)\t\(weight)")
        }
        return """
        # Rime dictionary
        # encoding: utf-8
        # 由 BestInput 导入
        ---
        name: \(name)
        version: "1.0"
        sort: by_weight
        use_preset_vocabulary: true
        ...

        """ + rows.joined(separator: "\n") + "\n"
    }

    /// 把 user_dicts/xxx 挂进指定词典的 import_tables（幂等）。返回是否挂上：
    /// 文件缺失或没有 import_tables 段都算失败，让调用方把话说明白，不再静默。
    @discardableResult
    private static func attachToImportTables(_ name: String, in dictURL: URL) -> Bool {
        var lines = read(dictURL).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard !lines.contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- \(name)") }) else { return true }
        guard let idx = lines.firstIndex(where: { $0.contains("import_tables:") }) else { return false }
        // 沿用已有子项的缩进（2 空格 / 4 空格 / Tab 都可能），别固定写死两空格把 YAML 层级插错
        var indent = "  "
        var probe = idx + 1
        while probe < lines.count {
            let t = lines[probe]
            if t.trimmingCharacters(in: .whitespaces).isEmpty { probe += 1; continue }
            if t.trimmingCharacters(in: .whitespaces).hasPrefix("- ") {
                indent = String(t.prefix { $0 == " " || $0 == "\t" })
            }
            break
        }
        var insertAt = idx + 1
        while insertAt < lines.count,
              lines[insertAt].hasPrefix(indent + "- ") || lines[insertAt].trimmingCharacters(in: .whitespaces).isEmpty {
            insertAt += 1
        }
        lines.insert("\(indent)- \(name)     # 导入的扩展词库", at: insertAt)
        // 写失败要如实返回 false，否则用户被告知「导入成功」但实际没挂上
        return write(lines.joined(separator: "\n"), to: dictURL)
    }

    /// 重新部署：编译词典、重载配置。耗时几秒到几十秒。
    static func redeploy(completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            // 必须用运行时同源的引擎重建（--deploy 子进程）。brew 的
            // rime_deployer 是另一份 librime：prism 写 4.0、本运行时要 5.0，
            // 重建出的产物会被运行时拒收——「只能输入英文」事故的根源。
            // 子进程方式没有线程安全问题；与活进程并存时 userdb 可能报锁，
            // 只影响那个子进程的学习记录读写，不影响词典编译产物。
            guard let exe = Bundle.main.executableURL else {
                DispatchQueue.main.async { completion("找不到可执行文件，部署失败") }
                return
            }
            let p = Process()
            p.executableURL = exe
            p.arguments = ["--deploy"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            var message = "部署完成（运行中的会话要等输入法重启才换上新配置）"
            do {
                try p.run()
                // 先读干净管道再等退出：librime 编译日志可能超过 64KB 管道缓冲，
                // 先 wait 会双向死锁，completion 永不回调。
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let out = String(data: data, encoding: .utf8) ?? ""
                if p.terminationStatus != 0 {
                    message = "部署失败（\(p.terminationStatus)）：" + out.suffix(200)
                }
            } catch {
                message = "部署启动失败：\(error.localizedDescription)"
            }
            DispatchQueue.main.async { completion(message) }
        }
    }
}

/// 模型密钥存 Keychain，不再明文写 UserDefaults（任何能读容器 plist 的进程都能拿到）。
private enum Keychain {
    static let service = "com.yg.inputmethod.BestInput.polish"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let s = String(data: data, encoding: .utf8) else { return nil }
        return s
    }

    static func set(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if value.isEmpty {
            SecItemDelete(base as CFDictionary)
            return
        }
        let data = Data(value.utf8)
        if SecItemCopyMatching(base as CFDictionary, nil) == errSecSuccess {
            SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        } else {
            var add = base
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

/// 用户偏好。只放真正被代码读取的项——每个都得有地方用到才加。
enum Prefs {
    private static let asciiPunctKey = "asciiPunct"

    /// 半角标点：上屏时把全角标点换成半角。
    /// 不用 librime 的 ascii_punct 选项——实测改完状态后再打标点会 SIGSEGV。
    static var asciiPunct: Bool {
        get { UserDefaults.standard.bool(forKey: asciiPunctKey) }
        set { UserDefaults.standard.set(newValue, forKey: asciiPunctKey) }
    }

    private static let endpointKey = "polishEndpoint"
    private static let apiKeyKey = "polishAPIKey"
    private static let modelKey = "polishModel"

    /// 模型端点（OpenAI 兼容的 /chat/completions）
    static var polishEndpoint: String {
        get { UserDefaults.standard.string(forKey: endpointKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: endpointKey) }
    }

    /// 模型密钥。存 Keychain；首次访问时把旧的 UserDefaults 明文值迁移过去。
    static var polishAPIKey: String {
        get {
            if let k = Keychain.get("apiKey") { return k }
            if let legacy = UserDefaults.standard.string(forKey: apiKeyKey), !legacy.isEmpty {
                Keychain.set(legacy, account: "apiKey")
                UserDefaults.standard.removeObject(forKey: apiKeyKey)
                return legacy
            }
            return ""
        }
        set { Keychain.set(newValue, account: "apiKey") }
    }

    static var polishModel: String {
        get { UserDefaults.standard.string(forKey: modelKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: modelKey) }
    }

    private static let polishKey = "polishEnabled"

    /// 润色建议：一句结束上屏后，在输入行上方给建议表达
    static var polishEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: polishKey) }
        set { UserDefaults.standard.set(newValue, forKey: polishKey) }
    }
}

/// 勾选行：方框 icon14 + radius xs，选中填 accent 画白勾，文字恒为主墨色。
/// 不用系统 checkbox——它在深色下画自己的强调色，与 accent 撞成两种颜色。
final class CheckControl: NSControl {
    private let label: String

    var isOn = false {
        didSet { needsDisplay = true }
    }

    init(title: String, isOn: Bool, target: AnyObject?, action: Selector?) {
        self.label = title
        super.init(frame: .zero)
        self.isOn = isOn
        self.target = target
        self.action = action
        focusRingType = .none
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Fang.rowHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSRect(x: 0, y: (bounds.height - Fang.icon14) / 2,
                         width: Fang.icon14, height: Fang.icon14)
        let path = NSBezierPath(roundedRect: box, xRadius: Fang.radiusXS, yRadius: Fang.radiusXS)
        if isOn {
            Fang.accent.setFill()
            path.fill()
            let tick = NSBezierPath()
            tick.lineWidth = 1.5
            tick.lineCapStyle = .round
            tick.move(to: NSPoint(x: box.minX + 3, y: box.midY))
            tick.line(to: NSPoint(x: box.midX - 0.5, y: box.minY + 4))
            tick.line(to: NSPoint(x: box.maxX - 3, y: box.maxY - 4))
            Fang.onAccent.setStroke()
            tick.stroke()
        } else {
            Fang.inkEdge.setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: Fang.font(Fang.Text.md, Fang.Weight.normal),
            .foregroundColor: Fang.inkPrimary,
        ]
        let text = label as NSString
        let size = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: box.maxX + Fang.space8,
                              y: (bounds.height - size.height) / 2),
                  withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        isOn.toggle()
        sendAction(action, to: target)
    }
}

/// 胶囊按钮：透明底 + ink-secondary 文字，hover 走状态填充档，焦点用环而不是描边。
/// 高度由使用方按 `--fang-btn-height` 的某一档约束。
final class PillButton: NSButton {
    private var trackingAreaRef: NSTrackingArea?

    init(title: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.clear.cgColor
        applyTitle(Fang.inkSecondary)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 文字色随状态变，字体固定 md
    private func applyTitle(_ color: NSColor) {
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: Fang.font(Fang.Text.md, Fang.Weight.medium),
            .foregroundColor: color,
        ])
    }

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        return NSSize(width: base.width + Fang.space24, height: Fang.btnHeightSM)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow],
                                  owner: self)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = Fang.hoverFill.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        layer?.backgroundColor = Fang.activeFill.cgColor
        super.mouseDown(with: event)
        layer?.backgroundColor = Fang.hoverFill.cgColor
    }
}

/// 设置窗口：把 Rime 里常用的开关摆出来，改完自动重新部署。
@MainActor
final class SettingsWindow: NSObject, NSTextFieldDelegate {
    static let shared = SettingsWindow()

    private var window: NSWindow?
    private var statusLabel = NSTextField(labelWithString: "")

    func present() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            return
        }
        // 宽度取 compact 档（440）；高度按内容算，不留大片空白。
        // 只 build 一次——建两遍会让输入框各挂一份 delegate
        let content = build()
        // 视图还没入窗时 fittingSize 不准，先把约束求解一遍
        content.layoutSubtreeIfNeeded()
        let height = max(content.fittingSize.height, Fang.space24 * 8)
        let size = NSSize(width: Fang.widthCompact, height: height)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "小方输入法"
        // fang-style 是深色固定色板：地色纯黑是决定，不跟系统主题走
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = Fang.bg
        w.contentView = content
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    private func build() -> NSView {
        let page = NSView()
        page.wantsLayer = true
        page.layer?.backgroundColor = Fang.bg.cgColor

        // 标题（xl 档）
        let title = withLabel("小方输入法", size: Fang.Text.xl, line: Fang.Text.xlLine,
                              weight: Fang.Weight.strong, color: Fang.inkPrimary)

        // 列表卡片：一项一行
        let inputTitle = groupTitle("输入")
        let card = cardView(rows: [
            checkRow("半角标点", isOn: Prefs.asciiPunct, action: #selector(togglePunct(_:)),
                     tooltip: "上屏的句读用 , . 而不是 ，。"),
            checkRow("润色建议", isOn: Prefs.polishEnabled, action: #selector(togglePolish(_:)),
                     tooltip: "按 Command+; 在句首给出这句的建议表达，Tab 采纳、Esc 忽略"),
        ])

        // 模型：三项配置，失焦即存；下一次按快捷键自动用新配置（后端每次重建）
        let modelTitle = groupTitle("模型")
        let modelCard = cardView(rows: [
            fieldRow("端点", identifier: "endpoint", value: Prefs.polishEndpoint, secure: false,
                     placeholder: "https://apihub.agnes-ai.com/v1/chat/completions"),
            fieldRow("密钥", identifier: "apiKey", value: Prefs.polishAPIKey, secure: true,
                     placeholder: "sk-…"),
            fieldRow("模型", identifier: "model", value: Prefs.polishModel, secure: false,
                     placeholder: "agnes-3.0-flash"),
        ])

        // 动作行放内容流末尾，右对齐（动作按钮只放标题行行尾或内容流末尾）
        let actions = NSStackView(views: [
            pillButton("导入词库…", action: #selector(importDict)),
        ])
        actions.orientation = .horizontal
        actions.alignment = .trailing
        actions.spacing = Fang.space8

        statusLabel.font = Fang.font(Fang.Text.sm, Fang.Weight.normal)
        statusLabel.textColor = Fang.inkTertiary
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.alignment = .left
        statusLabel.isHidden = true

        let column = NSStackView(views: [title, inputTitle, card, modelTitle, modelCard, actions, statusLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = Fang.space16
        column.setCustomSpacing(Fang.space24, after: title)
        column.setCustomSpacing(Fang.space8, after: inputTitle)
        column.setCustomSpacing(Fang.space8, after: card)
        column.setCustomSpacing(Fang.space8, after: modelTitle)
        column.setCustomSpacing(Fang.space8, after: actions)
        column.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(column)

        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: page.topAnchor, constant: Fang.frameGutter),
            column.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: Fang.frameGutter),
            column.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Fang.frameGutter),
            card.widthAnchor.constraint(equalTo: column.widthAnchor),
            modelCard.widthAnchor.constraint(equalTo: column.widthAnchor),
            actions.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            statusLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        return page
    }

    /// 输入行：左边标签，右边无边界的井（fang-style 的字段：surface 填充、radius sm）
    private func fieldRow(_ title: String, identifier: String, value: String,
                          secure: Bool, placeholder: String) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: title)
        label.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        label.textColor = Fang.inkSecondary
        label.translatesAutoresizingMaskIntoConstraints = false

        let field: NSTextField = secure ? NSSecureTextField() : NSTextField()
        field.stringValue = value
        field.placeholderString = placeholder
        field.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        field.textColor = Fang.inkPrimary
        field.backgroundColor = Fang.surface
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.identifier = NSUserInterfaceItemIdentifier(identifier)
        field.delegate = self
        field.target = self
        field.action = #selector(fieldEdited(_:))
        field.wantsLayer = true
        field.layer?.cornerRadius = Fang.radiusSM
        field.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(label)
        row.addSubview(field)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: Fang.space12),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.widthAnchor.constraint(equalToConstant: Fang.space24 * 2),
            field.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: Fang.space8),
            field.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -Fang.space12),
            field.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            field.heightAnchor.constraint(equalToConstant: Fang.rowHeightCompact),
        ])
        return row
    }

    /// 分组标题：卡片外上方的小字
    private func groupTitle(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = Fang.font(Fang.Text.sm, Fang.Weight.medium)
        l.textColor = Fang.inkTertiary
        l.alignment = .left
        return l
    }

    /// 列表卡片：surface 填充 + 发丝描边 + radius md
    private func cardView(rows: [NSView]) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = Fang.surface.cgColor
        card.layer?.borderColor = Fang.inkHair.cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = Fang.radiusMD
        card.layer?.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = Fang.hairline()
                line.translatesAutoresizingMaskIntoConstraints = false
                stack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: Fang.space4),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Fang.space4),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        return card
    }

    /// 勾选行：行高走 rowHeight 梯子，左右内边距 12
    private func checkRow(_ title: String, isOn: Bool, action: Selector,
                          tooltip: String) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let control = CheckControl(title: title, isOn: isOn, target: self, action: action)
        control.toolTip = tooltip
        control.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(control)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
            control.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: Fang.space12),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -Fang.space12),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
        ])
        return row
    }

    private func pillButton(_ title: String, action: Selector) -> NSButton {
        let b = PillButton(title: title, target: self, action: action)
        b.font = Fang.font(Fang.Text.md, Fang.Weight.medium)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: Fang.space24 * 2 + Fang.btnHeightSM).isActive = true
        b.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        return b
    }

    private func withLabel(_ text: String, size: CGFloat, line: CGFloat,
                           weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let l = NSTextField(labelWithAttributedString: NSAttributedString(
            string: text,
            attributes: [
                .font: Fang.font(size, weight),
                .foregroundColor: color,
                .paragraphStyle: {
                    let s = NSMutableParagraphStyle()
                    s.minimumLineHeight = line
                    s.maximumLineHeight = line
                    return s
                }(),
            ]))
        l.alignment = .left
        return l
    }


    @objc private func importDict() {
        let panel = NSOpenPanel()
        // UTType(filenameExtension:) 是可失败初始化器：没有声明 yaml 的应用时返回 nil，
        // 强解包会让「导入词库…」直接崩。用 .plainText 兜底。
        panel.allowedContentTypes = [UTType(filenameExtension: "yaml") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = false
        panel.message = "选择要导入的词库文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let name = try RimeConfig.importDictionary(from: url)
            statusLabel.stringValue = "已导入 \(name)，正在重新部署…"
            deploy()
        } catch {
            statusLabel.stringValue = "导入失败：\(error.localizedDescription)"
        }
    }

    /// 失焦或回车时落盘
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        save(field)
    }

    @objc private func fieldEdited(_ sender: NSTextField) {
        save(sender)
    }

    private func save(_ field: NSTextField) {
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field.identifier?.rawValue {
        case "endpoint": Prefs.polishEndpoint = value
        case "apiKey": Prefs.polishAPIKey = value
        case "model": Prefs.polishModel = value
        default: break
        }
        statusLabel.isHidden = false
        statusLabel.stringValue = "已保存，下一次按快捷键就用新配置"
    }

    @objc private func togglePunct(_ sender: CheckControl) {
        Prefs.asciiPunct = sender.isOn
    }

    @objc private func togglePolish(_ sender: CheckControl) {
        Prefs.polishEnabled = sender.isOn
    }

    /// 只有导入词库会用到：换词库之后必须重新部署
    private func deploy() {
        statusLabel.isHidden = false
        statusLabel.stringValue = "正在重新部署…"
        RimeConfig.redeploy { [weak self] message in
            self?.statusLabel.stringValue = message
        }
    }
}
