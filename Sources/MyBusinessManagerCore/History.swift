// History: earlier versions of notes and records, and what was deleted lately, to look at and to put back.
//
// The records are plain files, and everything a resource writes goes through `ResourceStore.put`, `trash` and
// `removeFile`. Each tells the history first. For a list file (a JSON list of entries, each with its number)
// the history keeps the ENTRY as it was: one that changed is an earlier version, one that is gone is a deleted
// entry. For any other file (a note's words, the bookmarks tree, a single record of the Info page) it keeps the
// file as it was.
//
// What is kept lives in the resource's own folder, in `History/` (Matt, December 26, 2026: it should be in a
// backup and reach a second Mac). So it travels with the resource: in its backup, in a backup of the whole data
// folder, through a rename, and into a resource restored from a backup. It is not a record: nothing reads it
// but the History page, Search and the assistant never see it, and Export Everything leaves it out.
//
// Kept: an earlier version for 90 days and the last 50 of one thing; a deleted thing for 30 days. Never kept:
// Logins & Secrets and the tax numbers for 1099 forms (`ResourceStore.privateFiles`), the app's own counters,
// the Ledger's own history, chats with the assistant, and settings that are not records.
import Foundation
import CryptoKit

public struct HistoryEntry: Identifiable, Equatable {
    public enum Kind: String { case changed, deleted }
    public var id: Int
    public var kind: Kind
    /// UTC, as every stamp in the files
    public var at: String
    /// the file inside the resource
    public var path: String
    /// for an entry of a list file: the name of its number, and the number
    public var rowKey: String?
    public var rowID: Int?
    /// what it is called ("Insurance renewal", "Dockside Hardware, −$48.20 on 2026-11-03")
    public var title: String
    /// the entry as it was (a list file's entry)
    public var row: JSONObject?
    /// for a whole file: the name its bytes are kept under, and how many
    public var blob: String?
    public var bytes: Int
    /// what was recorded together: one thing the person did
    public var group: Int

    public var isRow: Bool { row != nil }
    /// what kind of thing it is, in words: "Note", "Ledger transaction"
    public var what: String { History.words(for: path, row: row != nil).what }
    /// the page it belongs to
    public var page: Page? { History.words(for: path, row: row != nil).page }

    init(id: Int, kind: Kind, at: String, path: String, rowKey: String? = nil, rowID: Int? = nil, title: String, row: JSONObject? = nil, blob: String? = nil, bytes: Int = 0, group: Int) {
        self.id = id; self.kind = kind; self.at = at; self.path = path; self.rowKey = rowKey; self.rowID = rowID
        self.title = title; self.row = row; self.blob = blob; self.bytes = bytes; self.group = group
    }
    init?(_ json: JSONValue) {
        guard let id = json["id"]?.int, let kind = Kind(rawValue: json["kind"]?.string ?? ""), let at = json["at"]?.string, let path = json["path"]?.string else { return nil }
        self.init(id: id, kind: kind, at: at, path: path, rowKey: json["row_key"]?.string, rowID: json["row_id"]?.int, title: json["title"]?.string ?? "",
                  row: json["row"]?.object, blob: json["blob"]?.string, bytes: json["bytes"]?.int ?? 0, group: json["group"]?.int ?? id)
    }
    var json: JSONValue {
        .object([("id", .int(id)), ("kind", .string(kind.rawValue)), ("at", .string(at)), ("path", .string(path)), ("row_key", .optional(rowKey)),
                 ("row_id", rowID.map { .int($0) } ?? .null), ("title", .string(title)), ("row", row.map { .object($0) } ?? .null),
                 ("blob", .optional(blob)), ("bytes", .int(bytes)), ("group", .int(group))])
    }
}

public final class History {
    /// Nothing is recorded while this is off (the app switches it on; a test that is not about history leaves it off).
    public var isOn = false
    /// An earlier version of one thing is not kept again within this many seconds of the last one: a note saved
    /// ten times in one sitting keeps how it was before the sitting, not ten copies.
    public var quiet: TimeInterval = 600
    public static let keepVersionsDays = 90
    public static let keepDeletedDays = 30
    public static let mostVersions = 50
    /// a file larger than this is not copied (it went to the Mac's Trash, which is where to look for it)
    public static var largestFile = 25 * 1024 * 1024
    /// a note or record file larger than this gets no earlier versions
    static let largestVersion = 5 * 1024 * 1024

