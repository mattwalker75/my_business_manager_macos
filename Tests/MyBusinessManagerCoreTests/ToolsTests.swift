import XCTest
@testable import MyBusinessManagerCore

final class ReminderTests: XCTestCase {
    func testRemindersAreGatheredFromWhereThingsAreKept() throws {
        let b = try Bench()
        // (the tax paperwork's own dates are tried in ThirdSetTests; this test is about the others)
        try b.files.setPaperworkReminds(false)
        let today = "2026-12-25"
        try b.files.createInvoice(number: "1", customer: "Marlow & Co", dueDate: "2026-12-20", amount: 185_000)
        let paid = try b.files.createInvoice(number: "2", customer: "Paid", dueDate: "2026-12-28", amount: 100)
        try b.files.setInvoiceStatus(id: paid.id, to: "paid")
        try b.files.createBill(vendor: "Hartwell", number: "HI-7", dueDate: "2026-12-28", amount: 41_200)
        try b.files.saveInfoRow(InfoRegistry.section("domains", for: .business)!, id: nil, ["domain": "harborlane.example", "registrar": "Namecheap", "expiry_date": "2027-01-09"])
        try b.files.saveInfoRow(InfoRegistry.section("contracts", for: .business)!, id: nil, ["title": "Old lease", "party": "Dockside", "end_date": "2026-12-30", "status": "terminated"])
        try b.files.saveInfoRecord(InfoRegistry.section("registered-agent", for: .business)!, ["name": "Maine Agents Inc", "renewal_date": "2027-01-15"])
        try b.files.saveEvent(id: nil, title: "Call the CPA", date: "2026-12-29", time: "9:05", notes: "Bring the mileage log")
        var m = Minutes()
        m.meetingDate = "2026-12-10"
        var a = ActionItem(); a.description = "Send the last invoices"; a.owner = "Dana"; a.due = "2026-12-31"
        m.actionItems = [a]
        try b.files.saveMinutes(m)
        let all = b.files.reminders(to: "2027-01-24", today: today)
        XCTAssertEqual(all.map(\.kind), ["invoice", "bill", "calendar_event", "action_item", "domain", "registered_agent_renewal"], "the earliest first; paid and terminated ones are left out")
        XCTAssertEqual(all[0].daysUntil, -5)
        XCTAssertTrue(all[0].isOverdue)
        XCTAssertEqual(all[0].title, "Invoice 1 · Marlow & Co")
        XCTAssertEqual(all[2].detail, "9:05 AM · Bring the mileage log", "the file keeps 09:05; it is shown like every other time")
        XCTAssertEqual(all[3].detail, "Owner: Dana · From minutes 2026-12-10")
        XCTAssertEqual(all[4].title, "harborlane.example")
        XCTAssertEqual(all[4].detail, "Domains · Namecheap")
        XCTAssertEqual(all[4].section, "domains")
        XCTAssertEqual(all[5].sourceID, "1")
        // a stretch of days (the calendar's month), a page turned off, a group of the Info page turned off, a snooze
        XCTAssertEqual(b.files.reminders(from: "2026-12-26", to: "2026-12-31", today: today).map(\.kind), ["bill", "calendar_event", "action_item"])
        XCTAssertFalse(b.files.reminders(to: "2027-01-24", today: today, off: ["invoices", "calendar"]).contains { $0.kind == "invoice" || $0.kind == "calendar_event" })
        XCTAssertFalse(b.files.reminders(to: "2027-01-24", today: today, off: ["bigroup:Contact Information"]).contains { $0.kind == "domain" })
        XCTAssertFalse(b.files.reminders(to: "2027-01-24", today: today, snoozed: [all[1].id]).contains { $0.kind == "bill" })
        // a personal workspace has no invoices and no minutes, whatever is in its files
        XCTAssertEqual(ReminderSource.all.count, 21)
    }

