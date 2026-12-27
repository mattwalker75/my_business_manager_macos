// Looking after the data without being asked (version 1.1.0): backups on a schedule, the due dates as a calendar
// file, and "Export everything" in formats any other program reads.
import Foundation

// MARK: - backups on a schedule

/// One of the app's own backups in the folder they are kept in.
public struct KeptBackup: Equatable, Identifiable {
    public var url: URL
    /// the day it was made, from its name
    public var day: String
    public var id: String { url.path }
}

extension DataStore {
    /// The app's own backups of this data folder in a folder, the latest first. Found by their names
    /// ("<data folder>_backup_2026-12-26.zip"): anything else kept there is never counted and never touched.
    public func keptBackups(in folder: URL) -> [KeptBackup] {
        let stem = wholeBackupName(on: "").replacingOccurrences(of: ".zip", with: "")       // "<name>_backup_"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name -> KeptBackup? in
            // (with a password on it a backup ends in .mbmbackup; both kinds are the app's own)
            guard name.hasPrefix(stem), let ending = [".zip", "." + BackupLock.fileExtension].first(where: { name.hasSuffix($0) }) else { return nil }
            // (the name exactly: "…_backup_2026-12-01 keep this one.zip", renamed by the person to keep it,
            // was still counted and went to the Trash with the old ones; second review, A15)
            let day = String(name.dropFirst(stem.count).dropLast(ending.count))
            return day.count == 10 && Clock.isRealDay(day) ? KeptBackup(url: folder.appendingPathComponent(name), day: day) : nil
        }.sorted { $0.day != $1.day ? $0.day > $1.day : $0.url.lastPathComponent > $1.url.lastPathComponent }
    }

    /// Why backups can't be made with these settings, in words for the person; nil when they can.
    public func backupProblem(_ settings: BackupSettings) -> String? {
        let path = settings.folder.trimmingCharacters(in: .whitespaces)
        if path.isEmpty { return "Choose the folder the backups go into." }
        let folder = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        let own = root.resolvingSymlinksInPath().standardizedFileURL.path, there = folder.resolvingSymlinksInPath().path
        if there == own || there.hasPrefix(own + "/") { return "The backups can't go inside the data folder itself: a copy kept in the place it backs up is lost with it. Choose a folder somewhere else, best on another disk." }
        var isFolder: ObjCBool = false
        if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) || !isFolder.boolValue { return "The backup folder is not there right now (\(folder.path)). If it is on a disk that is not plugged in, plug it in." }
        return nil
    }

    /// Whether a backup is due: switched on, and none of the app's own in the folder is recent enough.
    public func backupIsDue(_ settings: BackupSettings, today: String = Clock.today()) -> Bool {
        guard settings.enabled, backupProblem(settings) == nil else { return false }
        let folder = URL(fileURLWithPath: (settings.folder as NSString).expandingTildeInPath, isDirectory: true)
        guard let last = keptBackups(in: folder).first?.day, let age = Aging.days(from: last, to: today) else { return true }
        return age >= settings.every.days
    }

    /// Makes today's backup of the whole data folder in the chosen folder, then keeps the latest `keep` of the
    /// app's own there and moves the older ones to the Trash. Gives back the file that was made.
    @discardableResult
    public func runScheduledBackup(_ settings: BackupSettings, password: String? = nil, today: String = Clock.today()) throws -> URL {
        if let problem = backupProblem(settings) { throw FileProblem(problem) }
        // (a backup that should have a password is never made without one)
        if settings.protect, (password ?? "").isEmpty { throw FileProblem(DataStore.noBackupPassword) }
        let folder = URL(fileURLWithPath: (settings.folder as NSString).expandingTildeInPath, isDirectory: true)
        let file = folder.appendingPathComponent(DataStore.backupName(wholeBackupName(on: today), locked: settings.protect))
        try backupEverything(to: file, password: settings.protect ? password : nil)
        for old in keptBackups(in: folder).dropFirst(max(1, settings.keep)) where old.url.path != file.path { try? moveToTrash(old.url) }
        return file
    }

    public static let noBackupPassword = "Backups are set to have a password, and none is saved on this Mac. Set one in Settings, under Backups by themselves, or switch the password off there."
}

