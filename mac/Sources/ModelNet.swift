import Foundation

/// 模型网络请求：连接测试与拉取模型列表。被设置 Web 页与模型编辑窗调用。
/// 从原 SwiftUI EditorSheet 中抽出，作为独立活代码保留（不随 SwiftUI 设置页一起删除）。
enum ModelNet {
    static func testConnection(url: URL, key: String, model: String,
                               completion: @escaping (String) -> Void) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"; req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "ping"]],
            "max_tokens": 1,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let started = Date()
        URLSession.shared.dataTask(with: req) { _, response, error in
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            DispatchQueue.main.async {
                if let error { completion("连接失败：\(error.localizedDescription)") }
                else if let code = (response as? HTTPURLResponse)?.statusCode {
                    completion((200..<300).contains(code) ? "连接成功 · \(ms)ms" : "连接失败：HTTP \(code)")
                } else { completion("连接失败") }
            }
        }.resume()
    }

    static func fetchModels(url: URL, key: String,
                            completion: @escaping (Result<String, Error>) -> Void) {
        var base = url.absoluteString
        if let r = base.range(of: "/chat/completions") { base = String(base[..<r.lowerBound]) }
        guard let modelsURL = URL(string: base + "/models") else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法推导 /models 地址"])))
            return
        }
        var req = URLRequest(url: modelsURL)
        req.timeoutInterval = 10
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(error)); return }
                if let code = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) {
                    completion(.failure(NSError(domain: "", code: code, userInfo: [NSLocalizedDescriptionKey: "拉取失败：HTTP \(code)"]))); return
                }
                guard let data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = obj["data"] as? [[String: Any]],
                      let first = list.compactMap({ $0["id"] as? String }).first else {
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有取到模型"]))); return
                }
                completion(.success(first))
            }
        }.resume()
    }
}
