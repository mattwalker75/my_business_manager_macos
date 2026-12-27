// The assistant's three internet tools, used only when the person has switched the internet on: a search
// (DuckDuckGo's plain page: no key, no account), reading one page as words, and a site's own list of pages.
//
// Reading a page never reaches this Mac or the home network: an address that leads to this computer or to a
// private network is refused, and so is a redirect to one (the assistant reads what a web page says, and a page
// could tell it to "fetch http://192.168.1.1"). Only http and https, only web pages, 5 MB and 12 seconds at most.
import Foundation
#if canImport(Darwin)
import Darwin
#endif

public final class WebReader {
    /// One request out, one answer back, without following redirects. Tests put their own here.
    public typealias Transport = (URLRequest) async throws -> (Data, HTTPURLResponse)

    public static let userAgent = "my_business_manager/1.0 (local AI assistant; like Mozilla/5.0)"
    public static let searchAddress = "https://html.duckduckgo.com/html/"
    static let mostRedirects = 5
    static let seconds: TimeInterval = 12
    static let mostBytes = 5 * 1024 * 1024
    /// (the words of a page are handed to the model a piece at a time, `AssistantTools.pageOfText`; this is the
    /// most of a page that is kept to hand out)
    static let mostText = 400_000
    static let mostLinks = 80
    static let mostSitemap = 500

    let transport: Transport
    /// The addresses a host name leads to. Tests put their own here.
    let resolve: (String) -> [String]

    public init(transport: Transport? = nil, resolve: ((String) -> [String])? = nil) {
        self.transport = transport ?? WebReader.network
        self.resolve = resolve ?? WebReader.addresses
    }

    // MARK: the three tools

    public func search(_ query: String, limit: Int = 10) async throws -> [JSONValue] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { throw FileProblem("Nothing to search for.") }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = "q=" + (q.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        // (the search service itself is a fixed, public address: no check needed for it)
        let page = try await get(WebReader.searchAddress, method: "POST", body: body, checked: false)
        return Array(WebReader.searchResults(page.text).prefix(max(1, min(30, limit))))
    }

    public func fetch(_ address: String) async throws -> JSONValue {
        let start = try WebReader.whole(address)
        let got = try await get(start)
        let page = HTMLText.read(got.text, base: URL(string: got.final))
        var text = page.text
        if text.count > WebReader.mostText { text = String(text.prefix(WebReader.mostText)) + "…[truncated]" }
        return .object([
            ("final_url", .string(got.final)), ("title", .string(page.title.isEmpty ? String(text.prefix(80)) : page.title)), ("clean_text", .string(text)),
            ("links", .array(page.links.prefix(WebReader.mostLinks).map { .object([("text", .string($0.text)), ("url", .string($0.url))]) })),
            ("byte_size", .int(got.bytes)), ("fetched_at", .string(Clock.stamp())),
        ])
    }

    public func sitemap(_ domain: String) async throws -> JSONValue {
        guard let root = URL(string: try WebReader.whole(domain)), let scheme = root.scheme, let host = root.host else { throw FileProblem("\"\(domain)\" is not a web address.") }
        let got = try await get("\(scheme)://\(host)\(root.port.map { ":\($0)" } ?? "")/sitemap.xml", xml: true)
        let all = HTMLText.all(#"<loc>\s*([^<\s]+)\s*</loc>"#, in: got.text).map { HTMLText.unescape($0) }
        return .object([("sitemap_url", .string(got.final)), ("urls", .array(all.prefix(WebReader.mostSitemap).map { .string($0) })), ("truncated", .bool(all.count > WebReader.mostSitemap))])
    }

    // MARK: addresses

    /// "example.com" → "https://example.com"; anything but http and https is refused.
    static func whole(_ typed: String) throws -> String {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let withScheme = t.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) != nil ? t : "https://" + t
        guard let url = URL(string: withScheme), let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { throw FileProblem("\"\(typed)\" is not a web address.") }
        guard scheme == "http" || scheme == "https" else { throw FileProblem("Only http and https addresses can be read (not \(scheme)).") }
        return url.absoluteString
    }