    /// The folder inside a resource's folder that holds its history.
    public static let folderName = "History"
    private let lock = NSRecursiveLock()
    private var group = 0
    private var groupOpen = false
    private var counter: [String: Int] = [:]
    private var paused = 0
    private var forced = 0

    public init() {}

    // MARK: what is never kept, and names

    static func skips(_ path: String) -> Bool {
        let p = path.lowercased()
        if ResourceStore.privateFiles.contains(path) || p.hasSuffix("login_data.json") || p.hasSuffix("login_folders.json") { return true }
        if p.hasPrefix("history/") || p.hasPrefix("ai/") || p.hasPrefix("notifications/") || p.hasSuffix(".csv") || p.contains("/.") || p.hasPrefix(".") { return true }
        return [ResourceStore.idsFile, ResourceStore.changesFile, ResourceStore.booksFile, ResourceStore.checkupFile, ResourceStore.reportSettingsFile,
                DataStore.featuresFile].map { $0.lowercased() }.contains(p)
    }

    /// What a file's entries are called, and the page they are on.
    static func words(for path: String, row: Bool) -> (what: String, page: Page?) {
        let p = path.lowercased()
        func ends(_ name: String) -> Bool { p == name.lowercased() }
        if ends(ResourceStore.ledgerFile) { return ("Ledger transaction", .ledger) }
        if ends(ResourceStore.invoicesFile) { return ("Invoice", .invoices) }
        if ends(ResourceStore.lineItemsFile) { return ("Invoice line", .invoices) }
        if ends(ResourceStore.paymentsFile) { return ("Invoice payment", .invoices) }
        if p.hasPrefix("invoices/") { return ("Recurring invoice", .invoices) }
        if ends(ResourceStore.billsFile) { return ("Bill", .bills) }
        if p.hasPrefix("bills/") { return ("Recurring bill", .bills) }
        if ends(ResourceStore.budgetFile) { return ("Budget line", .budget) }
        if ends(ResourceStore.taxPaymentsFile) { return ("Estimated tax payment", .reports) }
        if ends(ResourceStore.reconciliationsFile) { return ("Reconciliation", .ledger) }
        if p.hasSuffix("/categories.json") { return ("Category", .settings) }
        if p.hasSuffix("/folders.json") { return ("Folder", nil) }
        if p.hasPrefix("financials/") { return (row ? "Ledger entry" : "Receipt or file of the Ledger", .ledger) }
        if ends(ResourceStore.notesFile) { return ("Note", .notes) }
        if ends(ResourceStore.rulesFile) { return ("Rule for bank lines", .ledger) }
        if p.hasPrefix("notes/") { return ("Note", .notes) }
        if p.hasPrefix("note_templates/") { return ("Note template", .notes) }
        if p.hasPrefix("meeting_minutes/") { return ("Meeting minutes", .meetingMinutes) }
        if ends(ResourceStore.documentsFile) { return ("Document", .documents) }
        if p.hasPrefix("documents/") { return ("Document's file", .documents) }
        if ends(ResourceStore.imagesFile) { return ("Picture", .images) }
        if p.hasPrefix("images/") { return ("Picture's file", .images) }
        if ends(ResourceStore.listsFile) { return ("List", .lists) }
        if ends(ResourceStore.listItemsFile) { return ("List item", .lists) }
        if ends(ResourceStore.contactsFile) { return ("Contact", .contacts) }
        if p.hasPrefix("contacts/") { return ("Contact's file", .contacts) }
        if ends(ResourceStore.catalogFile) { return ("Product or service", .productsServices) }
        if p.hasPrefix("products_services/") { return ("Product's file", .productsServices) }
        if ends(ResourceStore.bookmarksFile) { return ("Bookmarks (all of them)", .bookmarks) }
        if ends(ResourceStore.eventsFile) { return ("Calendar event", .calendar) }
        if p.hasPrefix("businessinfo/") {
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
            return (p.hasSuffix(".json") ? "Info: \(name)" : "Info page's file", .businessInfo)
        }
        return (row ? "Entry" : "File", nil)
    }

