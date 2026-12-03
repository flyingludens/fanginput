import Foundation

/// 版本检查：读 GitHub Releases 的最新 tag，与本机版本比较。
///
/// 为什么走 GitHub Releases 而不是自己搭接口：这个项目只有一个发布渠道，
/// 版本号已经在那里了，再维护一份只会两边不同步。
enum UpdateCheck {
    /// 仓库的 tag 列表，按提交时间倒序取第一条。
    ///
    /// 为什么用 tags 而不是 releases/latest：没建 Release 时那个接口一律 404，
    /// 用户看到的是「请求失败」而不是「还没有新版本」。打了 tag 就能比版本。
    static let tagsURL = URL(string: "https://api.github.com/repos/flyingludens/fanginput/tags?per_page=10")!

    /// 发布页，供「打开发布页」按钮使用。
    static let releasesPageURL = URL(string: "https://github.com/flyingludens/fanginput/releases")!

    struct Release: Equatable {
        let version: String     // 去掉前缀 v 的版本号，如 "0.2.0"
        let pageURL: URL
        let notes: String
    }

    enum CheckError: LocalizedError {
        case network(String)
        case http(Int)
        case malformed
        case noRelease

        /// 测试要按 case 断言，带关联值的枚举得自己给 ==。
        static func == (a: CheckError, b: CheckError) -> Bool {
            switch (a, b) {
            case (.network(let x), .network(let y)): return x == y
            case (.http(let x), .http(let y)): return x == y
            case (.malformed, .malformed), (.noRelease, .noRelease): return true
            default: return false
            }
        }

        var errorDescription: String? {
            switch self {
            case .network(let m): return "网络错误：\(m)"
            case .http(let code):
                // 403/429 在 GitHub 上几乎都是未认证请求的限流（每 IP 每小时 60 次），
                // 给一句能指导下一步的话，比裸的状态码有用。
                if code == 403 || code == 429 { return "请求太频繁，稍后再试" }
                return "请求失败：HTTP \(code)"
            case .malformed: return "返回内容无法解析"
            case .noRelease: return "还没有已发布的版本"
            }
        }
    }

    /// 比较两个点分版本号。返回 true 表示 remote 比 local 新。
    ///
    /// 只按数字段比较，缺的段补 0：`0.1` 与 `0.1.0` 相等，`0.2` 比 `0.1.9` 新。
    /// 预发布后缀（`-beta`）不参与比较——这里没有预发布渠道，比较它只会带来歧义。
    static func isNewer(_ remote: String, than local: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: "-").first.map(String.init)?
                .split(separator: ".")
                .map { Int($0) ?? 0 } ?? []
        }
        let a = parts(remote), b = parts(local)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// 解析 tags 列表，取第一条（API 按时间倒序返回）。
    /// 单独抽出来是为了能直接喂固定 JSON 测试，不必联网。
    static func parseTags(_ data: Data) throws -> Release {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CheckError.malformed
        }
        guard let first = list.first,
              let tag = first["name"] as? String, !tag.isEmpty else {
            throw CheckError.noRelease
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(version: version, pageURL: releasesPageURL, notes: "")
    }

    /// 查询最新版本。completion 在主线程回调。
    static func check(localVersion: String,
                      completion: @escaping (Result<Release, CheckError>) -> Void) {
        var req = URLRequest(url: tagsURL)
        req.timeoutInterval = 10
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, response, error in
            let finish: (Result<Release, CheckError>) -> Void = { r in
                DispatchQueue.main.async { completion(r) }
            }
            if let error {
                finish(.failure(.network(error.localizedDescription))); return
            }
            if let code = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) {
                finish(.failure(.http(code))); return
            }
            guard let data else { finish(.failure(.malformed)); return }
            do { finish(.success(try parseTags(data))) }
            catch let e as CheckError { finish(.failure(e)) }
            catch { finish(.failure(.malformed)) }
        }.resume()
    }
}
