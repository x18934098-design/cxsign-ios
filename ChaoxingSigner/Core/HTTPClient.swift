import Foundation

// MARK: - 保序查询串构造（等价于原版 okhttp HttpUrl.Builder）

struct QueryBuilder {
    private let base: String
    private var items: [(String, String)] = []

    init(_ base: String) { self.base = base }

    /// 仅在 value 非 nil 时追加，保持与 APK 相同的参数顺序
    @discardableResult
    mutating func add(_ name: String, _ value: String?) -> QueryBuilder {
        if let value { items.append((name, value)) }
        return self
    }

    @discardableResult
    mutating func add(_ name: String, _ value: Int) -> QueryBuilder {
        items.append((name, String(value)))
        return self
    }

    @discardableResult
    mutating func add(_ name: String, _ value: Int64) -> QueryBuilder {
        items.append((name, String(value)))
        return self
    }

    /// 原版 `xh0.k` 的 Referer 兜底：data-xxt 域被替换成 mobilelearn
    func url() -> URL? {
        var s = base
        var parts: [String] = []
        for (k, v) in items {
            parts.append("\(QueryBuilder.encode(k))=\(QueryBuilder.encode(v))")
        }
        if !parts.isEmpty {
            s += (s.contains("?") ? "&" : "?") + parts.joined(separator: "&")
        }
        return URL(string: s)
    }

    static func encode(_ raw: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}

// MARK: - Cookie 保管

/// 多账号切换时需要把 `HTTPCookieStorage.shared` 的内容整体换入换出。
/// 所有访问都串行化，避免两条签到流程互相污染会话。
actor CookieVault {
    static let shared = CookieVault()

    private let storage = HTTPCookieStorage.shared

    func snapshot() -> [StoredCookie] {
        (storage.cookies ?? []).map {
            StoredCookie(name: $0.name,
                         value: $0.value,
                         domain: $0.domain,
                         path: $0.path,
                         expires: $0.expiresDate)
        }
    }

    func install(_ cookies: [StoredCookie]) {
        // 空列表 = 这份账号记录里没存过 cookie（老版本存下来的就是空的）。
        // 这时候清空 jar 会把刚登录拿到、还在有效期里的会话一起抹掉，
        // 于是 activelist 又变回未登录（500）。只有真·换账号才需要覆盖。
        guard !cookies.isEmpty else { return }
        storage.removeCookies(since: .distantPast)
        for c in cookies where !c.isExpired {
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: c.name,
                .value: c.value,
                .domain: c.domain,
                .path: c.path.isEmpty ? "/" : c.path
            ]
            if let e = c.expires { props[.expires] = e }
            if let cookie = HTTPCookie(properties: props) {
                storage.setCookie(cookie)
            }
        }
    }

    func clear() {
        storage.removeCookies(since: .distantPast)
    }

    func merged(with fresh: [StoredCookie]) -> [StoredCookie] {
        var map: [String: StoredCookie] = [:]
        for c in fresh { map["\(c.domain)|\(c.name)"] = c }
        for c in snapshot() { map["\(c.domain)|\(c.name)"] = c }
        return Array(map.values).filter { !$0.isExpired }
    }

    /// 把一条 `Set-Cookie` 收进 jar（`httpShouldSetCookies = false` 时自己兜底）
    func absorb(setCookie: String, url: URL) {
        absorbSetCookie(setCookie, url: url)
    }

    /// 拼 `Cookie:` 头，等价于浏览器/OkHttp 的"按站点根共用一个 jar"：
    /// passport2 上登录拿到的 `_uid`/`fid`/`uf`，到 mobilelearn.chaoxing.com 也要带上。
    /// 发请求时由 `HTTPClient.send` 调用（`httpShouldSetCookies = false`，不交给 URLSession）。
    func cookieHeader(for url: URL) -> String? {
        // 交给系统按 host / domain / path / secure / 过期时间匹配：
        // Domain=.chaoxing.com 的 `_uid`/`fid`/`uf` 会自动跨到 mobilelearn，
        // host-only 的 JSESSIONID 则留在原来那个 host，不会被误发。
        guard let jar = HTTPCookieStorage.shared.cookies(for: url) else { return nil }
        let pairs: [String] = jar.filter { !$0.isStale }.map { "\($0.name)=\($0.value)" }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }
}

