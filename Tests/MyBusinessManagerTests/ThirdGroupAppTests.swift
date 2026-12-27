import XCTest
import SwiftUI
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

/// The third group Matt picked from the review's list (December 26, 2026), the part that lives in the window:
/// D-a, D-d, D-e, D-f, D-g, D-h, E2 (rest), E10, E12 (rest), E14, E15, E17, E22, E23. Version 1.1.0.
@MainActor
final class ThirdGroupAppTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-third-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = { _, _, _ in true }
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = nil
    }

    private func ready() throws -> (AppModel, Resource, ResourceStore) {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent("data"))
        let made = try m.addResource(name: "Acme LLC", type: .business)
        return (m, made, try XCTUnwrap(m.files(of: made)))
    }
    private func window(_ m: AppModel, on resource: Resource?) -> WindowSession {
        let w = WindowSession()
        w.attach(m, opening: resource?.id)
        return w
    }

    // MARK: D-a, D-e

    func testTheGuestsBoxAloneDoesNotMakeMinutesUnsavedAndANewMeetingCanBeSavedAsItOpens() throws {
        let (_, _, files) = try ready()
        var m = Minutes()
        m.meetingDate = "2026-12-01"
        m.guests = ["Pat Lee"]
        let saved = try files.saveMinutes(m)
        let state = MinutesState()
        try state.load(files)
        state.show(saved)
        state.editing = true
        XCTAssertFalse(state.dirty)
        // a Return after the last name, a letter typed and taken out again, spaces
        for same in [["Pat Lee", ""], ["Pat Lee", "", ""], [" Pat Lee "], ["", "Pat Lee"]] {
            state.draft.guests = same
            XCTAssertFalse(state.dirty, "\(same): leaving asked \"Discard unsaved changes?\" for nothing")
        }
        state.draft.guests = ["Pat Lee", "Sam Roe"]
        XCTAssertTrue(state.dirty)
        state.draft.guests = []
        XCTAssertTrue(state.dirty, "a guest taken out is a change")
        // a new meeting, left exactly as it opens: nothing "changed", and still it may be saved
        state.close()
        state.startNew()
        XCTAssertFalse(state.dirty)
        XCTAssertTrue(state.isNew, "Save was off until something was changed")
        XCTAssertNoThrow(try files.saveMinutes(state.draft))
        state.show(saved)
        XCTAssertFalse(state.isNew, "minutes that are only being read are not new")
    }

    // MARK: D-f

    func testANoteDeletedInAnotherWindowKeepsWhatWasBeingWrittenHere() throws {
        let (_, _, files) = try ready()
        let read = try files.createNote(title: "Only read", body: "words")
        let written = try files.createNote(title: "Being written", body: "first draft")
        let state = NotesState()
        try state.load(files)
        // nothing unsaved: it closes, and says why
        state.show(read, files)
        try files.deleteNote(id: read.id)
        try state.load(files)
        XCTAssertNil(state.selected)
        XCTAssertEqual(state.notice, "\"Only read\" was deleted in another window.")
        state.notice = nil
        // words not saved yet: they stay, and Save can keep them
        state.show(written, files)
        state.text = "first draft and an hour of typing"
        XCTAssertTrue(state.dirty)
        try files.deleteNote(id: written.id)
        try state.load(files)
        XCTAssertEqual(state.text, "first draft and an hour of typing", "the note closed without a word, with what was typed")
        XCTAssertTrue(state.deletedElsewhere)
        XCTAssertTrue(state.notice?.contains("Save keeps it as a new note") ?? false)
        state.notice = nil
        try state.load(files)
        XCTAssertNil(state.notice, "said once")
        XCTAssertEqual(state.text, "first draft and an hour of typing")
        // deleted in THIS window: no notice
        let own = try files.createNote(title: "Own", body: "x")
        state.show(own, files)
        try files.deleteNote(id: own.id)
        state.show(nil, files)
        try state.load(files)
        XCTAssertNil(state.notice)
    }

    func testMinutesDeletedInAnotherWindowKeepWhatWasBeingWrittenHere() throws {
        let (_, _, files) = try ready()
        var m = Minutes()
        m.meetingDate = "2026-12-01"
        let saved = try files.saveMinutes(m)
        let state = MinutesState()
        try state.load(files)
        state.show(saved)
        state.editing = true
        state.draft.notes = "- everything said in the meeting"
        try files.deleteMinutes(id: saved.id, path: saved.filePath)
        try state.load(files)
        XCTAssertTrue(state.open, "the minutes closed without a word, with what was typed")
        XCTAssertEqual(state.draft.notes, "- everything said in the meeting")
        XCTAssertTrue(state.isNew, "they are a meeting that has not been saved yet")
        XCTAssertTrue(state.dirty)
        XCTAssertTrue(state.notice?.contains("deleted in another window") ?? false)
        let again = try files.saveMinutes(state.draft)
        XCTAssertEqual(try files.minutes().map(\.notes), ["- everything said in the meeting"])
        XCTAssertNotEqual(again.id, saved.id, "a number is never used twice")
        // nothing being changed: closed, with a word
        state.notice = nil
        state.show(again)
        try files.deleteMinutes(id: again.id, path: again.filePath)
        try state.load(files)
        XCTAssertFalse(state.open)
        XCTAssertTrue(state.notice?.contains("deleted in another window") ?? false)
    }

    // MARK: D-g

    func testPastedWindowsLineEndsLeaveNoInvisibleMark() {
        XCTAssertEqual(NoteTextView.plainLines("first\r\nsecond\rthird\u{2028}fourth\u{2029}fifth\nsixth"), "first\nsecond\nthird\nfourth\nfifth\nsixth")
        XCTAssertEqual(NoteTextView.plainLines("nothing to change"), "nothing to change")
        let e = NoteEditorController(look: NoteLook(Palette()))
        e.load("- one\n")
        e.view.setSelectedRange(NSRange(location: 3, length: 0))
        e.view.insertText("\r\ntwo\r\nthree", replacementRange: e.view.selectedRange())
        XCTAssertFalse(e.storage.string.unicodeScalars.contains("\r"), "the \\r stayed in the note until it was saved and opened again")
        XCTAssertEqual(e.markdown, "- one\n- two\n- three\n")
        // a paste comes in the same way
        let board = NSPasteboard(name: NSPasteboard.Name("mbm-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("\r\nfour", forType: .string)
        e.view.setSelectedRange(NSRange(location: (e.storage.string as NSString).range(of: "three").upperBound, length: 0))
        XCTAssertTrue(e.view.readSelection(from: board, type: .string))
        XCTAssertFalse(e.storage.string.unicodeScalars.contains("\r"))
        XCTAssertEqual(e.markdown, "- one\n- two\n- three\n- four\n")
    }

    // MARK: D-h, D-d

    func testAFileThatIsGoneIsSaidAndASmallPictureIsReadAwayFromTheWindow() async throws {
        let (m, _, files) = try ready()
        let source = folder.appendingPathComponent("lease.txt")
        try Data("the lease".utf8).write(to: source)
        let doc = try files.addDocument(from: source, category: "General")
        XCTAssertTrue(Files.isThere(files.url(doc.filePath), doc.title, m))
        XCTAssertNil(m.notice)
        try FileManager.default.removeItem(at: files.url(doc.filePath))
        XCTAssertFalse(Files.isThere(files.url(doc.filePath), doc.title, m))
        XCTAssertEqual(m.notice?.isError, true, "Look, Open and Show in Finder did nothing, without a word")
        XCTAssertTrue(m.notice?.text.contains("no longer in the data folder") ?? false)
        // the grid's small pictures
        let png = folder.appendingPathComponent("logo.png")
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!.write(to: png)
        let pic = try files.addPicture(from: png)
        try? FileManager.default.removeItem(at: files.url("Images/\(pic.id)/.thumb.jpg"))
        let image = await Thumbs.image(of: pic, in: files)
        XCTAssertNotNil(image)
        XCTAssertNotNil(files.thumbnailThere(of: pic), "made the first time it is asked for")
        // one that can't be made small: nothing, and it is not tried again (nor loaded whole in its place)
        let other = try files.addPicture(from: png)
        try? FileManager.default.removeItem(at: files.url("Images/\(other.id)/.thumb.jpg"))
        try Data("not a picture any more".utf8).write(to: files.url(other.filePath))
        let none = await Thumbs.image(of: other, in: files)
        XCTAssertNil(none)
        try Data(contentsOf: png).write(to: files.url(other.filePath))
        let still = await Thumbs.image(of: other, in: files)
        XCTAssertNil(still, "remembered as one that can't be made, for this file as it was listed")
    }

    // MARK: E10

    func testACopiedSecretIsMarkedAsOneAndTakenOffAgain() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("mbm-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        SecretClipboard.copy("hunter2", to: board, keptFor: 0.3)
        XCTAssertEqual(board.string(forType: .string), "hunter2")
        XCTAssertTrue(board.types?.contains(SecretClipboard.concealed) ?? false, "clipboard-history tools go by this mark and do not record it")
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertNil(board.string(forType: .string), "it stayed on the clipboard for good")
        // something else copied in the meantime is not the app's to clear
        SecretClipboard.copy("hunter2", to: board, keptFor: 0.3)
        board.clearContents()
        board.setString("a phone number", forType: .string)
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertEqual(board.string(forType: .string), "a phone number")
    }

    // MARK: E12

    func testWorkDoneInTheBackgroundSaysWhatWentWrong() async {
        let fine = await BackupPage.inBackground { XCTAssertFalse(Thread.isMainThread, "a large backup stopped the whole window") }
        XCTAssertNil(fine)
        let failed = await BackupPage.inBackground { throw FileProblem("No room on the disk.") }
        XCTAssertEqual(failed, "No room on the disk.")
    }

    // MARK: E14

    func testAnEmptyFolderChosenForAMissingDataFolderIsAskedAboutFirst() throws {
        let m = AppModel()
        let empty = folder.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        var asked: [String] = []
        Confirm.answer = { title, _, _ in asked.append(title); return false }
        XCTAssertFalse(try m.useInPlaceOfMissing(empty))
        XCTAssertEqual(asked, ["Start a new, empty data folder?"], "it started a brand-new data folder at once")
        XCTAssertFalse(FileManager.default.fileExists(atPath: empty.appendingPathComponent("resources.json").path))
        XCTAssertNil(m.store)
        // yes: it is started
        Confirm.answer = { _, _, _ in true }
        XCTAssertTrue(try m.useInPlaceOfMissing(empty))
        XCTAssertTrue(FileManager.default.fileExists(atPath: empty.appendingPathComponent("resources.json").path))
        // a folder that holds the data is opened without a question
        asked = []
        Confirm.answer = { title, _, _ in asked.append(title); return true }
        let other = AppModel()
        XCTAssertTrue(try other.useInPlaceOfMissing(empty))
        XCTAssertEqual(asked, [])
        // and one inside a data folder is refused
        XCTAssertThrowsError(try other.useInPlaceOfMissing(empty.appendingPathComponent("New Folder")))
    }

    // MARK: E15

    func testANewDayIsToldToEveryPage() throws {
        let (m, resource, _) = try ready()
        let was = m.saves[resource.id] ?? 0
        m.dayMayHaveChanged(today: m.day)
        XCTAssertEqual(m.saves[resource.id] ?? 0, was, "the same day: nothing happens")
        m.dayMayHaveChanged(today: "2099-01-01")
        XCTAssertEqual(m.day, "2099-01-01", "the Dashboard and the Calendar kept yesterday's date until something was clicked")
        XCTAssertGreaterThan(m.saves[resource.id] ?? 0, was, "what is due is read again")
        // the Mac's own word that the day changed reaches the model
        m.dayMayHaveChanged(today: "2000-01-01")
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        let heard = expectation(description: "the day")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { heard.fulfill() }
        wait(for: [heard], timeout: 2)
        XCTAssertEqual(m.day, Clock.today())
    }

    // MARK: E17

    func testAMoneyBoxSaysDollarsOnce() {
        var money = 0
        for type in ResourceType.allCases {
            for section in InfoRegistry.sections(for: type) {
                for field in section.fields where field.kind == .cents {
                    money += 1
                    let label = InfoFormSheet.moneyLabel(field.label, isMoney: true)
                    XCTAssertEqual(label.components(separatedBy: "($)").count - 1, 1, "\(type.rawValue) / \(section.name): \"\(label)\"")
                }
            }
        }
        XCTAssertGreaterThan(money, 10)
        XCTAssertEqual(InfoFormSheet.moneyLabel("Renewal cost ($)", isMoney: true), "Renewal cost ($)")
        XCTAssertEqual(InfoFormSheet.moneyLabel("Worth", isMoney: true), "Worth ($)")
        XCTAssertEqual(InfoFormSheet.moneyLabel("Seats", isMoney: false), "Seats")
    }

    // MARK: E22

    func testASearchRunsAwayFromTheWindowAndOneThatWasCalledOffGivesNothing() async throws {
        let (_, _, files) = try ready()
        try files.createNote(title: "Lease terms", body: "the lease runs to 2029")
        let found = await SearchPage.find("lease", in: files, off: [], pause: 0)
        XCTAssertEqual(found?.map(\.title), ["Lease terms"])
        // another key was pressed during the pause: this question is dropped, and nothing is read for it
        let task = Task { await SearchPage.find("lease", in: files, off: [], pause: 0.5) }
        try await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        let dropped = await task.value
        XCTAssertNil(dropped)
    }

    // MARK: E23, E2

    func testSettingsBeingTriedBelongToTheWindowThatIsOnSettings() throws {
        let (m, resource, _) = try ready()
        let other = try m.addResource(name: "Second LLC", type: .business)
        let a = window(m, on: resource), b = window(m, on: resource)
        a.go(.settings)
        var tried = m.settings
        tried.accentColor = "#AA0000"
        m.preview = tried
        // another window opening a resource, going to a page, or going back to Choose a resource leaves it alone
        b.open(other)
        XCTAssertEqual(m.preview, tried, "window B put window A's tried settings back without a word")
        b.go(.notes)
        b.closeResource()
        XCTAssertEqual(m.preview, tried)
        // the window that is on Settings puts them away when it leaves…
        a.go(.dashboard)
        XCTAssertNil(m.preview)
        // …when it closes…
        a.go(.settings)
        m.preview = tried
        a.closing()
        XCTAssertNil(m.preview, "the tried look stayed on every other window")
        // …and when its resource is deleted from another window
        m.preview = tried
        a.settle(with: [other])
        XCTAssertNil(m.preview)
    }

    func testATriedTextSizeIsNotPutBackWhileAnotherWindowHasUnsavedWords() throws {
        let (m, resource, _) = try ready()
        let a = window(m, on: resource), b = window(m, on: resource)
        a.go(.settings)
        var tried = m.settings
        tried.textScale = 1.2
        tried.accentColor = "#AA0000"
        m.preview = tried                                      // allowed: nothing was unsaved at that moment
        var typing = true
        b.mayLeave = { !typing }
        b.unsaved = { typing }                                 // …and then typing began in the other window
        a.go(.dashboard)                                       // leaving Settings puts what was tried away
        XCTAssertEqual(m.shownSettings.textScale, 1.2, "going back to the saved size drew every window again, and the words were gone")
        XCTAssertEqual(m.shownSettings.accentColor, m.settings.accentColor, "everything else that was tried is put back")
        XCTAssertTrue(m.holdsSize)
        XCTAssertEqual(m.notice?.isError, true)
        // Put Back pressed again while the words are still unsaved: still held
        m.dropPreview()
        XCTAssertEqual(m.shownSettings.textScale, 1.2)
        // the words are saved (or the note closed): the size goes back by itself
        typing = false
        m.releaseHeldSize()
        XCTAssertNil(m.preview)
        XCTAssertFalse(m.holdsSize)
        XCTAssertEqual(m.shownSettings.textScale, m.settings.textScale)
        // with nothing unsaved anywhere, a tried size is put back at once, as before
        a.go(.settings)
        m.preview = tried
        a.go(.dashboard)
        XCTAssertNil(m.preview)
    }

    // MARK: the last group: A7, A11

    func testADataFolderThatIsThereButCannotBeOpenedSaysWhy() throws {
        let (m, _, _) = try ready()
        let root = try XCTUnwrap(m.store?.root)
        let list = root.appendingPathComponent("resources.json")
        let good = try Data(contentsOf: list)
        try Data("[{\"business_id\": 1,\n  \"name\": ".utf8).write(to: list)         // cut off in a hand edit
        let next = AppModel()                                    // the app is started again
        guard case .damaged(let path, let reason) = next.stage else { return XCTFail("the screen said the folder \"can't be found… plug the disk in\": \(next.stage)") }
        XCTAssertEqual(path, root.path)
        XCTAssertTrue(reason.contains("damaged"), reason)
        XCTAssertTrue(reason.contains("Line 2"), "the reason, with the line, was thrown away: \(reason)")
        XCTAssertNil(next.store)
        XCTAssertEqual(try String(contentsOf: list, encoding: .utf8), "[{\"business_id\": 1,\n  \"name\": ", "nothing is written over")
        // Try Again while it is still damaged: the same screen; once the file is put right, it opens
        next.tryRememberedFolderAgain()
        guard case .damaged = next.stage else { return XCTFail("\(next.stage)") }
        try good.write(to: list)
        next.tryRememberedFolderAgain()
        XCTAssertEqual(next.stage, .ready)
        XCTAssertEqual(next.resources.map(\.name), ["Acme LLC"])
        // a folder that is really gone is still "not there"
        try FileManager.default.moveItem(at: root, to: root.deletingLastPathComponent().appendingPathComponent("moved"))
        XCTAssertEqual(AppModel().stage, .missing(root.path))
    }

    func testAnArchivedResourceIsListedApartAndCanBeBroughtBackAndAnUnreadableLineIsCounted() throws {
        let (m, resource, _) = try ready()
        let list = try XCTUnwrap(m.store?.root.appendingPathComponent("resources.json"))
        var lines = try XCTUnwrap(JSON.parse(Data(contentsOf: list)).array)
        var line = try XCTUnwrap(lines[0].object)
        line["archived_at"] = .string("2026-01-05 10:00:00")
        lines[0] = .object(line)
        lines.append(.object([("business_id", .string("9")), ("name", .string("By hand"))]))
        try JSON.data(.array(lines)).write(to: list)
        m.reload()
        XCTAssertEqual(m.resources(of: .business), [], "an archived resource is not among the cards")
        XCTAssertEqual(m.archived.map(\.name), ["Acme LLC"], "…but it is listed under them (it was shown nowhere, with its name still taken)")
        XCTAssertEqual(m.unreadableResources, 1)
        // the answer is no: nothing changes
        Confirm.answer = { _, _, _ in false }
        m.bringBack(try XCTUnwrap(m.archived.first))
        XCTAssertEqual(m.archived.count, 1)
        Confirm.answer = { _, _, _ in true }
        m.bringBack(try XCTUnwrap(m.archived.first))
        XCTAssertEqual(m.archived, [])
        XCTAssertEqual(m.resources(of: .business).map(\.id), [resource.id])
        XCTAssertEqual(m.unreadableResources, 1, "the line that can't be read is still there, untouched")
    }
}
