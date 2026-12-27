// A document the assistant makes as a file (a PDF, a text file, an Excel workbook or a CSV file) for the person
// to keep: what it is called, how its Markdown reads as plain text, and saving it without ever replacing a file
// that is there. The PDF itself is drawn by the app (DocumentPDF); a spreadsheet's bytes are made by Spreadsheet.
import Foundation

public enum MadeDocument {
    public static let mostWords = 400_000

    /// What the assistant asked for, checked and ready to be made: a written document (`content`, Markdown) as
    /// "pdf" or "text", or a spreadsheet (`rows`) as "xlsx" or "csv".
    public struct Draft {
        public var title: String
        public var format: String
        public var content: String
        public var rows: [[Spreadsheet.Cell]]
        public init(title: String, format: String, content: String = "", rows: [[Spreadsheet.Cell]] = []) {
            self.title = title; self.format = format; self.content = content; self.rows = rows
        }
        public var isSpreadsheet: Bool { format == "xlsx" || format == "csv" }
        /// The ending of the file's name.
        public var ending: String { format == "text" ? "txt" : format }
    }

    /// The four kinds, by the names a model may give them ("excel", "spreadsheet", ".xlsx", "txt" …).
    public static func format(_ asked: String) -> String? {
        switch asked.trimmingCharacters(in: CharacterSet(charactersIn: ". \n\t")).lowercased() {
        case "pdf": return "pdf"
        case "text", "txt", "plain text", "text file": return "text"
        case "xlsx", "excel", "xls", "spreadsheet", "workbook", "excel spreadsheet", "excel file", "excel workbook": return "xlsx"
        case "csv", "csv file": return "csv"
        default: return nil
        }
    }

    /// A spreadsheet's bytes: the app saves them like any other document it made.
    public static func spreadsheet(_ draft: Draft) -> Data {
        draft.format == "csv" ? Spreadsheet.csv(draft.rows) : Spreadsheet.xlsx(draft.rows, sheet: draft.title)
    }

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

    // MARK: reading back a file that was made

    /// A file the assistant made earlier in a chat, as the chat's own record of it says.
    public struct MadeFile {
        public var url: URL
        /// what it was made from (its Markdown, or its rows); nil when the record does not say
        public var draft: Draft?
        /// its size when it was made
        public var bytes: Int?
        public init(url: URL, draft: Draft? = nil, bytes: Int? = nil) { self.url = url; self.draft = draft; self.bytes = bytes }
    }

    /// The files a chat's tool records say were made, oldest first. Only `create_document` records that say
    /// `"created": true` count: these are written by the app after it looked at the file on the disk, never
    /// taken from an answer's words.
    public static func madeFiles(in records: [ToolRecord]) -> [MadeFile] {
        records.filter { $0.name == "create_document" }.compactMap { record in
            guard let result = try? JSON.parse(record.result), result["created"]?.bool == true, let path = result["absolutePath"]?.string, path.hasPrefix("/") else { return nil }
            let asked = (try? JSON.parse(record.arguments.isEmpty ? "{}" : record.arguments))?.object
            return MadeFile(url: URL(fileURLWithPath: path), draft: asked.flatMap(draft(fromArguments:)), bytes: result["bytes"]?.int)
        }
    }

    /// What a `create_document` call asked for, read again from its arguments; nil when they don't say enough.
    static func draft(fromArguments a: JSONObject) -> Draft? {
        guard let title = a["title"]?.string else { return nil }
        guard let format = format(a["format"]?.string ?? (a["rows"]?.array?.isEmpty == false ? "xlsx" : "pdf")) else { return nil }
        var draft = Draft(title: title, format: format, content: a["content"]?.string ?? "")
        if draft.isSpreadsheet {
            guard let rows = try? Spreadsheet.rows(a["rows"], orTableIn: draft.content) else { return nil }
            draft.rows = rows
        } else if draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        return draft
    }