extension HTTPCookie {
    /// `HTTPCookie` 没有现成的过期判断，`expiresDate == nil` 表示会话 cookie（不过期）。
    var isStale: Bool {
        guard let d = expiresDate else { return false }
        return d < Date()
    }
}

/// 学习通各域之间共享会话靠的是**服务端给的 Domain=.chaoxing.com**，
/// 不是我们自己去改域。一开始我把所有 cookie 都强行收敛到 `.chaoxing.com`，
/// 结果是 passport2 的 host-only `JSESSIONID` 被一起带去了 mobilelearn，
/// 后端拿这个 session id 查不到会话，回的就是 tengine 500。现在按原样保留。

/// 一条 `Set-Cookie` 头里可能被合并了多块 cookie（`a=1; Path=/, b=2; Path=/`），
/// 直接丢给 `HTTPCookie.cookies(withResponseHeaderFields:)` 会解析失败，
/// 这里只在"逗号后面紧跟 `名字=`"的位置切。
func splitSetCookie(_ raw: String) -> [String] {
    var out: [String] = []
    var cur = ""
    let chars = Array(raw)
    var i = 0
    while i < chars.count {
        let c = chars[i]
        if c == "," {
            // 往后看是否形如 ` name=`
            var j = i + 1
            while j < chars.count, chars[j] == " " { j += 1 }
            var k = j
            while k < chars.count, chars[k].isLetter || chars[k].isNumber
                    || chars[k] == "_" || chars[k] == "-" { k += 1 }
            if k > j, k < chars.count, chars[k] == "=" {
                out.append(cur)
                cur = ""
                i = j
                continue
            }
        }
        cur.append(c)
        i += 1
    }
    if !cur.trimmingCharacters(in: .whitespaces).isEmpty { out.append(cur) }
    return out
}

/// 收 cookie 的非隔离版本：URLSession 的重定向回调是同步的，
/// 而在那里 `await` 一个 actor 会丢掉 `passport2` 302 里的 `_uid`。
/// 直接写 `HTTPCookieStorage.shared`（系统自带线程安全），actor 的 snapshot 照样能读到。
func absorbSetCookie(_ raw: String, url: URL) {
    for piece in splitSetCookie(raw) {
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": piece], for: url)
        for c in parsed {
            // 保持服务端给的原样：带 Domain 的就跨域，host-only 的就留在原 host。
            // 之前把一切都收敛成 `.chaoxing.com`，结果 passport2 的 JSESSIONID 被一起
            // 带到 mobilelearn，后端按那个会话 ID 去查会话查不到，直接 500。
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: c.name,
                .value: c.value,
                .domain: c.domain,
                .path: c.path.isEmpty ? "/" : c.path
            ]
            if let e = c.expiresDate { props[.expires] = e }
            if c.isSecure { props[.secure] = "TRUE" }
            if let cookie = HTTPCookie(properties: props) {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
    }
}

/// 登录是 `POST fanyalogin → 302 → …`，`_uid`/`uf` 这些关键 cookie 都挂在
/// 中间那几次 302 上。`httpShouldSetCookies = false` 之后 URLSession 不再帮忙收，
/// 而最终响应里根本没有它们，于是 jar 空着、activelist 被当成未登录（500）。
/// 这个 delegate 专门在每一次重定向前把 Set-Cookie 收进 jar。
final class RedirectCookieCatcher: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let base = response.url ?? request.url
        for (k, v) in response.allHeaderFields {
            guard let key = k as? String, key.lowercased() == "set-cookie",
                  let value = v as? String, let url = base else { continue }
            absorbSetCookie(value, url: url)
        }
        completionHandler(request)
    }
}

