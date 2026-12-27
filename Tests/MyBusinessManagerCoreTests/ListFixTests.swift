import XCTest
@testable import MyBusinessManagerCore

/// The second group Matt picked from the review's list (December 26, 2026), the part that lives in the core:
/// B13, B17, B23, C15, D8, D9, D13, D14, D15, D16. Version 1.1.0.
final class ListFixTests: XCTestCase {
    // MARK: B13

    func testABankNumberUsedAgainForAnotherAmountIsNotTheSameLine() throws {
        let b = try Bench()
        var november = try Statement.read("Date,Description,Amount\n11/05/2026,HARBOR COFFEE,-4.50\n", existing: [])
        november.rows[0].reference = "0001"
        try b.files.importStatement(november.rows)
        let ledger = try b.files.transactions()
        XCTAssertEqual(ledger.first?.bankRef, "0001")
        // the bank starts its numbers again with every download: December's first line is "0001" too
        var december = try Statement.read("Date,Description,Amount\n12/05/2026,NORTHSIDE HARDWARE,-88.00\n11/05/2026,HARBOR COFFEE,-4.50\n", existing: [])
        december.rows[0].reference = "0001"
        december.rows[1].reference = "0001"
        let compared = Statement.compared(december, with: ledger)
        XCTAssertEqual(compared.rows.map(\.duplicate), [false, true], "the hardware store was taken for the coffee, and left out of the ledger")
    }

    // MARK: B17

    func testATransactionOfAKindTheAppDoesNotHaveCanBeChangedAndKeepsItsKind() throws {
        let b = try Bench()
        let t = try b.files.addTransaction(date: "2026-12-01", type: "Expense", counterparty: "To the owner", amount: 50_000)
        var rows = try b.files.rows(ResourceStore.ledgerFile)
        rows[0]["txn_type"] = .string("Owner Draw")               // as a file from elsewhere has it
        try b.files.write(rows, to: ResourceStore.ledgerFile)
        let changed = try b.files.updateTransaction(id: t.id, date: "2026-12-02", type: "Owner Draw", counterparty: "Owner draw, December", amount: 60_000, category: nil, notes: "moved a day")
        XCTAssertEqual(changed.type, "Owner Draw", "its own kind was refused as \"not a kind of transaction\", so it could not be saved at all")
        XCTAssertEqual(changed.amountCents, -60_000, "money out stays money out")
        XCTAssertEqual(try b.files.transactions().first?.counterparty, "Owner draw, December")
        // another kind the app does not have is still refused, for this one and for any other
        XCTAssertThrowsError(try b.files.updateTransaction(id: t.id, date: "2026-12-02", type: "Made Up", counterparty: "X", amount: 100, category: nil, notes: nil)) { XCTAssertTrue("\($0)".contains("is not a kind of transaction"), "\($0)") }
        // and it can be given one of the app's kinds
        XCTAssertEqual(try b.files.updateTransaction(id: t.id, date: "2026-12-02", type: "Expense", counterparty: "X", amount: 100, category: nil, notes: nil).type, "Expense")
        // every summary puts such a kind on one side by its sign
        XCTAssertEqual(Reports.side("Owner Draw", cents: -5), .expense)
        XCTAssertEqual(Reports.side("Owner Draw", cents: 5), .income)
        XCTAssertEqual(Reports.side("Capital Contribution", cents: 5), .equity)
    }

    // MARK: B23

    func testSavingAThingKeepsTheKeysTheAppDoesNotKnow() throws {
        let b = try Bench()
        let t = try b.files.addTransaction(date: "2026-12-01", type: "Expense", counterparty: "Dockside", amount: 1_000)
        var rows = try b.files.rows(ResourceStore.ledgerFile)
        rows[0]["my_own_key"] = .string("kept by hand")
        try b.files.write(rows, to: ResourceStore.ledgerFile)
        try b.files.updateTransaction(id: t.id, date: "2026-12-01", type: "Expense", counterparty: "Dockside Offices", amount: 1_000, category: nil, notes: nil)
        let after = try b.files.rows(ResourceStore.ledgerFile)
        XCTAssertEqual(after[0]["my_own_key"]?.string, "kept by hand", "a key the app does not use was dropped by the first save")
        XCTAssertEqual(after[0]["counterparty"]?.string, "Dockside Offices")
        // the rule itself: what the new row has wins, what only the old one has stays, in its place
        let laid = JSONObject([("a", .int(2)), ("c", .null)]).over(JSONObject([("a", .int(1)), ("b", .string("old")), ("c", .int(3))]))
        XCTAssertEqual(laid.pairs.map(\.0), ["a", "b", "c"])
        XCTAssertEqual(laid["a"], .int(2))
        XCTAssertEqual(laid["b"], .string("old"))
        XCTAssertEqual(laid["c"], .null, "a key the app sets to nothing is set to nothing")
    }

