import Foundation

/// 版本检查：读 GitHub tags 的最新版本，与本机版本比较。
///
/// 为什么走 GitHub 而不是自己搭接口：这个项目只有一个发布渠道，版本号已经在那里了，
/// 再维护一份只会两边不同步。
///
/// 手动验证时用 `FANGINPUT_UPDATE_URL` 指向一个本地假接口（见
/// `docs/06-更新检查手动验证.md`），就不必为了看「有新版本」真去打一个 tag。
enum UpdateCheck {
    /// tags 接口。默认 GitHub 仓库；`FANGINPUT_UPDATE_URL` 可覆盖（手动验证/离线）。
    ///
    /// 为什么默认用 tags 而不是 releases/latest：没建 Release 时那个接口一律 404，
    /// 用户看到的是「请求失败」而不是「还没有新版本」。打了 tag 就能比版本。
    static var tagsURL: URL {
        if let raw = ProcessInfo.processInfo.environment["FANGINPUT_UPDATE_URL"],
           let override = URL(string: raw) {
            return override
        }
        return URL(string: "https://api.github.com/repos/flyingludens/fanginput/tags?per_page=10")!
    }

    /// releases 接口：给的是「最新一条 Release」及其资产，自更新靠它拿下载地址。
    /// 没建 Release 时它 404，这时退回 tags 接口——只报「有新版本」，不带安装包。
    static var releasesAPIURL: URL {
        if let raw = ProcessInfo.processInfo.environment["FANGINPUT_RELEASE_URL"],
           let override = URL(string: raw) {
            return override
        }
        return URL(string: "https://api.github.com/repos/flyingludens/fanginput/releases/latest")!
    }

    /// 发布页，供「打开发布页」按钮使用。
    static let releasesPageURL = URL(string: "https://github.com/flyingludens/fanginput/releases")!

    /// 一条 Release 里的下载资产。
    struct Asset: Equatable {
        let name: String
        let url: URL
        let size: Int64
    }

    struct Release: Equatable {
        let version: String     // 去掉前缀 v 的版本号，如 "0.2.0"
        let pageURL: URL
        let notes: String
        /// 可下载的资产；走 tags 兜底时为空（没有 Release 就没有安装包）
        var assets: [Asset] = []

        /// 挑一个能就地安装的包：优先名字里带 fanginput 的 .zip。
        /// 用 zip 而不是 pkg/dmg：zip 解出来就是 .app，用户级安装不需要管理员权限。
        var installable: Asset? {
            let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
            return zips.first { $0.name.lowercased().contains("fanginput") } ?? zips.first
        }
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
                // 403/429 在 GitHub 上几乎都是未认证请求的限流（每 IP 每小时 60 次）。
                // 走代理时出口 IP 是共享的，更容易被同一节点上别人用光——把这条写出来，
                // 否则用户只会看到「稍后再试」却不知道为什么一直失败。
                if code == 403 || code == 429 {
                    return "请求太频繁，稍后再试（GitHub 每小时限 60 次，代理共享出口更容易触发）"
                }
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

    /// 解析 tags 列表，取**版本号最大**的一条。
    ///
    /// 不能取第一条：GitHub 的 tags 接口按 commit 时间倒序，不按版本号排。
    /// tag 打在较老的 commit 上时（hotfix 合进 release 分支、cherry-pick），
    /// 列表第一条会是旧版本，关于页就会显示「已是最新」而实际有新版。
    /// 单独抽出来是为了能直接喂固定 JSON 测试，不必联网。
    static func parseTags(_ data: Data) throws -> Release {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CheckError.malformed
        }
        var best: String?
        for item in list {
            guard let tag = item["name"] as? String, !tag.isEmpty else { continue }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            if let current = best {
                if isNewer(version, than: current) { best = version }
            } else {
                best = version
            }
        }
        guard let best else { throw CheckError.noRelease }
        return Release(version: best, pageURL: releasesPageURL, notes: "")
    }

