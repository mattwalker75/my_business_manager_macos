// Undo for the records (version 1.1.0). The records are plain files, so undoing a change is putting the files it
// touched back as they were. Everything a resource writes goes through `ResourceStore.put`, `trash` and a few
// places that copy a file in: each tells the journal first, the journal keeps a copy of what was there, and all
// that one action of the person did is one step. Undo puts the copies back; Redo does the change again.
//
// What is NOT undone, on purpose: the numbers given out (a number is never used twice, undone or not), the
// Ledger's history of changes (an undo is written INTO it), anything outside the data folder (a PDF that was
// saved, a backup), and adding, renaming or deleting a whole resource.
import Foundation
import CryptoKit

public final class UndoJournal {
    /// One thing the person did, as the files it changed.
    public struct Step: Identifiable {
        public let id: Int
        /// what was changed, in words for the menu: "the Ledger", "Notes"
        public var name: String
        /// the resource it was done in
        public var resourceID: Int
        public var touchedLedger: Bool
        var entries: [Entry]
    }

    struct Entry {
        enum Kind { case wrote, removed, created, moved }
        var kind: Kind
        var url: URL
        /// for a move: where it went
        var other: URL?
        /// a copy of what was there before
        var heldBefore: URL?
        /// a copy of what the change made (taken when it is undone, for Redo)
        var heldAfter: URL?
        /// how the file looks now, as far as the journal knows (right after the change; after an undo, as the undo
        /// left it): an undo or a redo is refused when it no longer looks like that, because something else
        /// changed it since and would be written over
        var mark: String?
    }

    /// Steps are only recorded while this is on (the app switches it on; a test that is not about undo leaves it off).
    public var isOn = false
    /// One step for each turn of the main thread (the app), or only between `begin` and `end` (a test).
    public var groupsByTurn = false
    public private(set) var undoable: [Step] = []
    public private(set) var redoable: [Step] = []
    public static let most = 30

    private let holding: URL
    private var open: Step?
    private var depth = 0
    private var paused = 0
    private var counter = 0
    private var held = 0
    private var touched: [String] = []

    public init(holding: URL? = nil) {
        self.holding = holding ?? FileManager.default.temporaryDirectory.appendingPathComponent("\(UndoJournal.holdingPrefix)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)", isDirectory: true)
    }

    static let holdingPrefix = "mbm-undo-"

