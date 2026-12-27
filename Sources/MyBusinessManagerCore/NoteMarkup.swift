// A note as the editor works on it (paragraphs with a kind, and words that are bold, italic, code or a link), and
// its file form: plain Markdown, one paragraph per line, exactly the marks the web version understood (# headings,
// - bullets three spaces deeper per level, > quotes, --- lines, ``` blocks, `code`, **bold**, *italic*,
// [words](https://…)) plus numbered lists. The file stays a .md file anyone can read; the editor never shows the marks.
//
// `read` and `write` are exact inverses for anything the editor can make (NoteMarkupTests), and a file written by
// hand is read the way the web version drew it.
import Foundation

public enum NoteKind: Equatable, Hashable {
    case body
    /// 1 (largest) to 4
    case heading(Int)
    case bullet
    case number
    case quote
    /// a line across the page; it has no words
    case rule
    /// one line of a block of code
    case code

    public var isList: Bool { self == .bullet || self == .number }
}

/// A stretch of words with one look.
public struct NoteRun: Equatable {
    public var text: String
    public var bold = false
    public var italic = false
    public var code = false
    /// (Markdown has no mark for underlining; the file holds it as <u>…</u>, which other Markdown readers also show)
    public var underline = false
    /// the address it leads to
    public var link: String?
    /// the words a link shows when the mouse rests on it, for a link written `[words](address "title")`; kept so
    /// that the file is written back as it was
    public var title: String?
    public init(_ text: String, bold: Bool = false, italic: Bool = false, code: Bool = false, underline: Bool = false, link: String? = nil, title: String? = nil) {
        self.text = text; self.bold = bold; self.italic = italic; self.code = code; self.underline = underline; self.link = link; self.title = title
    }
    func sameLook(as other: NoteRun) -> Bool { bold == other.bold && italic == other.italic && code == other.code && underline == other.underline && link == other.link && title == other.title }
}

public struct NotePara: Equatable {
    public var kind: NoteKind
    /// how deep a list item sits: 0 at the left, up to `NoteMarkup.deepest`
    public var indent = 0
    public var runs: [NoteRun] = []
    /// a numbered item that counts on from the list above the empty line(s) before it ("1. … / (empty) / 2. …"),
    /// where otherwise an empty line ends a list and the next one starts at 1 again
    public var continues = false
    /// on the first line of a block of code: the word written after its opening backticks (```swift), which
    /// says what the code is; kept so that the file is written back as it was
    public var info: String?
    public init(_ kind: NoteKind = .body, indent: Int = 0, _ runs: [NoteRun] = [], continues: Bool = false, info: String? = nil) {
        self.kind = kind; self.indent = indent; self.runs = runs; self.continues = continues; self.info = info
    }
    public init(_ kind: NoteKind = .body, indent: Int = 0, text: String, continues: Bool = false, info: String? = nil) {
        self.kind = kind; self.indent = indent; self.runs = text.isEmpty ? [] : [NoteRun(text)]; self.continues = continues; self.info = info
    }
    public var text: String { runs.map(\.text).joined() }
}

public enum NoteMarkup {
    public static let deepest = 5
    /// (what the link box gives, `Bookmarks.address`: an ftp address made there came back as raw text)
    /// (`mbm-nav:` is a link to a record of the app itself: another note, an invoice, a contact; see `AssistantLink`)
    static let linkStarts = ["http://", "https://", "mailto:", "ftp://", "mbm-nav:"]

    /// Neighbouring runs with the same look become one, empty ones go, and a kind that has no words or no looks
    /// loses them: what `read` gives, and what the editor hands to `write`.
    public static func tidy(_ doc: [NotePara]) -> [NotePara] {
        var out = doc.map { para -> NotePara in
            var p = para
            if !p.kind.isList { p.indent = 0 } else { p.indent = max(0, min(deepest, p.indent)) }
            switch p.kind {
            case .rule: p.runs = []
            case .code: p.runs = p.text.isEmpty ? [] : [NoteRun(p.text)]               // code is shown as typed
            case .heading: p.runs = normalised(p.runs.map { var r = $0; r.bold = false; return r })   // a heading is bold as a whole
            default: p.runs = normalised(p.runs)
            }
            return p
        }
        // "counts on" is kept only where it does count on (a numbered item after an empty line, with a list
        // before that line to count on from)
        var count = Count()
        for i in out.indices {
            out[i].continues = count.step(out[i]).counted
            let word = out[i].info?.trimmingCharacters(in: .whitespaces) ?? ""
            out[i].info = out[i].kind == .code && (i == 0 || out[i - 1].kind != .code) && !word.isEmpty && !word.contains("`") ? word : nil
        }
        return out
    }

    /// How numbered items are counted, for the reader, the writer, the editor's own drawing and a made document
    /// alike. A numbered list counts on while its items follow each other (deeper items in between don't
    /// break it; a bullet at its depth or any other paragraph does). An empty line ends the list, unless the
    /// item after it is marked as counting on (`continues`): a list written by hand with an empty line between
    /// its items ("1. … / / 2. … / / 3. …") was saved as 1, 1, 1 (review of December 26, 2026).
    public struct Count {
        private var numbers: [Int: Int] = [:]                 // the running number at each depth
        private var beforeEmpty: [Int: Int]?                  // the same, as it stood before the empty line(s) just passed
        public init() {}