    /// A name for an entry of a list file, from what it holds.
    static func title(of row: JSONObject, path: String) -> String {
        if path == ResourceStore.ledgerFile, let txn = Txn(row) { return txn.summary }
        func text(_ key: String) -> String { row[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        if path == ResourceStore.invoicesFile { return "Invoice \(text("invoice_number")) for \(Invoice.firstLine(text("customer_name")))" }
        if path == ResourceStore.billsFile { return "\(Invoice.firstLine(text("vendor_name")))\(text("bill_number").isEmpty ? "" : ", bill \(text("bill_number"))")" }
        if path == ResourceStore.paymentsFile { return "Payment of $\(Cents.plain(Cents.from(row["amount"]) ?? 0)) on \(text("payment_date").prefix(10))" }
        for key in ["title", "name", "label", "display_name", "legal_name", "description", "text", "content", "subject", "customer_name", "vendor_name", "counterparty",
                    "lender", "carrier", "product", "institution", "motion", "original_filename", "filename", "contains", "category"] {
            let found = text(key)
            if !found.isEmpty { return Invoice.oneLine(String(found.prefix(120))) }
        }
        let first = [text("first_name"), text("last_name")].filter { !$0.isEmpty }.joined(separator: " ")
        if !first.isEmpty { return first }
        return "Entry"
    }

    /// The key that numbers a list file's entries: the first "…_id" (or "id") that every entry has, each with
    /// its own whole number. Nil when the file is not a list of numbered entries.
    static func numberKey(_ rows: [JSONObject]) -> String? {
        guard let first = rows.first else { return nil }
        for key in first.keys where key == "id" || key.hasSuffix("_id") {
            let ids = rows.compactMap { $0[key]?.int }
            if ids.count == rows.count, Set(ids).count == ids.count { return key }
        }
        return nil
    }

    /// Files kept as a whole even though they are lists: the bookmarks, where a folder holds its bookmarks inside it.
    static let wholeFiles: Set<String> = [ResourceStore.bookmarksFile]

    /// Keys that change with every save and say nothing by themselves: a change in only these is no new version.
    static let bookkeeping: Set<String> = ["updated_at", "byte_size", "last_generated_at"]

    // MARK: recording

    /// Nothing written inside is kept: what the app does by itself (taking in a stray note file, putting numbers right).
    public func unrecorded<T>(_ work: () throws -> T) rethrows -> T {
        lock.lock(); paused += 1; lock.unlock()
        defer { lock.lock(); paused -= 1; lock.unlock() }
        return try work()
    }

    /// What is written inside always leaves an earlier version, however lately the last one was kept: making
    /// something as it was before must never be the one change that can't be taken back.
    func always<T>(_ work: () throws -> T) rethrows -> T {
        lock.lock(); forced += 1; lock.unlock()
        defer { lock.lock(); forced -= 1; lock.unlock() }
        return try work()
    }

    /// Ends the group of things recorded together (the app: at the end of each turn of the main thread).
    public func endGroup() { lock.lock(); groupOpen = false; lock.unlock() }

    private func currentGroup() -> Int {
        if !groupOpen {
            group = Int(Date().timeIntervalSince1970 * 1000)
            groupOpen = true
            if Thread.isMainThread { DispatchQueue.main.async { [weak self] in self?.endGroup() } } else { groupOpen = false }
        }
        return group
    }

    private func indexFile(_ home: URL) -> URL { home.appendingPathComponent("index.jsonl") }

    private func read(_ home: URL) -> [HistoryEntry] {
        guard let text = try? String(contentsOf: indexFile(home), encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in (try? JSON.parse(Data(line.utf8))).flatMap { HistoryEntry($0) } }
    }

    /// Whether the resource's folder (the one `home` is in) is still there. When it is not (the resource was
    /// renamed, deleted or moved in another window), nothing is written: making `home` would make the old
    /// folder again, empty but for its history.
    private func mayWrite(_ home: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: home.deletingLastPathComponent().path, isDirectory: &isFolder) && isFolder.boolValue
    }

    private func write(_ entries: [HistoryEntry], _ home: URL) {
        guard mayWrite(home) else { return }
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let text = entries.map { JSON.compact($0.json) }.joined(separator: "\n") + (entries.isEmpty ? "" : "\n")
        try? AtomicFile.write(Data(text.utf8), to: indexFile(home), mode: 0o600)
    }

    private func nextID(_ home: URL, _ existing: [HistoryEntry]) -> Int {
        let next = max(counter[home.path] ?? 0, existing.map(\.id).max() ?? 0) + 1
        counter[home.path] = next
        return next
    }

    private func keep(_ data: Data, id: Int, home: URL) -> String? {
        guard mayWrite(home) else { return nil }
        let dir = home.appendingPathComponent("blobs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "\(id)"
        return (try? AtomicFile.write(data, to: dir.appendingPathComponent(name), mode: 0o600)) == nil ? nil : name
    }

    /// The bytes kept for a whole-file entry.
    public func bytes(of entry: HistoryEntry, home: URL) -> Data? {
        guard let blob = entry.blob, !blob.contains("/"), !blob.contains("..") else { return nil }
        return try? Data(contentsOf: home.appendingPathComponent("blobs/\(blob)"))
    }

    /// A file of a resource is about to be written whole: `old` is what it holds now (nil when it is new).
    func willWrite(home: URL, path: String?, old: Data?, new: Data) {
        guard isOn, let path, !History.skips(path), let old, old != new else { return }
        lock.lock(); defer { lock.unlock() }
        guard paused == 0 else { return }
        let now = Clock.now(), stamp = Clock.stamp(now)
        var entries = read(home), added: [HistoryEntry] = []
        func recently(_ match: (HistoryEntry) -> Bool) -> Bool {
            guard quiet > 0, forced == 0, let last = entries.last(where: { $0.kind == .changed && match($0) }), let when = Clock.date(fromStamp: last.at) else { return false }
            return now.timeIntervalSince(when) < quiet
        }
        // (a file that is one tree is kept whole: its entries hold each other, so one of them alone is not a thing to restore)
        let lists = path.lowercased().hasSuffix(".json") && !History.wholeFiles.contains(path) ? ((try? JSON.parse(old))?.array, (try? JSON.parse(new))?.array) : (nil, nil)
        if let was = lists.0, was.isEmpty, lists.1 != nil {
            // a list that held nothing: there is nothing of it to keep
            return
        } else if let before = lists.0?.compactMap(\.object), let after = lists.1?.compactMap(\.object),
                  let key = History.numberKey(before), after.isEmpty || History.numberKey(after) == key {
            let now = Dictionary(after.compactMap { row in row[key]?.int.map { ($0, row) } }, uniquingKeysWith: { a, _ in a })
            for row in before {
                guard let id = row[key]?.int else { continue }
                if let current = now[id] {
                    if current == row { continue }
                    // (a change in only the bookkeeping keys is not a version)
                    let differs = Set(row.keys).union(current.keys).contains { !History.bookkeeping.contains($0) && row[$0] != current[$0] }
                    if !differs || recently({ $0.path == path && $0.rowID == id }) { continue }
                    added.append(HistoryEntry(id: 0, kind: .changed, at: stamp, path: path, rowKey: key, rowID: id, title: History.title(of: row, path: path), row: row, group: 0))
                } else {
                    added.append(HistoryEntry(id: 0, kind: .deleted, at: stamp, path: path, rowKey: key, rowID: id, title: History.title(of: row, path: path), row: row, group: 0))
                }
            }
        } else if old.count <= History.largestVersion, !recently({ $0.path == path && $0.rowID == nil }) {
            added.append(HistoryEntry(id: 0, kind: .changed, at: stamp, path: path, title: History.fileTitle(path), bytes: old.count, group: 0))
        }
        guard !added.isEmpty else { return }
        let group = currentGroup()
        for var entry in added {
            entry.id = nextID(home, entries)
            entry.group = group
            if entry.row == nil { guard let name = keep(old, id: entry.id, home: home) else { continue }; entry.blob = name }
            entries.append(entry)
        }
        write(entries, home)
    }

    /// A file or a folder of a resource is about to go (to the Trash, or for good): its files are kept.
    func willRemove(home: URL, path: String?, url: URL) {
        guard isOn, let path, !History.skips(path) else { return }
        lock.lock(); defer { lock.unlock() }
        guard paused == 0 else { return }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return }
        var files: [(path: String, url: URL)] = []
        if isFolder.boolValue {
            // (by the real places of both: a folder reached through a link is spelled two ways, and cutting one
            // spelling by the length of the other gives a wrong name)
            let base = url.resolvingSymlinksInPath().standardizedFileURL.path
            for case let file as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) ?? FileManager.DirectoryEnumerator() {
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let real = file.resolvingSymlinksInPath().standardizedFileURL.path
                guard real.hasPrefix(base + "/") else { continue }
                files.append((path + String(real.dropFirst(base.count)), file))
            }
        } else { files = [(path, url)] }
        var entries = read(home)
        let stamp = Clock.stamp(), group = currentGroup()
        var total = 0, changed = false
        for file in files where !History.skips(file.path) {
            guard let size = (try? FileManager.default.attributesOfItem(atPath: file.url.path)[.size]) as? Int else { continue }
            let id = nextID(home, entries)
            // A file too large to copy is still NOTED (with no bytes kept): Put Back then knows that a file
            // belongs to the entry it is asked to return, and says where to get it, instead of returning an
            // entry whose file is not there.
            var name: String?
            if size <= History.largestFile, total + size <= History.largestFile * 4, let data = try? Data(contentsOf: file.url) {
                name = keep(data, id: id, home: home)
                if name != nil { total += size }
            }
            entries.append(HistoryEntry(id: id, kind: .deleted, at: stamp, path: file.path, title: History.fileTitle(file.path), blob: name, bytes: size, group: group))
            changed = true
        }
        if changed { write(entries, home) }
    }

