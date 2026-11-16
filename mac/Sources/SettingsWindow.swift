import Cocoa

/// Rime 配置的读写口。
///
/// 设置项全部落在 `~/Library/Rime/*.yaml` 里——那是 librime 自己的配置格式，
/// 不另造一份 JSON 副本，否则两边会分叉。改完调 rime_deployer 重新编译。
enum RimeConfig {
    static let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Rime")
    static var schema: URL { dir.appendingPathComponent("rime_ice.schema.yaml") }
    static var defaults: URL { dir.appendingPathComponent("default.yaml") }

    static func read(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    static func write(_ text: String, to url: URL) {
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// 把形如 `- derive/^([zcs])h/$1/` 的行打开或注释掉
    static func setLine(_ marker: String, enabled: Bool, in url: URL) {
        var lines = read(url).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let bare = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed
            guard bare.contains(marker) else { continue }
            let indent = String(line.prefix { $0 == " " })
            if enabled {
                lines[i] = indent + bare
            } else {
                lines[i] = indent + "# " + bare
            }
        }
        write(lines.joined(separator: "\n"), to: url)
    }

    static func isLineEnabled(_ marker: String, in url: URL) -> Bool {
        read(url).split(separator: "\n").contains { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("#") && t.contains(marker)
        }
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

    /// 声调键开关：一页 6 个时 7890 是声调键，这时没有第 7 个候选，数字选词自然只剩 1-6。
    static var toneKeysEnabled: Bool { pageSize() <= columns }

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
        if raw.contains("\nname:") || raw.hasPrefix("name:") || raw.contains("\n---") {
            body = raw                      // 已经是 Rime 词库
        } else {
            body = convertPlainText(raw, name: base)
        }
        try body.write(to: target, atomically: true, encoding: .utf8)
        attachToImportTables(name)
        return name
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

    /// 把 user_dicts/xxx 挂进 rime_ice.dict.yaml 的 import_tables（幂等）
    private static func attachToImportTables(_ name: String) {
        let url = dir.appendingPathComponent("rime_ice.dict.yaml")
        var lines = read(url).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard !lines.contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- \(name)") }) else { return }
        guard let idx = lines.firstIndex(where: { $0.contains("import_tables:") }) else { return }
        // 插在 import_tables 段的末尾，保持缩进
        var insertAt = idx + 1
        while insertAt < lines.count,
              lines[insertAt].hasPrefix("  - ") || lines[insertAt].trimmingCharacters(in: .whitespaces).isEmpty {
            insertAt += 1
        }
        lines.insert("  - \(name)     # 导入的扩展词库", at: insertAt)
        write(lines.joined(separator: "\n"), to: url)
    }

    /// 重新部署：编译词典、重载配置。耗时几秒到几十秒。
    static func redeploy(completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/rime_deployer")
            p.arguments = ["--build", dir.path, dir.path]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            var message = "部署完成"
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
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 436, height: 470),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "小方输入法 设置"
        w.center()
        w.contentView = build()
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    private func build() -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 12
        outer.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)

        let title = NSTextField(labelWithString: "小方输入法")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        outer.addArrangedSubview(title)

        let subtitle = NSTextField(labelWithString: "引擎 librime 1.17 · 方案 wanxiang · 语法模型 wanxiang-lts-zh-hans")
        subtitle.font = .systemFont(ofSize: 10)
        subtitle.textColor = .secondaryLabelColor
        outer.addArrangedSubview(subtitle)

        outer.addArrangedSubview(group("候选", rows: [
            checkboxRow("声调键（7 / 8 / 9 / 0）",
                        note: "开启：一页 6 个候选，7 / 8 / 9 / 0 打声调。关闭：一页 4 行共 24 个，数字只选当前行的前 6 个，要选下一行按 ↓。",
                        action: #selector(toggleTone(_:)),
                        on: RimeConfig.toneKeysEnabled),
        ]))

        outer.addArrangedSubview(group("词库", rows: [
            buttonRow("导入词库…", action: #selector(importDict)),
            noteRow("支持 .dict.yaml 与纯文本（每行：词 Tab 拼音 Tab 权重，拼音可留空）"),
        ]))

        outer.addArrangedSubview(group("维护", rows: [
            buttonRow("打开配置目录", action: #selector(openConfig)),
            buttonRow("打开日志", action: #selector(openLog)),
            buttonRow("重新部署", action: #selector(redeployNow)),
            buttonRow("重启输入法", action: #selector(restart)),
        ]))

        statusLabel.font = .systemFont(ofSize: 10)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        outer.addArrangedSubview(statusLabel)
        return outer
    }

    /// 一组设置：标题 + 内容，边框用 NSBox 画，跟系统设置的「分组」一致
    private func group(_ title: String, rows: [NSView]) -> NSView {
        let box = NSBox()
        box.boxType = .custom
        box.borderType = .lineBorder
        box.borderColor = .separatorColor
        box.cornerRadius = 6
        box.fillColor = .clear
        box.titlePosition = .atTop
        box.title = title
        box.titleFont = .systemFont(ofSize: 11, weight: .medium)

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(stack)
        if let content = box.contentView {
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                stack.topAnchor.constraint(equalTo: content.topAnchor),
                stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            ])
        }
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 400).isActive = true
        return box
    }

    private func checkboxRow(_ title: String, note: String,
                             action: Selector, on: Bool) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        let box = NSButton(checkboxWithTitle: title, target: self, action: action)
        box.state = on ? .on : .off
        stack.addArrangedSubview(box)
        stack.addArrangedSubview(noteRow(note))
        return stack
    }

    private func buttonRow(_ title: String, action: Selector) -> NSView {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .regular
        return b
    }

    private func noteRow(_ text: String) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byWordWrapping
        label.preferredMaxLayoutWidth = 360
        return label
    }

    private func section(_ text: String) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func check(_ title: String, marker: String, url: URL) -> NSView {
        let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(toggle(_:)))
        box.state = RimeConfig.isLineEnabled(marker, in: url) ? .on : .off
        box.identifier = NSUserInterfaceItemIdentifier(marker)
        return box
    }

    @objc private func toggle(_ sender: NSButton) {
        guard let marker = sender.identifier?.rawValue else { return }
        RimeConfig.setLine(marker, enabled: sender.state == .on, in: RimeConfig.schema)
        deploy()
    }

    @objc private func toggleTone(_ sender: NSButton) {
        // 声调键和「一页多于 6 个候选」是同一件事的两面：一页超过 6 个，
        // 7 / 8 / 9 / 0 就会被引擎拿去选第 7-10 个候选，声调就打不出来了。
        if sender.state == .on {
            RimeConfig.setPageSize(RimeConfig.columns)
        } else if RimeConfig.pageSize() <= RimeConfig.columns {
            RimeConfig.setPageSize(RimeConfig.fullPageSize)
        }
        deploy()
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
        statusLabel.stringValue = "正在重新部署…"
        RimeConfig.redeploy { [weak self] message in
            self?.statusLabel.stringValue = message
        }
    }
}
