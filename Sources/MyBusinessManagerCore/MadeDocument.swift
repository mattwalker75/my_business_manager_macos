// A document the assistant makes as a file (a PDF or a text file) for the person to keep: what it is called, how
// its Markdown reads as plain text, and saving it without ever replacing a file that is there. The PDF itself is
// drawn by the app (DocumentPDF).
import Foundation

public enum MadeDocument {
    public static let mostWords = 400_000

    /// A file name from a title: no path marks, not too long, "Document" when nothing is left.
    public static func fileName(_ title: String, ending: String) -> String {
        // (path marks, and anything that is not a letter one can see: a tab, a line break, a zero byte)
        var name = title.map { c -> Character in
            "/\\:*?\"<>|".contains(c) || c.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) ? " " : c
        }.reduce(into: "") { $0.append($1) }
        name = name.split(whereSeparator: { $0 == " " }).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if name.count > 80 { name = String(name.prefix(80)).trimmingCharacters(in: .whitespaces) }
        if name.isEmpty { name = "Document" }
        return name + "." + ending
    }

    /// The document as plain text: the Markdown without its marks (a heading on a line of its own, bullets as •,
    /// numbered items numbered, a link as its words and its address).
    public static func plainText(_ markdown: String) -> String {
        var lines: [String] = []
        let doc = NoteMarkup.read(markdown), numbers = NoteMarkup.numbers(of: doc)
        for (at, para) in doc.enumerated() {
            let words = para.runs.map { run -> String in
                if let link = run.link, link != run.text, NoteMarkup.address(run.text) != link { return "\(run.text) (\(link))" }
                return run.text
            }.joined()
            let lead = String(repeating: "   ", count: para.indent)
            switch para.kind {
            case .heading(let level):
                if !lines.isEmpty, lines.last != "" { lines.append("") }
                lines.append(level == 1 ? words.uppercased() : words)
                if level <= 2 { lines.append(String(repeating: level == 1 ? "=" : "-", count: min(72, max(3, words.count)))) }
            case .bullet: lines.append(lead + "• " + words)
            case .number:
                lines.append(lead + "\(numbers[at] ?? 1). " + words)
            case .quote: lines.append("    " + words)
            case .rule: lines.append(String(repeating: "-", count: 40))
            case .code, .body: lines.append(words)
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    /// Writes the document into `folder` under a name made from its title; if that name is taken, a number is
    /// added (`Report 2.pdf`), so nothing that is there is ever replaced. The name keeps its spaces: this is a
    /// file for the person's own Downloads folder, not one of the data folder's (those get underscores).
    public static func save(_ data: Data, title: String, ending: String, in folder: URL) throws -> URL {
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            throw FileProblem("The folder \(folder.path) can't be used: \(error.localizedDescription)")
        }
        let first = fileName(title, ending: ending), stem = String(first.dropLast(ending.count + 1))
        for n in 1..<10_000 {
            let url = folder.appendingPathComponent(n == 1 ? first : "\(stem) \(n).\(ending)")
            if FileManager.default.fileExists(atPath: url.path) { continue }
            // (`withoutOverwriting` holds even if a file of that name appeared a moment ago)
            do { try data.write(to: url, options: .withoutOverwriting) } catch { throw FileProblem("The document could not be saved in \(folder.lastPathComponent): \(error.localizedDescription)") }
            return url
        }
        throw FileProblem("Could not find a free name for \"\(first)\" in \(folder.lastPathComponent).")
    }
}
