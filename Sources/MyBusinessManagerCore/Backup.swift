// Backup: a resource's whole folder as one .zip with a small MANIFEST.json beside it (what it is, when it was
// made); restoring makes a new resource from such a file. The year-end package is a .zip for an accountant: the
// year's transactions, receipts, mileage, the 1099 table, a profit and loss, and whatever the app hands it (the
// reports PDF). Zips are made and opened with the Mac's own `ditto`.
import Foundation

public struct BackupInfo: Equatable {
    /// "resource_backup" or "data_folder_backup"
    public var kind: String
    public var resourceName: String
    public var resourceType: ResourceType
    public var dirName: String
    public var madeAt: String
    public var appVersion: String
    /// how many files it holds
    public var fileCount: Int
    public var bytes: Int
    /// where it was unpacked to look at it; the resource's folder is inside, under files/
    public var unpacked: URL
}

public enum Zip {
    @discardableResult
    static func run(_ arguments: [String]) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        task.arguments = arguments
        let errors = Pipe()
        task.standardError = errors
        task.standardOutput = FileHandle.nullDevice
        do { try task.run() } catch { throw FileProblem("The Mac's zip tool could not be started: \(error.localizedDescription)") }
        // (what it says is read BEFORE waiting for it to end: a tool with a lot to say fills its pipe and waits
        // to be read, and the app, waiting for the tool to end, would wait for ever)
        let said = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        if task.terminationStatus != 0 { throw FileProblem("The zip file could not be \(arguments.first == "-x" ? "opened" : "made"). \(said.trimmingCharacters(in: .whitespacesAndNewlines))") }
        return said
    }

    /// One file out of a zip, read straight into memory and never unpacked onto the disk: nil when it is not
    /// there, can't be read, or is bigger than `most`. For looking inside a file that came from someone else (a
    /// Word or Excel file): unpacking the whole of it would follow a link planted inside to any file on the
    /// Mac, and would fill the disk from a small file made to do that.
    public static func entry(_ name: String, of zip: URL, most: Int = 40 * 1024 * 1024) -> Data? {
        piped(["-p", zip.path, name], most: most)
    }

    /// The names of what a zip holds.
    public static func names(of zip: URL) -> [String] {
        guard let listed = piped(["-Z1", zip.path], most: 4 * 1024 * 1024) else { return [] }
        return String(decoding: listed, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    private static func piped(_ arguments: [String], most: Int) -> Data? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        task.arguments = arguments
        let out = Pipe()
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        var data = Data()
        while true {
            let more = out.fileHandleForReading.availableData
            if more.isEmpty { break }
            data.append(more)
            if data.count > most {
                // Too large: the helper is stopped at once, in the one way it can't catch (SIGKILL), and nothing
                // more is read from it. It used to be asked politely (SIGTERM) and then read to its end: asked at
                // the very moment it was finishing by itself, unzip's own handler waited on itself for ever, with
                // its end of the pipe still open, and so did the app (seen once in a test run, December 26, 2026).
                kill(task.processIdentifier, SIGKILL)
                try? out.fileHandleForReading.close()
                task.waitUntilExit()
                return nil
            }
        }
        task.waitUntilExit()
        return task.terminationStatus == 0 || !data.isEmpty ? data : nil
    }

    /// Packs a folder (with the folder itself as the top of the zip).
    /// The zip is made under another name beside where it is going and put in place only when it is whole: a
    /// backup that fails leaves last week's good one of the same name where it was (it used to be deleted first).
    public static func pack(_ folder: URL, to zip: URL) throws {
        let making = zip.deletingLastPathComponent().appendingPathComponent(".\(zip.lastPathComponent).making-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.removeItem(at: making)
        do {
            try run(["-c", "-k", "--keepParent", folder.path, making.path])
            if FileManager.default.fileExists(atPath: zip.path) { _ = try FileManager.default.replaceItemAt(zip, withItemAt: making) }
            else { try FileManager.default.moveItem(at: making, to: zip) }
        } catch {
            try? FileManager.default.removeItem(at: making)
            throw error
        }
    }

    public static func unpack(_ zip: URL, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try run(["-x", "-k", zip.path, folder.path])
    }

    static func scratch(_ name: String) throws -> URL {
        let at = FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager work/\(UUID().uuidString)/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: at, withIntermediateDirectories: true)
        return at
    }

    static func count(_ folder: URL) -> (files: Int, bytes: Int) {
        var files = 0, bytes = 0
        for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) ?? FileManager.DirectoryEnumerator() {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else { continue }
            files += 1
            bytes += values.fileSize ?? 0
        }
        return (files, bytes)
    }
}