    /// Whether an address is this computer or a private network: never read.
    public static func isInternal(_ ip: String) -> Bool {
        var lower = ip.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        if let zone = lower.firstIndex(of: "%") { lower = String(lower[..<zone]) }                // fe80::1%en0
        if lower.contains(":") {
            // Read as its sixteen numbers, not as text: the Mac prints an IPv4 address carried inside an IPv6
            // one in hexadecimal (64:ff9b::c0a8:101 is 192.168.1.1 behind a NAT64 gateway), so a test on the
            // text for a dotted form never matched.
            var address = in6_addr()
            guard inet_pton(AF_INET6, lower, &address) == 1 else { return true }                    // not an address: treat as inside
            let b = withUnsafeBytes(of: &address) { Array($0) }
            func inside4(_ at: Int) -> Bool { isInternal("\(b[at]).\(b[at + 1]).\(b[at + 2]).\(b[at + 3])") }
            if b.allSatisfy({ $0 == 0 }) { return true }                                             // ::
            if b[0..<15].allSatisfy({ $0 == 0 }), b[15] == 1 { return true }                         // ::1
            if b[0] == 0xfe, b[1] & 0xc0 == 0x80 { return true }                                     // fe80::/10 link-local
            if b[0] == 0xfe, b[1] & 0xc0 == 0xc0 { return true }                                     // fec0::/10 site-local (old)
            if b[0] & 0xfe == 0xfc { return true }                                                   // fc00::/7 private
            if b[0..<10].allSatisfy({ $0 == 0 }), b[10] == 0xff, b[11] == 0xff { return inside4(12) }  // ::ffff:a.b.c.d
            if b[0..<12].allSatisfy({ $0 == 0 }) { return inside4(12) }                               // ::a.b.c.d
            if b[0] == 0x00, b[1] == 0x64, b[2] == 0xff, b[3] == 0x9b, b[4..<12].allSatisfy({ $0 == 0 }) { return inside4(12) }   // 64:ff9b::/96 (NAT64)
            if b[0] == 0x20, b[1] == 0x02 { return inside4(2) }                                      // 2002::/16 (6to4)
            return false
        }
        let parts = lower.split(separator: ".").map { Int($0) }
        guard parts.count == 4, let a = parts[0], let b = parts[1], parts[2] != nil, parts[3] != nil else { return true }   // not an address: treat as inside
        if a == 10 || a == 127 || a == 0 { return true }
        if a == 169 && b == 254 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true }
        return a >= 224
    }

    /// Every address a host name leads to, as text.
    static func addresses(of host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        var out: [String] = [], at = list
        while let info = at {
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 {
                var text = String(cString: name)
                if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
                out.append(text)
            }
            at = info.pointee.ai_next
        }
        return out
    }

    private func mustBeOutside(_ address: String) throws {
        guard let host = URL(string: address)?.host else { throw FileProblem("\"\(address)\" is not a web address.") }
        let found = resolve(host)
        if found.isEmpty { throw FileProblem("The site \(host) could not be found.") }
        if found.contains(where: WebReader.isInternal) { throw FileProblem("\(host) is on this computer or a private network, so it is not read.") }
    }

    // MARK: fetching

    private func get(_ address: String, method: String = "GET", body: String? = nil, xml: Bool = false, checked: Bool = true) async throws -> (text: String, final: String, bytes: Int) {
        var current = address, verb = method, sending = body
        for hop in 0...WebReader.mostRedirects {
            if checked { try mustBeOutside(current) }
            guard let url = URL(string: current) else { throw FileProblem("\"\(current)\" is not a web address.") }
            var request = URLRequest(url: url, timeoutInterval: WebReader.seconds)
            request.httpMethod = verb
            request.setValue(WebReader.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue(xml ? "application/xml, text/xml, */*;q=0.5" : "text/html, application/xhtml+xml;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            if let sending { request.httpBody = Data(sending.utf8); request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type") }
            let (data, response): (Data, HTTPURLResponse)
            do { (data, response) = try await transport(request) } catch let problem as FileProblem { throw problem } catch {
                if (error as? URLError)?.code == .timedOut { throw FileProblem("\(url.host ?? current) took longer than \(Int(WebReader.seconds)) seconds to answer.") }
                throw FileProblem("\(url.host ?? current) could not be read: \(error.localizedDescription)")
            }
            if (300..<400).contains(response.statusCode), let location = response.value(forHTTPHeaderField: "Location") {
                if hop == WebReader.mostRedirects { throw FileProblem("\(address) sends the reader on too many times.") }
                guard let next = URL(string: location, relativeTo: url)?.absoluteURL, let scheme = next.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                    throw FileProblem("\(address) sends the reader on to something that is not a web address.")
                }
                if response.statusCode == 303 || ((response.statusCode == 301 || response.statusCode == 302) && verb == "POST") { verb = "GET"; sending = nil }
                current = next.absoluteString
                continue
            }
            guard (200..<300).contains(response.statusCode) else { throw FileProblem("\(url.host ?? current) answered with an error (\(response.statusCode)).") }
            let kind = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if !xml, !kind.isEmpty, !kind.contains("text/html"), !kind.contains("application/xhtml") { throw FileProblem("\(current) is not a web page (\(kind)), so it is not read.") }
            if data.count > WebReader.mostBytes { throw FileProblem("\(current) is bigger than 5 MB, so it is not read.") }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            return (text, current, data.count)
        }
        throw FileProblem("\(address) could not be read.")
    }

    /// Stops the Mac from following a redirect by itself (each hop is checked here first), and notes the address
    /// the answer really came from.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var answeredFrom: String?
        var remote: String? { lock.lock(); defer { lock.unlock() }; return answeredFrom }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
            guard let address = metrics.transactionMetrics.last?.remoteAddress else { return }
            lock.lock(); answeredFrom = address; lock.unlock()
        }
    }

    /// Whether an answer may be used, given the address it came from. A name is looked up once to check it and
    /// once more by the Mac to connect: a site that answers the first time with an outside address and the
    /// second time with this computer's (or the home network's) would pass the check and be read from inside.
    /// So what counts in the end is where the answer came from.
    static func mayUse(answerFrom remote: String?) -> Bool {
        guard let remote, !remote.isEmpty else { return true }
        return !isInternal(remote)
    }

    /// The real network: no cookies, nothing kept, and the answer cut off once it is over the size allowed.
    static let network: Transport = { request in
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = seconds
        config.timeoutIntervalForResource = seconds * 2
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let watcher = NoRedirects()
        let (bytes, response) = try await session.bytes(for: request, delegate: watcher)
        guard let http = response as? HTTPURLResponse else { throw FileProblem("The site gave no answer.") }
        if http.expectedContentLength > Int64(mostBytes) { throw FileProblem("\(request.url?.absoluteString ?? "The page") is bigger than 5 MB, so it is not read.") }
        var data = Data()
        data.reserveCapacity(64 * 1024)
        for try await byte in bytes {
            data.append(byte)
            if data.count > mostBytes { throw FileProblem("\(request.url?.absoluteString ?? "The page") is bigger than 5 MB, so it is not read.") }
        }
        if !mayUse(answerFrom: watcher.remote) {
            throw FileProblem("\(request.url?.host ?? "That site") answered from this computer or a private network, so what it sent is not read.")
        }
        return (data, http)
    }

    // MARK: the search page

    /// The results on DuckDuckGo's plain page: a title, the address (unwrapped from its redirect), a line of text.
    static func searchResults(_ html: String) -> [JSONValue] {
        let links = HTMLText.pairs(#"<a[^>]+class="[^"]*result__a[^"]*"[^>]+href="([^"]+)"[^>]*>(.*?)</a>"#, in: html)
        let snippets = HTMLText.all(#"<a[^>]+class="[^"]*result__snippet[^"]*"[^>]*>(.*?)</a>"#, in: html)
        var out: [JSONValue] = []
        for (i, link) in links.enumerated() {
            guard let address = unwrapped(HTMLText.unescape(link.0)) else { continue }
            let title = HTMLText.tidy(HTMLText.unescape(HTMLText.dropTags(link.1)))
            if title.isEmpty { continue }
            let snippet = i < snippets.count ? HTMLText.tidy(HTMLText.unescape(HTMLText.dropTags(snippets[i]))) : ""
            out.append(.object([("title", .string(title)), ("url", .string(address)), ("snippet", .string(snippet))]))
        }
        return out
    }

    static func unwrapped(_ href: String) -> String? {
        let whole = href.hasPrefix("//") ? "https:" + href : href
        guard let parts = URLComponents(string: whole), let scheme = parts.scheme?.lowercased() else { return nil }
        if (parts.host ?? "").hasSuffix("duckduckgo.com"), parts.path == "/l/", let real = parts.queryItems?.first(where: { $0.name == "uddg" })?.value, !real.isEmpty { return real }
        return scheme == "http" || scheme == "https" ? whole : nil
    }
}
