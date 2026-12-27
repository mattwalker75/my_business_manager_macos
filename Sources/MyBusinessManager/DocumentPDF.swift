// A document the assistant writes, as a PDF: its Markdown (headings, paragraphs, bullets and numbered lists,
// quotes, code, simple tables, bold / italic / underlined words, links) set as running text on US Letter pages
// by the same page-maker the minutes use. This is paper: nothing here follows the Text size setting.
import AppKit
import MyBusinessManagerCore

enum DocumentPDF {
    static func data(title: String, content: String, resourceName: String) -> Data {
        PDFPages.data(text(title: title, content: content), footer: "\(resourceName) — \(title)")
    }

    private static let ink = NSColor.black, grey = NSColor(white: 0.35, alpha: 1), blue = NSColor(calibratedRed: 0.05, green: 0.30, blue: 0.75, alpha: 1)

    private static func style(space: CGFloat = 5, before: CGFloat = 0, indent: CGFloat = 0, hang: CGFloat = 0, tabs: [CGFloat] = []) -> NSParagraphStyle {
        let s = NSMutableParagraphStyle()
        s.paragraphSpacing = space
        s.paragraphSpacingBefore = before
        s.firstLineHeadIndent = indent
        s.headIndent = indent + hang
        s.lineSpacing = 2
        if !tabs.isEmpty { s.tabStops = tabs.map { NSTextTab(textAlignment: .left, location: $0) } }
        return s
    }

    private static func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false, code: Bool = false) -> NSFont {
        if code { return .monospacedSystemFont(ofSize: size - 1, weight: bold ? .semibold : .regular) }
        let base = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        return italic ? NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) : base
    }

    /// The words of one paragraph with their looks.
    private static func words(_ runs: [NoteRun], size: CGFloat, bold: Bool = false, color: NSColor = ink, paragraph: NSParagraphStyle) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        for run in runs {
            var a: [NSAttributedString.Key: Any] = [.font: font(size, bold: bold || run.bold, italic: run.italic, code: run.code), .foregroundColor: run.link == nil ? color : blue, .paragraphStyle: paragraph]
            if run.underline || run.link != nil { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if run.code { a[.backgroundColor] = NSColor(white: 0.93, alpha: 1) }
            out.append(NSAttributedString(string: run.text, attributes: a))
        }
        out.append(NSAttributedString(string: "\n", attributes: [.font: font(size, bold: bold), .foregroundColor: color, .paragraphStyle: paragraph]))
        return out
    }

    /// The cells of a table row written `| a | b |`; nil for a line that is not one.
    static func cells(_ line: String) -> [String]? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("|"), t.count > 1 else { return nil }
        var parts = t.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.first == "" { parts.removeFirst() }
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    static func text(title: String, content: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let paras = NoteMarkup.read(content)
        // the title, unless the document starts with its own
        var startsWithTitle = false
        if let first = paras.first(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }), case .heading(1) = first.kind { startsWithTitle = true }
        if !startsWithTitle { out.append(words([NoteRun(title)], size: 20, bold: true, paragraph: style(space: 4))) }
        let day = DateFormatter()
        day.dateFormat = "MMMM d, yyyy"
        var dated = false
        func date() {
            guard !dated else { return }
            dated = true
            out.append(words([NoteRun(day.string(from: Clock.now()))], size: 10, color: grey, paragraph: style(space: 12)))
        }
        if !startsWithTitle { date() }

        var table: [[String]] = []
        func endTable() {
            // the row of dashes under the header is not shown; the columns share the page's width
            let rows = table.filter { row in !row.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } } }
            table = []
            guard let columns = rows.map(\.count).max(), columns > 0 else { return }
            let width: CGFloat = 492 / CGFloat(columns)
            let stops = (1..<max(2, columns)).map { CGFloat($0) * width }
            for (i, row) in rows.enumerated() {
                let line = NSMutableAttributedString()
                for (c, cell) in row.enumerated() {
                    let runs = NoteMarkup.inline(cell)
                    let piece = words(runs.isEmpty ? [NoteRun("")] : runs, size: 10, bold: i == 0, paragraph: style(space: 3, tabs: stops))
                    piece.deleteCharacters(in: NSRange(location: piece.length - 1, length: 1))            // its line break
                    line.append(piece)
                    if c < row.count - 1 { line.append(NSAttributedString(string: "\t", attributes: [.font: font(10), .paragraphStyle: style(space: 3, tabs: stops)])) }
                }
                line.append(NSAttributedString(string: "\n", attributes: [.font: font(10), .paragraphStyle: style(space: 3, tabs: stops)]))
                out.append(line)
                if i == 0 { out.append(NSAttributedString(string: "\n", attributes: [.font: font(3), PDFPages.rule: NSColor(white: 0.6, alpha: 1), .paragraphStyle: style(space: 2)])) }
            }
            out.append(NSAttributedString(string: "\n", attributes: [.font: font(4), .paragraphStyle: style(space: 2)]))
        }

        // each paragraph with the line of the document it was read from: a table is found by its line
        let sources = NoteMarkup.lines(content).map(\.line)
        let numbers = NoteMarkup.numbers(of: paras)
        for (p, para) in paras.enumerated() {
            if para.kind == .body, p < sources.count, let line = sources[p], let row = cells(line) { table.append(row); continue }
            endTable()
            let depth = CGFloat(para.indent) * 16
            switch para.kind {
            case .heading(let level):
                let size: CGFloat = [20, 15, 12.5, 11][max(1, min(4, level)) - 1]
                out.append(words(para.runs, size: size, bold: true, paragraph: style(space: level == 1 ? 4 : 5, before: level == 1 ? 0 : 12)))
                if level == 1 { date() }
            case .bullet:
                out.append(words([NoteRun("•\t")] + para.runs, size: 11, paragraph: style(space: 3, indent: 8 + depth, hang: 14, tabs: [22 + depth])))
            case .number:
                let n = numbers[p] ?? 1
                out.append(words([NoteRun("\(n).\t")] + para.runs, size: 11, paragraph: style(space: 3, indent: 8 + depth, hang: 20, tabs: [28 + depth])))
            case .quote:
                out.append(words(para.runs, size: 11, color: grey, paragraph: style(indent: 16)))
            case .rule:
                out.append(NSAttributedString(string: "\n", attributes: [.font: font(6), PDFPages.rule: NSColor(white: 0.6, alpha: 1), .paragraphStyle: style(space: 6, before: 4)]))
            case .code:
                out.append(words([NoteRun(para.text, code: true)], size: 10.5, paragraph: style(space: 1, indent: 10)))
            case .body:
                if para.runs.isEmpty { out.append(NSAttributedString(string: "\n", attributes: [.font: font(5), .paragraphStyle: style(space: 2)])) }
                else { out.append(words(para.runs, size: 11, paragraph: style())) }
            }
        }
        endTable()
        return out
    }
}