    // MARK: C15

    func testEveryWayOfWritingThisMacOrTheHomeNetworkInIPv6IsInternal() {
        for inside in ["::1", "::", "[::1]", "fe80::1", "fe80::1%en0", "febf::1", "fec0::1", "fc00::1", "fd12:3456:789a::1",
                       "::ffff:127.0.0.1", "::ffff:192.168.1.1", "::ffff:c0a8:101", "::ffff:7f00:1", "::127.0.0.1", "::192.168.1.1",
                       "64:ff9b::c0a8:101", "64:ff9b::7f00:1", "64:ff9b::10.0.0.1", "2002:c0a8:101::1", "2002:7f00:1::", "0:0:0:0:0:0:0:1",
                       "0000:0000:0000:0000:0000:ffff:0a00:0001", "not:an:address", ":::"] {
            XCTAssertTrue(WebReader.isInternal(inside), inside)
        }
        for outside in ["2606:4700::1111", "2001:4860:4860::8888", "::ffff:8.8.8.8", "::ffff:808:808", "64:ff9b::808:808", "2002:808:808::1", "2a00:1450:4001::200e"] {
            XCTAssertFalse(WebReader.isInternal(outside), outside)
        }
    }

    // MARK: D8, D9

    func testACodeBlocksLanguageWordIsKept() {
        let text = "```swift\nlet x = 1\nlet y = 2\n```\nafter"
        let doc = NoteMarkup.read(text)
        XCTAssertEqual(doc.map(\.kind), [.code, .code, .body])
        XCTAssertEqual(doc.map(\.info), ["swift", nil, nil], "the word belongs to the block, and is carried by its first line")
        XCTAssertEqual(NoteMarkup.write(doc), text, "the word after the backticks was dropped by the first save")
        // a block with no word is as before, and words after the first one stay ("```swift title=x")
        for same in ["```\nplain\n```", "before\n```python\na\n```\nbetween\n```sh\nb\n```", "```swift title=\"main.swift\"\nlet x = 1\n```"] {
            XCTAssertEqual(NoteMarkup.write(NoteMarkup.read(same)), same, same)
        }
    }

    func testALinkWithATitleIsALinkAndKeepsItsTitle() {
        let text = "See [the site](https://example.com \"Our home page\") today."
        let doc = NoteMarkup.read(text)
        let link = doc[0].runs.first { $0.link != nil }
        XCTAssertEqual(link?.text, "the site", "it was shown as the raw brackets")
        XCTAssertEqual(link?.link, "https://example.com")
        XCTAssertEqual(link?.title, "Our home page")
        XCTAssertEqual(NoteMarkup.write(doc), text)
        // a link without one has none, and an address with a bracket in it still reads
        XCTAssertNil(NoteMarkup.read("[a](https://example.com)")[0].runs[0].title)
        let wiki = NoteMarkup.read("[page](https://en.wikipedia.org/wiki/Mac_(computer) \"Wiki\")")
        XCTAssertEqual(wiki[0].runs.map(\.text), ["page"])
        XCTAssertEqual(wiki[0].runs[0].link, NoteMarkup.read("[page](https://en.wikipedia.org/wiki/Mac_(computer))")[0].runs[0].link, "the same address with a title and without")
        XCTAssertEqual(wiki[0].runs[0].title, "Wiki")
        XCTAssertEqual(NoteMarkup.read(NoteMarkup.write(wiki)), wiki)
        // single quotes are a title too; what is not a title leaves the words as they are
        XCTAssertEqual(NoteMarkup.read("[a](https://example.com 'One')")[0].runs[0].title, "One")
        XCTAssertNil(NoteMarkup.read("[a](https://example.com and more words)")[0].runs.first { $0.link != nil && $0.text == "a" })
    }

    func testBulletsSteppedInByTwoSpacesKeepTheirLevels() {
        let byTwo = NoteMarkup.read("- top\n  - under\n    - under that\n  - under again\n- top again")
        XCTAssertEqual(byTwo.map(\.indent), [0, 1, 2, 1, 0], "two spaces a level came back flatter")
        XCTAssertEqual(NoteMarkup.write(byTwo), "- top\n   - under\n      - under that\n   - under again\n- top again", "written the app's way, three spaces a level")
        // the app's own three spaces, and four, read as they always did
        XCTAssertEqual(NoteMarkup.read("- a\n   - b\n      - c").map(\.indent), [0, 1, 2])
        XCTAssertEqual(NoteMarkup.read("1. a\n   - b\n   - c\n2. d").map(\.indent), [0, 1, 1, 0])
        // what the app writes reads back the same, whatever the levels
        for doc in [[NotePara(.bullet, indent: 0, text: "a"), NotePara(.bullet, indent: 2, text: "b")],
                    [NotePara(.bullet, indent: 1, text: "a"), NotePara(.bullet, indent: 3, text: "b"), NotePara(.bullet, indent: 2, text: "c")]] {
            XCTAssertEqual(NoteMarkup.read(NoteMarkup.write(doc)).map(\.indent), doc.map(\.indent))
        }
    }

