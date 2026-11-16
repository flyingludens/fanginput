import Cocoa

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

    static func write(_ text: String, to url: URL) {
        try? text.write(to: url, atomically: true, encoding: .utf8)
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
        for (i, line) in lines.enumerated() where line.contains("page_size:") {
            let indent = String(line.prefix { $0 == " " })
            let rest = line.components(separatedBy: "page_size:").last ?? ""
            let comment = rest.contains("#") ? "  #" + rest.components(separatedBy: "#").last! : ""
            lines[i] = "\(indent)page_size: \(n)\(comment)"
        }
        write(lines.joined(separator: "\n"), to: defaults)
        cachedPageSize = n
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
            let parts = t.split(whereSeparator: { $0 == "\t" || $0 == "," })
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
        // 插在 import_tables 段的末尾，保持缩进
        var insertAt = idx + 1
        while insertAt < lines.count,
              lines[insertAt].hasPrefix("  - ") || lines[insertAt].trimmingCharacters(in: .whitespaces).isEmpty {
            insertAt += 1
        }
        lines.insert("  - \(name)     # 导入的扩展词库", at: insertAt)
        write(lines.joined(separator: "\n"), to: dictURL)
        return true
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
                p.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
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

/// 分组卡片的底：不画边框，用一块比窗口背景略亮的圆角面把一组行包起来
/// （边框线条在深色下很脏，系统设置也不用）。
private final class Card: NSView {
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(white: 0.19, alpha: 1)
                : NSColor.white
        }.cgColor
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
    }
}

/// 设置窗口：把 Rime 里常用的开关摆出来，改完自动重新部署。
@MainActor
final class SettingsWindow: NSObject {
    static let shared = SettingsWindow()

    private var window: NSWindow?
    private var statusLabel = NSTextField(labelWithString: "")

    func present() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 460),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "小方输入法 设置"
        w.contentView = build()
        // 高度跟着内容走，别在下面留一大片空白
        w.setContentSize(w.contentView?.fittingSize ?? NSSize(width: 440, height: 460))
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    /// 内容宽度：卡片一行到底，窗口两侧各留 20
    private let contentWidth: CGFloat = 400

    private func build() -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 14

        let title = withLabel("小方输入法", size: 20, weight: .semibold, color: .labelColor)
        let subtitle = withLabel("librime 1.17 · 万象词库", size: 12, weight: .regular,
                                 color: .secondaryLabelColor)
        let head = NSStackView(views: [title, subtitle])
        head.orientation = .vertical
        head.alignment = .leading
        head.spacing = 2
        outer.addArrangedSubview(head)
        outer.setCustomSpacing(18, after: head)

        outer.addArrangedSubview(section("候选", rows: [
            infoRow("一页候选", value: "6 个"),
            infoRow("数字选词", value: "1–6 · 只选当前行"),
            infoRow("声调", value: "7 / 8 / 9 / 0"),
            infoRow("展开", value: "[ ] · 4 行 24 个"),
        ]))

        outer.addArrangedSubview(section("词库", rows: [
            actionRow("导入词库…", action: #selector(importDict)),
        ], note: "支持 .dict.yaml 与纯文本：词 Tab 拼音 Tab 权重（拼音可留空）"))

        outer.addArrangedSubview(section("维护", rows: [
            actionRow("打开配置目录", action: #selector(openConfig)),
            actionRow("打开日志", action: #selector(openLog)),
            actionRow("重新部署", action: #selector(redeployNow)),
            actionRow("重启输入法", action: #selector(restart)),
        ]))

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true
        outer.addArrangedSubview(statusLabel)
        statusLabel.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let box = NSView()
        outer.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(outer)
        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: box.topAnchor, constant: 22),
            outer.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 20),
            outer.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -20),
            outer.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -18),
        ])
        return box
    }

    /// 一组设置：小标题在外，内容在一块圆角卡片里，行之间用细线分隔
    private func section(_ title: String, rows: [NSView], note: String? = nil) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5

        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.alignment = .left
        stack.addArrangedSubview(label)

        let card = Card()
        card.translatesAutoresizingMaskIntoConstraints = false
        let inner = NSStackView()
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 0
        inner.translatesAutoresizingMaskIntoConstraints = false
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let sep = separator()
                inner.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
            }
            inner.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        }
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            card.widthAnchor.constraint(equalToConstant: contentWidth),
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        stack.addArrangedSubview(card)

        if let note {
            let n = NSTextField(wrappingLabelWithString: note)
            n.font = .systemFont(ofSize: 11)
            n.textColor = .secondaryLabelColor
            n.alignment = .left
            n.preferredMaxLayoutWidth = contentWidth
            stack.setCustomSpacing(6, after: card)
            stack.addArrangedSubview(n)
            n.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        }
        return stack
    }

    private func separator() -> NSView {
        let holder = NSView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(line)
        NSLayoutConstraint.activate([
            holder.heightAnchor.constraint(equalToConstant: 1),
            line.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 14),
            line.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -14),
            line.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        return holder
    }

    /// 只显示信息的行：左边名字，右边浅色值，整行同高
    private func infoRow(_ title: String, value: String) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let name = NSTextField(labelWithString: title)
        name.font = .systemFont(ofSize: 13)
        name.alignment = .left
        let val = NSTextField(labelWithString: value)
        val.font = .systemFont(ofSize: 12)
        val.textColor = .secondaryLabelColor
        val.alignment = .right
        name.translatesAutoresizingMaskIntoConstraints = false
        val.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(name)
        row.addSubview(val)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 34),
            name.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            val.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            val.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            val.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 8),
        ])
        return row
    }

    /// 可点的行：整行都能点，不用一堆小按钮
    private func actionRow(_ title: String, action: Selector) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.alignment = .left
        button.font = .systemFont(ofSize: 13)
        button.contentTintColor = .labelColor
        // 整行宽的按钮会画出键盘焦点环，看着像个输入框
        button.focusRingType = .none
        button.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(button)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 36),
            button.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            button.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
            button.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        return row
    }

    private func withLabel(_ text: String, size: CGFloat, weight: NSFont.Weight,
                           color: NSColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.alignment = .left
        return l
    }


    @objc private func importDict() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "yaml")!, .plainText].compactMap { $0 }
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

    @objc private func openConfig() { NSWorkspace.shared.open(RimeConfig.dir) }
    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/BestInput.log"))
    }
    @objc private func redeployNow() { deploy() }
    @objc private func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["BestInput"]
        try? p.run()
    }

    private func deploy() {
        statusLabel.isHidden = false
        statusLabel.stringValue = "正在重新部署…"
        RimeConfig.redeploy { [weak self] message in
            self?.statusLabel.stringValue = message
        }
    }
}