    /// What a file was made from, as text the model can send again: a document's Markdown, or a spreadsheet's
    /// rows, one JSON list per line (an amount shown in dollars as "$1240.50", which reads back as that).
    static func source(of draft: Draft) -> String {
        guard draft.isSpreadsheet else { return draft.content }
        return draft.rows.map { row in
            JSON.compact(.array(row.map { cell -> JSONValue in
                switch cell {
                case .empty: return .null
                case .text(let words): return .string(words)
                case .number(let n, let dollars):
                    if dollars { return .string((n < 0 ? "-$" : "$") + String(format: "%.2f", abs(n))) }
                    return n == n.rounded() && abs(n) < 1e15 ? .int(Int(n)) : .double(n)
                }
            }))
        }.joined(separator: "\n")
    }

    /// Whether a file is still exactly as it was made: the same size, and not written to since. (A file the
    /// person worked on in Excel, or typed into, is not: then what it holds NOW is what counts.)
    static func isAsMade(_ file: MadeFile) -> Bool {
        guard let bytes = file.bytes, let facts = try? FileManager.default.attributesOfItem(atPath: file.url.path), (facts[.size] as? Int) == bytes,
              let made = facts[.creationDate] as? Date, let changed = facts[.modificationDate] as? Date else { return false }
        return changed.timeIntervalSince(made) < 2
    }

    /// Why a file a chat's record names can't be read back, in words for the person; nil when it can. The
    /// record is the app's own, but it is a file like any other: so a thing that is not a plain file of a kind
    /// the assistant makes (a link put in its place), a private file, and anything inside the data folder is
    /// refused whatever the record says.
    static func readBackProblem(_ file: URL, dataFolder: URL?) -> String? {
        let name = file.lastPathComponent, place = placeWords(file.deletingLastPathComponent())
        guard let facts = try? FileManager.default.attributesOfItem(atPath: file.path) else {
            return "\"\(name)\" is no longer in the \(place): it was moved, renamed or deleted, so it can't be read back."
        }
        guard (facts[.type] as? FileAttributeType) == .typeRegular, ["pdf", "txt", "xlsx", "csv"].contains(file.pathExtension.lowercased()), !ResourceStore.isPrivateName(name),
              folderProblem(file.deletingLastPathComponent(), dataFolder: dataFolder, vault: nil) == nil else {
            return "\"\(name)\" is not a file the assistant can read back."
        }
        return nil
    }

    // MARK: where the files go

