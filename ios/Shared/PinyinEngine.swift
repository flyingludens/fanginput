/// 拼音引擎：切分 → 四路查询 → 打分排序 → 学习。
///
/// 与 proto/engine.py 的差距要诚实：这里是简化版（单层计数、无 bigram、无迟滞），
/// 目标是 iOS 键盘扩展的内存/延迟预算内先把「打拼音出词」做对。排序模型升级
/// 沿用 proto 那套断言再移植。
import Foundation

struct Candidate {
    let word: String
    let pinyin: String
    let score: Double
}

struct Segment {
    let text: String       // 用户打出的字母
    let syllable: String   // 规范音节（模糊时与 text 不同）
    let fuzzy: Bool
    let isPrefix: Bool     // 末段前缀补全
}

struct Segmenting {
    let segments: [Segment]
    var cost: Double {     // 越小越好：段数少、无模糊、非前缀
        let fuzzyCount = Double(segments.filter(\.fuzzy).count)
        let prefixCount = Double(segments.filter(\.isPrefix).count)
        return Double(segments.count) + fuzzyCount * 2 + prefixCount * 3
    }
    var joined: String { segments.map(\.syllable).joined(separator: " ") }
    var allSingleLetters: Bool { !segments.isEmpty && segments.allSatisfy { $0.text.count == 1 } }
}

