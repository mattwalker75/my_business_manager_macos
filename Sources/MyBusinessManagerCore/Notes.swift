// Notes. Each note's words are a plain text file, Notes/<year>/<month>/<name>.md, exactly as the web version kept
// them. What it kept only in its database (the title, the tags, when it was made and changed) is in
// Notes/notes.json, one entry per note.
import Foundation

public struct Note: Identifiable, Equatable {
    public var id: Int
    public var title: String
    public var slug: String
    /// the year and month it was made in: its file stays in that folder
    public var year: Int
    public var month: Int
    /// where its text is, inside the resource's folder: "Notes/2026/12/year-end-checklist.md"
    public var filePath: String
    public var byteSize: Int
    public var tags: [String]
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["note_id"]?.int, let path = row["file_path"]?.string else { return nil }
        self.id = id
        self.filePath = path
        self.title = row["title"]?.string ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        self.slug = row["slug"]?.string ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        self.year = row["year"]?.int ?? 0
        self.month = row["month"]?.int ?? 0
        self.byteSize = row["byte_size"]?.int ?? 0
        self.tags = Tags.read(row["tags"])
        self.createdAt = row["created_at"]?.string ?? ""
        self.updatedAt = row["updated_at"]?.string ?? self.createdAt
    }

    var row: JSONObject {
        JSONObject([
            ("note_id", .int(id)), ("title", .string(title)), ("slug", .string(slug)), ("year", .int(year)), ("month", .int(month)),
            ("file_path", .string(filePath)), ("byte_size", .int(byteSize)), ("tags", Tags.json(tags)),
            ("created_at", .string(createdAt)), ("updated_at", .string(updatedAt)),
        ])
    }
}

extension ResourceStore {
    public static let notesFile = "Notes/notes.json"
    public static let maxNoteTitle = 255
    public static let maxNoteBody = 5_000_000

    /// Every note: the newest year and month first, and inside a month the one changed last first.
    /// `takingIn`: a text file put into Notes by hand is taken in as a note, which WRITES the list. Only the
    /// Notes page asks for that. Search and the assistant read while the person works (and away from the main
    /// thread): they pass false and write nothing, or a note being made at that moment could be listed twice
    /// or lose its title.
    public func notes(takingIn: Bool = true) throws -> [Note] {
        var rows = try self.rows(ResourceStore.notesFile)
        var all = rows.compactMap { Note($0) }
        // a text file put into Notes by hand is taken in as a note, named after its file
        let known = Set(all.map { $0.filePath.lowercased() })
        var adopted = false
        for path in (takingIn ? strayNoteFiles() : []) where !known.contains(path.lowercased()) {
            let parts = path.split(separator: "/").map(String.init)
            let name = ((parts.last ?? "note") as NSString).deletingPathExtension
            let made = (try? FileManager.default.attributesOfItem(atPath: url(path).path)[.creationDate] as? Date) ?? Date()
            let local = Calendar.current.dateComponents([.year, .month], from: made)
            let year = parts.count == 4 ? Int(parts[1]) ?? (local.year ?? 0) : (local.year ?? 0)
            let month = parts.count == 4 ? Int(parts[2]) ?? (local.month ?? 0) : (local.month ?? 0)
            let size = (try? FileManager.default.attributesOfItem(atPath: url(path).path)[.size] as? Int) ?? 0
            var row = JSONObject([("note_id", .int(try newID("notes", among: rows, key: "note_id")))])
            for (k, v) in [("title", JSONValue.string(name)), ("slug", .string(name)), ("year", .int(year)), ("month", .int(month)), ("file_path", .string(path)),
                           ("byte_size", .int(size)), ("tags", .array([])), ("created_at", .string(Clock.stamp(made))), ("updated_at", .string(Clock.stamp(made)))] { row[k] = v }
            rows.append(row)
            if let note = Note(row) { all.append(note) }
            adopted = true
        }
        if adopted { try write(rows, to: ResourceStore.notesFile) }
        return all.sorted {
            if $0.year != $1.year { return $0.year > $1.year }
            if $0.month != $1.month { return $0.month > $1.month }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id > $1.id
        }
    }

