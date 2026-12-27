import XCTest
@testable import MyBusinessManagerCore

/// A data folder with one resource, for the Workspace pages. Deleted things go beside it, never to the real Trash.
final class Bench {
    let root: URL
    let trash: URL
    let store: DataStore
    let files: ResourceStore

    init(_ name: String = "Acme LLC") throws {
        root = scratchFolder()
        let pair = try scratchStore(root)
        store = pair.0
        trash = pair.1
        files = ResourceStore(store, try store.createResource(name: name, type: .business))
    }
    deinit {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: trash)
    }
    func file(_ name: String, _ words: String = "words") -> URL {
        let folder = root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-in", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try? Data(words.utf8).write(to: url)
        return url
    }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: files.url(path).path) }
    func inTrash(_ name: String) -> Bool { FileManager.default.fileExists(atPath: trash.appendingPathComponent(name).path) }
}

final class NotesTests: XCTestCase {
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testANoteIsAPlainFileAndItsFactsAreInTheList() throws {
        let b = try Bench()
        let note = try b.files.createNote(title: "  Year-end Checklist ", body: "- one\n", tags: ["taxes", "Taxes", " year-end "], now: day(2026, 12, 25))
        XCTAssertEqual(note.title, "Year-end Checklist")
        XCTAssertEqual(note.filePath, "Notes/2026/12/year-end-checklist.md")
        XCTAssertEqual(note.tags, ["taxes", "year-end"])
        XCTAssertEqual(try String(contentsOf: b.files.url(note.filePath), encoding: .utf8), "- one\n")
        XCTAssertEqual(b.files.body(of: note), "- one\n")
        let row = try JSON.parse(Data(contentsOf: b.files.url("Notes/notes.json"))).array?.first
        XCTAssertEqual(row?.object?.keys, ["note_id", "title", "slug", "year", "month", "file_path", "byte_size", "tags", "created_at", "updated_at"])
        XCTAssertThrowsError(try b.files.createNote(title: "   "))
        // the same title again gets its own file
        XCTAssertEqual(try b.files.createNote(title: "Year-end checklist", now: day(2026, 12, 25)).filePath, "Notes/2026/12/year-end-checklist-1.md")
    }

    func testSavingKeepsTheFileWhereItIsAndDeletingMovesItToTheTrash() throws {
        let b = try Bench()
        let note = try b.files.createNote(title: "Call the CPA", body: "old", now: day(2026, 11, 3))
        let saved = try b.files.updateNote(id: note.id, title: "Call with the CPA", body: "new words", tags: ["taxes"], now: day(2026, 12, 1))
        XCTAssertEqual(saved.title, "Call with the CPA")
        XCTAssertEqual(saved.filePath, "Notes/2026/11/call-the-cpa.md", "a note stays in the month it was made, under its first name")
        XCTAssertEqual(b.files.body(of: saved), "new words")
        XCTAssertThrowsError(try b.files.updateNote(id: note.id, title: " ", body: "x", tags: []))
        XCTAssertThrowsError(try b.files.updateNote(id: 999, title: "x", body: "x", tags: []))
        try b.files.deleteNote(id: note.id)
        XCTAssertEqual(try b.files.notes(), [])
        XCTAssertFalse(b.exists("Notes/2026/11/call-the-cpa.md"))
        XCTAssertTrue(b.inTrash("call-the-cpa.md"))
        // a number is never used twice, even after its note is gone
        XCTAssertEqual(try b.files.createNote(title: "Another").id, 2)
    }

    func testNotesAreListedNewestMonthFirstAndATextFilePutThereByHandIsTakenIn() throws {
        let b = try Bench()
        try b.files.createNote(title: "October", now: day(2026, 10, 6))
        try b.files.createNote(title: "December early", now: day(2026, 12, 2))
        try b.files.createNote(title: "December late", now: day(2026, 12, 20))
        XCTAssertEqual(try b.files.notes().map(\.title), ["December late", "December early", "October"])
        try FileManager.default.createDirectory(at: b.files.url("Notes/2025/03"), withIntermediateDirectories: true)
        try Data("by hand".utf8).write(to: b.files.url("Notes/2025/03/from-the-finder.md"))
        let all = try b.files.notes()
        let adopted = try XCTUnwrap(all.first { $0.filePath == "Notes/2025/03/from-the-finder.md" })
        XCTAssertEqual(adopted.title, "from-the-finder")
        XCTAssertEqual(adopted.year, 2025)
        XCTAssertEqual(adopted.month, 3)
        XCTAssertEqual(b.files.body(of: adopted), "by hand")
        XCTAssertEqual(try b.files.notes().count, 4, "it is taken in once")
    }