// MARK: - 网络

/// 最近若干次请求的摘要，设置页「请求诊断」直接读它。
/// 判断会话失效 / 风控页 / 参数错时不用猜，看 content-type 和响应开头就够了。
struct DiagEntry: Identifiable, Equatable {
    let id = UUID()
    var at = Date()
    var method: String
    var url: String
    var status: Int
    var contentType: String
    var bodyHead: String
    /// 这次请求带出去的 cookie 名字和总字节数 —— 判断"到底有没有带会话"只看这一行，
    /// 不用再把用户当探针反复试。
    var cookieNames: String = ""
    var cookieBytes: Int = 0
}

actor Diagnostics {
    static let shared = Diagnostics()
    private(set) var entries: [DiagEntry] = []

    func record(_ entry: DiagEntry) {
        entries.insert(entry, at: 0)
        if entries.count > 40 { entries.removeLast(entries.count - 40) }
    }

    func snapshot() -> [DiagEntry] { entries }
    func clear() { entries.removeAll() }
}

final class HTTPClient {
    static let shared = HTTPClient()

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpCookieAcceptPolicy = .always
        // 不靠 URLSession 自动带 cookie：iOS 会因为 host-only / Domain 缺失漏发，
        // 表现就是 mobilelearn 拿不到会话、回 500 HTML。改成自己按站点根拼 Cookie 头，
        // 和原版 OkHttp 的 CookieJar 行为一致（见 CookieVault.cookieHeader）。
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 40
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            "User-Agent": HTTPClient.userAgent
        ]
        session = URLSession(configuration: cfg, delegate: redirectCatcher, delegateQueue: nil)
    }

    /// 抓重定向途中的 Set-Cookie，必须强引用住（URLSession 只持弱引用）
    private let redirectCatcher = RedirectCookieCatcher()

    /// 学习通 App 的 UA，服务端会据此返回移动端签到页
    static let uaBrowser =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Mobile/15E148 ChaoXingStudy/ChaoxingMobile"

    /// 安卓端 UA（网关按 UA 家族分流：非 Mozilla 直接 403，Mozilla 家族才放进后端）
    static let uaAndroidApp =
        "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
        + "Chrome/120.0.6099.144 Mobile Safari/537.36 ChaoXingStudy/ChaoxingMobile"

    /// 原版 OkHttp 默认 UA（对照组）
    static let uaDalvik = "Dalvik/2.1.0 (Linux; U; Android 13; Pixel 7 Build/TQ3A.230805.001)"

    static let userAgent = uaBrowser

    struct Response {
        var data: Data
        var status: Int
        var headers: [AnyHashable: Any]
        /// 本次请求真正带出去的 cookie 名（日志里直接写，省得再翻诊断页）
        var cookieNames: String = ""

        var text: String {
            if let s = String(data: data, encoding: .utf8) { return s }
            // 学习通偶尔返回 GB18030
            let gb = CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            if let s = String(data: data, encoding: String.Encoding(rawValue: gb)) { return s }
            return String(decoding: data, as: UTF8.self)
        }

        var finalURL: String { (headers["url"] as? URL)?.absoluteString ?? "" }
    }

    func get(_ url: URL, referer: String? = nil, headers: [String: String] = [:]) async throws -> Response {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        return try await send(req, referer: referer, headers: headers)
    }

    func post(_ url: URL, form: [(String, String)], referer: String? = nil,
              headers: [String: String] = [:]) async throws -> Response {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8",
                     forHTTPHeaderField: "Content-Type")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let body = form.map { "\(QueryBuilder.encode($0.0))=\(QueryBuilder.encode($0.1))" }
                       .joined(separator: "&")
        req.httpBody = body.data(using: .utf8)
        return try await send(req, referer: referer, headers: headers)
    }

    private func send(_ request: URLRequest, referer: String?,
                      headers: [String: String]) async throws -> Response {
        var req = request
        if let referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if req.value(forHTTPHeaderField: "Cookie") == nil,
           let url = req.url,
           let jar = await CookieVault.shared.cookieHeader(for: url) {
            req.setValue(jar, forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw ChaoxingError.network("响应格式异常")
            }
            var hs = http.allHeaderFields
            hs["url"] = http.url
            // 不自动带 cookie 之后，登录响应的 Set-Cookie 也要自己收进 jar
            if let u = http.url {
                for (k, v) in http.allHeaderFields {
                    guard let key = k as? String, key.lowercased() == "set-cookie",
                          let value = v as? String else { continue }
                    absorbSetCookie(value, url: u)
                }
            }
            var response = Response(data: data, status: http.statusCode, headers: hs)
            let jar = req.value(forHTTPHeaderField: "Cookie") ?? ""
            let names = jar.split(separator: ";")
                .map { $0.split(separator: "=").first.map(String.init) ?? "" }
                .filter { !$0.isEmpty }
                .joined(separator: ",")
            response.cookieNames = names.isEmpty ? "(无)" : names
            await Diagnostics.shared.record(
                DiagEntry(method: req.httpMethod ?? "GET",
                          url: req.url?.absoluteString ?? "",
                          status: http.statusCode,
                          contentType: http.value(forHTTPHeaderField: "Content-Type") ?? "",
                          bodyHead: String(response.text
                                            .trimmingCharacters(in: .whitespacesAndNewlines)
                                            .prefix(300)),
                          cookieNames: names.isEmpty ? "(无)" : names,
                          cookieBytes: jar.utf8.count))
            return response
        } catch let e as ChaoxingError {
            throw e
        } catch {
            throw ChaoxingError.network(error.localizedDescription)
        }
    }
}

