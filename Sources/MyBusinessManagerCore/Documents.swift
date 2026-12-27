// Documents: files you add, kept under Documents/<Category>/ with their own names. Documents/documents.json lists
// them (title, category, folder, tags, notes), Documents/folders.json holds the page's folders and
// Documents/categories.json the categories — the web version's three files, with each document's tags added.
import Foundation
import UniformTypeIdentifiers

public struct Doc: Identifiable, Equatable {
    public var id: Int
    public var category: String
    public var title: String
    public var notes: String?
    public var originalFilename: String
    public var storedFilename: String
    /// inside the resource's folder: "Documents/Contracts/Lease_2026.pdf"
    public var filePath: String
    public var mimeType: String?
    public var byteSize: Int
    public var folderID: Int?
    public var tags: [String]
    /// How long to keep it: a day (YYYY-MM-DD) after which it can go, "forever", or nil when nothing was said.
    public var keepUntil: String?
    public var createdAt: String
    public var updatedAt: String

    /// It may go: its keep-until day has passed.
    public func isPastKeeping(today: String = Clock.today()) -> Bool {
        guard let keepUntil, keepUntil != Retention.forever, Clock.isRealDay(keepUntil) else { return false }
        return keepUntil < today
    }

    init?(_ row: JSONObject) {
        guard let id = row["document_id"]?.int, let path = row["file_path"]?.string else { return nil }
        self.id = id
        filePath = path
        category = row["category"]?.string ?? ""
        originalFilename = row["original_filename"]?.string ?? (path as NSString).lastPathComponent
        storedFilename = row["stored_filename"]?.string ?? (path as NSString).lastPathComponent
        title = row["title"]?.string ?? originalFilename
        notes = row["notes"]?.string
        mimeType = row["mime_type"]?.string
        byteSize = row["byte_size"]?.int ?? 0
        folderID = row["folder_id"]?.int
        tags = Tags.read(row["tags"])
        keepUntil = row["keep_until"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }
}

/// How long papers are usually kept. These are cautious rules of thumb for a small business in the United
/// States (the IRS asks for three years in the ordinary case, six when income was under-reported, seven for
/// some losses: seven covers them all); a CPA or attorney may say otherwise for a particular paper.
public enum Retention {
    public static let forever = "forever"

    /// What to offer for a document of a category that was added on a day: a day seven years after the end of
    /// that year, "forever", or nil when it depends on the paper (a contract is kept while it is in force).
    public static func suggested(category: String, added: String) -> String? {
        let c = category.lowercased().replacingOccurrences(of: "_", with: " ")
        if ["ein", "formation", "operating agreement", "annual report", "licens", "permit", "meeting minutes", "minutes"].contains(where: c.contains) { return forever }
        if ["tax return", "bank statement", "credit card statement", "1099", "w9", "w-9", "receipt", "payroll"].contains(where: c.contains) {
            guard let year = Int(added.prefix(4)), year > 1900 else { return nil }
            return "\(year + 7)-12-31"
        }
        return nil
    }

    /// "Keep forever", "Keep until Dec 31, 2033", or "" when nothing was said.
    public static func words(_ keepUntil: String?) -> String {
        guard let keepUntil, !keepUntil.isEmpty else { return "" }
        return keepUntil == forever ? "Keep forever" : "Keep until \(keepUntil)"
    }
}

public struct Category: Identifiable, Equatable {
    public var id: Int
    public var name: String
    public var enabled: Bool
    public var sortOrder: Int
    /// one the app came with: it can be turned off but not deleted
    public var isDefault: Bool

    init?(_ row: JSONObject) {
        guard let id = row["category_id"]?.int, let name = row["name"]?.string else { return nil }
        self.id = id
        self.name = name
        enabled = row["enabled"]?.bool ?? ((row["enabled"]?.int ?? 1) != 0)
        sortOrder = row["sort_order"]?.int ?? (id + 100)
        isDefault = row["is_default"]?.bool ?? ((row["is_default"]?.int ?? 0) != 0)
    }
}

/// A list of categories kept in one file (documents now; transactions and contacts later).
public struct CategoryKind: Equatable {
    public let file: String
    public let table: String
    public let defaults: [String]
    public static let documents = CategoryKind(file: "Documents/categories.json", table: "document_categories", defaults: [
        "EIN", "Certificate_of_Formation", "Operating_Agreement", "Annual_Report_Filings", "Tax_Returns", "Licenses_and_Permits", "Insurance_Policies",
        "Contracts", "Meeting_Minutes", "1099_and_W9", "Lease_and_Property", "Bank_Statements", "Credit_Card_Statements", "General",
    ])
}

extension ResourceStore {
    public static let documentsFile = "Documents/documents.json"