    func testBoldInsideItalicWithNoSpacesKeepsItsBold() {
        let doc = NoteMarkup.read("*a**b**c*")
        XCTAssertEqual(doc[0].runs.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(doc[0].runs.map(\.italic), [true, true, true])
        XCTAssertEqual(doc[0].runs.map(\.bold), [false, true, false], "the bold was lost")
        XCTAssertEqual(NoteMarkup.read(NoteMarkup.write(doc)), doc, "what is written for it reads back the same")
        let spaced = NoteMarkup.read("*an **important** word*")[0].runs.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        XCTAssertEqual(spaced.map(\.text), ["an", "important", "word"])
        XCTAssertEqual(spaced.map(\.bold), [false, true, false])
        XCTAssertEqual(spaced.map(\.italic), [true, true, true])
        // the usual ways of writing both, by hand and by the app, read as they did
        XCTAssertEqual(NoteMarkup.read("***both*** and **bold *both* bold** and *plain italic*")[0].runs.filter { $0.bold && $0.italic }.map(\.text), ["both", "both"])
        XCTAssertEqual(NoteMarkup.read("2 * 3 ** 4 and a*b")[0].runs.map(\.text).joined(), "2 * 3 ** 4 and a*b", "stars that are not marks stay stars")
    }

    func testAnFTPAddressGivenToALinkIsKeptAsALink() {
        let doc = [NotePara(.body, indent: 0, [NoteRun("the files", link: "ftp://files.example.com/pub"), NoteRun(" are there")])]
        let text = NoteMarkup.write(doc)
        XCTAssertEqual(text, "[the files](ftp://files.example.com/pub) are there")
        XCTAssertEqual(NoteMarkup.read(text), doc, "the link box took the address, and it came back as raw text")
    }

    // MARK: D13

    func testADropIsTakenOnlyFromTheSameKindOfThingInTheSameResource() {
        let five = DragTag.text("picture", resource: 2, id: 5)
        XCTAssertEqual(DragTag.numbers(in: [five], kind: "picture", resource: 2), [5])
        XCTAssertEqual(DragTag.numbers(in: [five], kind: "document", resource: 2), [], "picture 5 dropped on a Documents folder filed document 5")
        XCTAssertEqual(DragTag.numbers(in: [five], kind: "picture", resource: 3), [], "from another window's resource")
        XCTAssertEqual(DragTag.numbers(in: ["5", "", "mbm-drag|picture|2|", "mbm-drag|picture|2", "words from another program"], kind: "picture", resource: 2), [], "a bare number is not a thing of the app's")
        XCTAssertEqual(DragTag.numbers(in: [five, DragTag.text("picture", resource: 2, id: 9), DragTag.text("document", resource: 2, id: 7)], kind: "picture", resource: 2), [5, 9])
        // a reminder's id is words, and may hold the mark that divides the parts
        let reminder = DragTag.text("reminder", resource: 1, id: "invoice|12:due")
        XCTAssertEqual(DragTag.ids(in: [reminder], kind: "reminder", resource: 1), ["invoice|12:due"])
        XCTAssertEqual(DragTag.ids(in: [reminder], kind: "reminder", resource: 2), [])
    }

    // MARK: D14

    func testACopyThatFailsLeavesWhatWasThere() throws {
        let folder = scratchFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("lease.pdf"), target = folder.appendingPathComponent("copy.pdf")
        try Data("the lease".utf8).write(to: original)
        try Data("what was there".utf8).write(to: target)
        // the original is gone by the time the copy is made (the old way deleted the target first, then failed)
        XCTAssertThrowsError(try AtomicFile.copy(folder.appendingPathComponent("gone.pdf"), to: target)) { XCTAssertTrue("\($0)".contains("no copy was made"), "\($0)") }
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "what was there")
        // a place that can't be written to
        let locked = folder.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
        XCTAssertThrowsError(try AtomicFile.copy(original, to: locked.appendingPathComponent("copy.pdf"))) { XCTAssertTrue("\($0)".contains("Nothing was changed"), "\($0)") }
        // a good copy takes the place of what was there, and leaves nothing else behind
        try AtomicFile.copy(original, to: target)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "the lease")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["copy.pdf", "lease.pdf", "locked"])
        // "save a copy" onto the file itself: it is still there, whole (the old way deleted it and then had nothing to copy)
        try AtomicFile.copy(original, to: original)
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "the lease")
    }

    // MARK: D15

    func testTwoMeetingFilesWithOneNumberAreToldApartAndPutRight() throws {
        let b = try Bench()
        let f = b.files
        var m = Minutes()
        m.meetingDate = "2026-12-01"
        m.subtitle = "Board sync"
        m.notes = "the original"
        let first = try f.saveMinutes(m)
        // copied in the Finder
        let copyPath = first.filePath.replacingOccurrences(of: ".json", with: " copy.json")
        try FileManager.default.copyItem(at: f.url(first.filePath), to: f.url(copyPath))
        var both = try f.minutes()
        XCTAssertEqual(both.map(\.id), [first.id, first.id])
        // before anything is put right: Save goes to the file that was opened, whichever is found first
        var copy = try XCTUnwrap(both.first { $0.filePath == copyPath })
        copy.notes = "typed into the copy"
        let savedCopy = try f.saveMinutes(copy)
        XCTAssertEqual(savedCopy.filePath, copyPath)
        both = try f.minutes()
        XCTAssertEqual(both.first { $0.filePath == first.filePath }?.notes, "the original", "Save wrote over the other file")
        XCTAssertEqual(both.first { $0.filePath == copyPath }?.notes, "typed into the copy")
        // put right: the copy gets a number of its own, the original keeps its number, nothing else changes
        XCTAssertEqual(try f.repairMinutesNumbers(), [(copyPath as NSString).lastPathComponent])
        both = try f.minutes()
        XCTAssertEqual(Set(both.map(\.id)).count, 2)
        XCTAssertEqual(both.first { $0.filePath == first.filePath }?.id, first.id)
        XCTAssertEqual(both.first { $0.filePath == copyPath }?.notes, "typed into the copy")
        XCTAssertEqual(try f.repairMinutesNumbers(), [], "nothing more to do")
        // a new meeting takes a number neither of them has
        var next = Minutes()
        next.meetingDate = "2026-12-20"
        XCTAssertFalse(both.map(\.id).contains(try f.saveMinutes(next).id))
        // Delete takes the file it was asked for
        try FileManager.default.copyItem(at: f.url(first.filePath), to: f.url(first.filePath.replacingOccurrences(of: ".json", with: " 2.json")))
        try f.deleteMinutes(id: first.id, path: first.filePath.replacingOccurrences(of: ".json", with: " 2.json"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.url(first.filePath).path), "Delete took the first one found")
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.url(first.filePath.replacingOccurrences(of: ".json", with: " 2.json")).path))
        XCTAssertThrowsError(try f.deleteMinutes(id: first.id, path: "Meeting_Minutes/not_there.json"))
    }

    // MARK: D16

    func testShiftTabOverSeveralLinesKeepsTheCaretInTheText() {
        // the selection ends at the start of the second line: the caret went before the start of the text
        let out = BulletKeys.tab("   a\n   b", selection: NSRange(location: 0, length: 5), shift: true)
        XCTAssertEqual(out.text, "a\nb")
        XCTAssertEqual(out.caret, 2, "at the start of the last line, where the selection ended")
        // ends inside the last line's words: it stays after the same letter
        let inside = BulletKeys.tab("   one\n   two", selection: NSRange(location: 2, length: 10), shift: true)
        XCTAssertEqual(inside.text, "one\ntwo")
        XCTAssertEqual((inside.text as NSString).substring(to: inside.caret), "one\ntw")
        // Tab over several lines: as it was
        let tabbed = BulletKeys.tab("a\nb", selection: NSRange(location: 0, length: 3), shift: false)
        XCTAssertEqual(tabbed.text, "   a\n   b")
        XCTAssertEqual(tabbed.caret, 9)
        // whatever is selected, the caret is a place in the text
        var dice = Dice(16)
        let pieces = ["", " ", "  ", "   ", "    ", "- ", "a", "word", "é", "😀", "\n", "\n", "-"]
        for _ in 0..<20_000 {
            let text = (0..<dice.below(12)).map { _ in pieces[dice.below(pieces.count)] }.joined()
            let length = (text as NSString).length
            let start = dice.below(length + 1)
            let selection = NSRange(location: start, length: dice.below(length - start + 1))
            for shift in [true, false] {
                let r = BulletKeys.tab(text, selection: selection, shift: shift)
                XCTAssertTrue((0...(r.text as NSString).length).contains(r.caret), "\(text.debugDescription) \(selection) shift \(shift): caret \(r.caret)")
            }
        }
    }
}