        /// The number the next item at `depth` would get: counting on directly, and counting on across the empty line(s) just passed.
        public func next(at depth: Int) -> (direct: Int, across: Int?) {
            ((numbers[depth] ?? 0) + 1, beforeEmpty.map { ($0[depth] ?? 0) + 1 })
        }

        /// Takes one paragraph: its number when it is a numbered item, and whether it counted on across an empty line.
        @discardableResult
        public mutating func step(_ para: NotePara) -> (number: Int?, counted: Bool) {
            if para.kind == .body, para.runs.isEmpty {
                if beforeEmpty == nil { beforeEmpty = numbers }
                numbers = [:]
                return (nil, false)
            }
            var counted = false
            if para.kind == .number, para.continues, let before = beforeEmpty, (before[para.indent] ?? 0) > 0 {
                numbers = before
                counted = true
            }
            beforeEmpty = nil
            guard para.kind.isList else { numbers = [:]; return (nil, false) }
            numbers = numbers.filter { $0.key <= para.indent }
            if para.kind == .bullet { numbers[para.indent] = nil; return (nil, false) }
            let n = (numbers[para.indent] ?? 0) + 1
            numbers[para.indent] = n
            return (n, counted)
        }
    }

    /// The number of every paragraph that is a numbered item (nil for the others).
    public static func numbers(of doc: [NotePara]) -> [Int?] {
        var count = Count()
        return doc.map { count.step($0).number }
    }

    /// One character of a paragraph with its look, so that the edges of a stretch can be moved.
    private struct Cell { var c: Character; var bold: Bool; var italic: Bool; var code: Bool; var underline: Bool; var link: String?; var title: String? = nil }

    /// The web addresses written out in a text ("https://…" or "http://…" at the start of a word, up to the next
    /// space, without the full stop or bracket that ends the sentence): these are links without being marked.
    static let sentenceEnds = ".,;:!?)]}'*"

    /// What an address written out never holds: it ends there. (A backslash, a star, a square bracket and a
    /// backtick are Markdown's own marks; with them inside, an address changed when the note was saved: the
    /// writer puts a backslash before a star, and the reader then took the backslash for part of the address.)
    static let addressEnds: Set<Character> = ["<", ">", "\"", "`", "\\", "[", "]", "*"]

    public static func addresses(in text: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var i = text.startIndex
        var previous: Character?
        while i < text.endIndex {
            let c = text[i]
            let wordStart = previous.map { !($0.isLetter || $0.isNumber) } ?? true
            if wordStart, c == "h" || c == "H" {
                // (only the few letters that could be the start are looked at: lower-casing all that follows, at
                // every word, made typing in a long note drag)
                let head = text[i...].prefix(8).lowercased()
                if let scheme = ["https://", "http://"].first(where: { head.hasPrefix($0) }) {
                    var end = text[i...].firstIndex(where: { $0.isWhitespace || addressEnds.contains($0) }) ?? text.endIndex
                    while end > i {
                        let last = text[text.index(before: end)]
                        guard sentenceEnds.contains(last) else { break }
                        // a closing bracket whose opening one is in the address belongs to it (…/wiki/Foo_(bar))
                        if last == ")" {
                            let inside = text[i..<end]
                            if inside.reduce(0, { $0 + ($1 == "(" ? 1 : 0) }) >= inside.reduce(0, { $0 + ($1 == ")" ? 1 : 0) }) { break }
                        }
                        end = text.index(before: end)
                    }
                    if text.distance(from: i, to: end) > scheme.count {
                        out.append(i..<end)
                        previous = text[text.index(before: end)]
                        i = end
                        continue
                    }
                }
            }
            previous = c
            i = text.index(after: i)
        }
        return out
    }