    // MARK: categories

    /// The categories, the app's own first and yours after. The app's own are written the first time they are asked for.
    /// `writing: false` only reads (the assistant, away from the main thread): with no file yet it gives nothing.
    public func categories(_ kind: CategoryKind, writing: Bool = true) throws -> [Category] {
        var rows = try self.rows(kind.file)
        if writing, !FileManager.default.fileExists(atPath: url(kind.file).path) {
            for (i, name) in kind.defaults.enumerated() {
                rows.append(JSONObject([("category_id", .int(try newID(kind.table, among: rows, key: "category_id"))), ("name", .string(name)), ("enabled", .bool(true)),
                                        ("sort_order", .int(100 + i)), ("is_default", .bool(true))]))
            }
            try write(rows, to: kind.file)
        }
        return rows.compactMap { Category($0) }.sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @discardableResult
    public func addCategory(_ kind: CategoryKind, name: String) throws -> Category {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw FileProblem("Give the category a name.") }
        if trimmed.contains("/") || trimmed.contains("\\") { throw FileProblem("A category's name can't contain / or \\.") }
        // A document's category is also the name of the folder its files go into: "." and ".." are the folder
        // itself and the one above it (files filed under ".." landed at the top of the resource's folder), a
        // name that starts with a dot is hidden in the Finder, and a folder's name has room for 255 bytes.
        if trimmed.hasPrefix(".") { throw FileProblem("A category's name can't start with a dot.") }
        if trimmed.utf8.count > 200 { throw FileProblem("That name is too long for a category. Shorten it.") }
        _ = try categories(kind)
        var rows = try self.rows(kind.file)
        if rows.contains(where: { $0["name"]?.string?.lowercased() == trimmed.lowercased() }) { throw FileProblem("A category named \"\(trimmed)\" already exists.") }
        let row = JSONObject([("category_id", .int(try newID(kind.table, among: rows, key: "category_id"))), ("name", .string(trimmed)), ("enabled", .bool(true)),
                              ("sort_order", .int(1000)), ("is_default", .bool(false))])
        rows.append(row)
        try write(rows, to: kind.file)
        return Category(row)!
    }

    public func setCategory(_ kind: CategoryKind, id: Int, enabled: Bool) throws {
        var rows = try self.rows(kind.file)
        guard let i = rows.firstIndex(where: { $0["category_id"]?.int == id }) else { throw FileProblem("That category is no longer there.") }
        rows[i]["enabled"] = .bool(enabled)
        try write(rows, to: kind.file)
    }

    /// Removes one of your own categories. The app's own can only be turned off.
    public func deleteCategory(_ kind: CategoryKind, id: Int) throws {
        var rows = try self.rows(kind.file)
        guard let i = rows.firstIndex(where: { $0["category_id"]?.int == id }), let row = Category(rows[i]) else { return }
        if row.isDefault { throw FileProblem("\"\(row.name)\" comes with the app. It can be turned off, not deleted.") }
        rows.remove(at: i)
        try write(rows, to: kind.file)
    }

    // MARK: documents