    /// The .md files under Notes/, as paths inside the resource's folder.
    private func strayNoteFiles() -> [String] {
        let top = url("Notes")
        guard let walker = FileManager.default.enumerator(at: top, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var out: [String] = []
        for case let file as URL in walker where file.pathExtension.lowercased() == "md" {
            if let path = relativePath(of: file) { out.append(path) }
        }
        return out.sorted()
    }

    /// A note's words; nothing when its file is missing or can't be read (for Search and the assistant, which
    /// only look). The editor uses `readBody`, which says so when the file is there but can't be read.
    public func body(of note: Note) -> String { (try? readBody(of: note)) ?? "" }

    /// A note's words, for the editor. No file is an empty note. A file that is there but can't be read is an
    /// error, never an empty note: shown as empty, the next Save wrote the emptiness over the file (review of
    /// December 26, 2026).
    public func readBody(of note: Note) throws -> String {
        let file = url(note.filePath)
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        guard let data = try? Data(contentsOf: file) else { throw FileProblem("The file of \"\(note.title)\" is there but can't be read (\(note.filePath)). Nothing was changed.") }
        return ResourceStore.words(data)
    }

    /// Text from a file's bytes: UTF-8 (what the app writes), else UTF-16 when the file starts with its mark,
    /// else the Windows alphabet (a note made long ago by another program), which reads any bytes.
    public static func words(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) { return text }
        return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    public func createNote(title: String, body: String = "", tags: [String] = [], now: Date = Clock.now()) throws -> Note {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("Give the note a title.") }
        if name.count > ResourceStore.maxNoteTitle { throw FileProblem("That title is too long (\(ResourceStore.maxNoteTitle) characters at most).") }
        if body.utf8.count > ResourceStore.maxNoteBody { throw FileProblem("That note is too long to save.") }
        var rows = try self.rows(ResourceStore.notesFile)
        let taken = Set(rows.compactMap { $0["slug"]?.string })
        let base = Naming.slug(name, fallback: "note")
        var slug = base, n = 0
        while taken.contains(slug) { n += 1; slug = "\(base)-\(n)" }
        let local = Calendar.current.dateComponents([.year, .month], from: now)
        let year = local.year ?? 0, month = local.month ?? 0
        var path = "Notes/\(year)/" + String(format: "%02d", month) + "/\(slug).md"
        // a file of that name that is not a note of the list is never written over
        while FileManager.default.fileExists(atPath: url(path).path) { n += 1; slug = "\(base)-\(n)"; path = "Notes/\(year)/" + String(format: "%02d", month) + "/\(slug).md" }
        try put(Data(body.utf8), to: url(path))
        let stamp = Clock.stamp(now)
        var row = JSONObject([("note_id", .int(try newID("notes", among: rows, key: "note_id")))])
        for (k, v) in [("title", JSONValue.string(name)), ("slug", .string(slug)), ("year", .int(year)), ("month", .int(month)), ("file_path", .string(path)),
                       ("byte_size", .int(body.utf8.count)), ("tags", Tags.json(Tags.tidy(tags))), ("created_at", .string(stamp)), ("updated_at", .string(stamp))] { row[k] = v }
        rows.append(row)
        try write(rows, to: ResourceStore.notesFile)
        guard let note = Note(row) else { throw FileProblem("The note could not be made.") }
        return note
    }

    /// Saves a note's title, tags and words. Its file keeps its name and place.
    @discardableResult
    public func updateNote(id: Int, title: String, body: String, tags: [String], now: Date = Clock.now()) throws -> Note {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("The title can't be empty.") }
        if name.count > ResourceStore.maxNoteTitle { throw FileProblem("That title is too long (\(ResourceStore.maxNoteTitle) characters at most).") }
        if body.utf8.count > ResourceStore.maxNoteBody { throw FileProblem("That note is too long to save.") }
        var rows = try self.rows(ResourceStore.notesFile)
        guard let i = rows.firstIndex(where: { $0["note_id"]?.int == id }), let path = rows[i]["file_path"]?.string else { throw FileProblem("That note is no longer there.") }
        try mustBeThere()
        // a file that is there but can't be read was never shown, so what would be written is not what it holds
        if FileManager.default.fileExists(atPath: url(path).path), (try? Data(contentsOf: url(path))) == nil {
            throw FileProblem("The note's file is there but can't be read (\(path)), so it was not written over.")
        }
        try put(Data(body.utf8), to: url(path))
        rows[i]["title"] = .string(name)
        rows[i]["byte_size"] = .int(body.utf8.count)
        rows[i]["tags"] = Tags.json(Tags.tidy(tags))
        rows[i]["updated_at"] = .string(Clock.stamp(now))
        try write(rows, to: ResourceStore.notesFile)
        guard let note = Note(rows[i]) else { throw FileProblem("The note could not be saved.") }
        return note
    }

    /// Takes a note out of the list and moves its file to the Trash.
    public func deleteNote(id: Int) throws {
        var rows = try self.rows(ResourceStore.notesFile)
        guard let i = rows.firstIndex(where: { $0["note_id"]?.int == id }) else { return }
        let path = rows[i]["file_path"]?.string
        rows.remove(at: i)
        if let path { try trash(url(path)) }
        try write(rows, to: ResourceStore.notesFile)
    }
}
