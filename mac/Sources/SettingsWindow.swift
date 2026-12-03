import Cocoa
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
        # 由 fanginput 导入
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

    // MARK: - 模糊音 / 词库 设置

    /// 当前激活方案名（default.yaml schema_list 第一项）
    static var activeSchemaName: String? { value(after: "- schema:", in: read(defaults)) }

    /// 开/关模糊音：写/删 <方案>.custom.yaml，向 speller algebra 追加模糊音组。
    /// 模糊音用 derive 追加别名，精确拼写仍命中且排在前，所以"精确优先"天然成立。
    @discardableResult
    static func setFuzzyPinyin(_ on: Bool) -> Bool {
        guard let schema = activeSchemaName else { return false }
        let url = dir.appendingPathComponent("\(schema).custom.yaml")
        if on {
            let groups = ["模糊音_z_zh", "模糊音_c_ch", "模糊音_s_sh", "模糊音_nl",
                          "模糊音_hf", "模糊音_kg", "模糊音_rl", "模糊音_en_eng", "模糊音_in_ing"]
            var lines = ["# 由 fanginput 设置：模糊音（derive 追加别名，精确输入仍优先）",
                         "patch:", "  speller/algebra/__patch:", "    - wanxiang_algebra:/base/全拼"]
            for g in groups { lines.append("    - wanxiang_algebra:/\(g)") }
            return write(lines.joined(separator: "\n") + "\n", to: url)
        } else {
            try? FileManager.default.removeItem(at: url)
            return true
        }
    }

    /// 词典文件（活方案）的 import_tables 行区间
    private static func importTableRegion() -> (url: URL, lines: [String], bodyStart: Int, bodyEnd: Int)? {
        guard let url = try? activeDictYaml() else { return nil }
        let lines = read(url).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let i = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("import_tables:") }) else { return nil }
        var j = i + 1
        while j < lines.count {
            let t = lines[j].trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("- ") || t.hasPrefix("#") { j += 1; continue }
            break
        }
        return (url, lines, i + 1, j)
    }

    /// 取某行里的词典名（"  - dicts/jichu  #..." -> "jichu"）
    private static func dictName(inLine line: String) -> String? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let r = t.range(of: "- ") else { return nil }
        var rest = String(t[r.upperBound...])
        if let h = rest.firstIndex(of: "#") { rest = String(rest[..<h]) }
        rest = rest.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        return (rest as NSString).lastPathComponent.replacingOccurrences(of: ".dict.yaml", with: "")
            .replacingOccurrences(of: ".userdb", with: "")
    }

    /// 已导入的词典名字（import_tables 里未注释项）
    static func importedDictionaries() -> [String] {
        guard let r = importTableRegion() else { return [] }
        var out: [String] = []
        for k in r.bodyStart..<r.bodyEnd {
            let t = r.lines[k].trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") || !t.hasPrefix("- ") { continue }
            if let n = dictName(inLine: r.lines[k]) { out.append(n) }
        }
        return out
    }

    /// 某词典文件是否已在本地（dicts/ 或 user_dicts/）
    static func dictFileExists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent("dicts/\(name).dict.yaml").path)
            || FileManager.default.fileExists(atPath: userDictDir.appendingPathComponent("\(name).dict.yaml").path)
    }

    /// 本地 dicts/ 里已有的词典名（可添加但当前未启用）
    static func localDictionaryFiles() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("dicts").path)) ?? []
        return names.filter { $0.hasSuffix(".dict.yaml") }
            .map { $0.replacingOccurrences(of: ".dict.yaml", with: "") }.sorted()
    }

    /// 启/停某词典：在 import_tables 里注释/取消注释对应行；不存在则追加。
    @discardableResult
    static func setDictionary(_ name: String, enabled: Bool) -> Bool {
        guard let r = importTableRegion() else { return false }
        var lines = r.lines
        // 找匹配行（含被注释的）
        var found = -1
        for k in r.bodyStart..<r.bodyEnd {
            if dictName(inLine: lines[k]) == name { found = k; break }
        }
        if enabled {
            if found >= 0 {
                let t = lines[found].trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("#") {
                    // 去掉注释符，恢复该行
                    if let hash = lines[found].range(of: "#") {
                        lines[found] = String(lines[found][..<hash.lowerBound]).trimmingCharacters(in: .whitespaces) + "  # 已启用"
                    }
                }
            } else {
                // 追加到 import_tables 末尾（沿用两空格缩进）
                lines.insert("  - dicts/\(name)      # 由 fanginput 启用", at: r.bodyEnd)
            }
        } else {
            if found >= 0 {
                let indent = String(lines[found].prefix { $0 == " " })
                let content = lines[found].trimmingCharacters(in: .whitespaces)
                if !content.hasPrefix("#") {
                    lines[found] = "\(indent)#\(content)"
                }
            }
        }
        return write(lines.joined(separator: "\n"), to: r.url)
    }

    /// 在线词库目录（万象数据发布：amzxyz/rime-wanxiang-data，dict-nightly）。
    /// 这些是 wanxiang.dict.yaml 里注释掉的扩展词库；需先下载到 dicts/ 再启用。
    static let onlineDictBase = "https://github.com/amzxyz/rime-wanxiang-data/releases/download/dict-nightly"
    static func onlineDictionaries() -> [(name: String, title: String)] {
        [("yixue", "医学"), ("huaxue", "化学"), ("yaopin", "药品"),
         ("wuzhong", "物种多样性"), ("taifeng", "台风表"),
         ("fangyan", "方言"), ("shici", "更多诗词")]
    }

    /// 下载在线词库到 dicts/<name>.dict.yaml。完成回调 (成功?, 消息)。
    static func downloadDictionary(_ name: String, completion: @escaping (Bool, String) -> Void) {
        guard let url = URL(string: "\(onlineDictBase)/\(name).dict.yaml") else { completion(false, "URL 无效"); return }
        URLSession.shared.dataTask(with: url) { data, resp, err in
            DispatchQueue.main.async {
                if let err { completion(false, "下载失败：\(err.localizedDescription)"); return }
                if let code = (resp as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) {
                    completion(false, "下载失败：HTTP \(code)"); return
                }
                guard let data, !data.isEmpty else { completion(false, "下载为空"); return }
                let dest = dir.appendingPathComponent("dicts/\(name).dict.yaml")
                do { try data.write(to: dest); completion(true, "已下载 \(name)") }
                catch { completion(false, "写入失败：\(error.localizedDescription)") }
            }
        }.resume()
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

/// 一套模型配置。密钥单独存本地偏好（modelAPIKeys，按 id），主页不回显。
struct ModelProfile: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var endpoint: String
    var model: String
    /// 拉取到的可用模型列表（随配置保存；旧配置没有）。
    var models: [String]?
    /// 接口协议；旧配置没有时按 OpenAI 兼容。
    var apiType: String?

    var resolvedApiType: String { apiType ?? "openai" }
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

    private static let themeColorKey = "themeColor"

    /// 主题色（#RRGGBB）。默认纯黑。用于候选条选中高亮、开关等强调处；设置里可改。
    static var themeColor: String {
        get { UserDefaults.standard.string(forKey: themeColorKey) ?? "#000000" }
        set { UserDefaults.standard.set(newValue, forKey: themeColorKey) }
    }

    private static let polishKey = "polishEnabled"

    /// 润色建议：一句结束上屏后，在输入行上方给建议表达
    static var polishEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: polishKey) }
        set { UserDefaults.standard.set(newValue, forKey: polishKey) }
    }

    private static let animationsKey = "animationsEnabled"

    /// 界面动效开关：候选窗/润色 tooltip 的弹出/收起动画。默认开。
    static var animationsEnabled: Bool {
        get { (UserDefaults.standard.object(forKey: animationsKey) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: animationsKey) }
    }

    private static let fuzzyKey = "fuzzyPinyin"

    /// 模糊音开关：开启后向 Rime 追加模糊音别名（derive 追加，精确码仍优先）。
    static var fuzzyPinyin: Bool {
        get { UserDefaults.standard.bool(forKey: fuzzyKey) }
        set { UserDefaults.standard.set(newValue, forKey: fuzzyKey) }
    }

    private static let englishKeyKey = "englishSwitchKey"

    /// 中英切换键：轻点它就在「中文输入」和「英文直通」之间切换，不用切输入法。
    /// 取值 "shift"（默认）/ "control" / "none"（关闭，只能从输入法菜单切）。
    static var englishSwitchKey: String {
        get {
            let v = UserDefaults.standard.string(forKey: englishKeyKey) ?? "control+shift"
            return ["shift", "control", "control+shift", "none"].contains(v) ? v : "control+shift"
        }
        set {
            let allowed = ["shift", "control", "control+shift", "none"]
            UserDefaults.standard.set(allowed.contains(newValue) ? newValue : "control+shift",
                                      forKey: englishKeyKey)
        }
    }

    private static let autoAppSwitchKey = "autoAppSwitch"

    /// 按当前应用自动切换中英文的总开关。默认关；打开后未单独设置的应用默认英文。
    static var autoAppSwitchEnabled: Bool {
        get { (UserDefaults.standard.object(forKey: autoAppSwitchKey) as? Bool) ?? false }
        set { UserDefaults.standard.set(newValue, forKey: autoAppSwitchKey) }
    }

    private static let knownAppsKey = "knownApps"

    /// 懒加载的已识别应用：bundle id → 显示名。只记录用输入法激活过的应用。
    static var knownApps: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: knownAppsKey) as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: knownAppsKey) }
    }

    /// 记录识别到的应用；返回是否新增或名字变化（用于通知设置页刷新）。
    @discardableResult
    static func recordApp(bundleID: String, name: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        var apps = knownApps
        if apps[bundleID] == name { return false }
        apps[bundleID] = name
        knownApps = apps
        return true
    }

    private static let appModesKey = "appModes"

    /// bundle id → "zh" / "en"；未设置按 "en" 处理。
    static var appModes: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: appModesKey) as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: appModesKey) }
    }

    static func appMode(for bundleID: String) -> String {
        appModes[bundleID] == "zh" ? "zh" : "en"
    }

    static func setAppMode(bundleID: String, mode: String) {
        guard !bundleID.isEmpty else { return }
        var modes = appModes
        modes[bundleID] = (mode == "zh") ? "zh" : "en"
        appModes = modes
    }

    private static let contextLengthKey = "contextLength"

    /// 润色/续写时从光标前读取的最大字数（读太多既慢又贵）。非法值回落 400。
    static var contextLength: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: contextLengthKey)
            return v > 0 ? min(4000, max(100, v)) : 400
        }
        set { UserDefaults.standard.set(min(4000, max(100, newValue)), forKey: contextLengthKey) }
    }

    // MARK: - 模型配置（可多套；主页只选当前模型，端点/密钥只在「配置模型」页出现）

    private static let profilesKey = "modelProfiles"
    private static let selectedKey = "selectedModelProfile"

    static var modelProfiles: [ModelProfile] {
        get {
            if let data = UserDefaults.standard.data(forKey: profilesKey),
               let list = try? JSONDecoder().decode([ModelProfile].self, from: data) {
                return list
            }
            return migrateLegacyIfNeeded()
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: profilesKey)
        }
    }

    static var selectedProfileID: String? {
        get { UserDefaults.standard.string(forKey: selectedKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedKey) }
    }

    static var selectedProfile: ModelProfile? {
        let list = modelProfiles
        if let id = selectedProfileID, let p = list.first(where: { $0.id == id }) { return p }
        return list.first
    }

    private static let disabledKey = "disabledModelProfileIDs"

    /// 被停用的模型（开关关掉）。停用不影响已保存的配置，只是不参与轮换/选择。
    static var disabledProfileIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: disabledKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: disabledKey) }
    }

    static func isProfileEnabled(_ id: String) -> Bool {
        !disabledProfileIDs.contains(id)
    }

    static func setProfileEnabled(_ id: String, _ enabled: Bool) {
        var set = disabledProfileIDs
        if enabled { set.remove(id) } else { set.insert(id) }
        disabledProfileIDs = set
        // 停用当前选中的模型时，退到第一个仍启用的模型
        if !enabled, selectedProfileID == id {
            selectedProfileID = modelProfiles.first { isProfileEnabled($0.id) }?.id
        }
    }

    private static let disabledModelsKey = "disabledModels"

    /// 被关掉的模型（列表里每行的开关）。键是「配置 id + 模型名」。
    ///
    /// 为什么与 disabledProfileIDs 分开：那条按配置记，管的是「这条配置整体是否参与」；
    /// 列表里一行是一个模型，关掉的是某一个模型。两者粒度不同，混用一个键会互相覆盖。
    static var disabledModels: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: disabledModelsKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: disabledModelsKey) }
    }

    static func modelKey(_ profileID: String, _ model: String) -> String { profileID + "\u{1F}" + model }

    static func isModelEnabled(_ profileID: String, _ model: String) -> Bool {
        !disabledModels.contains(modelKey(profileID, model))
    }

    static func setModelEnabled(_ profileID: String, _ model: String, _ enabled: Bool) {
        var set = disabledModels
        let k = modelKey(profileID, model)
        if enabled { set.remove(k) } else { set.insert(k) }
        disabledModels = set
    }

    private static let apiKeysKey = "modelAPIKeys"
    static func apiKey(for id: String) -> String {
        (UserDefaults.standard.dictionary(forKey: apiKeysKey) as? [String: String])?[id] ?? ""
    }
    static func setAPIKey(_ value: String, for id: String) {
        var dict = (UserDefaults.standard.dictionary(forKey: apiKeysKey) as? [String: String]) ?? [:]
        if value.isEmpty { dict.removeValue(forKey: id) } else { dict[id] = value }
        UserDefaults.standard.set(dict, forKey: apiKeysKey)
    }

    /// 旧的单配置（endpoint/key/model 三个键）迁移成一套 profile，只迁一次。
    private static func migrateLegacyIfNeeded() -> [ModelProfile] {
        let d = UserDefaults.standard
        let endpoint = d.string(forKey: "polishEndpoint") ?? ""
        let model = d.string(forKey: "polishModel") ?? ""
        let legacyKey = d.string(forKey: "polishAPIKey") ?? ""
        d.removeObject(forKey: "polishEndpoint")
        d.removeObject(forKey: "polishModel")
        d.removeObject(forKey: "polishAPIKey")
        guard !endpoint.isEmpty else { return [] }
        let id = UUID().uuidString
        let profile = ModelProfile(id: id, name: model.isEmpty ? "默认模型" : model,
                                   endpoint: endpoint, model: model.isEmpty ? "gpt-4o-mini" : model)
        if !legacyKey.isEmpty { setAPIKey(legacyKey, for: id) }
        let list = [profile]
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: profilesKey)
        selectedProfileID = id
        return list
    }
}

/// 词库导入：弹出文件选择并写入 Rime，只做这一件事（设置 Web 页调用）。
enum DictImporter {
    static func importPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "yaml") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = false
        panel.message = "选择要导入的词库文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try RimeConfig.importDictionary(from: url)
            RimeConfig.redeploy { _ in }
        } catch {
            NSSound.beep()
        }
    }
}