extension ResourceStore {
    /// "Acme_LLC_backup_2026-12-25.zip"
    public func backupName(on day: String = Clock.today()) -> String { "\(resource.dirName)_backup_\(day).zip" }

    /// Packs this resource's whole folder into a .zip, with a MANIFEST.json that says what it is.
    public func backup(to zip: URL) throws {
        let top = try Zip.scratch("\(resource.dirName)_backup")
        defer { try? FileManager.default.removeItem(at: top.deletingLastPathComponent()) }
        let files = top.appendingPathComponent("files", isDirectory: true)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: folder, to: files.appendingPathComponent(resource.dirName, isDirectory: true))
        // (half-written files left by a crash are not part of the records, and do not go into the backup)
        AtomicFile.sweep(files, olderThan: -1)
        let counted = Zip.count(files)
        let manifest = JSONValue.object([
            ("app", .string("My Business Manager (Mac)")), ("app_version", .string(AppVersion.version)), ("format", .int(1)), ("kind", .string("resource_backup")),
            ("made_at", .string(Clock.stamp())),
            ("resource", .object([("name", .string(resource.name)), ("type", .string(resource.type.rawValue)), ("dir_name", .string(resource.dirName))])),
            ("file_count", .int(counted.files)), ("bytes", .int(counted.bytes)),
        ])
        try AtomicFile.write(JSON.data(manifest), to: top.appendingPathComponent("MANIFEST.json"))
        try Zip.pack(top, to: zip)
    }

    // MARK: the year-end package for an accountant

    public func yearEndName(_ year: Int) -> String { "\(resource.dirName)_year_end_\(year).zip" }

    /// Packs what an accountant asks for at year end. `extras` are files the app made (the reports PDF), by name.
    public func yearEndPackage(_ year: Int, to zip: URL, extras: [String: Data] = [:]) throws {
        let top = try Zip.scratch("\(resource.dirName)_year_end_\(year)")
        defer { try? FileManager.default.removeItem(at: top.deletingLastPathComponent()) }
        let all = try transactions()
        let ofYear = all.filter { $0.year == year }.sorted { $0.date != $1.date ? $0.date < $1.date : $0.id < $1.id }
        var listed: [String] = []
        func put(_ name: String, _ data: Data, _ says: String) throws {
            try data.write(to: top.appendingPathComponent(name))
            listed.append("\(name)  —  \(says)")
        }
        try put("transactions_\(year).csv", ledgerCSV(ofYear), "every transaction of \(year): date, type, category, counterparty, amount, notes")
        let pnl = Reports.profitAndLoss(all, year: year)
        var lines = ["\(resource.name) — Profit and loss \(year)", ""]
        for row in pnl.byType { lines.append("\(row.typeKey): \(Cents.plain(row.totalCents))  (\(row.count) transactions)") }
        lines += ["", "Income: \(Cents.plain(pnl.incomeCents))", "Expenses: \(Cents.plain(-pnl.expenseCents))", "Net: \(Cents.plain(pnl.netCents))", "Owner contributions (not income): \(Cents.plain(pnl.equityCents))"]
        let byCategory = Reports.expensesByCategory(all, year: year)
        if !byCategory.isEmpty { lines += ["", "Expenses by category:"] + byCategory.map { "  \($0.name): \(Cents.plain($0.totalCents))" } }
        try put("pnl_\(year).txt", Data((lines.joined(separator: "\n") + "\n").utf8), "profit and loss, with expenses by category")
        try put("1099-prep-\(year).csv", Reports.ten99CSV(Reports.ten99(all, year: year)), "everyone paid in \(year), with those at or above the 1099-NEC line marked")
        let driven = trips().filter { $0.date.hasPrefix(String(year)) }
        if !driven.isEmpty {
            try put("mileage_\(year).csv", CSV.data(header: ["date", "miles", "rate_cents_per_mile", "deduction"], rows: driven.map {
                [$0.date, String($0.miles), String($0.rateCents), Cents.plain(($0.miles * $0.rateCents).nearestWhole)]
            }), "the mileage log, with the deduction of each trip")
        }
        if resource.type != .personal, let invoices = try? invoices(), !invoices.isEmpty { try put("invoices.csv", invoicesCSV(invoices), "every invoice and its state") }
        if let bills = try? bills(), !bills.isEmpty { try put("bills.csv", billsCSV(bills), "every bill and its state") }
        for name in ["assets", "capital_accounts", "loans"] {
            let from = url("BusinessInfo/\(name).json")
            if let data = try? Data(contentsOf: from), data.count > 4 { try put("\(name).json", data, "from the Info page") }
        }
        for (name, data) in extras.sorted(by: { $0.key < $1.key }) { try put(name, data, "made by My Business Manager") }
        let receipts = url("Financials/\(year)/receipts")
        if Zip.count(receipts).files > 0 {
            try FileManager.default.copyItem(at: receipts, to: top.appendingPathComponent("receipts_\(year)", isDirectory: true))
            listed.append("receipts_\(year)/  —  the receipts, in a folder per transaction (month/day/name)")
        }
        let readme = ["\(resource.name): year-end package for \(year)", "Made \(Clock.today()) by My Business Manager \(AppVersion.version)", "", "What is in it:"] + listed.map { "  " + $0 }
        try Data((readme.joined(separator: "\n") + "\n").utf8).write(to: top.appendingPathComponent("README.txt"))
        try Zip.pack(top, to: zip)
    }
}