    func testADamagedListIsNeverWrittenOver() throws {
        let b = try Bench()
        try b.files.createNote(title: "One")
        try Data("{ not a list".utf8).write(to: b.files.url("Notes/notes.json"))
        XCTAssertThrowsError(try b.files.notes())
        XCTAssertThrowsError(try b.files.createNote(title: "Two"))
        XCTAssertEqual(try String(contentsOf: b.files.url("Notes/notes.json"), encoding: .utf8), "{ not a list")
    }

    func testTheMarksOfANote() {
        XCTAssertEqual(Markdown.blocks("# Title\n\n- one\n   - under\n> said\n---\nplain **bold** *it* `c` [irs](https://irs.gov) [no](ftp://x)\n```\ncode\n```"), [
            .heading(level: 1, [MarkdownRun("Title")]), .blank, .bullet(depth: 1, [MarkdownRun("one")]), .bullet(depth: 2, [MarkdownRun("under")]),
            .quote([MarkdownRun("said")]), .rule,
            .paragraph([MarkdownRun("plain "), MarkdownRun("bold", .bold), MarkdownRun(" "), MarkdownRun("it", .italic), MarkdownRun(" "), MarkdownRun("c", .code), MarkdownRun(" "),
                        MarkdownRun("irs", .link("https://irs.gov")), MarkdownRun(" [no](ftp://x)")]),
            .code("code"),
        ])
        XCTAssertEqual(Markdown.runs("2 * 3 = 6"), [MarkdownRun("2 * 3 = 6")], "a lone star is only a star")
    }
}

final class ListsTests: XCTestCase {
    func testItemsNestTickMoveAndGoWithTheirParent() throws {
        let b = try Bench()
        let list = try b.files.createChecklist(title: " Year-end close ")
        XCTAssertEqual(list.title, "Year-end close")
        XCTAssertThrowsError(try b.files.createChecklist(title: " "))
        let a = try b.files.addItem(toList: list.id, text: "Invoices")
        let c = try b.files.addItem(toList: list.id, text: "Tax")
        let c1 = try b.files.addItem(toList: list.id, text: "Check the amount", parent: c.id)
        let d = try b.files.addItem(toList: list.id, text: "Receipts")
        XCTAssertEqual(try b.files.items(ofList: list.id).map(\.text), ["Invoices", "Tax", "Check the amount", "Receipts"], "a new item goes to the end")
        try b.files.updateItem(id: a.id, done: true)
        try b.files.updateItem(id: c1.id, text: "  Check with the CPA ")
        let items = try b.files.items(ofList: list.id)
        XCTAssertEqual(items.first { $0.id == a.id }?.done, true)
        XCTAssertEqual(items.first { $0.id == c1.id }?.text, "Check with the CPA")
        XCTAssertEqual(items.first { $0.id == c1.id }?.parentID, c.id)
        try b.files.reorderItems(ofList: list.id, [d.id, a.id, c.id, c1.id])
        XCTAssertEqual(try b.files.items(ofList: list.id).map(\.id), [d.id, a.id, c.id, c1.id])
        try b.files.deleteItem(id: c.id)
        XCTAssertEqual(try b.files.items(ofList: list.id).map(\.text), ["Receipts", "Invoices"], "what was under it goes too")
        XCTAssertThrowsError(try b.files.addItem(toList: list.id, text: "x", parent: c.id))
        XCTAssertThrowsError(try b.files.addItem(toList: 999, text: "x"))
        let row = try JSON.parse(Data(contentsOf: b.files.url("Lists/list_items.json"))).array?.first
        XCTAssertEqual(row?.object?.keys, ["item_id", "list_id", "parent_id", "text", "is_done", "sort_order", "created_at", "updated_at"])
        XCTAssertEqual(row?["is_done"], .bool(true), "ticked is written as true, as the web version's files had it")
    }