    static func fileTitle(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        if path == ResourceStore.bookmarksFile { return "Every folder and bookmark" }
        return name.lowercased().hasSuffix(".md") || name.lowercased().hasSuffix(".json") ? (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ") : name
    }

    // MARK: reading and tidying

    /// Everything kept for a resource, the latest first.
    public func entries(in home: URL) -> [HistoryEntry] {
        lock.lock(); defer { lock.unlock() }
        return read(home).sorted { $0.id > $1.id }
    }

    /// Takes entries out (they were put back, or the person cleared them), with the bytes kept for them.
    public func forget(_ ids: Set<Int>, home: URL) {
        lock.lock(); defer { lock.unlock() }
        let all = read(home)
        for entry in all where ids.contains(entry.id) { if let blob = entry.blob { try? FileManager.default.removeItem(at: home.appendingPathComponent("blobs/\(blob)")) } }
        write(all.filter { !ids.contains($0.id) }, home)
    }

    /// Drops what is older than it is kept for, and versions beyond the last fifty of one thing. Gives back how many went.
    @discardableResult
    public func tidy(home: URL, now: Date = Clock.now()) -> Int {
        lock.lock(); defer { lock.unlock() }
        let all = read(home)
        guard !all.isEmpty else { return 0 }
        var gone = Set<Int>(), seen: [String: Int] = [:]
        for entry in all.sorted(by: { $0.id > $1.id }) {
            let age = Clock.date(fromStamp: entry.at).map { now.timeIntervalSince($0) / 86_400 } ?? 0
            if age > Double(entry.kind == .deleted ? History.keepDeletedDays : History.keepVersionsDays) { gone.insert(entry.id); continue }
            guard entry.kind == .changed else { continue }
            let thing = "\(entry.path)|\(entry.rowID.map(String.init) ?? "")"
            seen[thing, default: 0] += 1
            if seen[thing, default: 0] > History.mostVersions { gone.insert(entry.id) }
        }
        if gone.isEmpty { return 0 }
        for entry in all where gone.contains(entry.id) { if let blob = entry.blob { try? FileManager.default.removeItem(at: home.appendingPathComponent("blobs/\(blob)")) } }
        write(all.filter { !gone.contains($0.id) }, home)
        return gone.count
    }

    /// Forgets everything kept for a resource (the person asked; or the resource was deleted).
    public func clear(home: URL) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: home)
        counter[home.path] = nil
    }

    /// How much room a resource's history takes on the disk, in bytes.
    public func size(home: URL) -> Int {
        var total = 0
        for case let file as URL in FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.fileSizeKey]) ?? FileManager.DirectoryEnumerator() {
            total += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }
}

