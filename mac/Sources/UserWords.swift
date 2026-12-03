import Foundation
import AppKit

/// 用户常用词记录：把上屏的词按出现次数存一份，供设置「词库」页查看 / 开关 / 重置。
///
/// 与 librime 自身的用户学习（userdb，会影响候选排序）是两回事——这份是**可见、可清**
/// 的记录。跨进程共享同一个 JSON 文件：输入法进程写入，设置进程读取/清空。
final class UserWords {
    static let shared = UserWords()

    private let fileURL: URL
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.yg.inputmethod.fanginput.userWordsIO")
    private var counts: [String: Int] = [:]
    private var lastResetStamp = UserDefaults.standard.double(forKey: "userWordsResetAt")
    private let maxEntries = 2000

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let base = support.appendingPathComponent("fanginput", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("userWords.json")

        // 改名前的目录叫 BestInput。不搬的话老用户的词频留在旧目录里成为孤儿，
        // 新位置读不到就当空词库处理，升级一次等于静默清零。
        let legacy = support.appendingPathComponent("BestInput/userWords.json")
        if !FileManager.default.fileExists(atPath: fileURL.path),
           FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: fileURL)
            Log.write("userWords: 从旧目录迁移词频 \(legacy.path)")
        }
        reload()
    }

    /// 是否记录常用词（默认开）。UserDefaults 同 bundle 跨进程共享。
    var enabled: Bool {
        get { (UserDefaults.standard.object(forKey: "userWordsEnabled") as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "userWordsEnabled") }
    }

    /// 从磁盘重读（跨进程：设置页可能刚重置过）。
    func reload() {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: Int].self, from: data) else {
            counts = [:]
            return
        }
        counts = decoded
    }

    /// 记录一次上屏的文本。只收含中文/字母的词，跳过标点、空白、超长串。
    func record(_ text: String) {
        guard enabled else { return }
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.count <= 20 else { return }
        let meaningful = word.unicodeScalars.contains { scalar in
            CharacterSet.alphanumerics.contains(scalar) || (0x4E00 ... 0x9FFF).contains(scalar.value)
        }
        guard meaningful else { return }

        // 设置页重置会写一个时间戳；变了才重读，避免每次上屏都读盘
        let stamp = UserDefaults.standard.double(forKey: "userWordsResetAt")
        if stamp != lastResetStamp {
            reload()
            lastResetStamp = stamp
        }
        lock.lock()
        counts[word, default: 0] += 1
        if counts.count > maxEntries {
            let kept = counts.sorted { $0.value > $1.value }.prefix(maxEntries)
            counts = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        let snapshot = counts
        lock.unlock()
        save(snapshot)
    }

    /// 内存里的词频快照（不读盘，供每次刷新候选时重排用）
    func snapshotCounts() -> [String: Int] {
        lock.lock()
        defer { lock.unlock() }
        return counts
    }

    func top(_ n: Int) -> [(word: String, count: Int)] {
        reload()
        lock.lock()
        defer { lock.unlock() }
        return counts.sorted { $0.value > $1.value }.prefix(n).map { ($0.key, $0.value) }
    }

    var wordCount: Int {
        reload()
        lock.lock()
        defer { lock.unlock() }
        return counts.count
    }

    var totalCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return counts.values.reduce(0, +)
    }

    /// 在访达里定位词库文件（不存在先落一个空文件，避免定位失败）
    func revealInFinder() {
        if !FileManager.default.fileExists(atPath: fileURL.path) { writeNow([:]) }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    func reset() {
        let stamp = Date().timeIntervalSince1970
        UserDefaults.standard.set(stamp, forKey: "userWordsResetAt")
        lastResetStamp = stamp
        lock.lock()
        counts = [:]
        lock.unlock()
        writeNow([:])   // 重置必须立即落盘：设置进程可能马上退出
    }

    private func save(_ snapshot: [String: Int]) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        ioQueue.async { try? data.write(to: self.fileURL, options: .atomic) }
    }

    private func writeNow(_ snapshot: [String: Int]) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