    public static func address(_ link: String) -> String {
        link.replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    /// The same words with their looks made regular: `code` is neither bold nor italic; the spaces at the edges
    /// of a bold or italic stretch are not part of it (Markdown does not take a mark that touches a space); an
    /// address has no spaces or brackets in it; neighbours with the same look are one run.
    public static func normalised(_ runs: [NoteRun]) -> [NoteRun] { normalised(runs, addressesAreLinks: true) }

    /// (`addressesAreLinks` false: for the words of a link, where an address written out is just the words shown)
    static func normalised(_ runs: [NoteRun], addressesAreLinks: Bool) -> [NoteRun] {
        var cells: [Cell] = []
        for r in runs {
            let title = r.link == nil || (r.title ?? "").isEmpty ? nil : r.title
            for c in r.text { cells.append(Cell(c: c, bold: r.bold && !r.code, italic: r.italic && !r.code, code: r.code, underline: r.underline && !r.code, link: r.link.map(address), title: title)) }
        }
        // An address written out is a link to itself. It is looked for in each stretch of words that has one
        // look, because that is what stands between two marks in the file: where the look changes a mark is
        // written (a star, <u>, a bracket, a backtick), an address ends there, and one can begin right after it.
        if addressesAreLinks {
            var from = 0
            while from < cells.count {
                var to = from + 1
                while to < cells.count, cells[to].bold == cells[from].bold, cells[to].italic == cells[from].italic, cells[to].underline == cells[from].underline,
                      cells[to].code == cells[from].code, cells[to].link == cells[from].link, cells[to].title == cells[from].title { to += 1 }
                if cells[from].link == nil, !cells[from].code {
                    let stretch = String(cells[from..<to].map(\.c))
                    for found in addresses(in: stretch) {
                        let a = from + stretch.distance(from: stretch.startIndex, to: found.lowerBound), b = from + stretch.distance(from: stretch.startIndex, to: found.upperBound)
                        for k in a..<b { cells[k].link = address(String(stretch[found])) }
                    }
                }
                from = to
            }
        }
        // A stretch here is what the writer puts between one pair of marks, which can be less than everything
        // that has the look: the marks are written inside a link's words and inside <u>…</u>, and italic is
        // written inside bold, so a stretch also ends where a link or the underlining begins or ends, and an
        // italic one where bold does. Each of those pieces must not begin or end with a space, or its marks
        // would not be read as marks: an italic sentence with a bold word in it was saved as
        // `*a ****bold**** word*` and came back with the stars showing (found December 26, 2026).
        func trimEdges(_ flag: WritableKeyPath<Cell, Bool>, alsoEndsWith outer: KeyPath<Cell, Bool>? = nil) {
            var i = 0
            while i < cells.count {
                guard cells[i][keyPath: flag] else { i += 1; continue }
                var j = i
                while j < cells.count, cells[j][keyPath: flag], cells[j].link == cells[i].link, cells[j].title == cells[i].title, cells[j].underline == cells[i].underline,
                      outer.map({ cells[j][keyPath: $0] == cells[i][keyPath: $0] }) ?? true { j += 1 }
                var a = i, b = j - 1
                while a <= b, cells[a].c.isWhitespace, !cells[a].code { cells[a][keyPath: flag] = false; a += 1 }
                while b >= a, cells[b].c.isWhitespace, !cells[b].code { cells[b][keyPath: flag] = false; b -= 1 }
                i = j
            }
        }
        trimEdges(\.bold)
        trimEdges(\.italic, alsoEndsWith: \.bold)
        var out: [NoteRun] = []
        for cell in cells {
            let run = NoteRun(String(cell.c), bold: cell.bold, italic: cell.italic, code: cell.code, underline: cell.underline, link: cell.link, title: cell.title)
            if let last = out.last, last.sameLook(as: run) { out[out.count - 1].text.append(cell.c) } else { out.append(run) }
        }
        return out
    }

    // MARK: reading

    public static func read(_ markdown: String) -> [NotePara] {
        let doc = tidy(lines(markdown).map(\.para))
        return doc.isEmpty ? [NotePara(.body)] : doc          // (nothing but the opening of a block of code: an empty note)
    }

    /// A line that opens a block of code: three or more backticks, then at most a word saying what the code is,
    /// with no further backtick (`` ```two ticks`` `` is words marked as code, not the start of a block). How many
    /// backticks it has; nil for any other line.
    static func fence(_ trimmed: String) -> Int? {
        let ticks = trimmed.prefix(while: { $0 == "`" }).count
        return ticks >= 3 && !trimmed.dropFirst(ticks).contains("`") ? ticks : nil
    }

    /// Every paragraph with the line of the file it was read from (nil for the one empty line of code that an
    /// empty block is given, which has no line of its own). `read` is this, tidied; a made document uses the
    /// lines to draw its tables.
    public static func lines(_ markdown: String) -> [(para: NotePara, line: String?)] {
        var out: [(para: NotePara, line: String?)] = []
        var open: Int?                                        // inside a block of code: how many backticks opened it
        var codeLines = 0, info: String?
        var count = Count()
        let all = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var step: Int?                                        // how many spaces one level of the list being read steps in by
        for (at, line) in all.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let ticks = open {
                // a block ends at a line of nothing but backticks, at least as many as opened it; so a line of
                // code may itself start with three
                if trimmed.count >= ticks, trimmed.allSatisfy({ $0 == "`" }) {
                    // an empty block still shows as one empty line of code
                    if codeLines == 0 { out.append((NotePara(.code, info: info), nil)); count.step(NotePara(.code)) }
                    open = nil
                } else {
                    // (what the code is written in is kept on the block's first line)
                    out.append((NotePara(.code, text: line, info: codeLines == 0 ? info : nil), line))
                    count.step(NotePara(.code))
                    codeLines += 1
                }
                continue
            }
            if let ticks = fence(trimmed) {
                // Two blocks written one right after the other are two blocks. A block is its lines and nothing
                // more (there is no mark for "a new block starts here"), so an empty line is put between them:
                // they used to be saved as one block, and the second one's language word was dropped.
                if out.last?.para.kind == .code { out.append((NotePara(.body), nil)); count.step(NotePara(.body)) }
                open = ticks
                codeLines = 0
                info = String(trimmed.dropFirst(ticks)).trimmingCharacters(in: .whitespaces)
                step = nil
                continue
            }
            // A list's levels are read by how far each line is stepped in. The app writes three spaces a level;
            // many people write two, and their lists came back flatter. So the step is taken from the list
            // itself: the lines of the list this one belongs to (with the empty lines between them).
            if listLead(line) != nil {
                if step == nil { step = stepOfList(all[at...]) }
            } else if !trimmed.isEmpty { step = nil }
            var (para, number) = paragraph(line, trimmed, step: step ?? 3)
            if para.kind == .number, let number {
                // "N. words" is an item of a numbered list when N is the number it would be given: the next one
                // of the list it follows, or 1 (a list starting; also a list written 1. 1. 1.). The next one
                // across an empty line counts on from there. Any other number is just how the line begins:
                // "15. April is the deadline" stays those words (it was renumbered to "1. April…").
                let next = count.next(at: para.indent)
                if number == next.direct || number == 1 {
                    para.continues = false
                } else if let across = next.across, number == across {
                    para.continues = true
                } else {
                    para = NotePara(.body, inline(line))
                }
            }
            count.step(para)
            out.append((para, line))
        }
        return out
    }

