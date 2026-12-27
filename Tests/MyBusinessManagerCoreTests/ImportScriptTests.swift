import XCTest
@testable import MyBusinessManagerCore

/// Runs IMPORT_FROM_WEB_VERSION.sh on a made-up web-version folder (a database with the web version's own
/// tables, a data_store, a config.json with a made-up key) and reads what it wrote with the app's own code.
/// Nothing here goes near a real web-version folder or the Keychain (--no-key).
final class ImportScriptTests: XCTestCase {
    private var top: URL!
    private var old: URL { top.appendingPathComponent("my_business_manager") }
    private var new: URL { top.appendingPathComponent("My Data") }
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let script = repo.appendingPathComponent("IMPORT_FROM_WEB_VERSION.sh")
    private static let schema = repo.appendingPathComponent("Tests/Fixtures/web_schema.sql")

    override func setUpWithError() throws {
        top = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: top, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: top) }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String], input: String? = nil) throws -> (status: Int32, said: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        let out = Pipe()
        task.standardOutput = out
        task.standardError = out
        let stdin = Pipe()
        task.standardInput = stdin
        try task.run()
        if let input { stdin.fileHandleForWriting.write(Data(input.utf8)) }
        stdin.fileHandleForWriting.closeFile()
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        return (task.terminationStatus, said)
    }
    private func put(_ words: String, at path: String) throws {
        let url = old.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(words.utf8).write(to: url)
    }
    private func everyFile(in folder: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) ?? FileManager.DirectoryEnumerator() {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { out[url.path] = try? Data(contentsOf: url) }
        }
        return out
    }

    private func makeOldFolder() throws {
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let db = old.appendingPathComponent("mbm.db").path
        XCTAssertEqual(try run("/usr/bin/sqlite3", [db, ".read \(ImportScriptTests.schema.path)"]).status, 0)
        let rows = """
            insert into businesses(business_id,name,slug,dir_name,type,created_at) values (1,'Acme LLC','acme-llc','Acme_LLC','business','2026-01-02 03:04:05'),(2,'Household','household','Household','personal','2026-02-02 03:04:05');
            insert into notes(note_id,business_id,title,slug,year,month,file_path,byte_size,tags,created_at,updated_at) values (3,1,'Call with the CPA','call',2026,5,'Notes/2026/05/call.md',26,'tax, year-end','2026-05-01 10:00:00','2026-05-02 10:00:00');
            insert into documents(document_id,business_id,category,title,original_filename,stored_filename,file_path,mime_type,byte_size,created_at,updated_at) values (7,1,'EIN','EIN letter','EIN Letter.txt','EIN_Letter.txt','Documents/EIN/EIN_Letter.txt','text/plain',4,'2026-03-01 10:00:00','2026-03-01 10:00:00');
            insert into document_tags values (7,'formation'),(7,'irs');
            insert into ledger_transactions(txn_id,business_id,txn_date,txn_year,txn_type,category,counterparty,amount_cents,notes,receipts_dir,created_at,updated_at) values (1,1,'2026-05-21',2026,'Income','Services','Pinecrest',125050,null,'receipts/05/21/Pinecrest_1267','2026-05-21 10:00:00','2026-05-21 10:00:00'),(2,1,'2026-06-12',2026,'Expense',null,'Office Depot',-4200,'paper',null,'2026-06-12 10:00:00','2026-06-12 10:00:00');
            insert into business_company(business_id,legal_name,ein) values (1,'Acme LLC','12-3456789');
            insert into business_mileage(mileage_id,business_id,trip_date,purpose,miles,deductible_rate_cents) values (1,1,'2026-04-01','Client visit',12.5,72.5);
            insert into business_owners(owner_id,business_id,name,is_board_member) values (1,1,'Dana Whitfield',1);
            insert into bookmarks(bookmark_id,business_id,parent_id,kind,title,url,sort_order) values (1,1,null,'folder','Government',null,0),(2,1,1,'entry','IRS','https://irs.gov',0),(3,1,null,'entry','Bank','https://bank.example.com',1),(4,1,1,'folder','State',null,1),(5,1,4,'entry','Portal','https://state.example.gov',0);
            insert into meeting_minutes(minutes_id,business_id,subtitle,meeting_date,location,quorum_present,attendees_json,attendees_detail_json,guests_json,notes_md,votes_json,action_items_json,file_path,created_at,updated_at) values (4,1,'Board sync','2026-06-14','Office',1,'["Dana"]','[{"name":"Dana","boardMember":true,"title":"President"}]','[]','- budget ok','[{"motion":"Approve","result":"passed","inFavor":["Dana"]}]','[{"description":"Send it","owner":"Dana","due":"2026-07-01"}]','Meeting_Minutes/26_06_14_Board_sync.json','2026-06-14 10:00:00','2026-06-14 10:00:00');
            insert into ai_conversations(conversation_id,business_id,title,created_at,updated_at) values (5,1,'What is my EIN?','2026-06-01 10:00:00','2026-06-01 10:00:00');
            insert into ai_messages(message_id,conversation_id,role,content,tool_calls_json) values (1,5,'user','What is my EIN?',null),(2,5,'assistant','12-3456789','[{"name":"get_business_info","args":{"section":"company"},"result":"{}"}]');
            insert into logins(login_id,business_id,description,url,secret,created_at,updated_at) values (1,1,'Bank sign-in','https://bank.example.com','  hunter2 keeps its spaces ','2026-01-01 00:00:00','2026-01-01 00:00:00');
            insert into project_lists(list_id,business_id,title,sort_order) values (1,1,'Year end',0);
            insert into project_list_items(item_id,list_id,business_id,parent_id,text,is_done,sort_order) values (1,1,1,null,'Second',0,1),(2,1,1,null,'First',1,0);
            insert into resource_feature_visibility(business_id,feature_key,enabled) values (1,'images',0);
            insert into invoices(invoice_id,business_id,invoice_number,customer_name,issue_date,due_date,status,subtotal_cents,tax_cents,total_cents) values (1,1,'1001','Marlow & Co','2026-06-01','2026-07-01','sent',100000,8250,108250);
            insert into invoice_line_items(item_id,invoice_id,sort_order,description,quantity,unit_price_cents,total_cents) values (1,1,0,'Design',2,50000,100000);
            insert into contacts(contact_id,business_id,name,phone,created_at,updated_at) values (1,2,'Jane Doe','555-0100','2026-01-01 00:00:00','2026-01-01 00:00:00');
            insert into business_compliance_events(event_id,business_id,title,due_date,recurrence) values (1,1,'Annual report','2027-04-15','annual');
            insert into users(user_id,login_name,password_hash) values (1,'someone','not-a-real-hash');
            """
        let loaded = try run("/usr/bin/sqlite3", [db, rows])
        XCTAssertEqual(loaded.status, 0, loaded.said)
        try put("Ask about the home office.", at: "data_store/Acme_LLC/Notes/2026/05/call.md")
        try put("EIN!", at: "data_store/Acme_LLC/Documents/EIN/EIN_Letter.txt")
        try put("the web version's guide", at: "data_store/Acme_LLC/README.txt")
        try put(#"{"minutesId":99,"meetingDate":"2020-01-01"}"#, at: "data_store/Acme_LLC/Meeting_Minutes/20_01_01_left_behind.json")
        try put("a receipt", at: "data_store/Acme_LLC/Financials/2026/receipts/05/21/Pinecrest_1267/receipt.txt")
        try put("picture", at: "data_store/images/app-Business_Management.png")
        try put("my_business_manager data", at: "data_store/README.txt")
        try put("the treasurer reported", at: "ai_vault/Acme_LLC/report.txt")
        try put("""
            {"port": 39999, "database": {"engine": "sqlite", "sqlite": {"filename": "./mbm.db"}}, "dataStore": {"path": "./data_store"},
             "appearance": {"theme": "dark", "app": {"backgroundColor": "#0056d6", "backgroundImage": "app-Business_Management.png", "surfaceOpacity": 0.8}},
             "auth": {"sessionSecret": "not-a-real-secret"},
             "ai": {"enabled": true, "provider": {"baseUrl": "http://localhost:1234/v1", "apiKey": "sk-FAKE-KEY-FOR-THE-TEST", "model": "local-model"}, "chatLayout": "dialog"},
             "aiVault": {"path": "./ai_vault"}, "aiWeb": {"enabled": true, "provider": "duckduckgo"}}
            """, at: "config.json")
    }

    func testEverythingComesOverAndTheOldFolderIsNotTouched() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        let before = everyFile(in: old)
        let ran = try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", old.path, new.path])
        XCTAssertEqual(ran.status, 0, ran.said)
        XCTAssertTrue(ran.said.contains("Finished. Everything in the old database was written and counted"), ran.said)
        XCTAssertEqual(everyFile(in: old), before, "the old folder was changed")

        // the key and the web version's secrets are nowhere in the new folder
        for (path, data) in everyFile(in: new) {
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertFalse(text.contains("sk-FAKE-KEY"), "the AI key was written to \(path)")
            XCTAssertFalse(text.contains("not-a-real-secret") || text.contains("not-a-real-hash"), "a sign-in secret was written to \(path)")
        }

        // the Mac app takes the folder as its own, with both resources
        XCTAssertEqual(DataStore.kind(of: new), .dataStore)
        let store = try DataStore.open(new)
        let resources = try store.loadResources()
        XCTAssertEqual(resources.map(\.name), ["Acme LLC", "Household"])
        XCTAssertEqual(resources.map(\.type), [.business, .personal])
        let settings = store.loadSettings()
        XCTAssertEqual(settings.theme, .dark)
        XCTAssertEqual(settings.backgroundColor, "#0056D6")
        XCTAssertEqual(settings.backgroundImage, "app-Business_Management.png")
        XCTAssertNotNil(store.image(named: "app-Business_Management.png").flatMap { try? Data(contentsOf: $0) })
        XCTAssertTrue(settings.ai.enabled)
        XCTAssertEqual(settings.ai.baseURL, "http://localhost:1234/v1")
        XCTAssertEqual(settings.ai.model, "local-model")
        XCTAssertFalse(settings.ai.beside)
        XCTAssertTrue(settings.ai.internet)
        XCTAssertEqual(settings.ai.vaultPath, "", "a vault inside the old folder is copied, not pointed at")
        XCTAssertEqual(try String(contentsOf: store.vaultFolder(of: resources[0]).appendingPathComponent("report.txt"), encoding: .utf8), "the treasurer reported")

        let f = ResourceStore(store, resources[0])
        let note = try XCTUnwrap(f.notes().first)
        XCTAssertEqual(note.title, "Call with the CPA")
        XCTAssertEqual(note.tags, ["tax", "year-end"])
        XCTAssertEqual(note.createdAt, "2026-05-01 10:00:00")
        XCTAssertEqual(f.body(of: note), "Ask about the home office.")
        let doc = try XCTUnwrap(f.documents().first)
        XCTAssertEqual(doc.id, 7)
        XCTAssertEqual(doc.tags, ["formation", "irs"])
        XCTAssertEqual(try String(contentsOf: f.url(doc.filePath), encoding: .utf8), "EIN!")
        let txns = try f.transactions()
        XCTAssertEqual(txns.map(\.amountCents).sorted(), [-4200, 125050])
        XCTAssertEqual(try f.balance(), 120850)
        XCTAssertEqual(f.receipts(of: try XCTUnwrap(txns.first { $0.id == 1 })).count, 1)
        let company = try XCTUnwrap(f.infoRecord(InfoRegistry.section("company", for: .business)!))
        XCTAssertEqual(company["ein"]?.string, "12-3456789")
        XCTAssertNil(try f.infoRecord(InfoRegistry.section("registered-agent", for: .business)!), "an empty single section stays empty")
        let trip = try XCTUnwrap(f.trips().first)
        XCTAssertEqual(trip.miles, 12.5)
        XCTAssertEqual(try f.rows("BusinessInfo/mileage.json").first?["deductible_rate"]?.double, 0.725, "72.5 cents a mile is kept as dollars, not rounded")
        XCTAssertEqual(try f.rows("BusinessInfo/owners.json").first?["is_board_member"]?.bool, true)
        // bookmarks: the tree is put together from the flat list, three levels deep
        let tree = try f.bookmarks()
        XCTAssertEqual(tree.map(\.title), ["Government", "Bank"])
        XCTAssertEqual(tree[0].children.map(\.title), ["IRS", "State"])
        XCTAssertEqual(tree[0].children[1].children.map(\.title), ["Portal"])
        XCTAssertEqual(tree[0].entryCount, 2)
        // minutes: made again from the database; one a deleted meeting left behind does not come back
        let minutes = try f.minutes()
        XCTAssertEqual(minutes.map(\.id), [4])
        XCTAssertEqual(minutes[0].attendeeDetails.first?.title, "President")
        XCTAssertEqual(minutes[0].quorumPresent, true)
        XCTAssertEqual(minutes[0].votes.first?.inFavor, ["Dana"])
        XCTAssertEqual(minutes[0].actionItems.first?.due, "2026-07-01")
        // the chat, with what was said (the web version kept that only in its database)
        XCTAssertEqual(try f.conversations().map(\.title), ["What is my EIN?"])
        let said = try f.messages(ofConversation: 5)
        XCTAssertEqual(said.map(\.content), ["What is my EIN?", "12-3456789"])
        XCTAssertEqual(said[1].tools.first?.name, "get_business_info")
        XCTAssertEqual(try f.createConversation().id, 6)
        XCTAssertEqual(try f.logins().first?.secret, "  hunter2 keeps its spaces ")
        let list = try XCTUnwrap(f.checklists().first)
        XCTAssertEqual(try f.items(ofList: list.id).map(\.text), ["First", "Second"], "the order the web version's database kept")
        XCTAssertEqual(try f.items(ofList: list.id).map(\.done), [true, false])
        XCTAssertEqual(store.disabledFeatures(of: resources[0]), ["images"])
        let invoice = try XCTUnwrap(f.invoices().first)
        XCTAssertEqual(invoice.totalCents, 108250)
        XCTAssertEqual(try f.lineItems(of: invoice.id).first?.unitPriceCents, 50000)
        XCTAssertTrue(f.reminders(to: "2027-12-31", today: "2026-12-25").contains { $0.title == "Annual report" })
        XCTAssertEqual(try ResourceStore(store, resources[1]).contacts().map(\.name), ["Jane Doe"])
        // the web version's own guide is not carried into a resource's folder
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.url("README.txt").path))
        // only this Mac's user may read what came over
        let mode = (try FileManager.default.attributesOfItem(atPath: f.url("login_data.json").path)[.posixPermissions] as? Int) ?? 0
        XCTAssertEqual(mode & 0o077, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.appendingPathComponent("IMPORT_REPORT.txt").path))
    }

    func testItNeverWritesIntoAFolderThatHoldsAnythingOrIntoTheOldFolder() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        let before = everyFile(in: old)
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: new.appendingPathComponent("something.txt"))
        let full = try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", old.path, new.path])
        XCTAssertNotEqual(full.status, 0)
        XCTAssertTrue(full.said.contains("already has things in it"), full.said)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: new.path), ["something.txt"])
        let inside = try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", old.path, old.appendingPathComponent("new data").path])
        XCTAssertNotEqual(inside.status, 0)
        XCTAssertTrue(inside.said.contains("can't be inside the old folder"), inside.said)
        let notOne = try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", top.path, top.appendingPathComponent("x").path])
        XCTAssertNotEqual(notOne.status, 0)
        XCTAssertTrue(notOne.said.contains("has no config.json"), notOne.said)
        XCTAssertEqual(everyFile(in: old), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: top.appendingPathComponent("x").path))
    }

    /// For a rehearsal by hand: `MBM_IMPORTED=<a folder the script made> swift test --filter Imported` opens the
    /// folder and reads every page of every resource, saying only how many of each it found.
    func testAnImportedFolderReadsEverywhere() throws {
        guard let path = ProcessInfo.processInfo.environment["MBM_IMPORTED"], !path.isEmpty else { throw XCTSkip("no folder named in MBM_IMPORTED") }
        let store = try DataStore.open(URL(fileURLWithPath: path))
        let resources = try store.loadResources()
        XCTAssertFalse(resources.isEmpty)
        for (i, r) in resources.enumerated() {
            let f = ResourceStore(store, r)
            var counts: [String] = []
            func count(_ name: String, _ read: () throws -> Int) { do { counts.append("\(name) \(try read())") } catch { XCTFail("resource \(i + 1), \(name): \(error)") } }
            count("notes") { let all = try f.notes(); for n in all { XCTAssertTrue(FileManager.default.fileExists(atPath: f.url(n.filePath).path), "a note's file is missing") }; return all.count }
            count("lists") { try f.checklists().count }
            count("documents") { let all = try f.documents(); for d in all { XCTAssertTrue(FileManager.default.fileExists(atPath: f.url(d.filePath).path), "a document's file is missing") }; return all.count }
            count("pictures") { let all = try f.pictures(); for p in all { XCTAssertTrue(FileManager.default.fileExists(atPath: f.url(p.filePath).path), "a picture's file is missing") }; return all.count }
            count("minutes") { try f.minutes().count }
            count("transactions") { try f.transactions().count }
            count("invoices") { try f.invoices().count }
            count("bills") { try f.bills().count }
            count("budget lines") { try f.rows(ResourceStore.budgetFile).count }
            count("contacts") { try f.contacts().count }
            count("catalog") { try f.catalog().count }
            count("bookmarks") { Bookmarks.flat(try f.bookmarks()).count }
            count("logins") { try f.logins().count }
            count("events") { try f.events().count }
            count("chats") { let all = try f.conversations(); for c in all { _ = try f.messages(ofConversation: c.id) }; return all.count }
            count("logos") { let all = try f.infoFiles(.logos); for l in all { XCTAssertTrue(FileManager.default.fileExists(atPath: f.url(l.filePath).path), "a logo's file is missing") }; return all.count }
            count("info entries") {
                var n = 0
                for section in InfoRegistry.sections(for: r.type) { n += section.isSingleton ? (try f.infoRecord(section) == nil ? 0 : 1) : try f.infoRows(section).count }
                return n
            }
            count("reminders") { f.reminders(to: "2099-12-31").count }
            count("things search can find") { f.searchEntries().count }
            print("IMPORTED resource \(i + 1) (\(r.type.rawValue)): " + counts.joined(separator: ", "))
        }
    }

    func testAVaultKeptElsewhereIsPointedAtAndATableItDoesNotKnowIsSaid() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        let elsewhere = top.appendingPathComponent("My_Vault")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let config = try String(contentsOf: old.appendingPathComponent("config.json"), encoding: .utf8).replacingOccurrences(of: "./ai_vault", with: elsewhere.path)
        try Data(config.utf8).write(to: old.appendingPathComponent("config.json"))
        XCTAssertEqual(try run("/usr/bin/sqlite3", [old.appendingPathComponent("mbm.db").path, "create table something_new(id integer, business_id integer); insert into something_new values (1, 1);"]).status, 0)
        let ran = try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", old.path, new.path])
        XCTAssertEqual(ran.status, 3, "a table that was not brought over is not passed off as success")
        XCTAssertTrue(ran.said.contains("\"something_new\" (1 rows). It was NOT brought over."), ran.said)
        let store = try DataStore.open(new)
        XCTAssertEqual(store.loadSettings().ai.vaultPath, elsewhere.path)
        XCTAssertEqual(store.vaultRoot().lastPathComponent, "My_Vault")
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.appendingPathComponent("AI_Vault").path))
    }

    private var db: String { old.appendingPathComponent("mbm.db").path }
    private func importNow() throws -> (status: Int32, said: String) { try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", old.path, new.path]) }

    /// The review of December 26, 2026: a number is never given twice after an import either.
    func testTheHighestNumbersEverGivenComeOverSoThatNoneIsGivenAgain() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        // the web version once had transaction 40 (a paid invoice still names it) and deleted it; and every
        // other table had given numbers up to 100
        let more = """
            insert into ledger_transactions(txn_id,business_id,txn_date,txn_year,txn_type,counterparty,amount_cents,created_at,updated_at) values (40,1,'2026-06-01',2026,'Income','Gone',100,'2026-06-01 00:00:00','2026-06-01 00:00:00');
            delete from ledger_transactions where txn_id = 40;
            update invoices set ledger_txn_id = 40, status = 'paid' where invoice_id = 1;
            update sqlite_sequence set seq = 100 where name <> 'ledger_transactions';
            insert into sqlite_sequence(name, seq) select name, 100 from sqlite_master where type = 'table' and sql like '%AUTOINCREMENT%' and name not in (select name from sqlite_sequence);
            """
        let loaded = try run("/usr/bin/sqlite3", [db, more])
        XCTAssertEqual(loaded.status, 0, loaded.said)
        let ran = try importNow()
        XCTAssertEqual(ran.status, 0, ran.said)
        let store = try DataStore.open(new)
        let acme = try XCTUnwrap(store.loadResources().first { $0.name == "Acme LLC" })
        let files = ResourceStore(store, acme)
        let ids = try XCTUnwrap(JSON.parse(Data(contentsOf: files.url(ResourceStore.idsFile))).object)
        XCTAssertEqual(ids["ledger_transactions"]?.int, 40)
        let added = try files.addTransaction(date: "2026-12-26", type: "Expense", counterparty: "New", amount: 500)
        XCTAssertEqual(added.id, 41, "it was given 2: the next free number in the file, and the number a paid invoice could still name")
        // every counter the Mac app keeps is there under the Mac app's own name for it
        var wanted = ["notes", "bookmarks", "meeting_minutes", "lists", "list_items", "images", "documents", "contacts", "logins", "invoices", "invoice_payments", "invoice_line_items", "bills",
                      "calendar_events", "budget_entries", "ai_conversations", "products_services", "property_values", "recurring_invoices", "recurring_bills",
                      InfoFileKind.logos.table, InfoFileKind.resumes.table, FolderKind.documents.table, FolderKind.images.table, FolderKind.minutes.table, FolderKind.contacts.table, FolderKind.logins.table,
                      CategoryKind.documents.table, CategoryKind.ledger.table, CategoryKind.contacts.table]
        for type in ResourceType.allCases { for section in InfoRegistry.sections(for: type) where !section.isSingleton { wanted.append("info_\(section.name)") } }
        for key in Set(wanted).sorted() { XCTAssertEqual(ids[key]?.int, 100, "\(key) is not in next_ids.json under that name") }
        XCTAssertEqual(try files.createNote(title: "After the import", body: "x").id, 101)
        XCTAssertEqual(try files.createChecklist(title: "After").id, 101)
        // the other resource has them too
        let home = ResourceStore(store, try XCTUnwrap(store.loadResources().first { $0.name == "Household" }))
        XCTAssertEqual(try home.addTransaction(date: "2026-12-26", type: "Expense", counterparty: "New", amount: 500).id, 41)
    }

    func testARunThatStopsHalfWaySaysSoAndLeavesAFolderTheAppRefuses() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        // one file of the old data_store that can't be read
        let locked = old.appendingPathComponent("data_store/Acme_LLC/Documents/EIN/EIN_Letter.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }
        try XCTSkipIf(FileManager.default.isReadableFile(atPath: locked.path), "this user can read any file (root)")
        let ran = try importNow()
        XCTAssertNotEqual(ran.status, 0)
        XCTAssertNotEqual(ran.status, 3)
        XCTAssertTrue(ran.said.contains("Stopped before the end"), ran.said)
        XCTAssertTrue(ran.said.contains("NOT complete"), ran.said)
        XCTAssertTrue(ran.said.contains("Nothing was changed in the old folder."), ran.said)
        XCTAssertFalse(ran.said.contains("Finished"), ran.said)
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.appendingPathComponent("resources.json").path), "the list of resources is written last")
        XCTAssertNotEqual(DataStore.kind(of: new), .dataStore, "the Mac app would have opened it and shown the businesses, empty")
        XCTAssertThrowsError(try DataStore.open(new))
    }

    func testAnApostropheAnArchivedResourceAndAKindOfItsOwnAllComeOverAndAreSaid() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        let more = """
            insert into businesses(business_id,name,slug,dir_name,type,created_at,archived_at) values (3,'O''Brien LLC','obrien-llc','O''Brien_LLC','business','2026-03-02 03:04:05',null),(4,'Old Venture','old-venture','Old_Venture','business','2025-01-01 00:00:00','2026-01-01 00:00:00');
            insert into notes(note_id,business_id,title,slug,year,month,file_path,byte_size,tags,created_at,updated_at) values (9,3,'It''s here','its-here',2026,6,'Notes/2026/06/its.md',5,'','2026-06-01 10:00:00','2026-06-01 10:00:00');
            insert into ledger_transactions(txn_id,business_id,txn_date,txn_year,txn_type,counterparty,amount_cents,receipts_dir,created_at,updated_at) values (8,3,'2026-06-02',2026,'Owner Draw','Sean',-50000,'','2026-06-02 00:00:00','2026-06-02 00:00:00');
            """
        let loaded = try run("/usr/bin/sqlite3", [db, more])
        XCTAssertEqual(loaded.status, 0, loaded.said)
        try put("words", at: "data_store/O'Brien_LLC/Notes/2026/06/its.md")
        try put("kept", at: "data_store/Old_Venture/Documents/Other/kept.txt")
        let ran = try importNow()
        XCTAssertEqual(ran.status, 3, "a kind of transaction the Mac app does not have is something to look at: \(ran.said)")
        XCTAssertTrue(ran.said.contains("transactions of a kind the Mac app does not have: Owner Draw (1)"), ran.said)
        XCTAssertTrue(ran.said.contains("1 resource(s) were archived in the web version"), ran.said)
        XCTAssertFalse(ran.said.contains("left out"), ran.said)
        let store = try DataStore.open(new)
        let all = try store.loadResources()
        XCTAssertEqual(all.map(\.name).sorted(), ["Acme LLC", "Household", "O'Brien LLC", "Old Venture"])
        XCTAssertTrue(all.allSatisfy { $0.archivedAt == nil }, "the Mac app has no archive: an archived resource would be shown nowhere")
        let sean = ResourceStore(store, try XCTUnwrap(all.first { $0.name == "O'Brien LLC" }))
        XCTAssertEqual(sean.resource.dirName, "O'Brien_LLC")
        let note = try XCTUnwrap(sean.notes().first)
        XCTAssertEqual(note.title, "It's here")
        XCTAssertEqual(try sean.readBody(of: note), "words")
        // the transaction with an empty receipts folder name: deleting it takes nothing else along
        let draw = try XCTUnwrap(sean.transactions().first)
        XCTAssertNil(draw.receiptsDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.appendingPathComponent("Old_Venture/Documents/Other/kept.txt").path))
    }

    /// The last group of the review of December 26, 2026: the chat messages are counted like every other table,
    /// and the old table of show / hide choices is explained, not just named.
    func testChatMessagesAreComparedAndTheOldSectionChoicesAreExplained() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        let more = """
            create table if not exists business_info_section_visibility (business_id integer not null, section_name text not null, enabled integer not null default 1, updated_at text, primary key (business_id, section_name));
            insert or replace into business_info_section_visibility(business_id, section_name, enabled) values (1, 'vehicles', 0), (1, 'domains', 1), (2, 'pets', 0);
            """
        let loaded = try run("/usr/bin/sqlite3", [db, more])
        XCTAssertEqual(loaded.status, 0, loaded.said)
        let ran = try importNow()
        XCTAssertEqual(ran.status, 0, ran.said)
        XCTAssertTrue(ran.said.contains("show / hide choices for single sections of the Info page (3)"), ran.said)
        XCTAssertTrue(ran.said.contains("the web version itself no longer used"), ran.said)
        XCTAssertFalse(ran.said.contains("\"business_info_section_visibility\""), "the table's own name means nothing to the person: \(ran.said)")
        XCTAssertFalse(ran.said.contains("Chat messages: the database has"), "every message was written, so nothing is said to be missing: \(ran.said)")
        XCTAssertTrue(ran.said.contains("AI/conversations (what was said)"), ran.said)
        // what was written is what the database had, message for message
        let store = try DataStore.open(new)
        var written = 0
        for resource in try store.loadResources() {
            let f = ResourceStore(store, resource)
            for chat in try f.conversations() { written += try f.messages(ofConversation: chat.id).count }
        }
        let had = try run("/usr/bin/sqlite3", [db, "select count(*) from ai_messages"]).said.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(String(written), had)
        XCTAssertGreaterThan(written, 0)
        // the script holds the comparison (a write that came up short is something to look at, exit 3)
        let script = try String(contentsOf: ImportScriptTests.script, encoding: .utf8)
        XCTAssertTrue(script.contains("Chat messages: the database has $N, $GOT were written"))
        XCTAssertFalse(script.contains("can't be edited until their kind is changed"), "no longer true since 1.1.0")
    }

    func testTheNewFolderCannotBeInsideAnOldDataStoreKeptSomewhereElse() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: ImportScriptTests.script.path), "the script is not beside the tests")
        try makeOldFolder()
        let elsewhere = top.appendingPathComponent("Old Store Elsewhere")
        try FileManager.default.moveItem(at: old.appendingPathComponent("data_store"), to: elsewhere)
        let config = try String(contentsOf: old.appendingPathComponent("config.json"), encoding: .utf8).replacingOccurrences(of: "./data_store", with: elsewhere.path)
        try Data(config.utf8).write(to: old.appendingPathComponent("config.json"))
        let before = everyFile(in: elsewhere)
        let inside = elsewhere.appendingPathComponent("New")
        let ran = try run("/bin/bash", [ImportScriptTests.script.path, "--no-key", old.path, inside.path])
        XCTAssertEqual(ran.status, 1, ran.said)
        XCTAssertTrue(ran.said.contains("can't be inside the old data_store folder"), ran.said)
        XCTAssertEqual(everyFile(in: elsewhere), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: inside.path))
    }
}
