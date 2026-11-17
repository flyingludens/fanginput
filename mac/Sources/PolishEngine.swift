import Foundation

/// 两种模式由「有没有选区」决定：选中的是润色，光标是续写。
enum PolishMode {
    /// 改写选中的文字
    case rewrite
    /// 接着光标处往下写
    case continueWriting

    var verb: String {
        switch self {
        case .rewrite: return "润色"
        case .continueWriting: return "续写"
        }
    }
}

/// 一条建议。两种模式共用同一个类型，靠 mode 区分渲染与采纳方式。
struct PolishSuggestion {
    let mode: PolishMode
    /// rewrite：选中的原文；continueWriting：光标前的文字
    let original: String
    /// rewrite：改写结果；continueWriting：接下来要写的文字
    let replacement: String
    /// 一句话说明，显示在窗标题上
    let note: String
    /// continueWriting 展示用：上文尾巴（半透明显示）
    let contextBefore: String
    /// continueWriting 展示用：下文开头（半透明显示）
    let contextAfter: String

    init(mode: PolishMode, original: String, replacement: String, note: String,
         contextBefore: String = "", contextAfter: String = "") {
        self.mode = mode
        self.original = original
        self.replacement = replacement
        self.note = note
        self.contextBefore = contextBefore
        self.contextAfter = contextAfter
    }
}

/// 后端。原型里有两个实现：本地规则（默认，不联网）与 OpenAI 兼容接口。
protocol Polisher {
    var name: String { get }
    /// - Parameters:
    ///   - selected: 有选区的润色模式下是选中的文字；续写时为 nil
    ///   - before: 光标之前的文字（续写要用，润色用来做上下文）
    /// - Parameter after: 光标之后的文字（续写要把前后接起来）
    func suggest(mode: PolishMode, selected: String?, before: String, after: String,
                 completion: @escaping (PolishSuggestion?) -> Void)
}

// MARK: - 本地规则后端

/// 不联网、立刻返回。原型默认用它，也是没配模型时的兜底。
struct RulePolisher: Polisher {
    let name = "本地规则"

    func suggest(mode: PolishMode, selected: String?, before: String, after: String,
                 completion: @escaping (PolishSuggestion?) -> Void) {
        // 规则能做的只有「把病句改掉」，续写要理解语义，不是规则该干的
        guard mode == .rewrite, let selected else {
            completion(nil)
            return
        }
        completion(Self.apply(selected, mode: .rewrite))
    }

    /// 规则按「改动最小、理由说得清」筛：宁可少提，不提没法解释的。
    /// 一句里通常不止一处问题，所以三类规则链式跑，直到不再变化。
    static func apply(_ sentence: String, mode: PolishMode) -> PolishSuggestion? {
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
        return PolishSuggestion(mode: mode, original: sentence, replacement: current,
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
        return (out, "「然后」出现 \(parts.count - 1) 次，换掉 \(parts.count - 2) 处")
    }
}

// MARK: - OpenAI 兼容后端

/// 填了 endpoint + key 就会用它。
/// 实测 agnes-3.0-flash 一次往返 6 秒左右，超时放到 15 秒（与 URLRequest.timeoutInterval 对齐）；
/// 等待期间由面板显示「改写中」，否则几秒钟没有任何反馈，用起来像坏了。
struct LLMPolisher: Polisher {
    let name = "模型"
    let endpoint: URL
    let apiKey: String
    let model: String

    /// 从配置读；缺任一项返回 nil（调用方回落到本地规则）
    static func fromDefaults() -> LLMPolisher? {
        let d = UserDefaults.standard
        // 端点必须是合法 https：URL(string:) 对缺 scheme 的串也返回非 nil（相对 URL），
        // 放任下去 Bearer token 会被发到任意 / 明文地址。key 必须 trim，否则粘贴带换行会拼出非法 header。
        guard let raw = d.string(forKey: "polishEndpoint")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw), url.scheme == "https", url.host != nil,
              let key = d.string(forKey: "polishAPIKey")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        let model = (d.string(forKey: "polishModel") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return LLMPolisher(endpoint: url, apiKey: key,
                           model: model.isEmpty ? "gpt-4o-mini" : model)
    }