extension DataStore {
    /// Opens a backup to look at it: what it is of and how much it holds. The unpacked copy is in a temporary
    /// folder; `discard` it when done.
    public func inspectBackup(_ zip: URL) throws -> BackupInfo {
        let work = try Zip.scratch("restore")
        do {
            try Zip.unpack(zip, to: work)
            // the zip's one top folder, or its contents directly
            var top = work
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: work.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            if !FileManager.default.fileExists(atPath: work.appendingPathComponent("MANIFEST.json").path), names.count == 1 { top = work.appendingPathComponent(names[0], isDirectory: true) }
            guard let bytes = try? Data(contentsOf: top.appendingPathComponent("MANIFEST.json")), let manifest = (try? JSON.parse(bytes))?.object else {
                // A backup of the WHOLE data folder (Save Everything, every scheduled backup) is one of the
                // app's own too, and was told it "is not a backup made by this app" (second review, A16).
                // It is put back another way, and the words say how.
                if FileManager.default.fileExists(atPath: top.appendingPathComponent("resources.json").path) {
                    throw FileProblem(DataStore.wholeBackupWords)
                }
                throw FileProblem("That file is not a backup made by this app (it has no MANIFEST.json).")
            }
            if manifest["db_dump"] != nil || manifest["bundleVersion"] != nil || FileManager.default.fileExists(atPath: top.appendingPathComponent("db_dump").path) {
                throw FileProblem("That backup was made by the web version of My Business Manager. Its data is brought over with the import script, not with Restore.")
            }
            guard manifest["kind"]?.string == "resource_backup", let resource = manifest["resource"]?.object, let dir = resource["dir_name"]?.string else {
                throw FileProblem("That file is not a backup of a resource made by this app.")
            }
            // (the folder's name is one plain name: a backup made by hand, or damaged, that says ".." is not followed out of its own folder)
            guard !dir.isEmpty, !dir.hasPrefix("."), !dir.contains("/"), !dir.contains("\\"), (try? Naming.fileOrFolderName(dir)) != nil else {
                throw FileProblem("That backup names a folder that can't be one (\"\(dir)\"), so it is not used.")
            }
            let files = top.appendingPathComponent("files/\(dir)", isDirectory: true)
            guard FileManager.default.fileExists(atPath: files.path) else { throw FileProblem("That backup is incomplete: the resource's folder is not in it.") }
            let counted = Zip.count(files)
            return BackupInfo(kind: "resource_backup", resourceName: resource["name"]?.string ?? dir, resourceType: ResourceType(rawValue: resource["type"]?.string ?? "") ?? .business, dirName: dir,
                              madeAt: manifest["made_at"]?.string ?? "", appVersion: manifest["app_version"]?.string ?? "", fileCount: counted.files, bytes: counted.bytes, unpacked: files)
        } catch {
            try? FileManager.default.removeItem(at: work.deletingLastPathComponent())
            throw error
        }
    }

