import XCTest
@testable import MyBusinessManagerCore

/// What the review of December 26, 2026 found and fixed: one test for each, so that it stays fixed.
final class ReviewFixTests: XCTestCase {
    private func r(_ t: String, b: Bool = false, i: Bool = false, u: Bool = false, l: String? = nil) -> NoteRun { NoteRun(t, bold: b, italic: i, underline: u, link: l) }

    // MARK: notes

    func testABoldWordInAnItalicSentenceIsSavedWithoutStrayStars() {
        let cases: [([NoteRun], String)] = [
            ([r("An italic sentence with a ", i: true), r("bold", b: true, i: true), r(" word in it.", i: true)], "*An italic sentence with a* ***bold*** *word in it.*"),
            ([r("Important:", b: true, i: true), r(" the rest", i: true)], "***Important:*** *the rest*"),
            ([r("italic ", i: true), r("both", b: true, i: true)], "*italic* ***both***"),
            ([r("bold ", b: true, u: true), r("more", b: true)], "<u>**bold** </u>**more**"),
            ([r("bold", b: true), r(" underlined", b: true, u: true)], "**bold**<u> **underlined**</u>"),
            // bold on the outside was always right, and still is
            ([r("A bold sentence with ", b: true), r("an italic part ", b: true, i: true), r("in it.", b: true)], "**A bold sentence with *an italic part* in it.**"),
        ]
        for (runs, file) in cases {
            let doc = [NotePara(.body, runs)]
            XCTAssertEqual(NoteMarkup.write(doc), file)
            XCTAssertEqual(NoteMarkup.read(file), NoteMarkup.tidy(doc), file)
            XCTAssertEqual(NoteMarkup.read(file).map(\.text), [runs.map(\.text).joined()], "not one word or space is lost: \(file)")
            XCTAssertFalse(NoteMarkup.read(file)[0].text.contains("*"), "no star is left showing: \(file)")
        }
        // a note written by hand the usual way reads the same after the editor saves it
        let byHand = "*An italic sentence with a **bold** word in it.*"
        let saved = NoteMarkup.write(NoteMarkup.read(byHand))
        XCTAssertEqual(NoteMarkup.read(saved), NoteMarkup.read(byHand))
        XCTAssertEqual(NoteMarkup.read(saved)[0].runs.filter { $0.bold }.map(\.text), ["bold"])
    }

    func testANoteThatCannotBeReadIsNeverWrittenOver() throws {
        let b = try Bench()
        let note = try b.files.createNote(title: "From another program", body: "placeholder")
        let file = b.files.url(note.filePath)
        // written long ago by a Windows program: "Café" with one byte for the é, which is not UTF-8
        let old = Data([0x43, 0x61, 0x66, 0xE9, 0x20, 0x6E, 0x6F, 0x74, 0x65])
        try old.write(to: file)
        XCTAssertEqual(try b.files.readBody(of: note), "Café note", "read with the alphabet it was written in, not shown as empty")
        XCTAssertEqual(b.files.body(of: note), "Café note")
        XCTAssertEqual(ResourceStore.words(Data("plain".utf8)), "plain")
        XCTAssertEqual(ResourceStore.words(Data([0xEF, 0xBB, 0xBF] + Array("marked".utf8))), "marked")
        XCTAssertEqual(ResourceStore.words("wide".data(using: .utf16)!), "wide")
        // a file that is there but can't be read at all (here: a folder where the file should be)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        try Data("inside".utf8).write(to: file.appendingPathComponent("kept.txt"))
        XCTAssertThrowsError(try b.files.readBody(of: note)) { XCTAssertTrue("\($0)".contains("can't be read"), "\($0)") }
        XCTAssertEqual(b.files.body(of: note), "", "Search and the assistant just find nothing")
        XCTAssertThrowsError(try b.files.updateNote(id: note.id, title: "New title", body: "", tags: [])) { XCTAssertTrue("\($0)".contains("not written over"), "\($0)") }
        XCTAssertEqual(try String(contentsOf: file.appendingPathComponent("kept.txt"), encoding: .utf8), "inside")
        XCTAssertEqual(try b.files.notes().first?.title, "From another program", "and the title was not changed either")
        // a note with no file at all is an empty note, as before
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(try b.files.readBody(of: note), "")
    }

