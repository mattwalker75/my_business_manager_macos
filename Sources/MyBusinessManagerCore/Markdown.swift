// The marks a note's text may carry, read the way the web version drew them: # to #### headings, - or * bullets
// (three spaces deeper per level), > quotes, --- lines, ``` blocks, and inside a line `code`, **bold**, *italic* and
// [words](https://…). Nothing here draws; the app turns these pieces into text on the page.
import Foundation

public enum MarkdownBlock: Equatable {
    case heading(level: Int, [MarkdownRun])
    case paragraph([MarkdownRun])
    case bullet(depth: Int, [MarkdownRun])
    case quote([MarkdownRun])
    case rule
    case code(String)
    case blank
    /// "1. words" (only read in a chat's answers: `rich`)
    case numbered(depth: Int, mark: String, [MarkdownRun])
    /// | a | b | rows (only read in a chat's answers: `rich`)
    case table(header: [[MarkdownRun]], rows: [[[MarkdownRun]]])
}

public struct MarkdownRun: Equatable {
    public enum Style: Equatable { case plain, bold, italic, code, link(String) }
    public var text: String
    public var style: Style
    public init(_ text: String, _ style: Style = .plain) { self.text = text; self.style = style }
}

public enum Markdown {
    /// The kinds of link a note may carry, and the ones an answer in a chat may: a place in the app, a file.
    public static let noteLinks = ["http://", "https://"]
    public static let chatLinks = ["http://", "https://", "mbm-nav:", "file://"]

    /// `rich` is for the assistant's answers: numbered lists, tables, and links to places in the app. A note is
    /// read without it, exactly as the web version drew notes.
    public static func blocks(_ text: String, rich: Bool = false) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        var code: [String]? = nil
        let links = rich ? chatLinks : noteLinks
        func runs(_ line: String) -> [MarkdownRun] { Markdown.runs(line, links: links) }
        var table: [[String]] = []
        func endTable() {
            guard !table.isEmpty else { return }
            // the row of dashes under the header is not shown
            let rows = table.filter { row in !row.allSatisfy { cell in !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" || $0 == " " } } }
            if let header = rows.first { out.append(.table(header: header.map(runs), rows: rows.dropFirst().map { $0.map(runs) })) }
            table = []
        }
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("```") {
                endTable()
                if let lines = code { out.append(.code(lines.joined(separator: "\n"))); code = nil } else { code = [] }
                continue
            }
            if code != nil { code?.append(line); continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if rich, trimmed.hasPrefix("|"), trimmed.count > 1 {
                var cells = trimmed.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                if cells.first == "" { cells.removeFirst() }
                if cells.last == "" { cells.removeLast() }
                table.append(cells)
                continue
            }
            endTable()
            if rich, let (indent, mark, rest) = numbered(line) { out.append(.numbered(depth: indent / 3 + 1, mark: mark, runs(rest))); continue }
            if let (level, rest) = heading(line) { out.append(.heading(level: level, runs(rest))); continue }
            if trimmed.count >= 3, trimmed.allSatisfy({ $0 == "-" }) || trimmed.allSatisfy({ $0 == "*" }) { out.append(.rule); continue }
            if line.hasPrefix(">") {
                var rest = line.dropFirst()
                if rest.first == " " { rest = rest.dropFirst() }
                out.append(.quote(runs(String(rest))))
                continue
            }
            if let (indent, rest) = bullet(line) { out.append(.bullet(depth: indent / 3 + 1, runs(rest))); continue }
            out.append(trimmed.isEmpty ? .blank : .paragraph(runs(line)))
        }
        endTable()
        if let lines = code { out.append(.code(lines.joined(separator: "\n"))) }
        return out
    }

    /// "  2. words" → (2, "2.", "words")
    private static func numbered(_ line: String) -> (Int, String, String)? {
        let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let rest = line.dropFirst(indent)
        let digits = rest.prefix(while: \.isNumber)
        guard (1...3).contains(digits.count) else { return nil }
        let after = rest.dropFirst(digits.count)
        guard let dot = after.first, dot == "." || dot == ")", let space = after.dropFirst().first, space == " " else { return nil }
        return (indent, "\(digits).", String(after.dropFirst(2).drop(while: { $0 == " " })))
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...4).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard let first = rest.first, first == " " || first == "\t" else { return nil }
        return (hashes, String(rest.drop(while: { $0 == " " || $0 == "\t" })))
    }

    private static func bullet(_ line: String) -> (Int, String)? {
        let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let rest = line.dropFirst(indent)
        guard let mark = rest.first, mark == "-" || mark == "*" else { return nil }
        let after = rest.dropFirst()
        guard let space = after.first, space == " " || space == "\t" else { return nil }
        return (indent, String(after.drop(while: { $0 == " " || $0 == "\t" })))
    }

    /// The pieces of one line. Marks don't nest, as in the web version.
    public static func runs(_ line: String, links: [String] = noteLinks) -> [MarkdownRun] {
        let chars = Array(line)
        var out: [MarkdownRun] = []
        var plain = ""
        var i = 0
        func flush() { if !plain.isEmpty { out.append(MarkdownRun(plain)); plain = "" } }
        // Where a mark next stands, from a place on. What the last search found is kept: the same mark asked for
        // again from further on, but before the place found, is still there; and one that was not found is not
        // there from any later place either. (Without this, a line of thousands of "[" searched from each one
        // to the end, which was enough to stop the window: review of December 26, 2026.)
        var found: [String: (from: Int, at: Int?)] = [:]
        func find(_ mark: [Character], from: Int) -> Int? {
            guard from < chars.count else { return nil }
            let key = String(mark)
            if let last = found[key], from >= last.from {
                guard let at = last.at else { return nil }
                if from <= at { return at }
            }
            var j = from, at: Int?
            search: while j + mark.count <= chars.count {
                var same = true
                for k in 0..<mark.count where chars[j + k] != mark[k] { same = false; break }
                if same { at = j; break search }
                j += 1
            }
            found[key] = (from, at)
            return at
        }
        while i < chars.count {
            let c = chars[i]
            if c == "`", let end = find(["`"], from: i + 1), end > i + 1 {
                flush(); out.append(MarkdownRun(String(chars[(i + 1)..<end]), .code)); i = end + 1; continue
            }
            if c == "*", i + 1 < chars.count, chars[i + 1] == "*", let end = find(["*", "*"], from: i + 2), end > i + 2,
               !chars[(i + 2)..<end].contains("*") {
                flush(); out.append(MarkdownRun(String(chars[(i + 2)..<end]), .bold)); i = end + 2; continue
            }
            if c == "*", let end = find(["*"], from: i + 1), end > i + 1 {
                flush(); out.append(MarkdownRun(String(chars[(i + 1)..<end]), .italic)); i = end + 1; continue
            }
            if c == "[", let close = find(["]", "("], from: i + 1), close > i + 1, let end = find([")"], from: close + 2) {
                let target = String(chars[(close + 2)..<end])
                if links.contains(where: { target.lowercased().hasPrefix($0) }), !target.contains(" ") {
                    flush(); out.append(MarkdownRun(String(chars[(i + 1)..<close]), .link(target))); i = end + 1; continue
                }
            }
            plain.append(c)
            i += 1
        }
        flush()
        return out
    }
}
