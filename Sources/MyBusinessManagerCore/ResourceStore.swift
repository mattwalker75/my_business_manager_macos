// One resource's own files. Most of what a resource holds is kept as "table" files: a JSON list with one entry
// per thing (a note, a list, a document …), in the shape the web version's files had, plus the few facts its
// database kept to itself (order, dates, tags). There is no database: these files are the only copy.
import Foundation

public final class ResourceStore {
    public let resource: Resource
    public let folder: URL
    let data: DataStore

    public init(_ data: DataStore, _ resource: Resource) {
        self.data = data
        self.resource = resource
        self.folder = data.folder(of: resource)
    }

    public func url(_ path: String) -> URL { folder.appendingPathComponent(path) }

    /// A path inside the resource's folder for a place that is inside it; nil for anywhere else. What is written
    /// into files is always such a path, never one that spells out the folder's own name (it can be renamed).
    public func relativePath(of url: URL) -> String? {
        let base = folder.standardizedFileURL.path, full = url.standardizedFileURL.path
        guard full.hasPrefix(base + "/") else { return nil }
        return String(full.dropFirst(base.count + 1))
    }

    // MARK: table files

    /// The entries of a table file; none when there is no file yet. A file that is there but can't be read is an
    /// error, so that it is never mistaken for an empty one and written over.
    public func rows(_ file: String) throws -> [JSONObject] {
        let at = url(file)
        guard FileManager.default.fileExists(atPath: at.path) else { return [] }
        guard let bytes = try? Data(contentsOf: at) else { throw FileProblem("\(file) of \"\(resource.name)\" can't be read.") }
        let json: JSONValue
        do { json = try JSON.parse(bytes) } catch { throw FileProblem("\(file) of \"\(resource.name)\" is damaged, so it was left as it is. \(error)") }
        guard let list = json.array else { throw FileProblem("\(file) of \"\(resource.name)\" is not a list, so it was left as it is.") }
        return list.compactMap(\.object)
    }

    /// Writes a table file whole. Private to the Mac's user, as the web version's files were.
    /// A store is of one folder, the one its resource had when the store was made. When that folder is no longer
    /// there (the resource was renamed or deleted in another window, or its folder was moved in the Finder),
    /// nothing is written: writing would make the old folder again, empty but for the one thing saved, and the
    /// entry would be stranded there.
    public func mustBeThere() throws {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw FileProblem("The folder of \"\(resource.name)\" is no longer where it was (it was renamed, deleted or moved). Nothing was saved. Close this, and open \(resource.name) again.")
        }
    }

    public func write(_ rows: [JSONObject], to file: String) throws {
        try put(JSON.data(.array(rows.map { .object($0) })), to: url(file), mode: 0o600)
    }

    /// Writes one of this resource's files whole. Everything the store writes goes through here (or checks
    /// `mustBeThere` itself before it makes a folder or copies a file in), so that nothing is ever written
    /// into a folder the resource no longer has.
    func put(_ data: Data, to place: URL, mode: Int? = nil) throws {
        try mustBeThere()
        // (what is there now is kept first, so that the change can be undone)
        let inside = relativePath(of: place)
        let token = self.data.journal.willWrite(place, resource: resource.id, path: inside)
        // (and for the History page: the entries of a list that change or go, or the file as it was)
        if self.data.history.isOn { self.data.history.willWrite(home: historyHome, path: inside, old: try? Data(contentsOf: place), new: data) }
        try AtomicFile.write(data, to: place, mode: mode)
        self.data.journal.wrote(token)
    }

    /// A file copied into the resource from outside is told to the undo journal (Undo then takes it out again).
    func noteCreated(_ url: URL) { data.journal.created(url, resource: resource.id, path: relativePath(of: url)) }

    /// Takes a file of the resource away for good, in a way Undo can put back (a meeting's file under its old
    /// name, once it was written under its new one).
    func removeFile(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        data.journal.willRemove(url, resource: resource.id, path: relativePath(of: url))
        // (not told to the History: this is how a meeting's file goes when the meeting was written under a new
        // name. Recorded as deleted, the meeting showed under Recently deleted, and Put Back made a second one.)
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: numbers that are never used twice

    static let idsFile = "next_ids.json"

    /// A new number for an entry of `table`: one more than the highest ever given there, even if that entry was
    /// deleted since (things elsewhere may still name it by its number). The highest given is kept in next_ids.json.
    public func newID(_ table: String, among rows: [JSONObject], key: String) throws -> Int {
        try mustBeThere()
        var counters = JSONObject()
        let at = url(ResourceStore.idsFile)
        if FileManager.default.fileExists(atPath: at.path) {
            guard let bytes = try? Data(contentsOf: at), let object = (try? JSON.parse(bytes))?.object else {
                throw FileProblem("\(ResourceStore.idsFile) of \"\(resource.name)\" can't be read, so nothing new was added.")
            }
            counters = object
        }
        let highestThere = rows.compactMap { $0[key]?.int }.max() ?? 0
        let id = max(counters[table]?.int ?? 0, highestThere) + 1
        counters[table] = .int(id)
        try put(JSON.data(.object(counters)), to: at, mode: 0o600)
        return id
    }

    /// Removes a file or folder of this resource by moving it to the Trash (nothing is deleted for good).
    /// Only something INSIDE this resource's folder: a path kept in a file is not trusted with this. An empty
    /// path names the folder itself, and one with ".." a place outside; moving those would take the whole
    /// resource (or more) to the Trash for the delete of one note.
    public func trash(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let inside = relativePath(of: url), !inside.isEmpty else {
            throw FileProblem("That is not a file inside \(resource.name), so it was not moved to the Trash (\(url.path)).")
        }
        data.journal.willRemove(url, resource: resource.id, path: inside)
        data.history.willRemove(home: historyHome, path: inside, url: url)
        try data.moveToTrash(url)
    }
}

/// Tags as people type them: trimmed, no empty ones, no repeats (whatever the capitals), 64 characters at most each.
public enum Tags {
    public static func tidy(_ tags: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for raw in tags {
            let t = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
            if t.isEmpty || seen.contains(t.lowercased()) { continue }
            seen.insert(t.lowercased())
            out.append(t)
        }
        return out
    }
    /// "taxes, year-end" → ["taxes", "year-end"]
    public static func parse(_ typed: String) -> [String] { tidy(typed.components(separatedBy: ",")) }
    static func json(_ tags: [String]) -> JSONValue { .array(tags.map { .string($0) }) }
    /// From a file: a list of words, or (the web version's database) one text with commas.
    static func read(_ value: JSONValue?) -> [String] {
        if let list = value?.array { return tidy(list.compactMap(\.string)) }
        return parse(value?.string ?? "")
    }
}
