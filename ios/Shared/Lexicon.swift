/// 词库：从 ios/Resources/lexicon.tsv 加载（tools/build_ios_lexicon.py 生成），
/// 三个倒排索引支撑四种查询路径：精确全拼 / 模糊音 / 简拼 / 末段前缀补全。
import Foundation

struct LexiconEntry {
    let word: String
    let pinyin: String   // 空格分隔的音节串
    let weight: Int
}

final class Lexicon {
    static let shared = Lexicon()

    private(set) var entries: [LexiconEntry] = []
    /// 全拼（音节串，空格连接）→ 词条下标
    private var mainIndex: [String: [Int]] = [:]
    /// 简拼（声母串，无分隔）→ 词条下标
    private var initialsIndex: [String: [Int]] = [:]
    /// 首音节 → 词条下标（末段前缀补全在这个桶里过滤）
    private var firstSyllableIndex: [String: [Int]] = [:]
    private(set) var loaded = false

    func load() {
        guard !loaded else { return }
        guard let url = Bundle.main.url(forResource: "lexicon", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        var newEntries: [LexiconEntry] = []
        var main: [String: [Int]] = [:]
        var initials: [String: [Int]] = [:]
        var first: [String: [Int]] = [:]

        text.split(separator: "\n").enumerated().forEach { idx, line in
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { return }
            let word = String(cols[0])
            let pinyin = String(cols[1])
            guard let weight = Int(cols[2]), weight > 0, !word.isEmpty else { return }
            let index = newEntries.count
            newEntries.append(LexiconEntry(word: word, pinyin: pinyin, weight: weight))
            main[pinyin, default: []].append(index)
            let initialsKey = pinyin.split(separator: " ").map { String($0.prefix(1)) }.joined()
            initials[initialsKey, default: []].append(index)
            if let firstSyll = pinyin.split(separator: " ").first {
                first[String(firstSyll), default: []].append(index)
            }
        }
        entries = newEntries
        mainIndex = main
        initialsIndex = initials
        firstSyllableIndex = first
        loaded = true
    }

    /// 精确全拼
    func lookupExact(key: String) -> [Int] { mainIndex[key] ?? [] }

    /// 简拼
    func lookupInitials(key: String) -> [Int] { initialsIndex[key] ?? [] }

    /// 首音节桶 + 全拼前缀过滤（末段前缀补全）
    func lookupPrefix(completeSyllables: [String], partial: String) -> [Int] {
        guard let firstSyll = completeSyllables.first else { return [] }
        let bucket = firstSyllableIndex[firstSyll] ?? []
        let prefix = (completeSyllables + [partial]).joined(separator: " ")
        // hasPrefix 要按音节边界比："bu s" 不会误中 "bu shi" 里的 "bu si"？
        // 会——"bu si" 的串是 "bu si"，hasPrefix("bu s") 为真，但 si 的声母 s
        // 与打出的 s 一致，这条候选本来就是合理的前缀补全，接受。
        return bucket.filter { entries[$0].pinyin.hasPrefix(prefix) }
    }

    /// 单字读音查询（学习回放用，暂未使用，保留）
    func entry(at index: Int) -> LexiconEntry { entries[index] }
}