    func testCompletingHidesAReminderAndMovesARepeatingOneOn() throws {
        let b = try Bench()
        // (the tax paperwork's own dates are tried in ThirdSetTests; this test is about the others)
        try b.files.setPaperworkReminds(false)
        let compliance = InfoRegistry.section("compliance", for: .business)!
        try b.files.saveInfoRow(compliance, id: nil, ["title": "Q4 estimated tax", "kind": "tax_federal_estimated", "due_date": "2027-01-15", "recurrence": "quarterly"])
        try b.files.saveInfoRow(compliance, id: nil, ["title": "BOI filing", "kind": "boi_filing", "due_date": "2027-01-20", "recurrence": "once"])
        let expenses = InfoRegistry.section("recurring-expenses", for: .business)!
        let label = try XCTUnwrap(expenses.fields.first { $0.required })
        try b.files.saveInfoRow(expenses, id: nil, [label.column: "Figma", "frequency": "monthly", "next_due_date": "2027-01-31"])
        let upkeep = InfoRegistry.section("equipment-maintenance", for: .business)!
        let item = try XCTUnwrap(upkeep.fields.first { $0.required })
        try b.files.saveInfoRow(upkeep, id: nil, [item.column: "Printer", "frequency": "semiannual", "next_service_date": "2027-01-10"])
        try b.files.createBill(vendor: "Hartwell", dueDate: "2027-01-05", amount: 100)
        var list = b.files.reminders(to: "2027-02-28", today: "2026-12-25")
        XCTAssertEqual(list.map(\.kind), ["bill", "equipment_maintenance", "compliance", "compliance", "recurring_expense"])
        for r in list { try b.files.completeReminder(r) }
        list = b.files.reminders(to: "2027-12-31", today: "2026-12-25")
        XCTAssertEqual(list.map { "\($0.kind) \($0.dueDate)" }, ["recurring_expense 2027-02-28", "compliance 2027-04-15", "equipment_maintenance 2027-07-10"],
                       "the bill and the one-time filing are done; the others moved on (the month's end is kept)")
        XCTAssertEqual(try b.files.rows(upkeep.file)[0]["service_date"]?.string, "2027-01-10")
        XCTAssertNotNil(try b.files.rows(compliance.file).first { $0["title"]?.string == "BOI filing" }?["completed_at"]?.string)
        XCTAssertEqual(try b.files.rows("Notifications/completions.json").count, 5)
        XCTAssertEqual(try b.files.rows("Notifications/completions.json")[0].keys, ["source_kind", "source_id", "due_date", "completed_at"])
        XCTAssertEqual(Reminders.rollForward("2027-01-31", .monthly), "2027-02-28")
        XCTAssertEqual(Reminders.rollForward("2027-02-28", .monthly), "2027-03-31")
        XCTAssertEqual(Reminders.rollForward("2027-01-15", .yearly), "2028-01-15")
        XCTAssertNil(Reminders.frequency("once"))
        XCTAssertEqual(Reminders.frequency("Annual"), .yearly)
    }

    func testMovingAReminderChangesWhereItIsKept() throws {
        let b = try Bench()
        // (the tax paperwork's own dates are tried in ThirdSetTests; this test is about the others)
        try b.files.setPaperworkReminds(false)
        let invoice = try b.files.createInvoice(number: "1", customer: "Marlow", dueDate: "2026-12-20", amount: 100)
        let event = try b.files.saveEvent(id: nil, title: "Renew the lease", date: "2026-12-29")
        var m = Minutes()
        m.meetingDate = "2026-12-10"
        var a = ActionItem(); a.description = "File the report"; a.due = "2026-12-31"
        m.actionItems = [a]
        try b.files.saveMinutes(m)
        try b.files.saveInfoRecord(InfoRegistry.section("registered-agent", for: .business)!, ["name": "Maine Agents Inc", "renewal_date": "2027-01-15"])
        for r in b.files.reminders(to: "2027-12-31", today: "2026-12-25") { try b.files.rescheduleReminder(r, to: "2027-03-01") }
        XCTAssertEqual(try b.files.invoice(invoice.id).dueDate, "2027-03-01")
        XCTAssertEqual(try b.files.events().first { $0.id == event.id }?.date, "2027-03-01")
        XCTAssertEqual(try b.files.minutes().first?.actionItems.first?.due, "2027-03-01")
        XCTAssertEqual(try b.files.infoRecord(InfoRegistry.section("registered-agent", for: .business)!)?["renewal_date"]?.string, "2027-03-01")
        let any = try XCTUnwrap(b.files.reminders(to: "2027-12-31", today: "2026-12-25").first)
        XCTAssertThrowsError(try b.files.rescheduleReminder(any, to: "sometime"))
    }