    func suggest(mode: PolishMode, selected: String?, before: String, after: String,
                 completion: @escaping (PolishSuggestion?) -> Void) {
        let payload: String
        switch mode {
        case .rewrite:
            payload = selected ?? ""
        case .continueWriting:
            // 光标之后有内容时是「衔接」，没有才是「往下写」
            payload = after.isEmpty
                ? "【光标前】\n\(before)"
                : "【光标前】\n\(before)\n【光标后】\n\(after)"
        }
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(nil)
            return
        }

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let instruction: String
        switch mode {
        case .rewrite:
            instruction = """
            你是中文写作助手。把用户给出的这段文字改得更书面、更简洁，保持原意、            语气与专有名词不变。只输出改写后的文字本身：不要解释、不要引号、            不要前后缀。若原句已经足够好，原样输出。
            """
        case .continueWriting:
            instruction = """
            用户在写中文。给你的是光标之前的文字，请顺着往下写一到两句。            风格与上文一致，不要重复上文已有的内容，不要解释，不要加引号。            只输出接下来要写的文字本身。
            """
        }

        let body: [String: Any] = [
            "model": model,
            // 短文本改写不需要推理链：关掉思考，省一半往返时间
            "reasoning_effort": "none",
            "temperature": mode == .rewrite ? 0.3 : 0.7,
            "messages": [
                ["role": "system", "content": instruction],
                ["role": "user", "content": payload],
            ],
        ]
        do {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            Log.write("polish: 请求体序列化失败 \(error.localizedDescription)")
            completion(nil)
            return
        }

        URLSession.shared.dataTask(with: req) { data, response, error in
            // 401（key 错）/429（限流）/超时/非 2xx 都要能与「模型没给结果」区分，否则用户无法排查。
            if let error {
                Log.write("polish: 请求失败 \(error.localizedDescription)")
                completion(nil)
                return
            }
            if let status = (response as? HTTPURLResponse)?.statusCode,
               !(200 ..< 300).contains(status) {
                Log.write("polish: HTTP \(status)")
                completion(nil)
                return
            }
            guard let data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                completion(nil)
                return
            }
            let out = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty else {
                completion(nil)
                return
            }
            switch mode {
            case .rewrite:
                guard out != payload else { completion(nil); return }
                completion(PolishSuggestion(mode: .rewrite, original: payload,
                                            replacement: out, note: "模型改写"))
            case .continueWriting:
                let joined = trimDuplicatePunctuation(previous: before, addition: out, next: after)
                guard !joined.isEmpty else { completion(nil); return }
                completion(PolishSuggestion(mode: .continueWriting, original: before,
                                            replacement: joined, note: "模型续写"))
            }
        }.resume()
    }
}

/// 接续处不要出现两个连续标点。两个边界都要看：
/// 上文已用标点收尾 → 续写不以标点开头；下文以标点开头 → 续写末尾不重复补。
/// prompt 里已经要求模型注意，但模型不总会照做，出口再兜一道。
func trimDuplicatePunctuation(previous: String, addition: String, next: String) -> String {
    let marks: Set<Character> = ["，", "。", "；", "：", "！", "？", "、", ",", ".", ";", ":"]
    var out = addition

    if let last = previous.last, marks.contains(last),
       let first = out.first, marks.contains(first) {
        out = String(out.dropFirst())
    }
    if let first = next.first, marks.contains(first),
       let last = out.last, marks.contains(last) {
        out = String(out.dropLast())
    }
    return out
}

// MARK: - 对外入口

/// 决定用哪个后端：配了模型就用模型，否则本地规则。
enum PolishService {
    static var preferred: Polisher {
        LLMPolisher.fromDefaults() ?? RulePolisher()
    }
}
