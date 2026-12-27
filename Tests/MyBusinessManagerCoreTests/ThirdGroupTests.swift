import XCTest
@testable import MyBusinessManagerCore

/// The third group Matt picked from the review's list (December 26, 2026), the part that lives in the core:
/// D-b, D-c, D-d, E9, E12, E13, E14, E20, E21, and the reads that must not write (A18, done with E22).
/// Version 1.1.0. (D-i is in NoteMarkupTests.)
final class ThirdGroupTests: XCTestCase {
    private func picture(_ b: Bench, _ name: String) throws -> URL {
        let url = b.file(name, "")
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!.write(to: url)
        return url
    }
    /// The store's stand-in Trash, refusing every file whose name contains `stuck`.
    private func refuse(_ stuck: String, in b: Bench) {
        let trash = b.trash
        b.store.moveToTrash = { url in
            if url.path.contains(stuck) { throw FileProblem("The Trash would not take it.") }
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent))
        }
    }

    // MARK: D-b

    func testDeletingSeveralDocumentsGoesOnPastOneThatCannotGoToTheTrash() throws {
        let b = try Bench()
        let one = try b.files.addDocument(from: b.file("one.txt"), category: "General")
        let two = try b.files.addDocument(from: b.file("two.txt"), category: "General")
        let three = try b.files.addDocument(from: b.file("three.txt"), category: "General")
        refuse("two.txt", in: b)
        XCTAssertThrowsError(try b.files.deleteDocuments([one.id, two.id, three.id])) {
            XCTAssertTrue("\($0)".contains("2 were deleted"), "\($0)")
            XCTAssertTrue("\($0)".contains("\"two.txt\""), "\($0)")
            XCTAssertTrue("\($0)".contains("still in the list"), "\($0)")
        }
        XCTAssertEqual(try b.files.documents().map(\.id), [two.id], "the ones that went to the Trash were still listed, and the one after the failure was never tried")
        XCTAssertTrue(b.exists(two.filePath))
        XCTAssertFalse(b.exists(one.filePath))
        XCTAssertFalse(b.exists(three.filePath))
        // nothing could go: the list is as it was
        XCTAssertThrowsError(try b.files.deleteDocuments([two.id])) { XCTAssertFalse("\($0)".contains("deleted."), "\($0)") }
        XCTAssertEqual(try b.files.documents().count, 1)
        // a document whose file is already gone is simply taken out of the list
        try FileManager.default.removeItem(at: b.files.url(two.filePath))
        try b.files.deleteDocuments([two.id])
        XCTAssertEqual(try b.files.documents().count, 0)
    }

    // MARK: D-c

    func testAPictureIsDeletedByWhereItsFileIs() throws {
        let b = try Bench()
        let first = try b.files.addPicture(from: try picture(b, "first.png"))
        let second = try b.files.addPicture(from: try picture(b, "second.png"))
        XCTAssertEqual(second.filePath, "Images/2/second.png")
        // the list says the second picture's file is kept in the first one's folder (a list changed by hand,
        // or numbers and folders that no longer agree)
        try FileManager.default.moveItem(at: b.files.url(second.filePath), to: b.files.url("Images/1/second.png"))
        var rows = try b.files.rows(ResourceStore.imagesFile)
        let at = try XCTUnwrap(rows.firstIndex { $0["image_id"]?.int == second.id })
        rows[at]["file_path"] = .string("Images/1/second.png")
        try b.files.write(rows, to: ResourceStore.imagesFile)
        try b.files.deletePictures([second.id])
        XCTAssertFalse(b.exists("Images/1/second.png"), "its file was left behind")
        XCTAssertTrue(b.exists(first.filePath), "the folder it shares with another picture went with it")
        XCTAssertEqual(try b.files.pictures().map(\.id), [first.id])
        // a picture alone in its own folder takes the folder (and the small copy in it) along
        _ = b.files.thumbnail(of: first)
        try b.files.deletePictures([first.id])
        XCTAssertFalse(b.exists("Images/1"))
        XCTAssertEqual(try b.files.pictures(), [])
        // a path that points out of the resource is never followed
        let third = try b.files.addPicture(from: try picture(b, "third.png"))
        rows = try b.files.rows(ResourceStore.imagesFile)
        rows[0]["file_path"] = .string("../../somewhere/else.png")
        XCTAssertNil(b.files.pictureTrash(for: rows[0], among: rows))
        XCTAssertEqual(b.files.pictureTrash(for: try XCTUnwrap(try b.files.rows(ResourceStore.imagesFile).first), among: rows)?.lastPathComponent, String(third.id))
        // several at once: one that can't go stays, the other goes
        let fourth = try b.files.addPicture(from: try picture(b, "fourth.png"))
        refuse("/Images/\(third.id)", in: b)
        XCTAssertThrowsError(try b.files.deletePictures([third.id, fourth.id])) { XCTAssertTrue("\($0)".contains("1 was deleted"), "\($0)") }
        XCTAssertEqual(try b.files.pictures().map(\.id), [third.id])
    }

    // MARK: D-d

    func testASmallCopyIsMadeOnceAndAPictureThatCannotBeMadeSmallGivesNone() throws {
        let b = try Bench()
        let pic = try b.files.addPicture(from: try picture(b, "logo.png"))
        try? FileManager.default.removeItem(at: b.files.url("Images/1/.thumb.jpg"))
        XCTAssertNil(b.files.thumbnailThere(of: pic), "asking whether there is one makes none")
        XCTAssertFalse(b.exists("Images/1/.thumb.jpg"))
        XCTAssertEqual(b.files.makeThumbnail(of: pic)?.lastPathComponent, ".thumb.jpg")
        XCTAssertEqual(b.files.thumbnailThere(of: pic)?.lastPathComponent, ".thumb.jpg")
        // the file is not a picture any more (damaged, or replaced by hand): no small copy, and not the file itself
        try FileManager.default.removeItem(at: b.files.url("Images/1/.thumb.jpg"))
        try Data("not a picture".utf8).write(to: b.files.url(pic.filePath))
        XCTAssertNil(b.files.makeThumbnail(of: pic))
        try FileManager.default.removeItem(at: b.files.url(pic.filePath))
        XCTAssertNil(b.files.makeThumbnail(of: pic))
    }

    // MARK: E9

    func testAContactWithAPhotoThatCannotBeReadIsNotAddedAtAll() throws {
        let b = try Bench()
        var c = Contact()
        c.name = "Dana Whitfield"
        let bad = b.file("logo.svg", "<svg></svg>")
        XCTAssertThrowsError(try b.files.saveContact(c, photo: bad)) { XCTAssertTrue("\($0)".contains("nothing was saved"), "\($0)") }
        XCTAssertEqual(try b.files.contacts().count, 0, "the contact was added before the photo was looked at, and Add again made a second one")
        // the same sheet, the photo taken off: one contact
        let saved = try b.files.saveContact(c, photo: nil)
        XCTAssertEqual(try b.files.contacts().map(\.name), ["Dana Whitfield"])
        XCTAssertNil(b.files.contactPhoto(saved))
        // a good photo goes with the save; a bad one for a contact that is there changes nothing about it
        let good = try b.files.saveContact(saved, photo: try picture(b, "dana.png"))
        XCTAssertNotNil(b.files.contactPhoto(try XCTUnwrap(try b.files.contacts().first)))
        var renamed = good
        renamed.name = "Dana W."
        XCTAssertThrowsError(try b.files.saveContact(renamed, photo: bad))
        XCTAssertEqual(try b.files.contacts().map(\.name), ["Dana Whitfield"])
        try b.files.saveContact(try XCTUnwrap(try b.files.contacts().first), photo: nil, removePhoto: true)
        XCTAssertNil(b.files.contactPhoto(try XCTUnwrap(try b.files.contacts().first)))
    }

    // MARK: E12

    func testTheWholeDataFolderIsPackedFromACopyAndNeverIntoItself() throws {
        let b = try Bench()
        try b.files.createNote(title: "Kept", body: "words")
        let out = scratchFolder("out")
        defer { try? FileManager.default.removeItem(at: out) }
        let zip = out.appendingPathComponent("everything.zip")
        try Data("last week's backup".utf8).write(to: zip)
        let before = try FileManager.default.subpathsOfDirectory(atPath: b.root.path).sorted()
        try b.store.backupEverything(to: zip)
        let names = Zip.names(of: zip)
        XCTAssertTrue(names.contains { $0.hasSuffix("\(b.root.lastPathComponent)/resources.json") }, "\(names.prefix(5))")
        XCTAssertTrue(names.contains { $0.hasSuffix("Acme_LLC/Notes/notes.json") })
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: b.root.path).sorted(), before, "the data folder itself is only read")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), ["everything.zip"], "nothing else is left beside the backup")
        XCTAssertThrowsError(try b.store.backupEverything(to: b.root.appendingPathComponent("inside.zip")))
        XCTAssertThrowsError(try b.store.backupEverything(to: b.files.folder.appendingPathComponent("Documents/inside.zip")))
    }

    // MARK: E13

    func testEverySectionOfTheInfoPageIsInOneOfItsKindsGroups() {
        for type in ResourceType.allCases {
            let groups = Set(InfoRegistry.groups(for: type).map(\.key))
            for section in InfoRegistry.sections(for: type) {
                XCTAssertTrue(groups.contains(section.groupKey), "\(type.rawValue): \(section.name) is in \"\(section.groupKey)\", which that kind does not show, so it could never be reached")
            }
        }
        // a project's Time tracking is under Planning (it was under a group a project does not have)
        XCTAssertEqual(InfoRegistry.section("time-entries", for: .project)?.groupKey, "Planning")
    }

    // MARK: E14

    func testADataFolderIsNeverStartedInsideAnotherOne() throws {
        let b = try Bench()
        // inside a resource (some of its folders are kept empty), and a new folder made inside the data folder
        for inside in [b.files.folder.appendingPathComponent("Mileage"), b.root.appendingPathComponent("New Folder"), b.files.folder.appendingPathComponent("Documents/deeper/still")] {
            let problem = DataStore.problem(with: inside)
            XCTAssertTrue(problem?.contains("inside a My Business Manager data folder") ?? false, "\(inside.path): \(problem ?? "allowed")")
            XCTAssertThrowsError(try DataStore.open(inside))
            XCTAssertFalse(FileManager.default.fileExists(atPath: inside.appendingPathComponent("resources.json").path))
        }
        XCTAssertEqual(DataStore.dataFolder(above: b.files.folder.appendingPathComponent("Mileage"))?.standardizedFileURL.path, b.root.standardizedFileURL.path)
        // the data folder itself, and a folder beside it, are as before
        XCTAssertNil(DataStore.problem(with: b.root))
        XCTAssertNil(DataStore.problem(with: b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-beside")))
        XCTAssertNil(DataStore.dataFolder(above: b.root))
    }

    // MARK: E20

    func testCompletingAOneTimeComplianceEventWritesTheDayOnThisMac() throws {
        let b = try Bench()
        let compliance = try XCTUnwrap(InfoRegistry.section("compliance", for: .business))
        try b.files.saveInfoRow(compliance, id: nil, ["title": "BOI filing", "kind": "boi_filing", "due_date": "2027-01-20", "recurrence": "once"])
        let r = try XCTUnwrap(b.files.reminders(to: "2027-12-31", today: "2026-12-26").first { $0.kind == "compliance" })
        try b.files.completeReminder(r)
        let done = try XCTUnwrap(try b.files.rows(compliance.file).first?["completed_at"]?.string)
        XCTAssertEqual(done, Clock.today(), "a date, so the local day: it was a world-time stamp, a day ahead in the evening")
        XCTAssertTrue(Clock.isRealDay(done))
    }

    // MARK: E21

    func testAnEventsTimeIsReadHoweverTheClockHandsItOverAndShownOneWay() throws {
        let b = try Bench()
        let event = try b.files.saveEvent(id: nil, title: "Kickoff", date: "2026-12-29", time: "2:30 PM")
        XCTAssertEqual(event.time, "14:30", "the file keeps the 24-hour form the web version wrote")
        XCTAssertEqual(try b.files.rows(ResourceStore.eventsFile).first?["event_time"]?.string, "14:30")
        XCTAssertEqual(try b.files.saveEvent(id: event.id, title: "Kickoff", date: "2026-12-29", time: "9:05").time, "09:05")
        XCTAssertEqual(try b.files.saveEvent(id: event.id, title: "Kickoff", date: "2026-12-29", time: "12:00 AM").time, "00:00")
        XCTAssertNil(try b.files.saveEvent(id: event.id, title: "Kickoff", date: "2026-12-29", time: " ").time)
        for bad in ["25:00", "half past two", "10"] {
            XCTAssertThrowsError(try b.files.saveEvent(id: event.id, title: "Kickoff", date: "2026-12-29", time: bad)) { XCTAssertTrue("\($0)".contains("clock"), "\($0)") }
        }
        try b.files.saveEvent(id: event.id, title: "Kickoff", date: "2026-12-29", time: "14:30", notes: "Bring the plan")
        let reminder = try XCTUnwrap(b.files.reminders(to: "2027-01-31", today: "2026-12-26").first { $0.kind == "calendar_event" })
        XCTAssertEqual(reminder.detail, "2:30 PM · Bring the plan", "shown like every other time in the app")
        XCTAssertFalse(b.files.search("2:30 PM").isEmpty)
        XCTAssertEqual(TimeOfDay.clock24("2:30 pm"), "14:30")
        XCTAssertEqual(TimeOfDay.clock24("12:15 AM"), "00:15")
        XCTAssertNil(TimeOfDay.clock24("soon"))
        XCTAssertEqual(TimeOfDay.shown("09:05"), "9:05 AM")
        XCTAssertEqual(TimeOfDay.shown("after lunch"), "after lunch")
    }

    // MARK: reads that write nothing (A18, with E22)

    func testSearchAndTheAssistantsReadsWriteNothing() throws {
        let b = try Bench()
        try b.files.createNote(title: "Listed", body: "alpha words")
        // a text file put into Notes by hand, not yet taken in
        let stray = b.files.url("Notes/2026/12/By_hand.md")
        try FileManager.default.createDirectory(at: stray.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("alpha stray".utf8).write(to: stray)
        let list = try Data(contentsOf: b.files.url(ResourceStore.notesFile)), ids = try Data(contentsOf: b.files.url(ResourceStore.idsFile))
        XCTAssertEqual(b.files.search("alpha").filter { $0.page == .notes }.count, 1)
        XCTAssertEqual(try b.files.notes(takingIn: false).count, 1)
        XCTAssertEqual(try Data(contentsOf: b.files.url(ResourceStore.notesFile)), list, "a search wrote the list of notes")
        XCTAssertEqual(try Data(contentsOf: b.files.url(ResourceStore.idsFile)), ids)
        // no categories file yet: reading for the assistant makes none
        XCTAssertEqual(try b.files.categories(.contacts, writing: false).count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.files.url(CategoryKind.contacts.file).path))
        // the Notes page still takes the file in
        XCTAssertEqual(try b.files.notes().count, 2)
        XCTAssertEqual(b.files.search("alpha").filter { $0.page == .notes }.count, 2)
    }
}