/// What was deleted together, as one thing to put back.
public struct DeletedGroup: Identifiable, Equatable {
    public var id: Int
    public var at: String
    public var entries: [HistoryEntry]
    /// the entry it is named after: a list file's entry before a bare file
    public var lead: HistoryEntry { entries.first { $0.isRow && !$0.path.hasSuffix("/folders.json") } ?? entries.first { $0.isRow } ?? entries[0] }
    public var title: String { lead.title }
    public var what: String { lead.what }
    public var page: Page? { lead.page }
    /// "and 3 more things", for a delete that took several with it
    public var others: Int { entries.count - 1 }
}

extension ResourceStore {
    var history: History { data.history }
    /// Where this resource's history is kept: `History/` in its own folder.
    public var historyHome: URL { folder.appendingPathComponent(History.folderName, isDirectory: true) }

    /// Everything kept for this resource, the latest first.
    public func historyEntries() -> [HistoryEntry] { history.entries(in: historyHome) }
    /// Drops what is older than it is kept for; how many went.
    @discardableResult
    public func tidyHistory(now: Date = Clock.now()) -> Int { history.tidy(home: historyHome, now: now) }
    /// Forgets everything kept for this resource.
    public func clearHistory() { history.clear(home: historyHome) }
    /// How much room the history takes in the resource's folder, in bytes.
    public func historySize() -> Int { history.size(home: historyHome) }