    /// 解析 `/releases/latest` 的响应。
    /// 单独抽出来同样是为了能直接喂固定 JSON 测试。
    static func parseRelease(_ data: Data) throws -> Release {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CheckError.malformed
        }
        guard let tag = obj["tag_name"] as? String, !tag.isEmpty else {
            throw CheckError.noRelease
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let page = (obj["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPageURL
        var assets: [Asset] = []
        for raw in (obj["assets"] as? [[String: Any]]) ?? [] {
            guard let name = raw["name"] as? String, !name.isEmpty,
                  let urlString = raw["browser_download_url"] as? String,
                  let url = URL(string: urlString) else { continue }
            let size = (raw["size"] as? NSNumber)?.int64Value ?? 0
            assets.append(Asset(name: name, url: url, size: size))
        }
        return Release(version: version, pageURL: page, notes: "", assets: assets)
    }

    // MARK: - 缓存

    /// 成功的查询结果在 10 分钟内复用。
    /// 未认证的 GitHub 接口是每 IP 每小时 60 次——连点「检查」会把额度打光，
    /// 之后用户看到的变成「请求太频繁」，那不是他要的信息。
    static var cacheTTL: TimeInterval = 600
    private static var cache: (release: Release, at: Date)?

    /// 测试替换时钟，避免为了验缓存过期而真睡 10 分钟。
    static var clock: () -> Date = { Date() }

    static func resetCache() { cache = nil }

    /// tags 兜底：没有 Release 时，用 tag 报「有新版本」（无安装包）。
    private static func checkTags(finish: @escaping (Result<Release, CheckError>) -> Void) {
        var req = URLRequest(url: tagsURL)
        req.timeoutInterval = 10
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let code = (error as NSError?)?.code, code == NSURLErrorCancelled { return }
            if let error {
                finish(.failure(.network(error.localizedDescription))); return
            }
            if let code = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) {
                finish(.failure(.http(code))); return
            }
            guard let data else { finish(.failure(.malformed)); return }
            do {
                let release = try parseTags(data)
                cache = (release, Self.clock())
                finish(.success(release))
            } catch let e as CheckError {
                finish(.failure(e))
            } catch {
                finish(.failure(.malformed))
            }
        }.resume()
    }

    /// 查询最新版本。completion 在主线程回调。
    ///
    /// - Returns: 本次网络请求的任务；命中缓存时为 nil。调用方拿它取消
    ///   （页面点「取消」、或窗口关掉时）。被取消的任务不再回调 completion——
    ///   否则页面会拿到一条「网络错误：已取消」并画成失败。
    @discardableResult
    static func check(completion: @escaping (Result<Release, CheckError>) -> Void) -> URLSessionDataTask? {
        if let cache, clock().timeIntervalSince(cache.at) < cacheTTL {
            DispatchQueue.main.async { completion(.success(cache.release)) }
            return nil
        }
        let finish: (Result<Release, CheckError>) -> Void = { r in
            DispatchQueue.main.async { completion(r) }
        }
        // 先问 releases/latest：只有它带下载资产（自更新要用）。
        // 没建 Release（404）就退回 tags：仍然能报「有新版本」，只是没安装包。
        var req = URLRequest(url: releasesAPIURL)
        req.timeoutInterval = 10
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let task = URLSession.shared.dataTask(with: req) { data, response, error in
            if let code = (error as NSError?)?.code, code == NSURLErrorCancelled { return }
            if let error {
                finish(.failure(.network(error.localizedDescription))); return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 {
                Self.checkTags(finish: finish)
                return
            }
            if !(200..<300).contains(status) {
                finish(.failure(.http(status))); return
            }
            guard let data else { finish(.failure(.malformed)); return }
            do {
                let release = try parseRelease(data)
                cache = (release, Self.clock())
                finish(.success(release))
            } catch let e as CheckError {
                finish(.failure(e))
            } catch {
                finish(.failure(.malformed))
            }
        }
        task.resume()
        return task
    }
}
