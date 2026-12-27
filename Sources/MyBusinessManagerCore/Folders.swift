// Folders inside a page (Documents, Images, Meeting Minutes, later Contacts and Logins): a tree kept in that
// page's folders.json. These are the app's own folders for sorting things, not folders on disk.
import Foundation

public struct Folder: Identifiable, Equatable {
    public var id: Int
    public var parentID: Int?
    public var name: String
    public var notes: String?
    public var sortOrder: Int

    init?(_ row: JSONObject) {
        guard let id = row["folder_id"]?.int else { return nil }
        self.id = id
        parentID = row["parent_id"]?.int
        name = row["name"]?.string ?? ""
        notes = row["notes"]?.string
        sortOrder = row["sort_order"]?.int ?? 100
    }
}

/// Which page's folders: its file, and the name its numbers are counted under.
public struct FolderKind: Equatable {
    public let file: String
    public let table: String
    public static let documents = FolderKind(file: "Documents/folders.json", table: "document_folders")
    public static let images = FolderKind(file: "Images/folders.json", table: "image_folders")
    public static let minutes = FolderKind(file: "Meeting_Minutes/folders.json", table: "meeting_minutes_folders")
    public static let contacts = FolderKind(file: "Contacts/folders.json", table: "contact_folders")
    public static let logins = FolderKind(file: "login_folders.json", table: "login_folders")
}

public enum FolderTree {
    /// The folders as they are shown: each after its parent, by name, with how deep it sits.
    public static func rows(_ folders: [Folder]) -> [(folder: Folder, depth: Int)] {
        var out: [(Folder, Int)] = []
        func add(_ parent: Int?, _ depth: Int) {
            let here = folders.filter { $0.parentID == parent }
                .sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            for f in here {
                out.append((f, depth))
                if depth < 30 { add(f.id, depth + 1) }
            }
        }
        add(nil, 0)
        let shown = Set(out.map { $0.0.id })
        for f in folders where !shown.contains(f.id) { out.append((f, 0)) } // its parent is gone
        return out.map { (folder: $0.0, depth: $0.1) }
    }

    /// "Tax Returns › 2025" for a folder.
    public static func path(of id: Int?, in folders: [Folder]) -> String {
        var names: [String] = []
        var at = id, guardCount = 0
        while let now = at, let f = folders.first(where: { $0.id == now }), guardCount < 40 {
            names.insert(f.name, at: 0)
            at = f.parentID
            guardCount += 1
        }
        return names.joined(separator: " › ")
    }

    /// A folder and every folder inside it.
    public static func family(of id: Int, in folders: [Folder]) -> Set<Int> {
        var out: Set<Int> = [id], grew = true
        while grew {
            grew = false
            for f in folders { if let p = f.parentID, out.contains(p), !out.contains(f.id) { out.insert(f.id); grew = true } }
        }
        return out
    }
}

extension ResourceStore {
    public func folders(_ kind: FolderKind) throws -> [Folder] {
        try rows(kind.file).compactMap { Folder($0) }
    }