    func testRenamingAndDeletingAList() throws {
        let b = try Bench()
        let one = try b.files.createChecklist(title: "One"), two = try b.files.createChecklist(title: "Two")
        try b.files.addItem(toList: one.id, text: "a")
        try b.files.addItem(toList: two.id, text: "b")
        try b.files.renameChecklist(id: one.id, to: "First")
        XCTAssertEqual(try b.files.checklists().map(\.title), ["First", "Two"])
        try b.files.deleteChecklist(id: one.id)
        XCTAssertEqual(try b.files.checklists().map(\.title), ["Two"])
        XCTAssertEqual(try b.files.items(ofList: one.id), [])
        XCTAssertEqual(try b.files.items(ofList: two.id).map(\.text), ["b"])
        XCTAssertEqual(try b.files.createChecklist(title: "Three").id, 3)
    }
}

final class DocumentsTests: XCTestCase {
    func testFoldersNestAndOnlyAnEmptyOneCanBeDeleted() throws {
        let b = try Bench()
        let contracts = try b.files.createFolder(.documents, name: " Contracts ", notes: " signed ones ")
        let year = try b.files.createFolder(.documents, name: "2026", parent: contracts.id)
        XCTAssertEqual(contracts.name, "Contracts")
        XCTAssertEqual(contracts.notes, "signed ones")
        XCTAssertThrowsError(try b.files.createFolder(.documents, name: "Contracts"), "the same name at the same level")
        XCTAssertNoThrow(try b.files.createFolder(.documents, name: "Contracts", parent: year.id), "the same name elsewhere is fine")
        XCTAssertThrowsError(try b.files.createFolder(.documents, name: "a/b"))
        XCTAssertThrowsError(try b.files.createFolder(.documents, name: "x", parent: 999))
        let all = try b.files.folders(.documents)
        XCTAssertEqual(FolderTree.rows(all).map { "\($0.depth) \($0.folder.name)" }, ["0 Contracts", "1 2026", "2 Contracts"])
        XCTAssertEqual(FolderTree.path(of: year.id, in: all), "Contracts › 2026")
        XCTAssertEqual(FolderTree.family(of: contracts.id, in: all).count, 3)
        XCTAssertThrowsError(try b.files.deleteFolder(.documents, id: contracts.id, holdsThings: false), "it has a folder inside")
        try b.files.updateFolder(.documents, id: year.id, name: "2026 signed", notes: "")
        XCTAssertNil(try b.files.folders(.documents).first { $0.id == year.id }?.notes)
        XCTAssertTrue(try b.files.folders(.images).isEmpty, "each page has its own folders")
    }