final class PinyinEngine {
    private let lexicon = Lexicon.shared
    /// 模糊音开关（设置页控制，键盘 viewWillAppear 时刷新）
    var fuzzyEnabled = true
    /// 用户学习：(全拼|词) → 计数。简化版单层计数；上限防无限膨胀。
    private var learning: [String: Int] = [:]
    private static let learningKey = "bestinput_user_learning_v1"
    private static let learningCap = 4000

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.learningKey),
           let saved = try? JSONDecoder().decode([String: Int].self, from: data) {
            learning = saved
        }
    }

    var isReady: Bool { lexicon.loaded }

    func loadLexicon(from url: URL? = nil) { lexicon.load(from: url) }

    // MARK: - 切分

    /// 对输入做动态切分：每个位置尝试所有匹配的音节（含模糊派生），
    /// 末段额外加「音节前缀」变体（"bush" → bu + sh‥，渐进打词的关键）。
    /// 每个起点最多保留 4 个分支防爆。
    func segment(_ input: String) -> [Segmenting] {
        let chars = Array(input.lowercased())
        var memo: [Int: [Segmenting]] = [:]

        func best(i: Int) -> [Segmenting] {
            if i == chars.count { return [Segmenting(segments: [])] }
            if let hit = memo[i] { return hit }
            var out: [Segmenting] = []
            let rest = String(chars[i...])
            let maxLen = min(6, rest.count)
            for len in 1 ... maxLen {
                let typed = String(rest.prefix(len))
                for (syllable, fuzzy) in Syllabary.fuzzyKeyMap[typed] ?? []
                where fuzzyEnabled || !fuzzy {
                    for tail in best(i: i + len) {
                        let seg = Segment(text: typed, syllable: syllable,
                                          fuzzy: fuzzy, isPrefix: false)
                        out.append(Segmenting(segments: [seg] + tail.segments))
                    }
                }
            }
            // 末段前缀补全：剩余部分是更长音节的严格前缀时，加一条前缀变体。
            // 与完整匹配并存（"bush" 既要 bu+sh 精确、也要 bu+sh‥ 前缀出「部署」）。
            let prefixLen = Syllabary.strictPrefixLength(of: rest)
            if prefixLen > 0 {
                let typed = String(rest.prefix(prefixLen))
                if let representative = Syllabary.syllables.first(where: { $0.hasPrefix(typed) }) {
                    for tail in best(i: i + prefixLen) {
                        let seg = Segment(text: typed, syllable: representative,
                                          fuzzy: false, isPrefix: true)
                        out.append(Segmenting(segments: [seg] + tail.segments))
                    }
                }
            }
            // 分数低的排前，每个位置截断，防组合爆炸
            out.sort { $0.cost < $1.cost }
            if out.count > 4 { out = Array(out.prefix(4)) }
            memo[i] = out
            return out
        }

        return best(i: 0)
    }

    // MARK: - 查询

    /// 调试用：暴露切分结果（harness 验证用，键盘路径不走）
    func debugSegment(_ input: String) -> [Segmenting] { segment(input) }

    func candidates(for input: String) -> [Candidate] {
        guard isReady, !input.isEmpty else { return [] }
        var best: [String: Candidate] = [:]   // word 去重（同词不同路径取高分）

        func add(_ index: Int, score: Double) {
            let e = lexicon.entry(at: index)
            let boosted = score + userBoost(pinyin: e.pinyin, word: e.word)
            if let old = best[e.word], old.score >= boosted { return }
            best[e.word] = Candidate(word: e.word, pinyin: e.pinyin, score: boosted)
        }

        for seg in segment(input) {
            if seg.allSingleLetters, seg.segments.count >= 2 {
                let key = seg.segments.map(\.text).joined()
                for idx in lexicon.lookupInitials(key: key) {
                    add(idx, score: logWeight(idx) - 0.35)  // 简拼折减（与 mac 端一致）
                }
            }
            if seg.segments.contains(where: \.isPrefix) {
                let complete = seg.segments.filter { !$0.isPrefix }.map(\.syllable)
                let partial = seg.segments.last?.text ?? ""
                for idx in lexicon.lookupPrefix(completeSyllables: complete, partial: partial) {
                    add(idx, score: logWeight(idx) - 0.20)
                }
            } else {
                // 精确键 + 模糊替换组合（限制只替换前 2 个模糊段，防组合爆炸）
                for key in keyVariants(of: seg) {
                    for idx in lexicon.lookupExact(key: key) {
                        add(idx, score: logWeight(idx))
                    }
                }
            }
        }

        return best.values.sorted { $0.score > $1.score }.prefix(12).map { $0 }
    }

    private func logWeight(_ index: Int) -> Double {
        log10(Double(lexicon.entry(at: index).weight) + 1)
    }

    /// 段落组合出候选键：非模糊段取规范音节；模糊段在「派生音节/原样」之间组合。
    private func keyVariants(of seg: Segmenting) -> [String] {
        var results: [String] = []
        var current: [String] = []
        var replaced = 0
        func walk(_ i: Int) {
            if i == seg.segments.count {
                results.append(current.joined(separator: " "))
                return
            }
            let s = seg.segments[i]
            let options = s.fuzzy && replaced < 2 ? [s.syllable, s.text] : [s.syllable]
            for opt in options {
                if opt != s.syllable { replaced += 1 }
                current.append(opt)
                walk(i + 1)
                current.removeLast()
                if opt != s.syllable { replaced -= 1 }
            }
        }
        walk(0)
        return results
    }

    // MARK: - 九键（T9）

    /// 九键查询：输入数字串，按「词的整条拼音的 T9 数字串」做前缀匹配。
    /// 用户渐进打字（"24" 还没打完 "bian"），所以走首数字桶 + hasPrefix。
    func candidatesT9(for digits: String) -> [Candidate] {
        guard isReady, !digits.isEmpty else { return [] }
        lexicon.loadT9IfNeeded()
        let digitSet = Set("23456789")
        guard digits.allSatisfy({ digitSet.contains($0) }) else { return [] }
        var best: [String: Candidate] = [:]
        for idx in lexicon.lookupT9(digits: digits) {
            let e = lexicon.entry(at: idx)
            let score = log10(Double(e.weight) + 1) + userBoost(pinyin: e.pinyin, word: e.word)
            if let old = best[e.word], old.score >= score { continue }
            best[e.word] = Candidate(word: e.word, pinyin: e.pinyin, score: score)
        }
        return best.values.sorted { $0.score > $1.score }.prefix(12).map { $0 }
    }

    // MARK: - 学习

    private func userBoost(pinyin: String, word: String) -> Double {
        let n = learning["\(pinyin)|\(word)"] ?? 0
        return Double(min(n, 5)) * 0.5
    }

    /// 上屏反馈：同一 (全拼, 词) 计数 +1，封顶 5，等效 boost 2.5。
    func learn(pinyin: String, word: String) {
        let key = "\(pinyin)|\(word)"
        learning[key] = min((learning[key] ?? 0) + 1, 5)
        if learning.count > Self.learningCap {
            // 简单裁剪：随机丢一半（学习是加速器不是资产，丢得起）
            let drop = learning.keys.prefix(learning.count - Self.learningCap / 2)
            for k in drop { learning.removeValue(forKey: k) }
        }
        if let data = try? JSONEncoder().encode(learning) {
            UserDefaults.standard.set(data, forKey: Self.learningKey)
        }
    }
}