    /// What was deleted lately, grouped by what went together, the latest first. Listed is only what is really
    /// gone right now (something put back, or brought back by Undo, is there again and is not listed; if that
    /// is undone in turn it is listed again: nothing is forgotten before its thirty days are over), and only
    /// what stands by itself:
    /// - an invoice's lines and payments are listed with their invoice, never alone (saving an invoice writes
    ///   its lines afresh under new numbers: the old ones are not "deleted lines", and putting them back
    ///   doubled the invoice);
    /// - a Ledger line that went because an invoice or a bill was marked unpaid, or a payment was deleted, is
    ///   not listed (putting it back beside the new line counted the money twice).
    public func recentlyDeleted() -> [DeletedGroup] {
        let all = history.entries(in: historyHome)
        var order: [Int] = [], groups: [Int: [HistoryEntry]] = [:], touched: [Int: Set<String>] = [:]
        for entry in all {
            touched[entry.group, default: []].insert(entry.path)
            guard entry.kind == .deleted else { continue }
            if groups[entry.group] == nil { order.append(entry.group) }
            groups[entry.group, default: []].append(entry)
        }
        let papers: Set<String> = [ResourceStore.invoicesFile, ResourceStore.billsFile, ResourceStore.paymentsFile]
        // (a thing deleted, put back and deleted again is listed once, as it was the last time it went)
        var listed = Set<String>()
        return order.compactMap { id -> DeletedGroup? in
            var entries = (groups[id] ?? []).filter { listed.insert("\($0.path)|\($0.rowID.map(String.init) ?? "file")").inserted }
            let invoicesGone = Set(entries.filter { $0.path == ResourceStore.invoicesFile }.compactMap(\.rowID))
            entries = entries.filter { entry in
                if ResourceStore.dependents.contains(entry.path) { return entry.row?["invoice_id"]?.int.map(invoicesGone.contains) ?? false }
                if entry.path == ResourceStore.ledgerFile, !(touched[id] ?? []).isDisjoint(with: papers) { return false }
                return true
            }
            // what is there again is not listed; a group of which nothing is gone any more is not shown
            let gone = entries.filter { !isThere($0) }
            guard gone.contains(where: { $0.isRow }) || (!gone.isEmpty && !entries.contains(where: { $0.isRow })) else { return nil }
            return DeletedGroup(id: id, at: entries.map(\.at).max() ?? "", entries: entries.sorted { $0.id < $1.id })
        }
    }