    func testADocumentIsCopiedUnderItsCategoryWithItsOwnName() throws {
        let b = try Bench()
        XCTAssertEqual(try b.files.categories(.documents).count, 14)
        let folder = try b.files.createFolder(.documents, name: "Formation")
        let source = b.file("EIN Letter.pdf", "ein")
        let doc = try b.files.addDocument(from: source, category: "EIN", folder: folder.id, title: " ", tags: ["formation", "Formation"], notes: " keep ")
        XCTAssertEqual(doc.title, "EIN Letter.pdf", "with no title it is known by its file name")
        XCTAssertEqual(doc.storedFilename, "EIN_Letter.pdf")
        XCTAssertEqual(doc.filePath, "Documents/EIN/EIN_Letter.pdf")
        XCTAssertEqual(doc.mimeType, "application/pdf")
        XCTAssertEqual(doc.byteSize, 3)
        XCTAssertEqual(doc.tags, ["formation"])
        XCTAssertEqual(doc.notes, "keep")
        XCTAssertTrue(b.exists("Documents/EIN/EIN_Letter.pdf"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "the file that was chosen is left where it was")
        XCTAssertEqual(try b.files.addDocument(from: source, category: "EIN").storedFilename, "EIN_Letter_1.pdf")
        XCTAssertThrowsError(try b.files.addDocument(from: source, category: "Nonsense"))
        XCTAssertThrowsError(try b.files.addDocument(from: source, category: "EIN", folder: 999))
        XCTAssertThrowsError(try b.files.addDocument(from: b.root, category: "EIN"), "a folder is not a document")
        XCTAssertThrowsError(try b.files.deleteFolder(.documents, id: folder.id, holdsThings: true))
    }

    func testChangingMovingAndDeletingDocuments() throws {
        let b = try Bench()
        let folder = try b.files.createFolder(.documents, name: "Contracts")
        let one = try b.files.addDocument(from: b.file("Lease.txt"), category: "General")
        let two = try b.files.addDocument(from: b.file("W9.txt"), category: "General")
        try b.files.updateDocument(id: one.id, title: "Studio lease", notes: "renews", category: "Contracts", folder: folder.id, tags: ["lease"])
        let changed = try XCTUnwrap(try b.files.documents().first { $0.id == one.id })
        XCTAssertEqual(changed.title, "Studio lease")
        XCTAssertEqual(changed.category, "Contracts")
        XCTAssertEqual(changed.filePath, "Documents/General/Lease.txt", "its file stays where it is when the category changes")
        try b.files.moveDocuments([one.id, two.id], to: nil)
        XCTAssertTrue(try b.files.documents().allSatisfy { $0.folderID == nil })
        let csv = String(decoding: try b.files.documentsCSV(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}title,file_name,category,tags,size_bytes,uploaded,path,notes\n"))
        XCTAssertTrue(csv.contains("Studio lease,Lease.txt,Contracts,lease,5,"))
        try b.files.deleteDocuments([one.id])
        XCTAssertEqual(try b.files.documents().map(\.id), [two.id])
        XCTAssertFalse(b.exists("Documents/General/Lease.txt"))
        XCTAssertTrue(b.inTrash("Lease.txt"))
    }

    func testCategoriesOfYourOwnCanGoTheAppsOwnCanOnlyBeTurnedOff() throws {
        let b = try Bench()
        let mine = try b.files.addCategory(.documents, name: " Grants ")
        XCTAssertEqual(mine.name, "Grants")
        XCTAssertFalse(mine.isDefault)
        XCTAssertThrowsError(try b.files.addCategory(.documents, name: "grants"))
        XCTAssertThrowsError(try b.files.addCategory(.documents, name: "a/b"))
        let ein = try XCTUnwrap(try b.files.categories(.documents).first { $0.name == "EIN" })
        try b.files.setCategory(.documents, id: ein.id, enabled: false)
        XCTAssertEqual(try b.files.categories(.documents).first { $0.name == "EIN" }?.enabled, false)
        XCTAssertThrowsError(try b.files.deleteCategory(.documents, id: ein.id))
        try b.files.deleteCategory(.documents, id: mine.id)
        XCTAssertEqual(try b.files.categories(.documents).map(\.name).last, "General")
    }

    func testCSVFieldsAreSafeToOpenInASpreadsheet() {
        XCTAssertEqual(CSV.field("plain"), "plain")
        XCTAssertEqual(CSV.field("Smith, Jones"), "\"Smith, Jones\"")
        XCTAssertEqual(CSV.field("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSV.field("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertEqual(CSV.field("-45.00"), "-45.00", "a number stays a number")
        XCTAssertEqual(CSV.text(header: ["a", "b"], rows: [["1", "x,y"]]), "a,b\n1,\"x,y\"\n")
    }
}

final class ImagesTests: XCTestCase {
    /// A real small picture file.
    private func picture(_ b: Bench, _ name: String) throws -> URL {
        let url = b.file(name, "")
        let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
        try bytes.write(to: url)
        return url
    }

    func testAPictureGetsItsOwnFolderAndASmallCopy() throws {
        let b = try Bench()
        let brand = try b.files.createFolder(.images, name: "Brand")
        let pic = try b.files.addPicture(from: try picture(b, "My Logo.png"), folder: brand.id, title: "", tags: ["logo"], notes: "")
        XCTAssertEqual(pic.filePath, "Images/1/My_Logo.png")
        XCTAssertEqual(pic.title, "My Logo.png")
        XCTAssertEqual(pic.mimeType, "image/png")
        XCTAssertEqual(b.files.thumbnail(of: pic).lastPathComponent, ".thumb.jpg")
        XCTAssertTrue(b.exists("Images/1/.thumb.jpg"))
        XCTAssertThrowsError(try b.files.addPicture(from: b.file("notes.png", "not a picture")), "a file that only claims to be a picture is refused")
        try b.files.updatePicture(id: pic.id, title: "Logo", notes: "blue", folder: nil, tags: ["logo", "blue"])
        let changed = try XCTUnwrap(try b.files.pictures().first)
        XCTAssertEqual(changed.title, "Logo")
        XCTAssertNil(changed.folderID)
        try b.files.movePictures([pic.id], to: brand.id)
        XCTAssertEqual(try b.files.pictures().first?.folderID, brand.id)
        try b.files.deletePictures([pic.id])
        XCTAssertEqual(try b.files.pictures(), [])
        XCTAssertFalse(b.exists("Images/1"))
        XCTAssertTrue(b.inTrash("1/My_Logo.png"))
        XCTAssertEqual(try b.files.addPicture(from: try picture(b, "again.png")).filePath, "Images/2/again.png")
    }
}

final class MinutesTests: XCTestCase {
    private func meeting() -> Minutes {
        var m = Minutes()
        m.meetingDate = "2026-08-25"
        m.subtitle = "Board sync!"
        m.startTime = "10:00 AM"
        m.attendees = [" Dana ", "", "Sam"]
        m.guests = ["Priya", " "]
        m.notes = "- budget"
        var kept = Vote(); kept.motion = "Approve the budget"; kept.inFavor = ["Dana", "Sam"]; kept.result = "passed"
        m.votes = [kept, Vote()]
        var todo = ActionItem(); todo.description = "Send it"; todo.due = "2026-09-01"
        m.actionItems = [todo, ActionItem()]
        return m
    }

    func testAMeetingIsOneFileInTheWebVersionsShape() throws {
        let b = try Bench()
        let saved = try b.files.saveMinutes(meeting())
        XCTAssertEqual(saved.id, 1)
        XCTAssertEqual(saved.filePath, "Meeting_Minutes/26_08_25_Board_sync.json")
        XCTAssertEqual(saved.attendees, ["Dana", "Sam"])
        XCTAssertEqual(saved.guests, ["Priya"])
        XCTAssertEqual(saved.votes.count, 1, "a motion with no words is left out")
        XCTAssertEqual(saved.actionItems.count, 1)
        let json = try JSON.parse(Data(contentsOf: b.files.url(saved.filePath)))
        XCTAssertEqual(json.object?.keys, ["minutesId", "subtitle", "meetingDate", "location", "startTime", "adjournTime", "quorumPresent", "attendees", "attendeeDetails", "guests",
                                           "notesMd", "votes", "actionItems", "nextMeeting", "recordedBy", "folderId", "filePath", "createdAt", "updatedAt"])
        XCTAssertEqual(json["location"], .null)
        XCTAssertEqual(json["quorumPresent"], .null)
        XCTAssertEqual(json["attendeeDetails"]?.array?.first?["boardMember"], .bool(false))
        XCTAssertEqual(try b.files.minutes(), [saved], "what is read back is what was saved")
        XCTAssertEqual(saved.heading, "August 25, 2026 — Board sync!")
        XCTAssertEqual(b.files.minutesPDFName(saved), "Acme_LLC_Meeting_Minutes_2026_08_25_Board_sync.pdf")
    }

    func testTheFileIsRenamedWhenTheDayOrSubtitleChangesAndASecondMeetingThatDayGetsANumber() throws {
        let b = try Bench()
        var first = try b.files.saveMinutes(meeting())
        let second = try b.files.saveMinutes(meeting())
        XCTAssertEqual(second.filePath, "Meeting_Minutes/26_08_25_Board_sync_2.json")
        first.notes = "- changed"
        XCTAssertEqual(try b.files.saveMinutes(first).filePath, "Meeting_Minutes/26_08_25_Board_sync.json", "saving again keeps its file")
        first.meetingDate = "2026-09-01"
        first.subtitle = ""
        let moved = try b.files.saveMinutes(first)
        XCTAssertEqual(moved.filePath, "Meeting_Minutes/26_09_01.json")
        XCTAssertEqual(moved.createdAt, first.createdAt)
        XCTAssertFalse(b.exists("Meeting_Minutes/26_08_25_Board_sync.json"))
        XCTAssertEqual(try b.files.minutes().map(\.id), [1, 2], "the latest meeting first")
        try b.files.deleteMinutes(id: 2)
        XCTAssertTrue(b.inTrash("26_08_25_Board_sync_2.json"))
        XCTAssertEqual(try b.files.saveMinutes(meeting()).id, 3)
    }

    func testDatesMustBeRealAndBoardMembersComeFromTheInfoPage() throws {
        let b = try Bench()
        var bad = meeting(); bad.meetingDate = "2026-02-30"
        XCTAssertThrowsError(try b.files.saveMinutes(bad))
        bad = meeting(); bad.meetingDate = ""
        XCTAssertThrowsError(try b.files.saveMinutes(bad))
        bad = meeting(); bad.nextMeeting = "soon"
        XCTAssertThrowsError(try b.files.saveMinutes(bad))
        bad = meeting(); bad.actionItems[0].due = "2026-13-01"
        XCTAssertThrowsError(try b.files.saveMinutes(bad))
        bad = meeting(); bad.folderID = 999
        XCTAssertThrowsError(try b.files.saveMinutes(bad))
        try Data("[{\"owner_id\":1,\"name\":\"Dana\",\"role\":\"President\",\"is_board_member\":true},{\"owner_id\":2,\"name\":\"Sam\",\"role\":\"Member\",\"is_board_member\":false}]".utf8)
            .write(to: b.files.url("BusinessInfo/owners.json"))
        XCTAssertEqual(b.files.ownerNames(), ["Dana", "Sam"])
        let saved = try b.files.saveMinutes(meeting())
        XCTAssertEqual(saved.attendeeDetails, [Attendee(name: "Dana", boardMember: true, title: "President"), Attendee(name: "Sam", boardMember: false, title: nil)])
    }

    func testAMeetingFileFromTheWebVersionIsRead() throws {
        let b = try Bench()
        let web = "{\n  \"minutesId\": 7,\n  \"subtitle\": \"Board sync\",\n  \"meetingDate\": \"2026-08-25\",\n  \"location\": null,\n  \"startTime\": \"10:00 AM\",\n  \"adjournTime\": null,\n  \"quorumPresent\": null,\n  \"attendees\": [\"Matt\"],\n  \"attendeeDetails\": [{\"name\": \"Matt\", \"boardMember\": false, \"title\": null}],\n  \"guests\": [],\n  \"notesMd\": null,\n  \"votes\": [],\n  \"actionItems\": [],\n  \"nextMeeting\": null,\n  \"recordedBy\": null,\n  \"folderId\": null,\n  \"filePath\": \"Meeting_Minutes/26_08_25_Board_sync.json\",\n  \"createdAt\": \"2026-08-25 21:19:52\",\n  \"updatedAt\": \"2026-08-25 21:19:52\"\n}\n"
        try Data(web.utf8).write(to: b.files.url("Meeting_Minutes/26_08_25_Board_sync.json"))
        try Data("not a meeting".utf8).write(to: b.files.url("Meeting_Minutes/scribble.json"))
        let all = try b.files.minutes()
        XCTAssertEqual(all.count, 1, "a file that can't be read is left out and left alone")
        XCTAssertEqual(all[0].id, 7)
        XCTAssertEqual(all[0].attendees, ["Matt"])
        XCTAssertEqual(try b.files.saveMinutes(Minutes.init().with { $0.meetingDate = "2026-09-01" }).id, 8, "a new meeting counts on from the files that are there")
        XCTAssertTrue(b.exists("Meeting_Minutes/scribble.json"))
    }
}

private extension Minutes {
    func with(_ change: (inout Minutes) -> Void) -> Minutes { var m = self; change(&m); return m }
}
