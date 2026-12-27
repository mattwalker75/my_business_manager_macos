import XCTest
@testable import MyBusinessManagerCore

/// The last group of bugs from the review of December 26, 2026, the part that lives in the core: storage (A9,
/// A11, A-a to A-e) and the 1099 line (W3). Version 1.1.0. (A-f and W4 are in ImportScriptTests; A7 and the
/// wording in the app's tests.)
final class StorageGroupTests: XCTestCase {
    private func list(_ b: Bench) throws -> [JSONValue] { try XCTUnwrap(JSON.parse(Data(contentsOf: b.root.appendingPathComponent("resources.json"))).array) }
    private func setList(_ b: Bench, _ lines: [JSONValue]) throws { try JSON.data(.array(lines)).write(to: b.root.appendingPathComponent("resources.json")) }

    // MARK: A9

    func testTheListOfResourcesKeepsWhatTheAppDoesNotKnowAndCannotRead() throws {
        let b = try Bench()
        var lines = try list(b)
        var first = try XCTUnwrap(lines[0].object)
        first["colour"] = .string("teal")                       // a key the app does not use
        lines[0] = .object(first)
        // a line the app can't read: its number became text in a hand edit. Its folder is there.
        lines.append(.object([("business_id", .string("7")), ("name", .string("Hand Edited LLC")), ("dir_name", .string("Hand_Edited_LLC")), ("type", .string("business"))]))
        try setList(b, lines)
        try FileManager.default.createDirectory(at: b.root.appendingPathComponent("Hand_Edited_LLC"), withIntermediateDirectories: true)
        XCTAssertEqual(try b.store.loadResources().map(\.name), ["Acme LLC"], "the line that can't be read is not shown")
        XCTAssertEqual(b.store.unreadableResourceLines(), 1)
        // add, rename, delete: the line is still there afterwards, word for word, and so is the key
        let made = try b.store.createResource(name: "Second LLC", type: .project)
        XCTAssertEqual(made.id, 8, "the number of the line that can't be read is taken too")
        try b.store.renameResource(id: b.files.resource.id, to: "Acme Holdings LLC")
        try b.store.deleteResource(id: made.id)
        let after = try list(b)
        XCTAssertEqual(after.count, 2)
        XCTAssertEqual(after[0]["name"]?.string, "Acme Holdings LLC")
        XCTAssertEqual(after[0]["dir_name"]?.string, "Acme_Holdings_LLC")
        XCTAssertEqual(after[0]["colour"]?.string, "teal", "a key the app does not use was dropped at the next add, rename or delete")
        XCTAssertEqual(after[1], lines[1], "the line the app can't read was gone from the list, and its resource with it")
        XCTAssertEqual(b.store.unreadableResourceLines(), 1)
        // a name that is that line's folder is still refused
        XCTAssertNotNil(b.store.nameProblem("Hand Edited LLC"))
        // a list that is damaged as a whole is never written over
        try Data("[{\"business_id\": 1,".utf8).write(to: b.root.appendingPathComponent("resources.json"))
        XCTAssertThrowsError(try b.store.createResource(name: "Third", type: .business))
        XCTAssertEqual(try String(contentsOf: b.root.appendingPathComponent("resources.json"), encoding: .utf8), "[{\"business_id\": 1,")
    }

    // MARK: A11

    func testAnArchivedResourceCanBeBroughtBack() throws {
        let b = try Bench()
        var lines = try list(b)
        var line = try XCTUnwrap(lines[0].object)
        line["archived_at"] = .string("2026-01-05 10:00:00")    // as a data folder from elsewhere has it
        lines[0] = .object(line)
        try setList(b, lines)
        XCTAssertNotNil(try b.store.loadResources().first?.archivedAt)
        XCTAssertNotNil(b.store.nameProblem("Acme LLC"), "its name stays taken while it is shown nowhere")
        try b.store.unarchiveResource(id: b.files.resource.id)
        let back = try XCTUnwrap(try b.store.loadResources().first)
        XCTAssertNil(back.archivedAt)
        XCTAssertEqual(try list(b)[0]["archived_at"], .null)
        XCTAssertEqual(back.name, "Acme LLC")
        XCTAssertThrowsError(try b.store.unarchiveResource(id: 99))
    }