    func testEventsOfYourOwn() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.saveEvent(id: nil, title: " ", date: "2026-12-29"))
        XCTAssertThrowsError(try b.files.saveEvent(id: nil, title: "X", date: "2026-02-30"))
        XCTAssertThrowsError(try b.files.saveEvent(id: nil, title: "X", date: "2026-12-29", time: "25:00"))
        let e = try b.files.saveEvent(id: nil, title: " Dentist ", date: "2026-12-29", time: "", notes: " ")
        XCTAssertEqual(e.title, "Dentist")
        XCTAssertNil(e.time)
        XCTAssertNil(e.notes)
        try b.files.saveEvent(id: e.id, title: "Dentist", date: "2026-12-30", time: "8:5")
        XCTAssertEqual(try b.files.events().map { "\($0.date) \($0.time ?? "")" }, ["2026-12-30 08:05"])
        XCTAssertEqual(try b.files.rows("Calendar/calendar_events.json")[0].keys, ["event_id", "title", "event_date", "event_time", "notes", "created_at", "updated_at"])
        try b.files.deleteEvent(id: e.id)
        XCTAssertEqual(try b.files.events().count, 0)
    }
}

final class SearchTests: XCTestCase {
    func testOneBoxFindsThingsOnEveryPageButNeverASecret() throws {
        let b = try Bench()
        try b.files.createNote(title: "Year-end checklist", body: "Pay the Q4 estimated tax. Ask Hartwell about the deductible.\n", tags: ["taxes"])
        try b.files.addTransaction(date: "2026-12-08", type: "Expense", counterparty: "Hartwell Insurance", amount: 41_200, category: "Insurance", notes: "General liability")
        try b.files.createInvoice(number: "1042", customer: "Pinecrest Dental", amount: 320_000, notes: "Net 30")
        try b.files.createBill(vendor: "Hartwell Insurance", number: "HI-7", amount: 41_200)
        var c = Contact(name: "Pat Hartwell"); c.email = "pat@hartwell.example"
        try b.files.saveContact(c)
        try b.files.addBookmark(parent: nil, isFolder: false, title: "IRS", url: "irs.gov", notes: "estimated tax forms")
        try b.files.saveInfoRow(InfoRegistry.section("insurance", for: .business)!, id: nil, ["carrier": "Hartwell Insurance", "policy_number": "GL-20417"])
        try b.files.saveEvent(id: nil, title: "Call Hartwell", date: "2026-12-29")
        try b.files.saveLogin(id: nil, description: "Hartwell portal", url: nil, secret: "hartwell-secret-word", folder: nil)
        let doc = try b.files.addDocument(from: b.file("policy notes.txt", "The Hartwell policy renews in January."), category: "Insurance_Policies", title: "Policy notes")
        XCTAssertEqual(doc.title, "Policy notes")
        let hits = b.files.search("hartwell")
        XCTAssertEqual(Set(hits.map(\.kind)), ["Note", "Transaction", "Bill", "Contact", "Insurance policies", "Calendar event", "Document"])
        XCTAssertFalse(hits.contains { $0.title.contains("portal") }, "logins are never searched")
        XCTAssertEqual(b.files.search("hartwell-secret-word").count, 0)
        XCTAssertEqual(hits.first?.kind != "Note", true, "those with the word in their title come first")
        XCTAssertTrue(hits.first { $0.kind == "Note" }!.snippet.contains("Ask Hartwell about the deductible"))
        XCTAssertTrue(hits.first { $0.kind == "Document" }!.snippet.contains("renews in January"), "the words inside a text file are read")
        XCTAssertEqual(hits.first { $0.kind == "Insurance policies" }?.errand, "section|insurance")
        // every word has to be there; a page that is turned off is not searched
        XCTAssertEqual(b.files.search("estimated tax").map(\.kind).sorted(), ["Bookmark", "Note"])
        XCTAssertEqual(b.files.search("estimated hartwell").map(\.kind), ["Note"])
        XCTAssertEqual(b.files.search("hartwell", off: ["notes", "bigroup:Financial & Compliance"]).map(\.kind).contains("Note"), false)
        XCTAssertFalse(b.files.search("hartwell", off: ["bigroup:Financial & Compliance"]).contains { $0.kind == "Insurance policies" })
        XCTAssertEqual(b.files.search("  ").count, 0)
        XCTAssertEqual(b.files.search("1042").first?.title, "Invoice 1042 · Pinecrest Dental")
        XCTAssertEqual(Search.snippet("one two three four", for: ["three"], width: 9), "…three fou…", "it begins at a word")
    }
}

