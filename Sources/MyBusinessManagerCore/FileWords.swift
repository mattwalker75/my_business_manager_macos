// The words inside a file, for Search and for the assistant: plain text as it is, a web page without its tags, a
// Word or Excel file by opening the zip it really is. PDFs and old Word files are read by the app (it has the
// Mac's PDF reader); it hands that in as `with`.
import Foundation

public enum FileWords {
    /// File endings read as plain text.
    public static let plainEndings: Set<String> = ["txt", "md", "markdown", "csv", "tsv", "json", "log", "text"]
    /// File endings that are pictures: their words can't be read.
    public static let pictureEndings: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "heic", "tiff", "tif"]
    /// Everything this can read by itself or with the app's help.
    public static let readableEndings: Set<String> = plainEndings.union(["html", "htm", "docx", "xlsx", "pdf", "doc", "rtf", "rtfd", "odt"])

    /// The most text taken from one file (a very long one is cut, not refused).
    public static let most = 400_000

    public static func isReadable(_ url: URL) -> Bool { readableEndings.contains(url.pathExtension.lowercased()) }
    public static func isPicture(_ url: URL) -> Bool { pictureEndings.contains(url.pathExtension.lowercased()) }

    /// The file's words, or nil when it is a kind that can't be read. `with` reads what only the app can (PDF …).
    public static func read(_ url: URL, with extra: ((URL) -> String?)? = nil) -> String? {
        let ending = url.pathExtension.lowercased()
        var words: String?
        if plainEndings.contains(ending) { words = text(of: url) }
        else if ending == "html" || ending == "htm" { words = text(of: url).map { HTMLText.read($0).text } }
        else if ending == "docx" { words = docx(url) ?? extra?(url) }
        else if ending == "xlsx" { words = xlsx(url) }
        else { words = extra?(url) }
        return words.map { String($0.prefix(most)) }
    }

    /// A text file's words: UTF-8, or the older Western spelling when it is not.
    static func text(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    // MARK: Word and Excel (zips of XML)

    /// One part of a Word or Excel file as text. The file is a zip; only the part asked for is read, into
    /// memory (see `Zip.entry`).
    private static func part(_ name: String, of file: URL) -> String? {
        guard let data = Zip.entry(name, of: file) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
    }

    static func docx(_ url: URL) -> String? {
        do {
            guard var xml = part("word/document.xml", of: url) else { return nil }
            // a paragraph, a line break and a tab are tags; everything else between tags is the words
            xml = xml.replacingOccurrences(of: "</w:p>", with: "\n").replacingOccurrences(of: "<w:br/>", with: "\n").replacingOccurrences(of: "<w:tab/>", with: "\t")
                .replacingOccurrences(of: "</w:tc>", with: "\t")
            return HTMLText.unescape(HTMLText.dropTags(xml)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func xlsx(_ url: URL) -> String? {
        do {
            // the texts of a workbook are kept once, in a list; a cell holds its place in that list
            var shared: [String] = []
            if let xml = part("xl/sharedStrings.xml", of: url) {
                for item in HTMLText.all(#"<si>(.*?)</si>"#, in: xml) {
                    shared.append(HTMLText.unescape(HTMLText.all(#"<t[^>]*>(.*?)</t>"#, in: item).joined()))
                }
            }
            let names = Zip.names(of: url).filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") && !$0.dropFirst("xl/worksheets/".count).contains("/") }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(60)
            var out: [String] = []
            for name in names {
                guard let xml = part(name, of: url) else { continue }
                for row in HTMLText.all(#"<row[^>]*>(.*?)</row>"#, in: xml) {
                    var cells: [String] = []
                    for cell in HTMLText.pairs(#"<c([^>]*)>(.*?)</c>"#, in: row) {
                        let isShared = cell.0.contains("t=\"s\"")
                        if let inline = HTMLText.all(#"<t[^>]*>(.*?)</t>"#, in: cell.1).first { cells.append(HTMLText.unescape(inline)); continue }
                        guard let v = HTMLText.all(#"<v>(.*?)</v>"#, in: cell.1).first else { continue }
                        if isShared, let i = Int(v), shared.indices.contains(i) { cells.append(shared[i]) } else { cells.append(HTMLText.unescape(v)) }
                    }
                    if !cells.isEmpty { out.append(cells.joined(separator: "\t")) }
                }
            }
            return out.isEmpty && shared.isEmpty ? nil : (out.isEmpty ? shared.joined(separator: "\n") : out.joined(separator: "\n"))
        }
    }
}

/// A web page as words: its title, its text without tags, scripts and menus, and its links.
public enum HTMLText {
    public struct Page: Equatable {
        public var title: String
        public var text: String
        public var links: [(text: String, url: String)]
        public static func == (a: Page, b: Page) -> Bool { a.title == b.title && a.text == b.text && a.links.map(\.url) == b.links.map(\.url) }
    }

    /// Every first group of `pattern` in `text` (case does not matter, and "." also matches a line break).
    static func all(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { $0.numberOfRanges > 1 && $0.range(at: 1).location != NSNotFound ? ns.substring(with: $0.range(at: 1)) : nil }
    }
    static func pairs(_ pattern: String, in text: String) -> [(String, String)] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > 2 else { return nil }
            let a = m.range(at: 1).location == NSNotFound ? "" : ns.substring(with: m.range(at: 1))
            let b = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
            return (a, b)
        }
    }
    static func replacing(_ pattern: String, in text: String, with: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return text }
        return re.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: with)
    }

    static func dropTags(_ html: String) -> String { words(ofHTML: html, breaks: false) }

    /// The text between the tags, found by walking through once. With `breaks`, the tags that end a line of the
    /// page (a paragraph, a list item, a heading, a line break…) leave a line break, and the end of a table's
    /// cell a tab. A "<" with no ">" anywhere after it is not a tag, and neither is any later one (a pattern
    /// that tried each of thousands of them to the end of the page took minutes).
    static func words(ofHTML html: String, breaks: Bool) -> String {
        let ns = html as NSString
        let enders: Set<String> = ["br", "/p", "/div", "/li", "/tr", "/h1", "/h2", "/h3", "/h4", "/h5", "/h6", "/section", "/article", "/table", "/ul", "/ol", "/blockquote", "/dd", "/dt"]
        var out = "", at = 0
        while at < ns.length {
            let open = ns.range(of: "<", options: [], range: NSRange(location: at, length: ns.length - at))
            guard open.location != NSNotFound else { break }
            let close = ns.range(of: ">", options: [], range: NSRange(location: NSMaxRange(open), length: ns.length - NSMaxRange(open)))
            guard close.location != NSNotFound else { break }                 // no ">" from here on: the rest is words
            out += ns.substring(with: NSRange(location: at, length: open.location - at))
            if breaks {
                // the tag's name: letters and digits after an optional "/"
                var end = NSMaxRange(open)
                if end < close.location, ns.character(at: end) == 47 { end += 1 }
                while end < close.location, end - open.location < 14, let scalar = Unicode.Scalar(ns.character(at: end)), CharacterSet.alphanumerics.contains(scalar) { end += 1 }
                let name = ns.substring(with: NSRange(location: NSMaxRange(open), length: end - NSMaxRange(open))).lowercased()
                if enders.contains(name) { out += "\n" } else if name == "/td" || name == "/th" { out += "\t" }
            }
            at = NSMaxRange(close)
        }
        if at < ns.length { out += ns.substring(from: at) }
        return out
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—", "hellip": "…", "copy": "©", "reg": "®", "trade": "™",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bull": "•", "middot": "·", "deg": "°", "cent": "¢", "pound": "£", "euro": "€", "sect": "§", "times": "×",
        "frac12": "½", "frac14": "¼", "frac34": "¾", "laquo": "«", "raquo": "»", "eacute": "é", "egrave": "è", "aacute": "á", "ntilde": "ñ", "uuml": "ü", "ouml": "ö", "auml": "ä",
    ]

    /// "&amp;" → "&", "&#39;" → "'", "&#x2014;" → "—"
    public static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = "", rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.firstIndex(of: ";"), after.distance(from: after.startIndex, to: semi) <= 10 {
                let name = String(after[..<semi])
                var found: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") { found = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } }
                else if name.hasPrefix("#") { found = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) } }
                else { found = named[name] ?? named[name.lowercased()] }
                if let found { out += found; rest = after[after.index(after: semi)...]; continue }
            }
            out += "&"
            rest = after
        }
        return out + rest
    }

    /// Runs of spaces become one, and no more than one empty line stays between paragraphs.
    static func tidy(_ text: String) -> String {
        var lines: [String] = [], blank = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }).joined(separator: " ")
            if line.isEmpty { blank = !lines.isEmpty } else { if blank { lines.append("") }; blank = false; lines.append(line) }
        }
        return lines.joined(separator: "\n")
    }

    /// The most of a page that is read (what is over it is cut off: a page is read for its words, not kept).
    static let mostHTML = 1_500_000

    /// `html` without every `<tag …>…</tag>` block. Found by walking through the text once (a pattern that
    /// looks for the nearest closing from every opening goes through the whole page again for each opening
    /// that has none: thousands of unclosed `<script>` kept the reader busy for hours). An opening with no
    /// closing takes the rest of the page with it when `toTheEnd` (a script, a style: what follows is not
    /// words), and is left as it is otherwise.
    static func dropping(_ tag: String, from html: String, toTheEnd: Bool) -> String {
        let ns = html as NSString
        let open = "<" + tag, close = "</" + tag
        var out = "", at = 0
        var closeFrom = 0, noMoreCloses = false
        while at < ns.length {
            let found = ns.range(of: open, options: .caseInsensitive, range: NSRange(location: at, length: ns.length - at))
            guard found.location != NSNotFound else { break }
            // (`<nav` and not `<navigation`: the tag's name ends there)
            let after = NSMaxRange(found) < ns.length ? ns.character(at: NSMaxRange(found)) : 62
            guard after == 62 || after == 32 || after == 9 || after == 10 || after == 13 || after == 47 else {
                out += ns.substring(with: NSRange(location: at, length: NSMaxRange(found) - at))
                at = NSMaxRange(found)
                continue
            }
            out += ns.substring(with: NSRange(location: at, length: found.location - at))
            var end = NSRange(location: NSNotFound, length: 0)
            if !noMoreCloses {
                closeFrom = max(closeFrom, NSMaxRange(found))
                end = ns.range(of: close, options: .caseInsensitive, range: NSRange(location: closeFrom, length: ns.length - closeFrom))
                if end.location == NSNotFound { noMoreCloses = true }
            }
            guard end.location != NSNotFound else {
                if toTheEnd { return out + " " }
                // no closing anywhere further on: this opening, and every later one, is only a tag
                out += ns.substring(with: NSRange(location: found.location, length: ns.length - found.location))
                return out
            }
            out += " "
            let gt = ns.range(of: ">", options: [], range: NSRange(location: NSMaxRange(end), length: ns.length - NSMaxRange(end)))
            at = gt.location == NSNotFound ? ns.length : NSMaxRange(gt)
            closeFrom = at
        }
        if at < ns.length { out += ns.substring(from: at) }
        return out
    }

    /// `html` without its `<!-- … -->` comments (one never closed takes the rest with it).
    static func droppingComments(from html: String) -> String {
        let ns = html as NSString
        var out = "", at = 0
        while at < ns.length {
            let found = ns.range(of: "<!--", options: [], range: NSRange(location: at, length: ns.length - at))
            guard found.location != NSNotFound else { break }
            out += ns.substring(with: NSRange(location: at, length: found.location - at)) + " "
            let end = ns.range(of: "-->", options: [], range: NSRange(location: NSMaxRange(found), length: ns.length - NSMaxRange(found)))
            guard end.location != NSNotFound else { return out }
            at = NSMaxRange(end)
        }
        if at < ns.length { out += ns.substring(from: at) }
        return out
    }

    /// Every `<a …>…</a>` of a page: what is inside the opening tag, and what is between the two.
    static func anchors(in html: String) -> [(attributes: String, inner: String)] {
        let ns = html as NSString
        var out: [(String, String)] = [], at = 0
        while at < ns.length, out.count < 5_000 {
            let found = ns.range(of: "<a", options: .caseInsensitive, range: NSRange(location: at, length: ns.length - at))
            guard found.location != NSNotFound else { break }
            let after = NSMaxRange(found) < ns.length ? ns.character(at: NSMaxRange(found)) : 0
            guard after == 32 || after == 9 || after == 10 || after == 13 || after == 62 else { at = NSMaxRange(found); continue }
            let gt = ns.range(of: ">", options: [], range: NSRange(location: NSMaxRange(found), length: ns.length - NSMaxRange(found)))
            guard gt.location != NSNotFound else { break }
            let end = ns.range(of: "</a", options: .caseInsensitive, range: NSRange(location: NSMaxRange(gt), length: ns.length - NSMaxRange(gt)))
            guard end.location != NSNotFound else { break }              // no closing from here on: there are no more links
            out.append((ns.substring(with: NSRange(location: NSMaxRange(found), length: gt.location - NSMaxRange(found))),
                        ns.substring(with: NSRange(location: NSMaxRange(gt), length: end.location - NSMaxRange(gt)))))
            at = NSMaxRange(end)
        }
        return out
    }

    /// Reads a page. `base` is the page's own address, so that its links come out whole.
    public static func read(_ page: String, base: URL? = nil) -> Page {
        let html = page.utf16.count > mostHTML ? String(page.prefix(mostHTML)) : page
        var title = ""
        if let open = html.range(of: "<title", options: .caseInsensitive), let gt = html.range(of: ">", range: open.upperBound..<html.endIndex),
           let close = html.range(of: "</title", options: .caseInsensitive, range: gt.upperBound..<html.endIndex) {
            title = tidy(unescape(dropTags(String(html[gt.upperBound..<close.lowerBound].prefix(500)))))
        }
        var body = html
        // what is never the page's words
        for tag in ["script", "style", "noscript", "svg", "head", "template", "iframe"] { body = dropping(tag, from: body, toTheEnd: tag == "script" || tag == "style") }
        body = droppingComments(from: body)
        // the links, before the menus are dropped (a page's own menu is how the assistant finds its other pages)
        var links: [(text: String, url: String)] = [], seen = Set<String>()
        for (attributes, inner) in anchors(in: body) {
            guard let href = all(#"href\s*=\s*["']([^"']+)["']"#, in: attributes).first else { continue }
            let target = unescape(href).trimmingCharacters(in: .whitespaces)
            guard let whole = URL(string: target, relativeTo: base)?.absoluteURL, let scheme = whole.scheme?.lowercased(), scheme == "http" || scheme == "https" else { continue }
            var address = whole.absoluteString
            if let hash = address.firstIndex(of: "#") { address = String(address[..<hash]) }
            if address.isEmpty || seen.contains(address) { continue }
            seen.insert(address)
            links.append((String(tidy(unescape(dropTags(String(inner.prefix(2_000))))).prefix(120)), address))
        }
        // the page around the words: menus, the top and bottom bands, side boxes, forms
        var words = body
        for tag in ["nav", "footer", "aside", "form", "header"] { words = dropping(tag, from: words, toTheEnd: false) }
        func plain(_ html: String) -> String { tidy(unescape(HTMLText.words(ofHTML: html, breaks: true))) }
        var text = plain(words)
        // a page that keeps its words inside what was dropped (a form, a header) is read whole instead
        if text.count < 200 { let whole = plain(body); if whole.count > text.count { text = whole } }
        return Page(title: title, text: text, links: links)
    }
}
