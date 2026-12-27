import XCTest
@testable import MyBusinessManagerCore

/// Backups on a schedule (UP15), the due dates as a calendar file (UP16), and Export everything (UP17).
/// Version 1.1.0.
final class KeepingFeatureTests: XCTestCase {
    func testAScheduledBackupIsMadeWhenOneIsDueAndOnlyTheLatestAreKept() throws {
        let b = try Bench()
        try b.files.createNote(title: "Kept", body: "words")
        let out = scratchFolder("backups")
        defer { try? FileManager.default.removeItem(at: out) }
        var settings = BackupSettings()
        // off, or with no folder, nothing is due
        XCTAssertFalse(b.store.backupIsDue(settings))
        settings.enabled = true
        XCTAssertEqual(b.store.backupProblem(settings), "Choose the folder the backups go into.")
        XCTAssertFalse(b.store.backupIsDue(settings))
        // never inside the data folder; a folder that is not there says so (a disk not plugged in)
        settings.folder = b.files.folder.appendingPathComponent("Documents").path
        XCTAssertTrue(b.store.backupProblem(settings)?.contains("inside the data folder") ?? false)
        settings.folder = out.appendingPathComponent("not there").path
        XCTAssertTrue(b.store.backupProblem(settings)?.contains("not there right now") ?? false)
        XCTAssertThrowsError(try b.store.runScheduledBackup(settings))
        settings.folder = out.path
        XCTAssertNil(b.store.backupProblem(settings))
        // the first one is due at once; after it, not until the time has gone by
        settings.every = .weekly
        settings.keep = 3
        XCTAssertTrue(b.store.backupIsDue(settings, today: "2026-12-01"))
        let first = try b.store.runScheduledBackup(settings, today: "2026-12-01")
        XCTAssertEqual(first.lastPathComponent, "\(b.root.lastPathComponent)_backup_2026-12-01.zip")
        XCTAssertTrue(Zip.names(of: first).contains { $0.hasSuffix("Acme_LLC/Notes/notes.json") })
        XCTAssertFalse(b.store.backupIsDue(settings, today: "2026-12-07"))
        XCTAssertTrue(b.store.backupIsDue(settings, today: "2026-12-08"))
        settings.every = .daily
        XCTAssertFalse(b.store.backupIsDue(settings, today: "2026-12-01"))
        XCTAssertTrue(b.store.backupIsDue(settings, today: "2026-12-02"))
        // only the latest three of the app's own stay; the older go to the Trash, and nothing else in the folder is touched
        try Data("mine".utf8).write(to: out.appendingPathComponent("my own file.zip"))
        try Data("other".utf8).write(to: out.appendingPathComponent("Another_Folder_backup_2020-01-01.zip"))
        for day in ["2026-12-02", "2026-12-03", "2026-12-04"] { try b.store.runScheduledBackup(settings, today: day) }
        XCTAssertEqual(b.store.keptBackups(in: out).map(\.day), ["2026-12-04", "2026-12-03", "2026-12-02"])
        XCTAssertTrue(b.inTrash("\(b.root.lastPathComponent)_backup_2026-12-01.zip"), "the oldest went to the Trash, not away for good")
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("my own file.zip").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("Another_Folder_backup_2020-01-01.zip").path))
        // the same day again replaces that day's file
        try b.store.runScheduledBackup(settings, today: "2026-12-04")
        XCTAssertEqual(b.store.keptBackups(in: out).count, 3)
        // the settings travel in settings.json, with the rest
        var app = AppSettings()
        app.backup = settings
        app.macNotifications = true
        app.calendarFile = true
        let back = AppSettings(json: try JSON.parse(JSON.data(app.json)))
        XCTAssertEqual(back.backup, settings)
        XCTAssertTrue(back.macNotifications)
        XCTAssertTrue(back.calendarFile)
        XCTAssertFalse(AppSettings().backup.enabled, "off until it is switched on")
    }

    func testTheDueDatesAreWrittenAsACalendarFile() throws {
        let b = try Bench()
        // (the tax paperwork's own dates are tried in ThirdSetTests; this test is about the others)
        try b.files.setPaperworkReminds(false)
        try b.files.saveEvent(id: nil, title: "Renew the lease; call Dana, then sign", date: "2026-12-29", notes: "Bring the plan")
        let invoice = try b.files.createInvoice(number: "1041", customer: "Saltwater Roasters", issueDate: "2026-12-01", dueDate: "2027-01-05", amount: 240_000)
        try b.files.setInvoiceStatus(id: invoice.id, to: "sent")
        let due = b.files.reminders(from: "2026-12-26", to: "2027-12-31", today: "2026-12-26").map { (resource: "Acme LLC", reminder: $0) }
        XCTAssertEqual(due.count, 2)
        let ics = CalendarFeed.ics(due, made: Date(timeIntervalSince1970: 1_798_000_000))
        let lines = ics.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.first, "BEGIN:VCALENDAR")
        XCTAssertEqual(lines.dropLast().last, "END:VCALENDAR")
        XCTAssertEqual(lines.filter { $0 == "BEGIN:VEVENT" }.count, 2)
        XCTAssertTrue(lines.contains("DTSTART;VALUE=DATE:20261229"))
        XCTAssertTrue(lines.contains("DTEND;VALUE=DATE:20261230"), "an all-day entry ends the day after")
        XCTAssertTrue(lines.contains("DTSTART;VALUE=DATE:20270105"))
        XCTAssertTrue(ics.contains("SUMMARY:Renew the lease\\; call Dana\\, then sign (Acme LLC)"), "the format's own marks are escaped: \(ics)")
        XCTAssertTrue(lines.allSatisfy { $0.utf8.count <= 75 }, "no line longer than the format allows")
        XCTAssertEqual(Set(lines.filter { $0.hasPrefix("UID:") }).count, 2, "each entry has a name of its own, the same every time the file is written")
        XCTAssertEqual(CalendarFeed.ics(due, made: Date(timeIntervalSince1970: 1_798_000_000)), ics)
        // a very long title is carried on to the next line, as the format wants
        let long = CalendarFeed.folded("SUMMARY:" + String(repeating: "é long title ", count: 20))
        XCTAssertTrue(long.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        XCTAssertEqual(long.replacingOccurrences(of: "\r\n ", with: ""), "SUMMARY:" + String(repeating: "é long title ", count: 20))
        XCTAssertEqual(CalendarFeed.ics([]).components(separatedBy: "\r\n").filter { $0.hasPrefix("BEGIN:") }, ["BEGIN:VCALENDAR"])
    }

    func testEverythingIsExportedInFormatsAnyProgramReads() throws {
        let b = try Bench()
        let f = b.files
        try f.createNote(title: "Plan", body: "# The plan\nwords, \"quoted\"")
        try f.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Dockside, Offices", amount: 140_000, category: "Rent & lease",
                             parts: [])
        try f.addTransaction(date: "2026-12-13", type: "Expense", counterparty: "Club", amount: 10_000, parts: [TxnSplit(category: "Meals", amountCents: 4_000), TxnSplit(category: "Office supplies", amountCents: 6_000)])
        let doc = try f.addDocument(from: b.file("lease.pdf", "the lease"), category: "Contracts")
        try f.saveLogin(id: nil, description: "Bank", url: nil, secret: "hunter2-SECRET", folder: nil)
        let other = try b.store.createResource(name: "Household", type: .personal)
        try ResourceStore(b.store, other).createNote(title: "Home", body: "x")
        let out = scratchFolder("export")
        defer { try? FileManager.default.removeItem(at: out) }
        let zip = out.appendingPathComponent("export.zip")
        try b.store.exportEverything(to: zip, today: "2026-12-26")
        let names = Zip.names(of: zip)
        let top = "\(b.root.lastPathComponent)_export_2026-12-26"
        XCTAssertTrue(names.contains("\(top)/READ ME.txt"), "\(names.prefix(8))")
        XCTAssertTrue(names.contains("\(top)/Acme_LLC/Tables/Financials_transactions.csv"))
        XCTAssertTrue(names.contains("\(top)/Acme_LLC/Tables/Notes_notes.csv"))
        XCTAssertTrue(names.contains("\(top)/Acme_LLC/Files/\(doc.filePath)"), "every file as it is")
        XCTAssertTrue(names.contains { $0.hasPrefix("\(top)/Acme_LLC/Files/Notes/") && $0.hasSuffix(".md") })
        XCTAssertTrue(names.contains("\(top)/Household/Tables/Notes_notes.csv"), "every resource")
        XCTAssertFalse(names.contains { $0.contains("login") }, "Logins & Secrets are left out unless asked for")
        XCTAssertFalse(names.contains { $0.hasSuffix("next_ids.csv") || $0.hasSuffix(".json") }, "the app's own counters are of no use outside it; tables are spreadsheets")
        // a table as a spreadsheet: a heading for every key, quotes where a cell needs them, a split as JSON text
        let csv = String(decoding: try XCTUnwrap(Zip.entry("\(top)/Acme_LLC/Tables/Financials_transactions.csv", of: zip)), as: UTF8.self)
        let rows = csv.components(separatedBy: "\n")
        XCTAssertTrue(rows[0].contains("txn_id,txn_date,txn_year,txn_type,category,counterparty,amount"), rows[0])
        XCTAssertTrue(csv.contains("\"Dockside, Offices\",-1400"), csv)
        XCTAssertTrue(csv.contains("\"[{\"\"category\"\":\"\"Meals\"\""), "a list inside a cell is kept as JSON text: \(csv)")
        XCTAssertEqual(String(decoding: try XCTUnwrap(Zip.entry("\(top)/Acme_LLC/Files/\(doc.filePath)", of: zip)), as: UTF8.self), "the lease")
        let readme = String(decoding: try XCTUnwrap(Zip.entry("\(top)/READ ME.txt", of: zip)), as: UTF8.self)
        XCTAssertTrue(readme.contains("Logins & Secrets, and the tax numbers kept for 1099 forms, are NOT in this export."))
        XCTAssertTrue(readme.contains("Household (personal workspace)"))
        // asked for, the logins are there, and the READ ME says so
        let withLogins = out.appendingPathComponent("with.zip")
        try b.store.exportEverything(to: withLogins, includeLogins: true, today: "2026-12-26")
        XCTAssertTrue(String(decoding: try XCTUnwrap(Zip.entry("\(top)/Acme_LLC/Tables/login_data.csv", of: withLogins)), as: UTF8.self).contains("hunter2-SECRET"))
        XCTAssertTrue(String(decoding: try XCTUnwrap(Zip.entry("\(top)/READ ME.txt", of: withLogins)), as: UTF8.self).contains("Logins & Secrets ARE in this export"))
        // never into the data folder, and the data folder is only read
        XCTAssertThrowsError(try b.store.exportEverything(to: b.root.appendingPathComponent("x.zip")))
        XCTAssertEqual(try f.notes().count, 1)
        // a single record (not a list) is one row; a list of plain values is one column
        XCTAssertEqual(String(decoding: DataStore.table(.object([("name", .string("Acme")), ("ein", .null)])), as: UTF8.self).dropFirst(), "name,ein\nAcme,\n")
        XCTAssertEqual(String(decoding: DataStore.table(.array([.string("a"), .int(2)])), as: UTF8.self).dropFirst(), "value\na\n2\n")
    }
}