    /// How far in a line stands, if it is a list item ("- ", "* ", "1. ", "1) "): a tab counts as three spaces.
    static func listLead(_ line: String) -> Int? {
        let lead = line.prefix(while: { $0 == " " || $0 == "\t" })
        let rest = line.dropFirst(lead.count)
        var isItem = false
        if let mark = rest.first, mark == "-" || mark == "*", let space = rest.dropFirst().first, space == " " || space == "\t" { isItem = true }
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
        if (1...3).contains(digits.count), let dot = rest.dropFirst(digits.count).first, dot == "." || dot == ")", rest.dropFirst(digits.count + 1).first == " " { isItem = true }
        return isItem ? lead.reduce(0) { $0 + ($1 == "\t" ? 3 : 1) } : nil
    }

    /// The spaces one level steps in by in the list that begins `lines`: two when every item that is stepped
    /// in stands at an even place and the nearest at two (a list written with two spaces a level), else
    /// three, as the app writes it (and four, eight… then read as one level, two levels, as before).
    static func stepOfList(_ lines: ArraySlice<String>) -> Int {
        var leads: [Int] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            guard let lead = listLead(line), !line.prefix(while: { $0 == " " || $0 == "\t" }).contains("\t") || lead == 0 else {
                if listLead(line) == nil { break }
                return 3
            }
            if lead > 0 { leads.append(lead) }
        }
        return !leads.isEmpty && leads.allSatisfy({ $0 % 2 == 0 }) && leads.min() == 2 ? 2 : 3
    }

    /// One line as a paragraph; for a line written "N. words", also the N.
    private static func paragraph(_ line: String, _ trimmed: String, step: Int = 3) -> (NotePara, number: Int?) {
        let hashes = line.prefix(while: { $0 == "#" }).count
        if (1...4).contains(hashes), let after = line.dropFirst(hashes).first, after == " " || after == "\t" {
            return (NotePara(.heading(hashes), inline(String(line.dropFirst(hashes + 1)))), nil)
        }
        if trimmed.count >= 3, trimmed.allSatisfy({ $0 == "-" }) || trimmed.allSatisfy({ $0 == "*" }) { return (NotePara(.rule), nil) }
        if line.hasPrefix(">") {
            var rest = line.dropFirst()
            if rest.first == " " { rest = rest.dropFirst() }
            return (NotePara(.quote, inline(String(rest))), nil)
        }
        // how far in: a tab counts as one level
        let lead = line.prefix(while: { $0 == " " || $0 == "\t" })
        let depth = min(deepest, lead.reduce(0) { $0 + ($1 == "\t" ? 3 : 1) } / max(2, step))
        let rest = line.dropFirst(lead.count)
        if let mark = rest.first, mark == "-" || mark == "*", let space = rest.dropFirst().first, space == " " || space == "\t" {
            return (NotePara(.bullet, indent: depth, inline(String(rest.dropFirst(2)))), nil)
        }
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
        if (1...3).contains(digits.count) {
            let after = rest.dropFirst(digits.count)
            if let dot = after.first, dot == "." || dot == ")", after.dropFirst().first == " " {
                return (NotePara(.number, indent: depth, inline(String(after.dropFirst(2)))), Int(digits))
            }
        }
        return (NotePara(.body, inline(line)), nil)
    }

    /// One piece of a line while its stars are being paired up.
    private enum Piece {
        case words(NoteRun)
        /// a run of stars: how many are left, and whether it can start or end a stretch
        case stars(count: Int, opens: Bool, closes: Bool)
        /// <u> (true) or </u>
        case under(Bool)
    }

    private static let marks: Set<Character> = Set("\\`*_{}[]()#+-.!>|~\"'<=&$%^:;,?/@")

    /// The runs of one line: `code`, [links](…), then stars paired up the way Markdown pairs them.
    public static func inline(_ line: String) -> [NoteRun] { inline(line, insideLink: false) }

    /// (`insideLink`: these are the words of a link; an address written out among them is just the words shown)
    static func inline(_ line: String, insideLink: Bool) -> [NoteRun] {
        let chars = Array(line)
        var closers: [Int: Int]?                              // every "[" of the line with its "]", worked out once when first needed
        var pieces: [Piece] = []
        var plain = ""
        func flush() { if !plain.isEmpty { pieces.append(.words(NoteRun(plain))); plain = "" } }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\", i + 1 < chars.count, marks.contains(chars[i + 1]) { plain.append(chars[i + 1]); i += 2; continue }
            if c == "`" {
                // a run of n backticks ends at the next run of exactly n
                var n = 0
                while i + n < chars.count, chars[i + n] == "`" { n += 1 }
                var j = i + n, end: Int?
                while j < chars.count {
                    if chars[j] == "`" {
                        var m = 0
                        while j + m < chars.count, chars[j + m] == "`" { m += 1 }
                        if m == n { end = j; break }
                        j += m
                    } else { j += 1 }
                }
                if let end, end > i + n {
                    var inside = String(chars[(i + n)..<end])
                    // (one space each side is only there to keep a backtick inside apart from the marks)
                    if n > 1 || inside.contains("`"), inside.hasPrefix(" "), inside.hasSuffix(" "), inside.count > 2 { inside = String(inside.dropFirst().dropLast()) }
                    flush()
                    pieces.append(.words(NoteRun(inside, code: true)))
                    i = end + n
                    continue
                }
                plain.append(String(repeating: "`", count: n)); i += n; continue
            }
            if c == "[" {
                if closers == nil { closers = brackets(chars) }
                if let close = closers?[i] {
                    if close + 1 < chars.count, chars[close + 1] == "(", let found = target(chars, from: close + 1) {
                        if linkStarts.contains(where: { found.address.lowercased().hasPrefix($0) }), close > i + 1 {
                            flush()
                            for var run in inline(String(chars[(i + 1)..<close]), insideLink: true) {
                                run.link = address(found.address)
                                run.title = found.title
                                pieces.append(.words(run))
                            }
                            i = found.end + 1
                            continue
                        }
                    }
                }
            }
            if c == "<" {
                let ahead = String(chars[i..<min(chars.count, i + 4)]).lowercased()
                if ahead.hasPrefix("<u>") { flush(); pieces.append(.under(true)); i += 3; continue }
                if ahead == "</u>" { flush(); pieces.append(.under(false)); i += 4; continue }
            }
            if !insideLink, c == "h" || c == "H", i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber),
               String(chars[i..<min(chars.count, i + 7)]).lowercased().hasPrefix("http") {
                // (only up to where an address can end is handed over, not everything that follows)
                var stop = i
                while stop < chars.count, !chars[stop].isWhitespace { stop += 1 }
                let rest = String(chars[i..<stop])
                if let found = addresses(in: rest).first, found.lowerBound == rest.startIndex {
                    let url = String(rest[found])
                    flush()
                    pieces.append(.words(NoteRun(url, link: address(url))))
                    i += url.count
                    continue
                }
            }
            if c == "*" {
                var n = 0
                while i + n < chars.count, chars[i + n] == "*" { n += 1 }
                let before: Character? = i > 0 ? chars[i - 1] : nil, after: Character? = i + n < chars.count ? chars[i + n] : nil
                flush()
                pieces.append(.stars(count: n, opens: after.map { !$0.isWhitespace } ?? false, closes: before.map { !$0.isWhitespace } ?? false))
                i += n
                continue
            }
            plain.append(c)
            i += 1
        }
        flush()
        return paired(pieces, addressesAreLinks: !insideLink)
    }

    /// Every "[" of a line with the "]" that closes it: brackets pair up like brackets, escaped ones and those
    /// inside words marked as code are not marks. One pass over the line (asking again from every "[" took
    /// long enough on a line of thousands of them to stop the window).
    private static func brackets(_ chars: [Character]) -> [Int: Int] {
        var out: [Int: Int] = [:], open: [Int] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "\\" { i += 2; continue }
            if chars[i] == "`" {
                var n = 0
                while i + n < chars.count, chars[i + n] == "`" { n += 1 }
                var j = i + n, end: Int?
                while j < chars.count {
                    if chars[j] == "`" {
                        var m = 0
                        while j + m < chars.count, chars[j + m] == "`" { m += 1 }
                        if m == n { end = j; break }
                        j += m
                    } else { j += 1 }
                }
                // (an unpaired run of backticks is words; the search for its pair is given up after a while so
                // that a line of nothing but lone backticks is not searched from each of them to the end)
                i = end.map { $0 + n } ?? (i + n)
                continue
            }
            if chars[i] == "[" { open.append(i) }
            if chars[i] == "]", let from = open.popLast() { out[from] = i }
            i += 1
        }
        return out
    }

    /// What stands between the "(" at `from` and its ")": an address, and perhaps a title in quotes after it
    /// (`(https://x.example "The title")`). Nothing when it is not that.
    private static func target(_ chars: [Character], from: Int) -> (address: String, title: String?, end: Int)? {
        if let end = closingParenthesis(chars, from: from) { return (String(chars[(from + 1)..<end]), nil, end) }
        // an address, one or more spaces, then "…" or '…', then the closing bracket
        // (the address may have brackets of its own, …/wiki/Foo_(bar): it ends at a space, or at a ")" that closes none of its own)
        var i = from + 1, depth = 0
        while i < chars.count, !chars[i].isWhitespace {
            if chars[i] == "(" { depth += 1 }
            if chars[i] == ")" { if depth == 0 { break }; depth -= 1 }
            i += 1
        }
        let addressEnd = i
        while i < chars.count, chars[i] == " " { i += 1 }
        guard addressEnd > from + 1, i > addressEnd, i < chars.count, chars[i] == "\"" || chars[i] == "'" else { return nil }
        let quote = chars[i]
        var title = "", j = i + 1
        while j < chars.count, chars[j] != quote {
            // (a backslash before the quote mark or before another backslash makes it a plain character, which
            // is how `line` writes them: a title that ends with a backslash would otherwise swallow its closing mark)
            if chars[j] == "\\", j + 1 < chars.count, chars[j + 1] == quote || chars[j + 1] == "\\" { title.append(chars[j + 1]); j += 2; continue }
            title.append(chars[j])
            j += 1
        }
        guard j + 1 < chars.count, chars[j] == quote, chars[j + 1] == ")" else { return nil }
        return (String(chars[(from + 1)..<addressEnd]), title.isEmpty ? nil : title, j + 1)
    }

    /// The ")" that closes the "(" at `from`: the one that balances, so that an address with brackets of its own
    /// (…/wiki/Foo_(bar)) is taken whole. Nothing when a space comes first (an address has none).
    private static func closingParenthesis(_ chars: [Character], from: Int) -> Int? {
        var depth = 0, i = from
        while i < chars.count {
            if chars[i] == "(" { depth += 1 }
            if chars[i] == ")" { depth -= 1; if depth == 0 { return i } }
            if chars[i].isWhitespace { return nil }
            i += 1
        }
        return nil
    }

    /// Pairs the stars. A run of stars first closes what is open (the inner stretch first: one star for
    /// italic, two for bold) and then opens with what is left (two for bold, one for italic, three for both),
    /// which is exactly how `line` writes them, so what the editor saved is read back the same; marks written
    /// by hand the usual way come out the usual way. A run with a space on each side is just stars, and a mark
    /// that is never closed is shown as the stars it is.
    private static func paired(_ pieces: [Piece], addressesAreLinks: Bool) -> [NoteRun] {
        // `under` / `lines`: the star marks and the <u> marks a piece stands inside; `opener` / `lineOpener`: the
        // piece IS such a mark (shown as itself only if it is never closed)
        struct Item { var run: NoteRun; var under: [Int]; var opener: Int?; var lines: [Int]; var lineOpener: Int? }
        var items: [Item] = []
        var stack: [(mark: Character, id: Int)] = []
        var kinds: [Character] = []                          // by id
        var closed = Set<Int>()
        var lineStack: [Int] = [], lineCount = 0, lineClosed = Set<Int>()
        func item(_ run: NoteRun, opener: Int? = nil, lineOpener: Int? = nil) -> Item {
            Item(run: run, under: stack.map(\.id), opener: opener, lines: lineStack, lineOpener: lineOpener)
        }
        for piece in pieces {
            switch piece {
            case .words(let run): items.append(item(run))
            case .under(let on):
                if on { items.append(item(NoteRun("<u>"), lineOpener: lineCount)); lineStack.append(lineCount); lineCount += 1 }
                else if let last = lineStack.popLast() { lineClosed.insert(last) }
                else { items.append(item(NoteRun("</u>"))) }
            case .stars(var n, let opens, let closes):
                // `*a**b**c*`: two stars inside an italic stretch, against letters on both sides, open bold
                // INSIDE the italic (the usual way of writing it by hand). The writer never writes two stars
                // there (it closes the italic first, which makes a run of four), so this is never its own
                // output read differently; before, the pair was taken as "end the italic, begin it again",
                // and the bold was lost.
                if n == 2, opens, closes, stack.last?.mark == "i", !stack.contains(where: { $0.mark == "b" }) {
                    items.append(item(NoteRun("**"), opener: kinds.count))
                    stack.append(("b", kinds.count))
                    kinds.append("b")
                    continue
                }
                if closes {
                    while let top = stack.last {
                        let size = top.mark == "b" ? 2 : 1
                        guard n >= size else { break }
                        stack.removeLast(); closed.insert(top.id); n -= size
                    }
                }
                if opens, n > 0 {
                    let hasBold = stack.contains { $0.mark == "b" }, hasItalic = stack.contains { $0.mark == "i" }
                    var opening: [Character] = []
                    if n == 3, !hasBold, !hasItalic { opening = ["b", "i"] } else if n == 2, !hasBold { opening = ["b"] } else if n == 1, !hasItalic { opening = ["i"] }
                    if !opening.isEmpty { n = 0 }
                    for mark in opening {
                        items.append(item(NoteRun(mark == "b" ? "**" : "*"), opener: kinds.count))
                        stack.append((mark, kinds.count))
                        kinds.append(mark)
                    }
                }
                if n > 0 { items.append(item(NoteRun(String(repeating: "*", count: n)))) }
            }
        }
        var runs: [NoteRun] = []
        for item in items {
            if let opener = item.opener, closed.contains(opener) { continue }                  // a real mark: not shown
            if let opener = item.lineOpener, lineClosed.contains(opener) { continue }
            var run = item.run
            for id in item.under where closed.contains(id) { if kinds[id] == "b" { run.bold = true } else { run.italic = true } }
            if item.lines.contains(where: lineClosed.contains) { run.underline = true }
            runs.append(run)
        }
        return normalised(runs, addressesAreLinks: addressesAreLinks)
    }

    // MARK: writing

    public static func write(_ doc: [NotePara]) -> String {
        let paras = tidy(doc)
        var lines: [String] = []
        var fence: String?                                    // inside a block of code: the line that opened it
        var emptyBlock = false                                // …and it is one empty line: an empty block
        var count = Count()
        for (at, para) in paras.enumerated() {
            if para.kind == .code, fence == nil {
                // (an empty block is written as its two lines of backticks and nothing between them, which is
                // how it is read; written with an empty line between, a block written by hand grew by a line)
                let block = paras[at...].prefix(while: { $0.kind == .code })
                emptyBlock = block.count == 1 && para.text.isEmpty
                // enough backticks that no line of the block can be taken for its end
                var longest = 2
                for line in paras[at...].prefix(while: { $0.kind == .code }) {
                    let trimmed = line.text.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty, trimmed.allSatisfy({ $0 == "`" }) { longest = max(longest, trimmed.count) }
                }
                fence = String(repeating: "`", count: longest + 1)
                lines.append(fence! + (para.info ?? ""))
            } else if para.kind != .code, let was = fence {
                lines.append(was)
                fence = nil
            }
            // (the number this line would be read as, were it a numbered item: asked before it is counted)
            let next = count.next(at: para.kind == .body ? NoteMarkup.depth(ofLead: para.text) : para.indent)
            let number = count.step(para).number
            switch para.kind {
            case .code: if !emptyBlock { lines.append(para.text) }
            case .rule: lines.append("---")
            case .heading(let level): lines.append(String(repeating: "#", count: max(1, min(4, level))) + " " + line(para.runs))
            case .quote: lines.append("> " + line(para.runs))
            case .bullet: lines.append(String(repeating: "   ", count: para.indent) + "- " + line(para.runs))
            case .number: lines.append(String(repeating: "   ", count: para.indent) + "\(number ?? 1). " + line(para.runs))
            case .body: lines.append(guarded(line(para.runs), next: next))
            }
        }
        if let fence { lines.append(fence) }
        return lines.joined(separator: "\n")
    }

    /// How deep a line of plain words would be as a list item, from the spaces it begins with.
    static func depth(ofLead text: String) -> Int {
        min(deepest, text.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 3 : 1) } / 3)
    }

    /// A plain line that would be read as something else (a heading, a bullet, a quote, a number, a line across,
    /// the start of a code block) gets a backslash so that it stays the words it is.
    private static func guarded(_ text: String, next: (direct: Int, across: Int?)) -> String {
        let lead = text.prefix(while: { $0 == " " || $0 == "\t" })
        let rest = text.dropFirst(lead.count)
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 3, trimmed.allSatisfy({ $0 == "-" }) { return lead + "\\" + rest }
        if lead.isEmpty, rest.hasPrefix("#") || rest.hasPrefix(">") { return "\\" + text }
        if let first = rest.first, first == "-", let second = rest.dropFirst().first, second == " " || second == "\t" { return lead + "\\" + rest }
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
        if (1...3).contains(digits.count), let dot = rest.dropFirst(digits.count).first, dot == "." || dot == ")", rest.dropFirst(digits.count + 1).first == " ",
           let number = Int(digits), number == 1 || number == next.direct || number == next.across {
            // (only a number that would be read as a list's next item: "15. April" is left as it is)
            return lead + digits + "\\" + rest.dropFirst(digits.count)
        }
        return text
    }

    /// Words as they are, with a backslash before a character that would otherwise be read as a mark.
    private static func escaped(_ text: String, linkAhead: Bool) -> String {
        let chars = Array(text)
        var out = ""
        for (i, c) in chars.enumerated() {
            switch c {
            case "*", "`": out += "\\" + String(c)
            case "\\": out += i + 1 < chars.count && marks.contains(chars[i + 1]) || i + 1 == chars.count ? "\\\\" : "\\"
            case "[": out += linkAhead || text[text.index(text.startIndex, offsetBy: i)...].contains("](") ? "\\[" : "["
            case "]": out += linkAhead ? "\\]" : "]"
            case "<":
                // only where it would be read as the underline mark
                let ahead = String(chars[i..<min(chars.count, i + 4)]).lowercased()
                out += ahead.hasPrefix("<u>") || ahead == "</u>" ? "\\<" : "<"
            default: out.append(c)
            }
        }
        return out
    }

    private static func coded(_ text: String) -> String {
        // enough backticks around it that those inside are words
        var longest = 0, now = 0
        for c in text { now = c == "`" ? now + 1 : 0; longest = max(longest, now) }
        let fence = String(repeating: "`", count: longest + 1)
        let pad = text.hasPrefix("`") || text.hasSuffix("`") || (longest > 0 && text.hasPrefix(" ") && text.hasSuffix(" ")) ? " " : ""
        return fence + pad + text + pad + fence
    }

    /// The runs of one paragraph as Markdown. Bold and italic are opened and closed like brackets, so that a
    /// stretch that is both, beside one that is only bold, reads back the same; the spaces at the edges of a
    /// stretch are written outside its marks (Markdown does not take a mark that touches a space).
    static func line(_ runs: [NoteRun], insideLink: Bool = false) -> String {
        var cells: [Cell] = []
        for r in normalised(runs, addressesAreLinks: !insideLink) { for c in r.text { cells.append(Cell(c: c, bold: r.bold, italic: r.italic, code: r.code, underline: r.underline, link: r.link, title: r.title)) } }
        var underOpen = false

        var out = ""
        var open: [Character] = []                           // "b" and "i", the outer one first
        func want(_ bold: Bool, _ italic: Bool) {
            var need: [Character] = []
            if bold { need.append("b") }
            if italic { need.append("i") }
            // what is open is always bold outside, italic inside; closing the outer one means closing the inner
            // one first, and bold is never opened inside italic (the italic is closed and opened again)
            var keep = 0
            while keep < open.count, keep < need.count, open[keep] == need[keep] { keep += 1 }
            for mark in open[keep...].reversed() { out += mark == "b" ? "**" : "*" }
            open.removeSubrange(keep...)
            for mark in need[keep...] { out += mark == "b" ? "**" : "*"; open.append(mark) }
        }
        var i = 0
        while i < cells.count {
            let cell = cells[i]
            // one stretch: the same link, and inside it the same look
            var j = i
            while j < cells.count, cells[j].link == cell.link, cells[j].title == cell.title, cells[j].code == cell.code, cells[j].bold == cell.bold, cells[j].italic == cell.italic, cells[j].underline == cell.underline { j += 1 }
            let text = String(cells[i..<j].map(\.c))
            if let link = cell.link {
                // a link's words carry their own marks, inside the brackets
                var end = i
                while end < cells.count, cells[end].link == link, cells[end].title == cell.title { end += 1 }
                want(false, false)
                if underOpen { out += "</u>"; underOpen = false }
                let words = String(cells[i..<end].map(\.c))
                // an address written out, and nothing more: it is written as it is, with no brackets
                let plain = cells[i..<end].allSatisfy { !$0.bold && !$0.italic && !$0.code && !$0.underline }
                // … when it reads back as the same link: a word of its own, with at most what ends a sentence after it
                let before = i == 0 || !(cells[i - 1].c.isLetter || cells[i - 1].c.isNumber)
                // (what ends a sentence may follow; so may anything the address would stop at anyway: a mark, a
                // bracket, other words that are a link or code, a change of bold or underline, all written with a mark)
                var alone = before
                for cell in cells[end...] {
                    if cell.c.isWhitespace || addressEnds.contains(cell.c) || cell.link != nil || cell.code || cell.bold || cell.italic || cell.underline { break }
                    if !sentenceEnds.contains(cell.c) { alone = false; break }
                }
                if plain, alone, cell.title == nil, address(words) == link, !words.contains(where: { addressEnds.contains($0) }), let found = addresses(in: words).first, found == words.startIndex..<words.endIndex {
                    out += words
                    i = end
                    continue
                }
                var inner: [NoteRun] = []
                var k = i
                while k < end {
                    var m = k
                    while m < end, cells[m].code == cells[k].code, cells[m].bold == cells[k].bold, cells[m].italic == cells[k].italic, cells[m].underline == cells[k].underline { m += 1 }
                    inner.append(NoteRun(String(cells[k..<m].map(\.c)), bold: cells[k].bold, italic: cells[k].italic, code: cells[k].code, underline: cells[k].underline))
                    k = m
                }
                let title = cell.title.map { " \"" + $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" } ?? ""
                out += "[" + line(inner, insideLink: true) + "](" + address(link) + title + ")"
                i = end
                continue
            }
            // underlining is the outermost mark: the stars are closed before it changes and opened again after
            if cell.underline != underOpen {
                want(false, false)
                out += cell.underline ? "<u>" : "</u>"
                underOpen = cell.underline
            }
            want(cell.bold, cell.italic)
            out += cell.code ? coded(text) : escaped(text, linkAhead: insideLink)
            i = j
        }
        want(false, false)
        if underOpen { out += "</u>" }
        return out
    }
}