    /// Throws away the unpacked copy of a backup that was looked at.
    public func discard(_ info: BackupInfo) {
        var at = info.unpacked
        // up to the folder made for this one look
        while at.pathComponents.count > 3, at.deletingLastPathComponent().lastPathComponent != "My Business Manager work" { at = at.deletingLastPathComponent() }
        if at.deletingLastPathComponent().lastPathComponent == "My Business Manager work" { try? FileManager.default.removeItem(at: at) }
    }

    /// Makes a new resource from a backup that was looked at. Nothing that is already there is touched: the name
    /// has to be one no resource has.
    @discardableResult
    public func restore(_ info: BackupInfo, as name: String) throws -> Resource {
        let made = try createResource(name: name, type: info.resourceType)
        let place = folder(of: made)
        do {
            // the starting folders just made give way to the backup's own
            try FileManager.default.removeItem(at: place)
            try FileManager.default.copyItem(at: info.unpacked, to: place)
            try makeFolders(for: made)
        } catch {
            try? deleteResource(id: made.id)
            throw FileProblem("The backup could not be put in place: \(error.localizedDescription)")
        }
        discard(info)
        return made
    }

    /// "My_Business_Data_backup_2026-12-25.zip"
    public func wholeBackupName(on day: String = Clock.today()) -> String { "\(root.lastPathComponent.replacingOccurrences(of: " ", with: "_"))_backup_\(day).zip" }

    /// Packs the whole data folder, every resource and the settings, into one .zip (to keep somewhere safe; it is
    /// put back by unzipping it and choosing that folder as the data folder).
    /// (Not into the data folder itself: the zip would be made inside what it is a copy of, and would hold a
    /// cut-off copy of itself.)
    /// What Restore says to a backup of the whole data folder: Restore makes ONE resource again.
    public static let wholeBackupWords = "That is a backup of the whole data folder (every resource and the settings), and Restore here brings back one resource. To use it: unzip it (double-click it in the Finder), then choose the folder that comes out as the data folder in Settings. Nothing in the data folder you have open is changed by that."

    public func backupEverything(to zip: URL) throws {
        let data = root.resolvingSymlinksInPath().standardizedFileURL.path, target = zip.resolvingSymlinksInPath().standardizedFileURL.path
        if target.hasPrefix(data + "/") {
            throw FileProblem("Save the backup somewhere other than inside your data folder: it is a copy of that folder, and a backup kept in the place it backs up is lost with it.")
        }
        // Packed from a copy made first, like a resource's backup, never from the folder in use: the work runs
        // away from the window, so something could be saved while it is being read. (On the Mac's own disk the
        // copy is made at once and takes no room until something changes.)
        let top = try Zip.scratch("whole_backup")
        defer { try? FileManager.default.removeItem(at: top.deletingLastPathComponent()) }
        let copy = top.appendingPathComponent(root.lastPathComponent, isDirectory: true)
        do { try FileManager.default.copyItem(at: root, to: copy) }
        catch { throw FileProblem("The data folder could not be copied to be packed (\(error.localizedDescription)). Nothing was saved.") }
        AtomicFile.sweep(copy, olderThan: -1)
        try Zip.pack(copy, to: zip)
    }

    /// Empties the temporary folder backups are unpacked into to be looked at. A backup that was looked at and
    /// not restored used to stay there, whole (its logins too), until the Mac cleared its temporary files.
    public static func clearWorkFolder() {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager work", isDirectory: true))
    }
}