    // MARK: the Trash

    func testAPathKeptInAFileIsNotTrustedWithTheTrash() throws {
        let b = try Bench()
        let f = b.files
        // an empty receipts folder name is no folder: deleting the transaction leaves the year's other receipts alone
        try f.addTransaction(date: "2026-03-02", type: "Expense", counterparty: "First", amount: 1_000)
        let second = try f.addTransaction(date: "2026-03-03", type: "Expense", counterparty: "Second", amount: 2_000)
        let receipt = try f.addReceipt(to: second, from: b.file("receipt.pdf", "paid"))
        var rows = try f.rows(ResourceStore.ledgerFile)
        let first = try XCTUnwrap(rows.firstIndex { $0["counterparty"]?.string == "First" })
        rows[first]["receipts_dir"] = .string("")
        try f.write(rows, to: ResourceStore.ledgerFile)
        let broken = try XCTUnwrap(f.transactions().first { $0.counterparty == "First" })
        XCTAssertNil(broken.receiptsDir)
        try f.deleteTransaction(id: broken.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: receipt.url.path), "the other transaction's receipt is still there")
        XCTAssertTrue(b.exists("Financials/2026"))
        // the resource's own folder, and a place outside it, are refused
        XCTAssertThrowsError(try f.trash(f.url("")))
        XCTAssertThrowsError(try f.trash(f.url("../")))
        let outside = b.file("outside.txt")
        XCTAssertThrowsError(try f.trash(outside))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.folder.path))
        // a note whose file name was lost: Delete does not take the whole resource
        let note = try f.createNote(title: "Keep the rest", body: "words")
        var notes = try f.rows(ResourceStore.notesFile)
        notes[0]["file_path"] = .string("")
        try f.write(notes, to: ResourceStore.notesFile)
        XCTAssertThrowsError(try f.deleteNote(id: note.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.folder.path))
        // a resource with no folder name is not a resource: its "folder" would be the data folder
        XCTAssertNil(Resource(json: .object([("business_id", .int(9)), ("name", .string("Broken")), ("dir_name", .string(""))])))
        XCTAssertNil(Resource(json: .object([("business_id", .int(9)), ("name", .string("Broken")), ("dir_name", .string("../elsewhere"))])))
        XCTAssertNotNil(Resource(json: .object([("business_id", .int(9)), ("name", .string("Fine")), ("dir_name", .string("Fine_LLC"))])))
    }

    // MARK: the statement

    private func ofx(_ lines: [(day: String, amount: String, ref: String, name: String)]) -> String {
        "OFXHEADER:100\n<OFX><BANKTRANLIST>\n" + lines.map { "<STMTTRN><DTPOSTED>\($0.day)<TRNAMT>\($0.amount)<FITID>\($0.ref)<NAME>\($0.name)</STMTTRN>" }.joined(separator: "\n") + "\n</BANKTRANLIST></OFX>"
    }

    func testTwoThingsTheBankNumberedDifferentlyAreNeverTakenForOne() throws {
        let b = try Bench()
        // November's statement brought in a $4.50 on November 29
        try b.files.importStatement(try Statement.read(ofx([("20261129", "-4.50", "A1", "HARBOR COFFEE")]), existing: []).newRows)
        // December's has another $4.50 two days later, with its own number: it is new
        let december = try Statement.read(ofx([("20261201", "-4.50", "B7", "HARBOR COFFEE")]), existing: try b.files.transactions())
        XCTAssertEqual(december.rows.map(\.duplicate), [false], "it was filed under Already in the Ledger, and so never added")
        // a file with both, the latest first: the surest match is made first, whatever the order of the lines
        let both = try Statement.read(ofx([("20261201", "-4.50", "B7", "HARBOR COFFEE"), ("20261129", "-4.50", "A1", "HARBOR COFFEE")]), existing: try b.files.transactions())
        XCTAssertEqual(both.rows.map(\.duplicate), [false, true])
        try b.files.importStatement(both.newRows)
        XCTAssertEqual(try b.files.transactions().count, 2)
        XCTAssertEqual(try Statement.read(ofx([("20261201", "-4.50", "B7", "HARBOR COFFEE"), ("20261129", "-4.50", "A1", "HARBOR COFFEE")]), existing: try b.files.transactions()).rows.map(\.duplicate), [true, true],
                       "the same file a second time adds nothing")
        // something typed in by hand before the bank posted it is still known, a day or two apart
        try b.files.addTransaction(date: "2026-12-10", type: "Expense", counterparty: "Parking", amount: 1_200)
        let later = try Statement.read(ofx([("20261212", "-12.00", "C3", "CITY PARKING 0042")]), existing: try b.files.transactions())
        XCTAssertEqual(later.rows.map(\.duplicate), [true])
        // and a loose match for an earlier line never takes away a later line's exact one (a file with no numbers)
        let c = try Bench("Other LLC")
        try c.files.importStatement(try Statement.read("Date,Description,Amount\n12/03/2026,TRANSIT FARE,-2.75\n", existing: []).newRows)
        let again = try Statement.read("Date,Description,Amount\n12/05/2026,TRANSIT FARE,-2.75\n12/03/2026,TRANSIT FARE,-2.75\n", existing: try c.files.transactions())
        XCTAssertEqual(again.rows.map(\.duplicate), [false, true], "December 3 is the one in the Ledger; December 5 is new")
    }

    // MARK: dates

    func testSomethingDueOnThe30thStaysOnThe30th() {
        XCTAssertEqual(Reminders.rollForward("2026-04-30", .monthly), "2026-05-30", "it moved to the 31st and stayed at month ends from then on")
        XCTAssertEqual(Reminders.rollForward("2026-09-30", .quarterly), "2026-12-30")
        XCTAssertEqual(Reminders.rollForward("2026-06-30", .yearly), "2027-06-30")
        // the 31st, and February's last day, are the end of the month
        XCTAssertEqual(Reminders.rollForward("2027-01-31", .monthly), "2027-02-28")
        XCTAssertEqual(Reminders.rollForward("2027-02-28", .monthly), "2027-03-31")
        XCTAssertEqual(Reminders.rollForward("2028-02-29", .monthly), "2028-03-31")
        XCTAssertEqual(Reminders.rollForward("2028-02-29", .yearly), "2029-02-28")
        XCTAssertEqual(Reminders.rollForward("2026-05-31", .monthly), "2026-06-30")
        XCTAssertEqual(Reminders.rollForward("2026-04-15", .monthly), "2026-05-15")
        XCTAssertEqual(Reminders.rollForward("2026-04-30", .weekly), "2026-05-07")
    }

    // MARK: the assistant

    func testTheVaultNeverLeadsToLoginsAndSecrets() throws {
        let b = try filledForAssistant()
        let store = b.store, resource = b.files.resource
        let secret = "hunter2-SECRET-VALUE"
        XCTAssertTrue(try String(contentsOf: b.files.url("login_data.json"), encoding: .utf8).contains(secret))
        // a link inside the vault that leads out of it is not listed, searched or read
        let vault = Vault(folder: store.vaultFolder(of: resource))
        try FileManager.default.createDirectory(at: vault.folder, withIntermediateDirectories: true)
        try Data("an ordinary file about the bank".utf8).write(to: vault.folder.appendingPathComponent("notes.txt"))
        try FileManager.default.createSymbolicLink(at: vault.folder.appendingPathComponent("way-out.json"), withDestinationURL: b.files.url("login_data.json"))
        try FileManager.default.createSymbolicLink(at: vault.folder.appendingPathComponent("whole-resource"), withDestinationURL: b.files.folder)
        try FileManager.default.createSymbolicLink(at: vault.folder.appendingPathComponent("round"), withDestinationURL: vault.folder)
        let everything = JSON.compact(.array(vault.tree())) + JSON.compact(.array(vault.search("hunter2 SECRET bank sign-in"))) + JSON.compact(.array(vault.search("bank")))
        XCTAssertFalse(everything.contains(secret), "a login's secret came out through a link in the vault")
        XCTAssertFalse(everything.contains("way-out") || everything.contains("whole-resource"), everything)
        XCTAssertTrue(everything.contains("notes.txt"), "an ordinary file is still found")
        XCTAssertThrowsError(try vault.read("way-out.json"))
        XCTAssertThrowsError(try vault.read("whole-resource/login_data.json"))
        // the vault can be any folder on the Mac except the data folder itself: Settings then falls back to
        // the folder made for it
        var settings = AppSettings()
        for wrong in [store.root.path, ".", store.root.path + "/", store.root.path + "/Acme_LLC/.."] {
            settings.ai.vaultPath = wrong
            XCTAssertEqual(store.vaultRoot(settings).path, store.root.appendingPathComponent("AI_Vault").path, wrong)
        }
        for fine in [b.root.deletingLastPathComponent().appendingPathComponent("somewhere-else").path, "AI_Vault", "My Vault", b.files.folder.path] {
            settings.ai.vaultPath = fine
            XCTAssertNotEqual(store.vaultRoot(settings).path, store.root.path, fine)
            // and whatever it is, no resource's vault is that resource's own folder
            XCTAssertNotEqual(store.vaultFolder(of: resource, settings).standardizedFileURL.path, b.files.folder.standardizedFileURL.path, fine)
        }
        XCTAssertFalse(DataStore.mayBeVault(store.root, dataFolder: store.root))
        XCTAssertTrue(DataStore.mayBeVault(store.root.appendingPathComponent("AI_Vault"), dataFolder: store.root))
        XCTAssertTrue(DataStore.mayBeVault(b.root.deletingLastPathComponent().appendingPathComponent("somewhere-else"), dataFolder: store.root))
        // and even a vault that IS a resource's folder (set by hand in a file) gives no login away
        let wrongVault = Vault(folder: b.files.folder)
        XCTAssertFalse((JSON.compact(.array(wrongVault.tree())) + JSON.compact(.array(wrongVault.search("hunter2 SECRET")))).contains(secret))
        XCTAssertFalse(JSON.compact(.array(wrongVault.tree())).contains("login_data"))
        XCTAssertThrowsError(try wrongVault.read("login_data.json"))
    }

    /// Matt, December 26, 2026: every resource has its own folder in the AI Vault, made when the resource is
    /// added and renamed with it, "so the names always match".
    func testEveryResourceHasAVaultFolderOfItsOwnAndTheNamesAlwaysMatch() throws {
        let b = try Bench()
        let store = b.store, fm = FileManager.default
        func inVault(_ settings: AppSettings? = nil) -> [String] { ((try? fm.contentsOfDirectory(atPath: store.vaultRoot(settings).path)) ?? []).filter { !$0.hasPrefix(".") }.sorted() }
        XCTAssertEqual(inVault(), ["Acme_LLC"], "made with the resource, empty")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: store.vaultFolder(of: b.files.resource).path), [])
        let second = try store.createResource(name: "Harbor Lane Studio", type: .project)
        XCTAssertEqual(inVault(), ["Acme_LLC", "Harbor_Lane_Studio"])
        // files the person put there go along when the resource is renamed
        try Data("reference".utf8).write(to: store.vaultFolder(of: second).appendingPathComponent("report.txt"))
        try store.renameResource(id: second.id, to: "Harbor Lane Design")
        XCTAssertEqual(inVault(), ["Acme_LLC", "Harbor_Lane_Design"])
        XCTAssertEqual(try String(contentsOf: store.vaultRoot().appendingPathComponent("Harbor_Lane_Design/report.txt"), encoding: .utf8), "reference")
        // a resource whose vault folder had gone missing gets one under the new name
        try fm.removeItem(at: store.vaultRoot().appendingPathComponent("Acme_LLC"))
        try store.renameResource(id: b.files.resource.id, to: "Acme Holdings LLC")
        XCTAssertEqual(inVault(), ["Acme_Holdings_LLC", "Harbor_Lane_Design"])
        // every name in the vault is the name of a resource's folder
        XCTAssertEqual(inVault(), try store.loadResources().map(\.dirName).sorted())
        // a missing one is made again for all at once (when a data folder is opened)
        try fm.removeItem(at: store.vaultRoot())
        store.makeVaultFolders()
        XCTAssertEqual(inVault(), ["Acme_Holdings_LLC", "Harbor_Lane_Design"])
        // a vault kept somewhere else: folders are made in it when it is there…
        let elsewhere = b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-vault-elsewhere", isDirectory: true)
        defer { try? fm.removeItem(at: elsewhere) }
        var settings = store.loadSettings()
        settings.ai.vaultPath = elsewhere.path
        try store.saveSettings(settings)
        store.makeVaultFolders()
        XCTAssertFalse(fm.fileExists(atPath: elsewhere.path), "…but one that is not there right now (a disk not plugged in) is not made up from nothing")
        XCTAssertNoThrow(try store.createResource(name: "While it is away", type: .personal), "and adding a resource still works")
        try fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        store.makeVaultFolders()
        XCTAssertEqual(inVault(), ["Acme_Holdings_LLC", "Harbor_Lane_Design", "While_it_is_away"])
        // deleting a resource leaves its vault folder alone: what is in it is the person's own reference material
        try Data("keep me".utf8).write(to: elsewhere.appendingPathComponent("While_it_is_away/kept.txt"))
        try store.deleteResource(id: try XCTUnwrap(store.loadResources().first { $0.name == "While it is away" }).id)
        XCTAssertTrue(fm.fileExists(atPath: elsewhere.appendingPathComponent("While_it_is_away/kept.txt").path))
    }

    /// Matt, December 26, 2026: the AI Vault is reference material; the assistant reads it and never changes it.
    func testTheAssistantOnlyEverReadsTheVault() async throws {
        let b = try filledForAssistant()
        let folder = b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-my-vault", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var settings = b.store.loadSettings()
        settings.ai.vaultPath = folder.path
        try b.store.saveSettings(settings)
        let mine = b.store.vaultFolder(of: b.files.resource)
        // nothing there yet: every tool looks, finds nothing, and makes nothing
        var made: [URL] = []
        let tools = AssistantTools(files: b.files, off: [], vault: mine, makeDocument: { title, _, content in
            let out = try MadeDocument.save(Data(content.utf8), title: title, ending: "txt", in: b.root.appendingPathComponent("out"))
            made.append(out)
            return out
        })
        for (tool, arguments) in [("vault_list_tree", "{}"), ("vault_search", #"{"query":"lease bank"}"#), ("vault_read_file", #"{"relative_path":"a.txt"}"#), ("search", #"{"query":"lease"}"#)] {
            _ = await tools.run(tool, arguments: arguments)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "a tool made the vault folder")
        // with files in it: listed, searched and read, and afterwards not one byte, date or name is different
        try FileManager.default.createDirectory(at: mine.appendingPathComponent("minutes"), withIntermediateDirectories: true)
        try Data("The treasurer reported a balance of $4,200.".utf8).write(to: mine.appendingPathComponent("minutes/2026-01 board.txt"))
        try Data("# Plan\n\nBuy the **lease** out.".utf8).write(to: mine.appendingPathComponent("plan.md"))
        func picture() throws -> [String] {
            let all = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).sorted { $0.path < $1.path }
            return try all.map { url in
                let a = try FileManager.default.attributesOfItem(atPath: url.path)
                let bytes = (try? Data(contentsOf: url))?.base64EncodedString() ?? "folder"
                return "\(url.path)|\(a[.modificationDate] as? Date ?? .distantPast)|\(a[.size] as? Int ?? -1)|\(a[.posixPermissions] as? Int ?? -1)|\(bytes)"
            }
        }
        let before = try picture()
        XCTAssertEqual(before.count, 4)
        var said = ""
        for (tool, arguments) in [("vault_list_tree", "{}"), ("vault_search", #"{"query":"treasurer lease"}"#), ("vault_read_file", #"{"relative_path":"plan.md"}"#),
                                  ("vault_read_file", #"{"relative_path":"minutes/2026-01 board.txt"}"#), ("vault_read_file", #"{"relative_path":"new file.txt"}"#),
                                  ("create_document", #"{"title":"../../my-vault/planted","format":"text","content":"words"}"#)] {
            said += await tools.run(tool, arguments: arguments)
        }
        XCTAssertTrue(said.contains("treasurer reported") && said.contains("plan.md"))
        XCTAssertEqual(try picture(), before, "the assistant changed something in the vault")
        // the one thing the assistant writes, a document, never lands in the vault
        XCTAssertEqual(made.count, 1)
        XCTAssertFalse(made[0].path.hasPrefix(folder.path))
        // and no tool it is offered writes there: the only ones that write stage a change to the records, or make a document
        for tool in tools.definitions where tool.name.hasPrefix("vault_") { XCTAssertFalse(tool.write, tool.name) }
        XCTAssertEqual(tools.definitions.filter { $0.name.hasPrefix("vault_") }.map(\.name).sorted(), ["vault_list_tree", "vault_read_file", "vault_search"])
    }

    func testAnAbsurdAmountFromTheAssistantIsRefusedAndADocumentIsShownEvenIfNothingIsSaid() async throws {
        let b = try filledForAssistant()
        let folder = b.root.appendingPathComponent("out")
        let tools = AssistantTools(files: b.files, off: [], vault: b.store.vaultFolder(of: b.files.resource), makeDocument: { title, format, content in
            try MadeDocument.save(Data(content.utf8), title: title, ending: format == "pdf" ? "pdf" : "txt", in: folder)
        })
        for absurd in ["1e17", "1e300", "0.001", "-0.004", "\"99999999999999999999\""] {
            let result = await tools.run("propose_add_transaction", arguments: "{\"date\":\"2026-12-03\",\"type\":\"Expense\",\"counterparty\":\"X\",\"amountDollars\":\(absurd)}")
            XCTAssertTrue(result.hasPrefix(#"{"error""#), "\(absurd): \(result)")
        }
        XCTAssertTrue(tools.proposed.isEmpty)
        XCTAssertThrowsError(try b.files.apply(ProposedAction(kind: "add_transaction", summary: "", payload: JSONObject([("date", .string("2026-12-03")), ("type", .string("Expense")), ("counterparty", .string("X")), ("amountDollars", .double(1e17))]))))
        // a document was made and the model then said nothing: the answer still carries it
        let ai = FakeAI()
        ai.answers = [FakeAI.calls("create_document", #"{"title":"Balance","format":"text","content":"Balance: $3,157.50"}"#), FakeAI.says("")]
        let system = AssistantWords.system(for: b.files, off: [], internet: false, vault: tools.vault.folder, documents: true, today: "2026-12-26")
        let reply = try await Assistant.reply(service: ai.service(), system: system, history: [ChatTurn(role: "user", content: "Make a text file with my balance")], tools: tools)
        XCTAssertEqual(reply.created.map(\.lastPathComponent), ["Balance.txt"])
        XCTAssertTrue(reply.text.contains("Balance.txt"))
        XCTAssertFalse(reply.unbacked)
    }
}