    // MARK: A-a

    func testHalfWrittenFilesLeftByACrashAreSweptAndNothingElseIs() throws {
        for (name, isOne) in [(".notes.json.tmp-4242-99887766", true), (".a.tmp-1-2", true), (".x.pdf.tmp-12-0", true),
                              ("notes.json", false), (".DS_Store", false), (".thumb.jpg", false), (".notes.json.tmp-4242", false), (".notes.json.tmp-a-1", false),
                              ("notes.json.tmp-1-2", false), (".tmp-1-2", false), (".notes.json.tmp-1-2-3", false), (".notes.json.importing", false), (".x.tmp--1", false)] {
            XCTAssertEqual(AtomicFile.isLeftover(name), isOne, name)
        }
        let b = try Bench()
        try b.files.createNote(title: "Kept", body: "words")
        let old = b.files.url("Notes/.notes.json.tmp-4242-1"), fresh = b.files.url("Notes/.notes.json.tmp-4242-2"), deep = b.files.url("Documents/General/.lease.pdf.tmp-7-7")
        try FileManager.default.createDirectory(at: deep.deletingLastPathComponent(), withIntermediateDirectories: true)
        for url in [old, fresh, deep] { try Data("half".utf8).write(to: url) }
        let longAgo = Date().addingTimeInterval(-3 * 86_400)
        for url in [old, deep] { try FileManager.default.setAttributes([.modificationDate: longAgo], ofItemAtPath: url.path) }
        let before = try FileManager.default.subpathsOfDirectory(atPath: b.root.path).filter { !AtomicFile.isLeftover(($0 as NSString).lastPathComponent) }.sorted()
        XCTAssertEqual(AtomicFile.sweep(b.root), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: deep.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path), "one written a moment ago may be a save going on right now")
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: b.root.path).filter { !AtomicFile.isLeftover(($0 as NSString).lastPathComponent) }.sorted(), before, "nothing else is touched")
        // a backup does not carry them, whatever their age
        let out = scratchFolder("out")
        defer { try? FileManager.default.removeItem(at: out) }
        try b.files.backup(to: out.appendingPathComponent("one.zip"))
        try b.store.backupEverything(to: out.appendingPathComponent("all.zip"))
        for zip in ["one.zip", "all.zip"] {
            let names = Zip.names(of: out.appendingPathComponent(zip))
            XCTAssertFalse(names.contains { AtomicFile.isLeftover(($0 as NSString).lastPathComponent) }, zip)
            XCTAssertTrue(names.contains { $0.hasSuffix("Notes/notes.json") }, zip)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path), "the backup is made from a copy: the folder in use is only read")
        // a file is still written whole, with its mode, and leaves nothing beside it
        let file = b.files.url("Notes/check.json")
        try AtomicFile.write(Data("{}".utf8), to: file, mode: 0o600)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "{}")
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int), 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).filter { AtomicFile.isLeftover($0) }, [".notes.json.tmp-4242-2"])
    }

    // MARK: A-b

    func testADocumentIsNotCopiedInWhenTheListCannotBeRead() throws {
        let b = try Bench()
        try b.files.addDocument(from: b.file("first.txt"), category: "General")
        let listFile = b.files.url(ResourceStore.documentsFile)
        let good = try Data(contentsOf: listFile)
        try Data("[{ damaged".utf8).write(to: listFile)
        let before = try FileManager.default.contentsOfDirectory(atPath: b.files.url("Documents/General").path).sorted()
        for _ in 0..<3 { XCTAssertThrowsError(try b.files.addDocument(from: b.file("lease.pdf"), category: "General")) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: b.files.url("Documents/General").path).sorted(), before, "every try left another stray copy (lease.pdf, lease_1.pdf, …)")
        XCTAssertEqual(try String(contentsOf: listFile, encoding: .utf8), "[{ damaged", "and the damaged list is not written over")
        // put right, it works as before
        try good.write(to: listFile)
        XCTAssertEqual(try b.files.addDocument(from: b.file("lease.pdf"), category: "General").filePath, "Documents/General/lease.pdf")
        // no number can be taken (the counters can't be read): the copy just made is not left behind
        try Data("not json".utf8).write(to: b.files.url(ResourceStore.idsFile))
        XCTAssertThrowsError(try b.files.addDocument(from: b.file("deed.pdf"), category: "General"))
        XCTAssertFalse(b.exists("Documents/General/deed.pdf"))
    }

    // MARK: A-c

    func testDeletingAListNeverLeavesTheListThereWithItsItemsGone() throws {
        let b = try Bench()
        let keep = try b.files.createChecklist(title: "Keep"), go = try b.files.createChecklist(title: "Go")
        try b.files.addItem(toList: keep.id, text: "stays")
        try b.files.addItem(toList: go.id, text: "one")
        try b.files.addItem(toList: go.id, text: "two")
        // the items file can't be written (it is a folder now): the second write fails
        let items = b.files.url(ResourceStore.listItemsFile)
        let held = try Data(contentsOf: items)
        try FileManager.default.removeItem(at: items)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        XCTAssertThrowsError(try b.files.deleteChecklist(id: go.id))
        try FileManager.default.removeItem(at: items)
        try held.write(to: items)
        // (reading a folder as the items file fails first, so nothing at all was changed: both lists are whole)
        XCTAssertEqual(try b.files.checklists().map(\.title).sorted(), ["Go", "Keep"])
        XCTAssertEqual(try b.files.items(ofList: go.id).count, 2)
        // the order of the two writes: the list first. Items of a list that is gone are cleared along the way.
        var rows = try b.files.rows(ResourceStore.listItemsFile)
        rows.append(JSONObject([("item_id", .int(900)), ("list_id", .int(77)), ("parent_id", .null), ("text", .string("of a list that is gone")), ("is_done", .bool(false)), ("sort_order", .int(0))]))
        try b.files.write(rows, to: ResourceStore.listItemsFile)
        try b.files.deleteChecklist(id: go.id)
        XCTAssertEqual(try b.files.checklists().map(\.title), ["Keep"])
        XCTAssertEqual(try b.files.rows(ResourceStore.listItemsFile).compactMap { $0["text"]?.string }, ["stays"], "the deleted list's items go, and so do items no list owns")
    }

    // MARK: A-d

    func testACategoryCannotBeAFolderAboveAndANameThatIsTooLongForAFolderIsSaidWhileItIsTyped() throws {
        let b = try Bench()
        for bad in ["..", ".", ".hidden", " .. ", String(repeating: "é", count: 150), "a/b", "a\\b", ""] {
            XCTAssertThrowsError(try b.files.addCategory(.documents, name: bad), bad)
        }
        XCTAssertNoThrow(try b.files.addCategory(.documents, name: "Tax returns 2026"))
        XCTAssertNoThrow(try b.files.addCategory(.documents, name: "v1.2 drafts"))
        // a resource's name: 200 characters pass the count, but not every 200 characters fit a folder's name
        XCTAssertNil(b.store.nameProblem(String(repeating: "a", count: 200)))
        XCTAssertNotNil(b.store.nameProblem(String(repeating: "a", count: 201)))
        let chinese = String(repeating: "商", count: 100)                    // 100 characters, 300 bytes
        XCTAssertTrue(b.store.nameProblem(chinese)?.contains("too long for a folder") ?? false, "it passed while typing and failed when the folder was made")
        XCTAssertThrowsError(try b.store.createResource(name: chinese, type: .business))
        XCTAssertNil(b.store.nameProblem(String(repeating: "商", count: 80)))
        XCTAssertNoThrow(try b.store.createResource(name: String(repeating: "商", count: 80), type: .business))
    }

    // MARK: A-e

    func testTheFileReaderRefusesWhatItCouldNotKeepExactly() throws {
        // the same key twice in one entry: only one could be kept
        XCTAssertThrowsError(try JSON.parse(#"{"amount": 1, "amount": 2}"#)) { XCTAssertTrue("\($0)".contains("there twice"), "\($0)") }
        XCTAssertThrowsError(try JSON.parse("[{\"a\": 1},\n {\"b\": {\"c\": 1, \"c\": 1}}]")) { XCTAssertTrue("\($0)".contains("Line 2"), "\($0)") }
        XCTAssertNoThrow(try JSON.parse(#"[{"a": 1}, {"a": 2}]"#), "the same key in two entries is as it should be")
        // a whole number too large is not turned into a decimal with its last digits lost
        XCTAssertEqual(try JSON.parse("9223372036854775807"), .int(Int.max))
        XCTAssertEqual(try JSON.parse("-9223372036854775808"), .int(Int.min))
        XCTAssertThrowsError(try JSON.parse("9223372036854775808")) { XCTAssertTrue("\($0)".contains("too large"), "\($0)") }
        XCTAssertThrowsError(try JSON.parse(#"{"id": 123456789012345678901234567890}"#))
        XCTAssertEqual(try JSON.parse("1e30"), .double(1e30), "a decimal of any size is a decimal")
        // numbers as a file may hold them, and only those
        for (text, value) in [("0", JSONValue.int(0)), ("-0", .int(0)), ("12", .int(12)), ("-7", .int(-7)), ("0.5", .double(0.5)), ("-12.34", .double(-12.34)),
                              ("1e3", .double(1000)), ("1E-2", .double(0.01)), ("2.5e+3", .double(2500)), ("1400.00", .double(1400))] {
            XCTAssertEqual(try JSON.parse(text), value, text)
        }
        for bad in ["1.", ".5", "+1", "007", "-", "1e", "1e+", "--1", "1.2.3", "0x10", "1,000", "- 1", "1.e3", "-.5", "01.5"] {
            XCTAssertThrowsError(try JSON.parse("[\(bad)]"), bad)
        }
        // whatever the app writes, it reads back
        let written = JSON.data(.object([("a", .double(0.1 + 0.2)), ("b", .double(1e21)), ("c", .double(-0.000001)), ("d", .int(Int.max)), ("e", .double(1400)), ("f", .double(12.34))]))
        XCTAssertNoThrow(try JSON.parse(written), String(decoding: written, as: UTF8.self))
        var dice = Dice(31)
        for _ in 0..<20_000 {
            let d = Double(Int64(bitPattern: dice.next() >> 11)) / Double(dice.pick([1, 100, 1000, 1_000_000, 1e12]))
            let back = try JSON.parse(JSON.data(.array([.double(d), .double(-d), .int(Int(truncatingIfNeeded: dice.next()))])))
            XCTAssertEqual(back.array?.count, 3)
        }
    }

    // MARK: W3

    func testThe1099LineGoesByTheYearThePaymentsWereMade() throws {
        XCTAssertEqual(Reports.ten99Line(2024).cents, 60_000)
        XCTAssertEqual(Reports.ten99Line(2025).cents, 60_000)
        XCTAssertEqual(Reports.ten99Line(2026).cents, 200_000)
        XCTAssertEqual(Reports.ten99Line(2027).cents, 210_000, "$2,100 for payments made in 2027")
        XCTAssertTrue([2020, 2025, 2026, 2027].allSatisfy { Reports.ten99Line($0).known })
        // a year the app has no figure for: the last one it knows, and it says so
        XCTAssertEqual(Reports.ten99Line(2028).cents, 210_000)
        XCTAssertFalse(Reports.ten99Line(2028).known)
        let b = try Bench()
        try b.files.addTransaction(date: "2027-03-01", type: "Expense", counterparty: "Just under", amount: 209_999)
        try b.files.addTransaction(date: "2027-03-01", type: "Expense", counterparty: "On the line", amount: 210_000)
        try b.files.addTransaction(date: "2026-03-01", type: "Expense", counterparty: "Last year", amount: 205_000)
        try b.files.addTransaction(date: "2028-03-01", type: "Expense", counterparty: "Later", amount: 500_000)
        let all = try b.files.transactions()
        let y27 = Reports.ten99(all, year: 2027)
        XCTAssertEqual(y27.payees.filter(\.overThreshold).map(\.counterparty), ["On the line"], "$2,050 would be marked under 2026's line and not under 2027's")
        XCTAssertEqual(y27.caution, "")
        XCTAssertEqual(Reports.ten99(all, year: 2026).payees.filter(\.overThreshold).map(\.counterparty), ["Last year"])
        let y28 = Reports.ten99(all, year: 2028)
        XCTAssertFalse(y28.thresholdKnown)
        XCTAssertTrue(y28.caution.contains("2027's line is used for 2028"), y28.caution)
    }

    // MARK: W1

    /// "this personal" is not a thing: a sentence about a resource of the personal kind says "this personal workspace".
    func testNoSentenceSaysThisPersonal() throws {
        XCTAssertEqual(ResourceType.personal.noun, "personal workspace")
        XCTAssertEqual(ResourceType.business.noun, "business")
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sources.path), "the sources are not beside the tests")
        var found: [String] = []
        for case let url as URL in FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) ?? FileManager.DirectoryEnumerator() where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (n, line) in text.components(separatedBy: "\n").enumerated() where line.contains("type.label.lowercased()") || line.contains("Type.label.lowercased()") {
                found.append("\(url.lastPathComponent):\(n + 1)")
            }
        }
        XCTAssertEqual(found, [], "a kind's label in the middle of a sentence reads \"this personal\": use `noun`")
    }

    // MARK: the unzip helper never keeps the app waiting

    /// A file larger than the reader takes: the helper is stopped and the answer is "nothing", every time and at
    /// once. (Stopped politely at the moment it was finishing by itself, it hung for ever, and the app with it.)
    func testAnEntryThatIsTooLargeIsRefusedAtOnceEveryTime() throws {
        let b = try Bench()
        // entries of every size around the limit, so that the stop lands before, during and after the helper's own end
        let folder = scratchFolder("zip")
        defer { try? FileManager.default.removeItem(at: folder) }
        let inside = folder.appendingPathComponent("in", isDirectory: true)
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try Data(repeating: 65, count: 300_000).write(to: inside.appendingPathComponent("large.txt"))
        try Data("small".utf8).write(to: inside.appendingPathComponent("small.txt"))
        let zip = folder.appendingPathComponent("test.zip")
        try Zip.pack(inside, to: zip)
        _ = b
        let started = Date()
        for i in 0..<150 {
            // limits from far under to just under the entry's size
            let most = [1, 100, 65_536, 131_072, 262_144, 299_000, 299_999][i % 7]
            XCTAssertNil(Zip.entry("in/large.txt", of: zip, most: most), "limit \(most)")
        }
        XCTAssertEqual(Zip.entry("in/large.txt", of: zip, most: 300_000)?.count, 300_000, "exactly at the limit it is read")
        XCTAssertEqual(Zip.entry("in/small.txt", of: zip).map { String(decoding: $0, as: UTF8.self) }, "small")
        XCTAssertLessThan(Date().timeIntervalSince(started), 60)
    }
}