    private func checkedFolderName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw FileProblem("Give the folder a name.") }
        if trimmed.contains("/") || trimmed.contains("\\") { throw FileProblem("A folder's name can't contain / or \\.") }
        if trimmed.count > 200 { throw FileProblem("That name is too long.") }
        return trimmed
    }

    @discardableResult
    public func createFolder(_ kind: FolderKind, name: String, parent: Int? = nil, notes: String? = nil) throws -> Folder {
        let trimmed = try checkedFolderName(name)
        var rows = try self.rows(kind.file)
        if let parent, !rows.contains(where: { $0["folder_id"]?.int == parent }) { throw FileProblem("The folder this was meant to go in is no longer there.") }
        if rows.contains(where: { $0["parent_id"]?.int == parent && $0["name"]?.string == trimmed }) { throw FileProblem("A folder named \"\(trimmed)\" already exists at that level.") }
        let stamp = Clock.stamp()
        let tidyNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        let row = JSONObject([("folder_id", .int(try newID(kind.table, among: rows, key: "folder_id"))), ("parent_id", parent.map { .int($0) } ?? .null), ("name", .string(trimmed)),
                              ("notes", .optional(tidyNotes?.isEmpty == false ? tidyNotes : nil)), ("sort_order", .int(100)), ("created_at", .string(stamp)), ("updated_at", .string(stamp))])
        rows.append(row)
        try write(rows, to: kind.file)
        return Folder(row)!
    }

    public func updateFolder(_ kind: FolderKind, id: Int, name: String, notes: String?) throws {
        let trimmed = try checkedFolderName(name)
        var rows = try self.rows(kind.file)
        guard let i = rows.firstIndex(where: { $0["folder_id"]?.int == id }) else { throw FileProblem("That folder is no longer there.") }
        let parent = rows[i]["parent_id"]?.int
        if rows.contains(where: { $0["folder_id"]?.int != id && $0["parent_id"]?.int == parent && $0["name"]?.string == trimmed }) {
            throw FileProblem("A folder named \"\(trimmed)\" already exists at that level.")
        }
        let tidyNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        rows[i]["name"] = .string(trimmed)
        rows[i]["notes"] = .optional(tidyNotes?.isEmpty == false ? tidyNotes : nil)
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: kind.file)
    }

    /// Refuses when a folder something is about to be filed in is not there (any more).
    func folderMustBeThere(_ kind: FolderKind, _ id: Int) throws {
        if !(try rows(kind.file)).contains(where: { $0["folder_id"]?.int == id }) { throw FileProblem("That folder is no longer there.") }
    }

    /// The lists whose entries are filed in folders, with the kind of folder.
    static let filedIn: [String: FolderKind] = [documentsFile: .documents, imagesFile: .images, contactsFile: .contacts, loginsFile: .logins]

    /// An entry as it may be written back by the History: the folder it names, when that folder is gone, is
    /// replaced by `else` (the folder the thing is in now, or none). Without this a thing put back or made as
    /// it was pointed at a folder that is not there, and showed in no folder's list (second review, A20).
    func withFolderThatIsThere(_ row: JSONObject, of path: String, else now: JSONObject? = nil) -> JSONObject {
        guard let kind = ResourceStore.filedIn[path], let folder = row["folder_id"]?.int else { return row }
        guard let folders = try? rows(kind.file), !folders.contains(where: { $0["folder_id"]?.int == folder }) else { return row }
        var out = row
        out["folder_id"] = now?["folder_id"] ?? .null
        if out["folder_name"] != nil { out["folder_name"] = now?["folder_name"] ?? .null }
        return out
    }

    /// Whether anything is filed in a folder, read from the files as they are now.
    func holds(_ kind: FolderKind, folder id: Int) throws -> Bool {
        func listed(_ file: String) throws -> Bool { try rows(file).contains { $0["folder_id"]?.int == id } }
        if kind == .documents { return try listed(ResourceStore.documentsFile) }
        if kind == .images { return try listed(ResourceStore.imagesFile) }
        if kind == .contacts { return try listed(ResourceStore.contactsFile) }
        if kind == .logins { return try listed(ResourceStore.loginsFile) }
        if kind == .minutes { return try minutes().contains { $0.folderID == id } }
        return false
    }

    /// Removes a folder. It has to be empty. The store looks for itself, in the files as they are now, whether
    /// anything is filed in it: `holdsThings` is only what the page had on the screen, and another window may
    /// have filed something there since (the folder went, and that thing pointed at a folder that was not there).
    public func deleteFolder(_ kind: FolderKind, id: Int, holdsThings: Bool = false) throws {
        var rows = try self.rows(kind.file)
        if rows.contains(where: { $0["parent_id"]?.int == id }) { throw FileProblem("That folder still has folders inside it. Move or delete them first.") }
        if try holdsThings || holds(kind, folder: id) { throw FileProblem("That folder is not empty. Move what is in it somewhere else first.") }
        rows.removeAll { $0["folder_id"]?.int == id }
        try write(rows, to: kind.file)
    }
}

/// Text laid out as a .csv file, the way the web version wrote it: a field with a comma, a quote or a line break is
/// put in quotes, and one that a spreadsheet would run as a formula (it starts with = + - @) gets a ' in front.
public enum CSV {
    public static func field(_ value: String) -> String {
        var s = value
        if let first = s.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first), Double(s) == nil { s = "'" + s }
        // (looked at mark by mark: a Windows line break is one character to Swift, and equal to neither of its
        // two halves, so a cell holding one was written without quotes and cut its row in two)
        guard s.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    /// A whole file: the heading line, one line per row, and a line break at the end.
    public static func text(header: [String], rows: [[String]]) -> String {
        ([header] + rows).map { $0.map(field).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }
    /// The bytes to save: with the mark at the front that tells Excel the file is UTF-8.
    public static func data(header: [String], rows: [[String]]) -> Data { Data(("\u{FEFF}" + text(header: header, rows: rows)).utf8) }
}