    public func documents() throws -> [Doc] {
        try rows(ResourceStore.documentsFile).compactMap { Doc($0) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func checkedCategory(_ name: String) throws -> String {
        let all = try categories(.documents)
        guard let found = all.first(where: { $0.name == name }) else { throw FileProblem("\"\(name)\" is not one of this resource's document categories.") }
        return found.name
    }

    /// Copies a file into Documents/<Category>/ under its own name (spaces as underscores; a taken name gets _1, _2 …)
    /// and adds it to the list. The file you chose is left where it is.
    @discardableResult
    public func addDocument(from source: URL, category: String, folder: Int? = nil, title: String = "", tags: [String] = [], notes: String = "") throws -> Doc {
        try mustBeThere()
        let cat = try checkedCategory(category)
        if let folder, !(try folders(.documents)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isFolder), !isFolder.boolValue else { throw FileProblem("\"\(source.lastPathComponent)\" is not a file that can be added.") }
        // The list is read BEFORE the file is copied in: a list that can't be read stops it here, with nothing
        // copied. (The copy came first, so every try at a damaged list left another stray copy, x_1.pdf, x_2.pdf.)
        var rows = try self.rows(ResourceStore.documentsFile)
        let into = url("Documents/\(cat)")
        try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        let original = source.lastPathComponent
        let stored = try Naming.freeName(in: into, for: original)
        do { try FileManager.default.copyItem(at: source, to: into.appendingPathComponent(stored)) } catch {
            throw FileProblem("Could not copy \"\(original)\": \(error.localizedDescription)")
        }
        noteCreated(into.appendingPathComponent(stored))
        let size = (try? FileManager.default.attributesOfItem(atPath: into.appendingPathComponent(stored).path)[.size] as? Int) ?? 0
        let stamp = Clock.stamp()
        let tidyTitle = title.trimmingCharacters(in: .whitespacesAndNewlines), tidyNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let number: Int
        do { number = try newID("documents", among: rows, key: "document_id") } catch {
            // (no number could be taken: the copy just made is not left lying about)
            try? FileManager.default.removeItem(at: into.appendingPathComponent(stored))
            throw error
        }
        let row = JSONObject([
            ("document_id", .int(number)), ("category", .string(cat)),
            ("title", .string(tidyTitle.isEmpty ? original : tidyTitle)), ("notes", .optional(tidyNotes.isEmpty ? nil : tidyNotes)),
            ("original_filename", .string(original)), ("stored_filename", .string(stored)), ("file_path", .string("Documents/\(cat)/\(stored)")),
            ("mime_type", .optional(UTType(filenameExtension: source.pathExtension)?.preferredMIMEType)), ("byte_size", .int(size)),
            ("folder_id", folder.map { .int($0) } ?? .null), ("tags", Tags.json(Tags.tidy(tags))),
            // (how long papers of this kind are usually kept: offered from the start, and changed in Edit)
            ("keep_until", .optional(Retention.suggested(category: cat, added: Clock.today()))), ("created_at", .string(stamp)), ("updated_at", .string(stamp)),
        ])
        rows.append(row)
        do { try write(rows, to: ResourceStore.documentsFile) } catch {
            try? FileManager.default.removeItem(at: into.appendingPathComponent(stored))
            throw error
        }
        return Doc(row)!
    }

    /// Changes what the list says about a document. Its file stays where it is, whatever the category becomes.
    public func updateDocument(id: Int, title: String, notes: String, category: String, folder: Int?, tags: [String]) throws {
        if let folder, !(try folders(.documents)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        var rows = try self.rows(ResourceStore.documentsFile)
        guard let i = rows.firstIndex(where: { $0["document_id"]?.int == id }) else { throw FileProblem("That document is no longer in the list.") }
        // The category a document already HAS is kept without asking whether it is still in the list: deleting
        // one of your own categories says "Anything already in it keeps the name", and then every document
        // in it was refused on Save, tags and notes too (second review, D3). Another category must be in the list.
        let cat = category == rows[i]["category"]?.string ? category : try checkedCategory(category)
        let tidyTitle = title.trimmingCharacters(in: .whitespacesAndNewlines), tidyNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        rows[i]["title"] = .string(tidyTitle.isEmpty ? (rows[i]["original_filename"]?.string ?? "") : tidyTitle)
        rows[i]["notes"] = .optional(tidyNotes.isEmpty ? nil : tidyNotes)
        rows[i]["category"] = .string(cat)
        rows[i]["folder_id"] = folder.map { .int($0) } ?? .null
        rows[i]["tags"] = Tags.json(Tags.tidy(tags))
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: ResourceStore.documentsFile)
    }

    /// Says how long a document is kept: a day, "forever", or nil / "" for nothing said.
    public func setKeepUntil(documentID: Int, _ keepUntil: String?) throws {
        let value = keepUntil?.trimmingCharacters(in: .whitespaces) ?? ""
        if !value.isEmpty, value != Retention.forever, !Clock.isRealDay(value) { throw FileProblem("\"\(value)\" isn't a real date.") }
        var rows = try self.rows(ResourceStore.documentsFile)
        guard let i = rows.firstIndex(where: { $0["document_id"]?.int == documentID }) else { throw FileProblem("That document is no longer in the list.") }
        if rows[i]["keep_until"]?.string ?? "" == value { return }
        rows[i]["keep_until"] = value.isEmpty ? .null : .string(value)
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: ResourceStore.documentsFile)
    }

    /// The documents whose keep-until day has passed: what may go now, the longest past first.
    public func documentsPastKeeping(today: String = Clock.today()) throws -> [Doc] {
        try documents().filter { $0.isPastKeeping(today: today) }.sorted { ($0.keepUntil ?? "") < ($1.keepUntil ?? "") }
    }

    /// Gives every document that says nothing about keeping the usual rule for its category, where there is
    /// one. How many were given one.
    @discardableResult
    public func suggestKeepUntil() throws -> Int {
        var rows = try self.rows(ResourceStore.documentsFile)
        var given = 0
        for i in rows.indices where (rows[i]["keep_until"]?.string ?? "").isEmpty {
            let added = Clock.localDay(ofStamp: rows[i]["created_at"]?.string) ?? Clock.today()
            guard let rule = Retention.suggested(category: rows[i]["category"]?.string ?? "", added: added) else { continue }
            rows[i]["keep_until"] = .string(rule)
            given += 1
        }
        if given > 0 { try write(rows, to: ResourceStore.documentsFile) }
        return given
    }

    /// Files several documents in a folder (nil = in no folder).
    public func moveDocuments(_ ids: [Int], to folder: Int?) throws {
        if let folder, !(try folders(.documents)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        var rows = try self.rows(ResourceStore.documentsFile)
        for i in rows.indices where ids.contains(rows[i]["document_id"]?.int ?? -1) {
            rows[i]["folder_id"] = folder.map { .int($0) } ?? .null
            rows[i]["updated_at"] = .string(Clock.stamp())
        }
        try write(rows, to: ResourceStore.documentsFile)
    }

    /// Takes documents out of the list and moves their files to the Trash.
    /// One that can't go to the Trash stays in the list, the others still go, and the list is written for what
    /// did go: then the error names what is left. (It used to stop at the first one that failed, with the ones
    /// before it already in the Trash and still listed.)
    public func deleteDocuments(_ ids: [Int]) throws {
        var rows = try self.rows(ResourceStore.documentsFile)
        var gone = Set<Int>(), stuck: [String] = [], why = ""
        for row in rows {
            guard let id = row["document_id"]?.int, ids.contains(id) else { continue }
            do {
                if let path = row["file_path"]?.string, !path.isEmpty { try trash(url(path)) }
                gone.insert(id)
            } catch {
                stuck.append(row["title"]?.string ?? row["original_filename"]?.string ?? "document \(id)")
                why = "\(error)"
            }
        }
        if !gone.isEmpty {
            rows.removeAll { gone.contains($0["document_id"]?.int ?? -1) }
            try write(rows, to: ResourceStore.documentsFile)
        }
        if !stuck.isEmpty { throw ResourceStore.leftBehind(stuck, deleted: gone.count, why: why) }
    }

    /// What is said when some of several things could not be moved to the Trash.
    static func leftBehind(_ names: [String], deleted: Int, why: String) -> FileProblem {
        let shown = names.prefix(5).map { "\"\($0)\"" }.joined(separator: ", ") + (names.count > 5 ? " and \(names.count - 5) more" : "")
        let did = deleted == 0 ? "" : "\(deleted) \(deleted == 1 ? "was" : "were") deleted. "
        return FileProblem("\(did)\(names.count == 1 ? "This one" : "These") could not be moved to the Trash and \(names.count == 1 ? "is" : "are") still in the list: \(shown). \(why)")
    }

    /// The list of documents as a .csv file: title, file name, category, tags, size, when added, path and notes.
    public func documentsCSV() throws -> Data {
        let docs = try documents()
        return CSV.data(header: ["title", "file_name", "category", "tags", "size_bytes", "uploaded", "path", "notes"],
                        rows: docs.map { [$0.title, $0.originalFilename, $0.category, $0.tags.joined(separator: "; "), String($0.byteSize), $0.createdAt, $0.filePath, $0.notes ?? ""] })
    }
}

/// What to say after several files were added in one go (a drop, a choice of many). Everything that happened
/// is said: with four documents added and one thing refused, only the refusal was said, as if nothing had gone
/// in (second review, D19).
public enum SeveralAdded {
    /// `noun` is one of them ("document", "picture"); `tail` what follows the count (" under General").
    public static func words(added: Int, noun: String, tail: String = "", problems: [String]) -> (words: String, isError: Bool) {
        let went = "\(added) \(noun)\(added == 1 ? "" : "s") added\(tail)"
        guard let first = problems.first else { return (went, false) }
        let failed = problems.count == 1 ? "1 could not be added: \(first)" : "\(problems.count) could not be added. The first: \(first)"
        return (added > 0 ? "\(went). \(failed)" : (problems.count == 1 ? first : failed), true)
    }
}