// MARK: - JSON 宽松读取

extension Dictionary where Key == String, Value == Any {
    func int(_ key: String) -> Int? {
        if let v = self[key] as? Int { return v }
        if let v = self[key] as? Int64 { return Int(v) }
        if let v = self[key] as? Double { return Int(v) }
        if let s = self[key] as? String { return Int(s) }
        return nil
    }

    func int64(_ key: String) -> Int64? {
        if let v = self[key] as? Int64 { return v }
        if let v = self[key] as? Int { return Int64(v) }
        if let v = self[key] as? Double { return Int64(v) }
        if let s = self[key] as? String { return Int64(s) }
        return nil
    }

    func str(_ key: String) -> String? {
        if let s = self[key] as? String { return s }
        if let n = self[key] as? NSNumber { return n.stringValue }
        return nil
    }

    func bool(_ key: String) -> Bool? {
        if let b = self[key] as? Bool { return b }
        if let n = self[key] as? NSNumber { return n.boolValue }
        if let s = self[key] as? String { return s == "true" || s == "1" }
        return nil
    }

    func dict(_ key: String) -> [String: Any]? { self[key] as? [String: Any] }
    func array(_ key: String) -> [[String: Any]]? { self[key] as? [[String: Any]] }
}

func parseJSONObject(_ text: String) -> [String: Any]? {
    var s = text
    // 有的接口会带 UTF-8 BOM 或 `while(1);` 前缀，先剥掉
    if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
    s = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("while(1);") { s = String(s.dropFirst("while(1);".count)) }
    s = s.trimmingCharacters(in: .whitespacesAndNewlines)
    // 去掉 JSONP 包装：cx_captcha_function({...})
    if let lp = s.firstIndex(of: "("), let rp = s.lastIndex(of: ")"), lp < rp,
       !s.hasPrefix("{") {
        let inner = s[s.index(after: lp)..<rp]
        if inner.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
            s = String(inner)
        }
    }
    guard let data = s.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}