final class BackupTests: XCTestCase {
    private func temp(_ name: String) -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-zip-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    func testAResourceIsBackedUpAndComesBackAsANewOne() throws {
        let b = try Bench()
        try b.files.createNote(title: "Year-end checklist", body: "Pay the tax.\n")
        let t = try b.files.addTransaction(date: "2026-12-08", type: "Expense", counterparty: "Hartwell", amount: 41_200)
        try b.files.addReceipt(to: t, from: b.file("receipt.pdf"))
        let zip = temp(b.files.backupName(on: "2026-12-25"))
        XCTAssertEqual(zip.lastPathComponent, "Acme_LLC_backup_2026-12-25.zip")
        try b.files.backup(to: zip)
        let info = try b.store.inspectBackup(zip)
        XCTAssertEqual(info.resourceName, "Acme LLC")
        XCTAssertEqual(info.resourceType, .business)
        XCTAssertGreaterThan(info.fileCount, 3)
        XCTAssertThrowsError(try b.store.restore(info, as: "Acme LLC"), "a name that is taken is refused; nothing is replaced")
        let back = try b.store.restore(info, as: "Acme Restored")
        let restored = ResourceStore(b.store, back)
        XCTAssertEqual(try restored.notes().map(\.title), ["Year-end checklist"])
        XCTAssertEqual(restored.body(of: try restored.notes()[0]), "Pay the tax.\n")
        XCTAssertEqual(try restored.transactions().count, 1)
        XCTAssertEqual(restored.receipts(of: try restored.transactions()[0]).map(\.name), ["receipt.pdf"])
        XCTAssertEqual(try b.files.notes().count, 1, "the one that was backed up is untouched")
        XCTAssertEqual(try b.store.loadResources().map(\.name).sorted(), ["Acme LLC", "Acme Restored"])
        // something that is not one of this app's backups
        let other = temp("other.zip")
        try Zip.pack(b.files.url("Notes"), to: other)
        XCTAssertThrowsError(try b.store.inspectBackup(other))
    }

    func testTheYearEndPackageForAnAccountant() throws {
        let b = try Bench()
        let t = try b.files.addTransaction(date: "2026-12-08", type: "Expense", counterparty: "Hartwell", amount: 41_200, category: "Insurance")
        try b.files.addReceipt(to: t, from: b.file("receipt.pdf"))
        try b.files.addTransaction(date: "2026-11-05", type: "Income", counterparty: "Saltwater", amount: 610_000)
        try b.files.addTransaction(date: "2025-11-05", type: "Income", counterparty: "Last year", amount: 100)
        try b.files.saveInfoRow(InfoRegistry.section("mileage", for: .business)!, id: nil, ["trip_date": "2026-03-02", "miles": "100", "deductible_rate_cents": "72.5"])
        let zip = temp(b.files.yearEndName(2026))
        try b.files.yearEndPackage(2026, to: zip, extras: ["Reports_2026.pdf": Data("pdf".utf8)])
        let out = zip.deletingLastPathComponent().appendingPathComponent("out")
        try Zip.unpack(zip, to: out)
        let top = out.appendingPathComponent("Acme_LLC_year_end_2026")
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: top.path))
        XCTAssertTrue(names.isSuperset(of: ["README.txt", "transactions_2026.csv", "pnl_2026.txt", "1099-prep-2026.csv", "mileage_2026.csv", "Reports_2026.pdf", "receipts_2026"]))
        let csv = try String(contentsOf: top.appendingPathComponent("transactions_2026.csv"), encoding: .utf8)
        XCTAssertTrue(csv.contains("2026-11-05,Income,,Saltwater,6100.00,"))
        XCTAssertFalse(csv.contains("Last year"))
        let pnl = try String(contentsOf: top.appendingPathComponent("pnl_2026.txt"), encoding: .utf8)
        XCTAssertTrue(pnl.contains("Net: 5688.00"))
        XCTAssertTrue(pnl.contains("Insurance: 412.00"))
        XCTAssertTrue(try String(contentsOf: top.appendingPathComponent("mileage_2026.csv"), encoding: .utf8).contains("2026-03-02,100.0,72.5,72.50"))
        XCTAssertTrue(try String(contentsOf: top.appendingPathComponent("README.txt"), encoding: .utf8).contains("receipts_2026/"))
    }

    func testTheWholeDataFolderInOneFile() throws {
        let b = try Bench()
        try b.files.createNote(title: "A note", body: "words\n")
        let zip = temp(b.store.wholeBackupName(on: "2026-12-25"))
        try b.store.backupEverything(to: zip)
        let out = zip.deletingLastPathComponent().appendingPathComponent("out")
        try Zip.unpack(zip, to: out)
        let top = out.appendingPathComponent(b.root.lastPathComponent)
        XCTAssertTrue(FileManager.default.fileExists(atPath: top.appendingPathComponent("resources.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: top.appendingPathComponent("Acme_LLC/Notes/notes.json").path))
    }
}