    /// The folder named in Settings for the files the assistant makes; nil when none is named (they then go
    /// to the Downloads folder).
    public static func folder(named path: String) -> URL? {
        let typed = path.trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? nil : URL(fileURLWithPath: (typed as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// "Downloads folder", or "folder "Reports"": how a sentence names the place ("it is in your …").
    public static func placeWords(_ folder: URL) -> String {
        let name = folder.lastPathComponent
        return name == "Downloads" ? "Downloads folder" : "folder \"\(name)\""
    }

    /// Why a folder can't be where the assistant's files go, in words for the person; nil when it can.
    /// Two places are closed: the data folder and everything in it (only the person's records are kept there,
    /// and the assistant never writes among them), and the AI Vault and everything in it (the assistant only
    /// ever reads the vault). A folder that HOLDS one of them is fine: a file is written at the top of the
    /// chosen folder, never deeper.
    public static func folderProblem(_ folder: URL, dataFolder: URL?, vault: URL?) -> String? {
        func real(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }
        func isIn(_ outer: URL?) -> Bool {
            guard let outer else { return false }
            let mine = real(folder), theirs = real(outer)
            return mine == theirs || mine.hasPrefix(theirs.hasSuffix("/") ? theirs : theirs + "/")
        }
        let name = folder.lastPathComponent
        if isIn(dataFolder) { return "\"\(name)\" is your data folder, or a folder inside it. Only your records are kept there, so the files the assistant makes can't go there. Another folder has to be chosen for them, in Settings › AI assistant." }
        if isIn(vault) { return "\"\(name)\" is the AI Vault, or a folder inside it. The assistant only reads the vault and never writes there, so the files it makes can't go there. Another folder has to be chosen for them, in Settings › AI assistant." }
        return nil
    }

    /// Where a file is about to be made, with what is needed to say whether it may be.
    public struct Place {
        public var folder: URL
        /// true: the person chose it in Settings. false: the Downloads folder (made when it is missing).
        public var chosen: Bool
        public var dataFolder: URL?
        public var vault: URL?
        public init(folder: URL, chosen: Bool, dataFolder: URL? = nil, vault: URL? = nil) {
            self.folder = folder; self.chosen = chosen; self.dataFolder = dataFolder; self.vault = vault
        }

        /// What is wrong with the place right now, in words for the person; nil when a file can be made there.
        /// A folder the person chose is never made up from nothing and never swapped for another: when it is
        /// not there (a disk that is not plugged in, a folder that was moved) that is said.
        public var problem: String? {
            guard chosen else { return nil }
            if let closed = MadeDocument.folderProblem(folder, dataFolder: dataFolder, vault: vault) { return closed }
            var isFolder: ObjCBool = false
            let name = folder.lastPathComponent
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
                return "The folder chosen for the files the assistant makes, \"\(name)\", is not there right now. If it is on a disk that is not plugged in, plug it in; or choose another folder in Settings › AI assistant."
            }
            guard FileManager.default.isWritableFile(atPath: folder.path) else {
                return "The folder chosen for the files the assistant makes, \"\(name)\", can't be written to. Choose another folder in Settings › AI assistant."
            }
            return nil
        }

        /// The same, said when a file was asked for: it was not made, and nothing went to another folder.
        /// (Worded so that passing it on is not taken for a claim that something was done: `claimsAction`.)
        public var refusal: String? { problem.map { "The file could not be made. \($0) Then ask again." } }
    }

    /// Writes the document into `folder` under a name made from its title. When files of that name are there
    /// already, the new one gets the number after the HIGHEST one there (Matt, December 27, 2026: "always
    /// increment from the highest number", so that the highest number is the newest: with `file.txt` and
    /// `file 20.txt` there, the next is `file 21.txt`, also when 2 to 19 are free). Nothing that is there is
    /// ever replaced. The name keeps its spaces: this is a file for the person's own folder, not one of the
    /// data folder's (those get underscores).
    public static func save(_ data: Data, title: String, ending: String, in folder: URL) throws -> URL {
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            throw FileProblem("The folder \(folder.path) can't be used: \(error.localizedDescription)")
        }
        let first = fileName(title, ending: ending), stem = String(first.dropLast(ending.count + 1))
        var n = nextNumber(stem: stem, ending: ending, among: (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        for _ in 0..<10_000 {
            let url = folder.appendingPathComponent(n == 1 ? first : "\(stem) \(n).\(ending)")
            n += 1
            if FileManager.default.fileExists(atPath: url.path) { continue }
            // (`withoutOverwriting` holds even if a file of that name appeared a moment ago)
            do { try data.write(to: url, options: .withoutOverwriting) } catch {
                if FileManager.default.fileExists(atPath: url.path) { continue }
                throw FileProblem("The document could not be saved in \(folder.lastPathComponent): \(error.localizedDescription)")
            }
            return url
        }
        throw FileProblem("Could not find a free name for \"\(first)\" in \(folder.lastPathComponent).")
    }

    /// The number a new file named `stem` gets among the names in its folder: 1 (the bare name) when none of
    /// that name and kind is there, else one more than the highest there. `Report.pdf` is number 1 and
    /// `Report 7.pdf` number 7; capitals don't count (the Mac's disks don't tell them apart). Only a number of
    /// up to three digits is a copy's number: `Expenses 2026.xlsx` is a file named for its year, not the
    /// 2026th "Expenses". (A short number at the end of a title can't be told from a copy's: with a document
    /// that was named "Invoice 12" there, a new "Invoice" becomes `Invoice 13.pdf`. Nothing is replaced by
    /// that; it is the price of counting from the highest.)
    static func nextNumber(stem: String, ending: String, among names: [String]) -> Int {
        func plain(_ text: String) -> String { text.precomposedStringWithCanonicalMapping.lowercased() }
        let name = plain(stem), tail = "." + plain(ending)
        var highest = 0
        for other in names.map(plain) where other.hasSuffix(tail) {
            let body = other.dropLast(tail.count)
            if body == name { highest = max(highest, 1); continue }
            guard body.hasPrefix(name + " ") else { continue }
            let digits = body.dropFirst(name.count + 1)
            guard (1...3).contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(digits), n >= 1 else { continue }
            highest = max(highest, n)
        }
        return highest + 1
    }
}