// MARK: - the due dates as a calendar file

public enum CalendarFeed {
    /// What is due, as a calendar file (iCalendar): one all-day entry for each due date, named with the
    /// resource it belongs to. Apple Calendar and every other calendar program reads it.
    public static func ics(_ items: [(resource: String, reminder: Reminder)], made: Date = Clock.now()) -> String {
        let stamp: String = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return f.string(from: made)
        }()
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//My Business Manager//Due dates//EN", "CALSCALE:GREGORIAN", "X-WR-CALNAME:My Business Manager"]
        for item in items {
            let r = item.reminder
            let day = r.dueDate.replacingOccurrences(of: "-", with: "")
            guard day.count == 8, let next = Aging.day(r.dueDate, plus: 1)?.replacingOccurrences(of: "-", with: "") else { continue }
            lines += ["BEGIN:VEVENT",
                      "UID:\(text("\(item.resource)-\(r.kind)-\(r.sourceID)-\(r.dueDate)".replacingOccurrences(of: " ", with: "_")))@my-business-manager",
                      "DTSTAMP:\(stamp)", "DTSTART;VALUE=DATE:\(day)", "DTEND;VALUE=DATE:\(next)",
                      "SUMMARY:\(text("\(r.title) (\(item.resource))"))"]
            let detail = [r.kindLabel, r.detail].filter { !$0.isEmpty }.joined(separator: ": ")
            if !detail.isEmpty { lines.append("DESCRIPTION:\(text(detail))") }
            lines += ["TRANSP:TRANSPARENT", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        // (a line of the file is at most 75 bytes; a longer one goes on in the next line after a space)
        return lines.map(folded).joined(separator: "\r\n") + "\r\n"
    }

    /// Words as the format wants them: its own marks escaped, on one line.
    static func text(_ words: String) -> String {
        words.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\n")
    }

    static func folded(_ line: String) -> String {
        var out = "", count = 0
        for scalar in line.unicodeScalars {
            let size = String(scalar).utf8.count
            if count + size > 73 { out += "\r\n "; count = 1 }
            out.unicodeScalars.append(scalar)
            count += size
        }
        return out
    }
}

// MARK: - export everything

extension DataStore {
    /// Packs everything into one .zip that any other program can read: for each resource, every list as a
    /// spreadsheet (.csv) under Tables, and every file as it is (notes as text, documents, pictures, receipts)
    /// under Files. This is not a backup the app can restore from (that is Save Everything): it is the way OUT,
    /// so that the records never depend on this app. Logins & Secrets are left out unless asked for.
    public func exportEverything(to zip: URL, includeLogins: Bool = false, today: String = Clock.today()) throws {
        let data = root.resolvingSymlinksInPath().standardizedFileURL.path, target = zip.resolvingSymlinksInPath().standardizedFileURL.path
        if target.hasPrefix(data + "/") { throw FileProblem("Save the export somewhere other than inside your data folder.") }
        let top = try Zip.scratch("\(root.lastPathComponent)_export_\(today)")
        defer { try? FileManager.default.removeItem(at: top.deletingLastPathComponent()) }
        let fm = FileManager.default
        var said = ["Everything kept in My Business Manager, exported on \(today).", "",
                    "For each resource there are two folders:",
                    "  Tables   every list as a spreadsheet (.csv, opens in Numbers or Excel). A cell that holds a list or a group of values holds it as JSON text.",
                    "  Files    every file as it is: notes as plain text (.md), documents, pictures, receipts.",
                    "", includeLogins ? "Logins & Secrets ARE in this export (Tables/login_data.csv), and so are the tax numbers kept for 1099 forms (Tables/Financials_1099_details.csv), readable by anyone who opens it. Keep it somewhere safe."
                                      : "Logins & Secrets, and the tax numbers kept for 1099 forms, are NOT in this export.", ""]
        for resource in try loadResources() where resource.archivedAt == nil {
            let from = folder(of: resource)
            guard fm.fileExists(atPath: from.path) else { continue }
            let out = top.appendingPathComponent(resource.dirName, isDirectory: true)
            let tables = out.appendingPathComponent("Tables", isDirectory: true), files = out.appendingPathComponent("Files", isDirectory: true)
            try fm.createDirectory(at: tables, withIntermediateDirectories: true)
            var tableCount = 0, fileCount = 0
            let base = from.resolvingSymlinksInPath().standardizedFileURL.path
            for case let url as URL in fm.enumerator(at: from, includingPropertiesForKeys: [.isRegularFileKey]) ?? FileManager.DirectoryEnumerator() {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let name = url.lastPathComponent
                if name.hasPrefix(".") || AtomicFile.isLeftover(name) { continue }
                // Where the file is inside the resource, worked out from the real places of both (a data folder
                // reached through a link has two spellings, and cutting one by the length of the other gave a
                // wrong name that matched nothing: the private files would then have been exported).
                let real = url.resolvingSymlinksInPath().standardizedFileURL.path
                guard real.hasPrefix(base + "/") else { continue }
                let inside = String(real.dropFirst(base.count + 1))
                // (and a private file is private by its name as well, wherever it was found)
                let isLogin = ResourceStore.privateFiles.contains(inside) || ResourceStore.privateNames.contains(name.lowercased())
                if isLogin, !includeLogins { continue }
                // the app's own counters and the index for search by meaning are of no use outside it
                if inside == ResourceStore.idsFile || inside.hasPrefix("AI/index") || inside.hasPrefix("AI/embeddings") { continue }
                // nor is the history of changes: an export is the records as they are
                if inside.hasPrefix(History.folderName + "/") { continue }
                if name.hasSuffix(".json"), let bytes = try? Data(contentsOf: url), let json = try? JSON.parse(bytes) {
                    let csvName = inside.dropLast(5).replacingOccurrences(of: "/", with: "_") + ".csv"
                    try DataStore.table(json).write(to: tables.appendingPathComponent(csvName))
                    tableCount += 1
                } else {
                    let to = files.appendingPathComponent(inside)
                    try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.copyItem(at: url, to: to)
                    fileCount += 1
                }
            }
            said.append("\(resource.name) (\(resource.type.noun)): \(tableCount) tables, \(fileCount) files, in the folder \(resource.dirName)")
        }
        try Data(said.joined(separator: "\n").appending("\n").utf8).write(to: top.appendingPathComponent("READ ME.txt"))
        try Zip.pack(top, to: zip)
    }

    /// A list of entries as a spreadsheet: one column for every key any entry has, in the order they are first
    /// met. A single entry (not a list) is one row. A value that is itself a list or a group is written as JSON.
    static func table(_ json: JSONValue) -> Data {
        let entries: [JSONObject] = json.array?.compactMap(\.object) ?? (json.object.map { [$0] } ?? [])
        var header: [String] = []
        for entry in entries { for key in entry.keys where !header.contains(key) { header.append(key) } }
        func cell(_ value: JSONValue?) -> String {
            switch value {
            case .none, .some(.null): return ""
            case .some(.string(let s)): return s
            case .some(.bool(let b)): return b ? "yes" : "no"
            case .some(.int(let i)): return String(i)
            case .some(.double(let d)): return JSON.compact(.double(d))
            case .some(let other): return JSON.compact(other)
            }
        }
        if header.isEmpty { return CSV.data(header: ["value"], rows: (json.array ?? []).map { [cell($0)] }) }
        return CSV.data(header: header, rows: entries.map { entry in header.map { cell(entry[$0]) } })
    }

    public func exportName(on day: String = Clock.today()) -> String { "\(root.lastPathComponent.replacingOccurrences(of: " ", with: "_"))_export_\(day).zip" }
}