    /// Lists whose entries belong to an invoice and are never listed or put back without it.
    static let dependents: Set<String> = [lineItemsFile, paymentsFile]

    /// The earlier versions kept, the latest first: all of them, or those of one file, or of one entry of a list file.
    public func earlierVersions(path: String? = nil, rowID: Int? = nil) -> [HistoryEntry] {
        history.entries(in: historyHome).filter { $0.kind == .changed && (path == nil || $0.path == path) && (rowID == nil || $0.rowID == rowID) }
    }

    /// The words a whole-file entry holds (a note as it was), when they are words.
    public func words(of entry: HistoryEntry) -> String? {
        history.bytes(of: entry, home: historyHome).map { ResourceStore.words($0) }
    }

    /// The thing an earlier version is of, as it is now: an entry of a list file; nil when it is gone.
    public func currentRow(for entry: HistoryEntry) -> JSONObject? {
        guard let key = entry.rowKey, let id = entry.rowID else { return nil }
        return (try? rows(entry.path))?.first { $0[key]?.int == id }
    }

    /// Whether what an entry is of is there right now.
    public func isThere(_ entry: HistoryEntry) -> Bool {
        entry.isRow ? currentRow(for: entry) != nil : FileManager.default.fileExists(atPath: url(entry.path).path)
    }

    /// What a thing is in right now and a version must not take back: whether a bill is paid (and the Ledger
    /// line that says so), and where a recurring template has got to (set back, it made its invoice again).
    static let stateKeys: [String: Set<String>] = [
        billsFile: ["status", "paid_at", "ledger_txn_id"],
        Template.file(.invoice): ["next_run_date", "last_generated_at"], Template.file(.bill): ["next_run_date", "last_generated_at"],
    ]

    /// Why a version can only be looked at and not restored, in words; nil when it can be restored.
    public func whyNotRestored(_ entry: HistoryEntry) -> String? {
        guard entry.kind == .changed else { return "That was deleted: use Put Back." }
        if entry.path == ResourceStore.invoicesFile || ResourceStore.dependents.contains(entry.path) {
            return "An invoice is changed on the Invoices page, where its lines, its payments and the Ledger change with it. Look shows how it was, to type it in again."
        }
        if entry.path == ResourceStore.billsFile, let now = currentRow(for: entry), now["status"]?.string == "paid" {
            return "This bill is marked paid, and the Ledger holds the amount it was paid at. Mark it unpaid on the Bills page first; then it can be made as it was."
        }
        return nil
    }

    /// Makes something as it was in an earlier version. What is there now becomes an earlier version itself, so
    /// this can be taken back (and Undo takes it back too).
    public func restoreVersion(_ entry: HistoryEntry) throws { try history.always { try restore(entry) } }

    private func restore(_ entry: HistoryEntry) throws {
        if let why = whyNotRestored(entry) { throw FileProblem(why) }
        if let old = entry.row, let key = entry.rowKey, let id = entry.rowID {
            var all = try rows(entry.path)
            guard let i = all.firstIndex(where: { $0[key]?.int == id }) else { throw FileProblem("\"\(entry.title)\" is no longer there, so there is nothing to change back. If it was deleted, put it back from Recently deleted first.") }
            if entry.path == ResourceStore.ledgerFile {
                // through the Ledger's own change: the lock, its history, the year's list, and the receipts
                // (which move with a transaction that changes its year)
                guard let was = Txn(old) else { throw FileProblem("That version can't be read as a transaction.") }
                _ = try updateTransaction(id: id, date: was.date, type: was.type, counterparty: was.counterparty, amount: abs(was.amountCents), category: was.category, notes: was.notes,
                                          parts: was.splits.map { TxnSplit(category: $0.category, amountCents: abs($0.amountCents), notes: $0.notes) })
                return
            }
            var row = withFolderThatIsThere(old, of: entry.path, else: all[i])
            for stay in ResourceStore.stateKeys[entry.path] ?? [] { row[stay] = all[i][stay] ?? .null }
            row["updated_at"] = .string(Clock.stamp())
            all[i] = row
            try write(all, to: entry.path)
            return
        }
        guard let bytes = history.bytes(of: entry, home: historyHome) else { throw FileProblem("What was kept of \"\(entry.title)\" is no longer there.") }
        let place = url(entry.path)
        guard relativePath(of: place) == entry.path, FileManager.default.fileExists(atPath: place.path) else {
            throw FileProblem("\"\(entry.title)\" is no longer there, so there is nothing to change back. If it was deleted, put it back from Recently deleted first.")
        }
        // a note goes through the note's own save, so that its size and day in the list are right
        if entry.path.lowercased().hasPrefix("notes/"), let note = try notes(takingIn: false).first(where: { $0.filePath == entry.path }) {
            try updateNote(id: note.id, title: note.title, body: ResourceStore.words(bytes), tags: note.tags)
            return
        }
        try put(bytes, to: place, mode: 0o600)
    }