    /// Removes the copies a journal of an app that is no longer running left behind (it quit, or stopped,
    /// before it could clear them). The copies are whole files as they were, Logins & Secrets among them, so
    /// they are not left lying in the temporary folder. A folder is told by the number of the app that made
    /// it; one whose app is still running is left alone.
    public static func sweepLeftovers(in folder: URL = FileManager.default.temporaryDirectory) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(holdingPrefix) {
            let rest = name.dropFirst(holdingPrefix.count)
            // "<the app's number>-<a name>"; a folder from before the number was part of the name has none, and its app is long gone
            if let pid = Int32(rest.prefix(while: \.isNumber)), rest.dropFirst(String(pid).count).hasPrefix("-"), pid > 0, kill(pid, 0) == 0 || errno == EPERM { continue }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
    deinit { try? FileManager.default.removeItem(at: holding) }

    private var recording: Bool { isOn && paused == 0 && Thread.isMainThread && (groupsByTurn || depth > 0) }

    // MARK: grouping

    /// Everything written inside is one step (and is recorded even when steps are not grouped by turn).
    public func step<T>(_ work: () throws -> T) rethrows -> T {
        depth += 1
        defer { depth -= 1; if depth == 0 { close() } }
        return try work()
    }

    /// Nothing written inside is recorded: what the app does by itself (recurring invoices at the start of a
    /// day) is not something the person did, and is not theirs to undo by accident.
    public func unrecorded<T>(_ work: () throws -> T) rethrows -> T {
        paused += 1
        defer { paused -= 1 }
        return try work()
    }

    private func add(_ entry: Entry, resource: Int, path: String?) {
        if open == nil {
            counter += 1
            open = Step(id: counter, name: "", resourceID: resource, touchedLedger: false, entries: [])
            touched = []
            if depth == 0 { DispatchQueue.main.async { [weak self] in self?.close() } }
        }
        open?.entries.append(entry)
        if let path { touched.append(path) }
    }

    private func close() {
        guard var step = open else { return }
        open = nil
        if step.entries.isEmpty { return }
        step.name = UndoJournal.words(for: touched)
        step.touchedLedger = touched.contains { $0 == ResourceStore.ledgerFile }
        undoable.append(step)
        if undoable.count > UndoJournal.most { discard(undoable.removeFirst()) }
        for old in redoable { discard(old) }
        redoable = []
    }

    /// Forgets every step (another data folder; the books were locked or unlocked).
    public func clear() {
        close()
        for step in undoable + redoable { discard(step) }
        undoable = []
        redoable = []
    }

    private func discard(_ step: Step) {
        for entry in step.entries { for copy in [entry.heldBefore, entry.heldAfter].compactMap({ $0 }) { try? FileManager.default.removeItem(at: copy) } }
    }

    // MARK: what the store tells the journal

    private func hold(_ url: URL) -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        held += 1
        let to = holding.appendingPathComponent("\(held)")
        try? FileManager.default.createDirectory(at: holding, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return (try? FileManager.default.copyItem(at: url, to: to)) == nil ? nil : to
    }

    /// How a file looks: its bytes' fingerprint for a file of ordinary size, its size and time for a large one.
    static func mark(of url: URL) -> String? {
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.path), let size = values[.size] as? Int else { return nil }
        if size <= 16 * 1024 * 1024, let data = try? Data(contentsOf: url) { return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        return "\(size)|\((values[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }

    /// A file is about to be written whole: what is there now is kept. Gives back what `wrote` needs.
    func willWrite(_ url: URL, resource: Int, path: String?) -> Int? {
        guard recording, let path, !UndoJournal.unrecorded.contains(path) else { return nil }
        add(Entry(kind: .wrote, url: url, heldBefore: hold(url)), resource: resource, path: path)
        return (open?.entries.count ?? 0) - 1
    }
    func wrote(_ token: Int?) {
        guard let token, open != nil, open!.entries.indices.contains(token) else { return }
        open!.entries[token].mark = UndoJournal.mark(of: open!.entries[token].url)
    }

    /// A file or folder is about to go to the Trash (or away): a copy is kept.
    func willRemove(_ url: URL, resource: Int, path: String?) {
        guard recording, let copy = hold(url) else { return }
        add(Entry(kind: .removed, url: url, heldBefore: copy), resource: resource, path: path)
    }

    /// A file was copied in from outside (a document, a picture, a receipt).
    func created(_ url: URL, resource: Int, path: String?) {
        guard recording else { return }
        add(Entry(kind: .created, url: url, mark: UndoJournal.mark(of: url)), resource: resource, path: path)
    }

    /// A file or folder was moved inside the resource.
    func moved(from: URL, to: URL, resource: Int, path: String?) {
        guard recording else { return }
        add(Entry(kind: .moved, url: from, other: to), resource: resource, path: path)
    }

    /// Files that are never put back: the numbers given out, and the Ledger's own history.
    static let unrecorded: Set<String> = [ResourceStore.idsFile, ResourceStore.changesFile]

    // MARK: undo and redo

    public var undoName: String? { undoable.last?.name }
    public var redoName: String? { redoable.last?.name }

    /// Takes the last step back. Refused, with nothing changed, when a file it wrote has been changed since by
    /// something that is not in the list (another program, a hand edit).
    @discardableResult
    public func undo() throws -> Step {
        close()
        guard var step = undoable.last else { throw FileProblem("There is nothing to undo.") }
        let fm = FileManager.default
        for entry in step.entries where entry.kind == .wrote || entry.kind == .created {
            if UndoJournal.mark(of: entry.url) != entry.mark {
                throw FileProblem("\(entry.url.lastPathComponent) was changed since by something else, so this can't be undone safely. Nothing was changed.")
            }
        }
        for i in step.entries.indices.reversed() {
            var entry = step.entries[i]
            switch entry.kind {
            case .wrote:
                entry.heldAfter = hold(entry.url)
                if let before = entry.heldBefore { try AtomicFile.copy(before, to: entry.url) } else { try? fm.removeItem(at: entry.url) }
                entry.mark = UndoJournal.mark(of: entry.url)
            case .created:
                entry.heldAfter = hold(entry.url)
                try? fm.removeItem(at: entry.url)
                entry.mark = nil
            case .removed:
                // (still there: it could not be moved to the Trash after all, so there is nothing to put back)
                if let before = entry.heldBefore, !fm.fileExists(atPath: entry.url.path) {
                    try fm.createDirectory(at: entry.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.copyItem(at: before, to: entry.url)
                }
            case .moved:
                if let to = entry.other, fm.fileExists(atPath: to.path), !fm.fileExists(atPath: entry.url.path) { try? fm.moveItem(at: to, to: entry.url) }
            }
            step.entries[i] = entry
        }
        undoable.removeLast()
        redoable.append(step)
        return step
    }

    /// Does again what was last undone.
    @discardableResult
    public func redo() throws -> Step {
        close()
        guard var step = redoable.last else { throw FileProblem("There is nothing to do again.") }
        let fm = FileManager.default
        for entry in step.entries where entry.kind == .wrote || entry.kind == .created {
            if UndoJournal.mark(of: entry.url) != entry.mark {
                throw FileProblem("\(entry.url.lastPathComponent) was changed since by something else, so this can't be done again safely. Nothing was changed.")
            }
        }
        for i in step.entries.indices {
            var entry = step.entries[i]
            switch entry.kind {
            case .wrote, .created:
                if let after = entry.heldAfter {
                    try fm.createDirectory(at: entry.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try AtomicFile.copy(after, to: entry.url)
                    try? fm.removeItem(at: after)
                    entry.heldAfter = nil
                    entry.mark = UndoJournal.mark(of: entry.url)
                }
            case .removed:
                try? fm.removeItem(at: entry.url)
            case .moved:
                if let to = entry.other, fm.fileExists(atPath: entry.url.path), !fm.fileExists(atPath: to.path) { try? fm.moveItem(at: entry.url, to: to) }
            }
            step.entries[i] = entry
        }
        redoable.removeLast()
        undoable.append(step)
        return step
    }

    // MARK: words

    /// What a step changed, from the files it touched: "the Ledger", "Notes", "Invoices and the Ledger".
    static func words(for paths: [String]) -> String {
        var names: [String] = []
        func add(_ name: String) { if !names.contains(name) { names.append(name) } }
        for path in paths {
            let p = path.lowercased()
            if p.hasPrefix("invoices/") { add("Invoices") }
            else if p.hasPrefix("bills/") { add("Bills") }
            else if p == "financials/budget.json" { add("the Budget") }
            else if p == "financials/bank_rules.json" { add("the rules for bank lines") }
            else if p == "financials/books.json" || p == "financials/reconciliations.json" { add("the books") }
            else if p.hasPrefix("financials/") { if !p.hasSuffix(".csv") { add("the Ledger") } }
            else if p.hasPrefix("notes/") || p.hasPrefix("note_templates/") { add("Notes") }
            else if p.hasPrefix("meeting_minutes/") { add("Meeting Minutes") }
            else if p.hasPrefix("documents/") { add("Documents") }
            else if p.hasPrefix("images/") { add("Images") }
            else if p.hasPrefix("lists/") { add("Lists") }
            else if p.hasPrefix("contacts/") { add("Contacts") }
            else if p.hasPrefix("products_services/") { add("Products / Services") }
            else if p.hasPrefix("bookmarks/") { add("Bookmarks") }
            else if p.hasPrefix("login_") { add("Logins & Secrets") }
            else if p.hasPrefix("businessinfo/") { add("the Info page") }
            else if p.hasPrefix("calendar/") || p.hasPrefix("notifications/") { add("the Calendar") }
            else if p.hasPrefix("ai/") { add("the assistant's chats") }
            else if p == "feature_visibility.json" { add("Features") }
        }
        if names.isEmpty { return "the last change" }
        // (the Ledger last: an invoice marked paid is "Invoices and the Ledger")
        names.sort { ($0 == "the Ledger" ? 1 : 0) < ($1 == "the Ledger" ? 1 : 0) }
        let shown = names.prefix(3)
        return "the change to " + (shown.count == 1 ? shown[0] : shown.dropLast().joined(separator: ", ") + " and " + shown.last!)
    }
}
