import Foundation

/// 一条润色建议。
struct PolishSuggestion {
    /// 原句（用来校验替换范围，也是对比的基准）
    let original: String
    /// 建议表达
    let polished: String
    /// 一句话说明改了什么，显示在小窗标题旁
    let note: String
}

/// 润色后端。原型里有两个实现：本地规则（默认，不联网）与 OpenAI 兼容接口。
protocol Polisher {
    var name: String { get }
    func polish(_ sentence: String, completion: @escaping (PolishSuggestion?) -> Void)
}

// MARK: - 本地规则后端

/// 不联网、立刻返回。原型默认用它，也是没配模型时的兜底。
struct RulePolisher: Polisher {
    let name = "本地规则"

    func polish(_ sentence: String, completion: @escaping (PolishSuggestion?) -> Void) {
        completion(Self.apply(sentence))
    }

    /// 规则按「改动最小、理由说得清」筛：宁可少提，不提没法解释的。
    /// 一句里通常不止一处问题，所以三类规则链式跑，直到不再变化。
    static func apply(_ sentence: String) -> PolishSuggestion? {
        var current = sentence
        var notes: [String] = []
        for _ in 0 ..< 4 {
            var changed = false
            for (out, note) in [dropFiller(current), dedupeRepeat(current),
                                thinRepeatedConnector(current)].compactMap({ $0 }) {
                if out != current {
                    current = out
                    notes.append(note)
                    changed = true
                    break
                }
            }
            if !changed { break }
        }
        guard current != sentence else { return nil }
        return PolishSuggestion(original: sentence, polished: current,
                                note: notes.joined(separator: " · "))
    }

    /// 口语填充词：删掉不损失信息
    private static let fillers = ["就是说", "怎么说呢", "其实吧", "那个", "然后呢", "的话"]

    private static func dropFiller(_ s: String) -> (String, String)? {
        var out = s
        var hit: [String] = []
        for filler in fillers where out.contains(filler) {
            out = out.replacingOccurrences(of: filler, with: "")
            hit.append(filler)
        }
        // 删掉后可能留下连续相同标点
        while out.contains("，，") { out = out.replacingOccurrences(of: "，，", with: "，") }
        while out.contains("。。") { out = out.replacingOccurrences(of: "。。", with: "。") }
        guard !hit.isEmpty, out.count >= 4, out != s else { return nil }
        return (out, "去掉口语填充「\(hit.joined(separator: "」「"))」")
    }

    /// 相邻重复：只处理两字以上的重复，单字叠词是正常汉语（爸爸、看看、慢慢）
    private static func dedupeRepeat(_ s: String) -> (String, String)? {
        let chars = Array(s)
        guard chars.count >= 4 else { return nil }
        for len in stride(from: min(4, chars.count / 2), through: 2, by: -1) {
            var i = 0
            while i + len * 2 <= chars.count {
                let head = String(chars[i ..< i + len])
                let tail = String(chars[i + len ..< i + len * 2])
                if head == tail, !head.trimmingCharacters(in: .whitespaces).isEmpty {
                    var out = chars
                    out.removeSubrange(i ..< i + len)
                    return (String(out), "重复了「\(head)」")
                }
                i += 1
            }
        }
        return nil
    }

    /// 「然后」用了两次以上：换掉第二处，语义不变
    private static func thinRepeatedConnector(_ s: String) -> (String, String)? {
        let parts = s.components(separatedBy: "然后")
        guard parts.count >= 3 else { return nil }
        var out = parts[0]
        for (i, part) in parts.dropFirst().enumerated() {
            out += (i == 0 ? "然后" : "接着") + part
        }
        return (out, "「然后」出现 \(parts.count - 1) 次，换掉一处")
    }
}

// MARK: - OpenAI 兼容后端

/// 填了 endpoint + key 就会用它。
/// 实测 agnes-3.0-flash 一次往返 6 秒左右，超时放到 10 秒；等待期间由面板显示
/// 「改写中」，否则几秒钟没有任何反馈，用起来像坏了。
struct LLMPolisher: Polisher {
    let name = "模型"
    let endpoint: URL
    let apiKey: String
    let model: String

    /// 从配置读；缺任一项返回 nil（调用方回落到本地规则）
    static func fromDefaults() -> LLMPolisher? {
        let d = UserDefaults.standard
        guard let raw = d.string(forKey: "polishEndpoint"), !raw.isEmpty,
              let url = URL(string: raw),
              let key = d.string(forKey: "polishAPIKey"), !key.isEmpty else { return nil }
        let model = d.string(forKey: "polishModel") ?? ""
        return LLMPolisher(endpoint: url, apiKey: key,
                           model: model.isEmpty ? "gpt-4o-mini" : model)
    }

    func polish(_ sentence: String, completion: @escaping (PolishSuggestion?) -> Void) {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let instruction = """
        你是中文写作助手。把用户这句话改得更书面、更简洁，保持原意与语气，不改专有名词。
        只输出改写后的句子本身，不要解释、不要引号、不要前后缀。如果原句已经足够好，输出原句。
        """
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "messages": [
                ["role": "system", "content": instruction],
                ["role": "user", "content": sentence],
            ],
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                completion(nil)
                return
            }
            let out = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty, out != sentence else {
                completion(nil)
                return
            }
            completion(PolishSuggestion(original: sentence, polished: out, note: "模型改写"))
        }.resume()
    }
}

// MARK: - 对外入口

/// 决定用哪个后端：配了模型就用模型，否则本地规则。
enum PolishService {
    static var preferred: Polisher {
        LLMPolisher.fromDefaults() ?? RulePolisher()
    }
}