    /// Puts back what was deleted together: each entry into its list (unless its number is in use again) and
    /// each file into its place. Gives back how many came back and how many were there already.
    /// Everything that can refuse is asked BEFORE anything is written, so a thing never comes back in part:
    /// a file whose place is taken by something else, and a file that was too large to keep, stop the whole of it
    /// with the reason (an entry returned without its file would point at nothing, or at another thing's file).
    /// Nothing is forgotten by putting it back: if that is undone, the thing is listed again.
    @discardableResult
    public func putBack(_ group: DeletedGroup) throws -> (back: Int, skipped: Int) {
        try mustBeThere()
        var back = 0, skipped = 0
        // the Ledger's lock
        for entry in group.entries where entry.path == ResourceStore.ledgerFile { if let row = entry.row, let txn = Txn(row) { try mustBeUnlocked(txn.date) } }
        // the files: which have to be written, which are there already, which can't come back
        var toWrite: [(place: URL, bytes: Data)] = []
        for entry in group.entries where !entry.isRow {
            let place = url(entry.path)
            guard relativePath(of: place) == entry.path, !entry.path.contains("..") else { throw FileProblem("\"\(entry.title)\" has a place that is not inside \(resource.name), so it was not put back.") }
            let kept = history.bytes(of: entry, home: historyHome)
            if FileManager.default.fileExists(atPath: place.path) {
                // the same file is there already (it was put back before, or from the Trash): nothing to do
                if kept == nil || (try? Data(contentsOf: place)) == kept { skipped += 1; continue }
                throw FileProblem("The place of \"\(entry.title)\" (\(entry.path)) is taken by another file now, so nothing was put back. Rename or move that one first.")
            }
            guard let kept else {
                let size = ByteCountFormatter.string(fromByteCount: Int64(entry.bytes), countStyle: .file)
                throw FileProblem(entry.blob == nil
                    ? "\"\(entry.title)\" (\(size)) was too large to keep in the History, so nothing was put back yet. It is in the Mac's Trash: open the Trash, right-click it and choose Put Back, then press Put Back here again."
                    : "What was kept of \"\(entry.title)\" is no longer there, so nothing was put back.")
            }
            toWrite.append((place, kept))
        }
        for file in toWrite {
            try FileManager.default.createDirectory(at: file.place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try put(file.bytes, to: file.place)
            back += 1
        }
        var byFile: [String: [HistoryEntry]] = [:]
        for entry in group.entries where entry.isRow { byFile[entry.path, default: []].append(entry) }
        for (path, entries) in byFile.sorted(by: { $0.key < $1.key }) {
            var all = try rows(path), years = Set<Int>(), changed = false
            for entry in entries.sorted(by: { ($0.rowID ?? 0) < ($1.rowID ?? 0) }) {
                guard let row = entry.row, let key = entry.rowKey, let id = entry.rowID, !all.contains(where: { $0[key]?.int == id }) else { skipped += 1; continue }
                all.append(withFolderThatIsThere(row, of: path))
                back += 1; changed = true
                if path == ResourceStore.ledgerFile, let txn = Txn(row) { years.insert(txn.year); noteChange("added", txn.summary + " (put back from Recently deleted)", txn: txn.id) }
            }
            if changed { try write(all, to: path) }
            for year in years { try writeYearCSV(year) }
        }
        return (back, skipped)
    }
}
