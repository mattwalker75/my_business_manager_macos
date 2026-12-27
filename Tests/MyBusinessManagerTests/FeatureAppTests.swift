import XCTest
import SwiftUI
import PDFKit
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

/// The features of version 1.1.0 that live in the window (Matt's pick of December 26, 2026).
@MainActor
final class FeatureAppTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-feature-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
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

    /// A picture of words, as a scanner or a phone makes one.
    private func picture(of words: String) -> NSImage {
        let size = NSSize(width: 1200, height: 300)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        (words as NSString).draw(at: NSPoint(x: 40, y: 110), withAttributes: [.font: NSFont.systemFont(ofSize: 64, weight: .medium), .foregroundColor: NSColor.black])
        image.unlockFocus()
        return image
    }

    // MARK: UP14

    func testTheWordsInAPhotographAndInAScannedPDFAreReadOnThisMac() throws {
        let shot = picture(of: "Harbor Hardware 315.00")
        let png = folder.appendingPathComponent("receipt.png")
        let tiff = try XCTUnwrap(shot.tiffRepresentation), bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: png)
        XCTAssertTrue(ScanWords.isScan(png))
        XCTAssertNil(ScanWords.alreadyRead(png), "nothing is read until it is asked for, away from the window")
        let read = try XCTUnwrap(ScanWords.read(png))
        XCTAssertTrue(read.contains("Harbor Hardware"), read)
        XCTAssertTrue(read.contains("315"), read)
        XCTAssertEqual(ScanWords.alreadyRead(png), read, "kept, so it is read once")
        // a scanned PDF: its page is a picture, and it has no text of its own
        let pdf = PDFDocument()
        pdf.insert(try XCTUnwrap(PDFPage(image: picture(of: "Lease renewal 2027"))), at: 0)
        let scan = folder.appendingPathComponent("scan.pdf")
        XCTAssertTrue(pdf.write(to: scan))
        XCTAssertTrue(ScanWords.isScan(scan))
        XCTAssertTrue(try XCTUnwrap(ScanWords.read(scan)).contains("Lease renewal"))
        // a PDF that has its text is not a scan, and a text file is not either
        let words = folder.appendingPathComponent("words.txt")
        try Data("plain".utf8).write(to: words)
        XCTAssertFalse(ScanWords.isScan(words))
        // Search finds a document and a picture by the words read in them (and only once they are read)
        let (_, _, files) = try ready()
        let doc = try files.addDocument(from: scan, category: "General")
        let pic = try files.addPicture(from: png)
        XCTAssertEqual(files.search("renewal") { DocumentWords.read($0) }.count, 0, "not read yet: Search does not wait for it")
        XCTAssertEqual(Set(ScanWords.waiting(in: files).map(\.lastPathComponent)), [files.url(doc.filePath).lastPathComponent, files.url(pic.filePath).lastPathComponent])
        for file in ScanWords.waiting(in: files) { ScanWords.read(file) }
        XCTAssertEqual(ScanWords.waiting(in: files), [])
        XCTAssertEqual(files.search("renewal") { DocumentWords.read($0) }.map(\.kind), ["Document"])
        XCTAssertEqual(files.search("hardware") { DocumentWords.read($0) }.map(\.kind), ["Image"])
        // what was read is in the app's own folder, never in the data folder
        XCTAssertFalse(try FileManager.default.subpathsOfDirectory(atPath: files.folder.path).contains { $0.hasSuffix(".txt") && $0.count > 60 })
    }

    // MARK: UP12 in the editor

    func testALinkToARecordIsMadeAndFollowedInTheEditor() throws {
        let e = NoteEditorController(look: NoteLook(Palette()))
        e.load("Call Dana about the rent\n")
        let r = (e.storage.string as NSString).range(of: "Dana")
        e.view.setSelectedRange(r)
        e.link("mbm-nav:/contacts?focus=7", name: e.linkDraft().name)
        XCTAssertEqual(e.markdown, "Call [Dana](mbm-nav:/contacts?focus=7) about the rent\n", "the address of a record is kept as it is, not turned into a web address")
        // with nothing selected, the record's own name is put in
        e.view.setSelectedRange(NSRange(location: e.storage.length - 1, length: 0))
        e.link(AssistantLink.to(.ledger, errand: "find|Dockside Offices"), name: " Dockside Offices")
        XCTAssertTrue(e.markdown.contains("[Dockside Offices](mbm-nav:/ledger?go=find%7CDockside%20Offices)"), e.markdown)
        // a click on it goes to the record, inside the app
        var followed: AssistantLink?
        e.followRecord = { followed = $0 }
        XCTAssertTrue(e.textView(e.view, clickedOnLink: "mbm-nav:/contacts?focus=7", at: r.location))
        XCTAssertEqual(followed?.page, .contacts)
        XCTAssertEqual(followed?.errand, "focus|7")
        XCTAssertTrue(e.textView(e.view, clickedOnLink: "mbm-nav:/ledger?go=find%7CDockside%20Offices", at: 0))
        XCTAssertEqual(followed?.errand, "find|Dockside Offices")
        // opened again, the note is as it was saved
        let again = NoteEditorController(look: NoteLook(Palette()))
        again.load(e.markdown)
        XCTAssertEqual(again.markdown, e.markdown)
    }

    // MARK: UP3 in the sheet

    func testTheSplitEditorSaysWhatIsStillToPlace() {
        var parts = [TxnSheet.Part(category: "Office supplies", amount: "60"), TxnSheet.Part(category: "Meals", amount: "25.50")]
        XCTAssertEqual(TxnSheet.placed(parts, of: "100").sum, 8_550)
        XCTAssertEqual(TxnSheet.placed(parts, of: "100").left, 1_450)
        parts.append(TxnSheet.Part(amount: "14.50"))
        XCTAssertEqual(TxnSheet.placed(parts, of: "100.00").left, 0)
        XCTAssertNil(TxnSheet.placed(parts, of: "").left, "no whole amount typed yet")
        XCTAssertEqual(TxnSheet.placed(parts, of: "90").left, -1_000)
    }

    // MARK: UP16

    func testDueDatesAreHandedToTheMacSoonestFirstWithAWeeksWarning() throws {
        let (m, _, files) = try ready()
        try files.saveEvent(id: nil, title: "Soon", date: "2099-01-03")
        try files.saveEvent(id: nil, title: "Later", date: "2099-03-01")
        let due = m.dueEverywhere(days: 40_000).filter { $0.reminder.dueDate.hasPrefix("2099") }
        XCTAssertEqual(due.map(\.reminder.title), ["Soon", "Later"])
        XCTAssertEqual(due.first?.resource, "Acme LLC")
        let plan = DueNotifications.plan(due, today: "2099-01-01")
        XCTAssertEqual(plan.map { "\($0.day) \($0.title)" }, ["2099-01-03 Due today: Soon", "2099-02-22 Due in a week: Later", "2099-03-01 Due today: Later"],
                       "on the day, and a week before when that is still to come")
        XCTAssertEqual(Set(plan.map(\.id)).count, plan.count)
        XCTAssertEqual(DueNotifications.plan(due, today: "2099-01-01", most: 2).count, 2, "the Mac keeps only so many waiting: the soonest are handed over")
        XCTAssertEqual(DueNotifications.plan(due, today: "2099-06-01").count, 0, "what is past is not announced")
        XCTAssertFalse(DueNotifications.available, "a test run never touches the Mac's notifications")
        // the calendar file is written only when its switch is on
        try? FileManager.default.removeItem(at: AppModel.calendarFileURL)
        m.publishDueDates()
        XCTAssertFalse(FileManager.default.fileExists(atPath: AppModel.calendarFileURL.path))
        try files.saveEvent(id: nil, title: "In ten days", date: try XCTUnwrap(Aging.day(Clock.today(), plus: 10)))
        var s = m.settings
        s.calendarFile = true
        XCTAssertTrue(m.saveSettings(s))
        let written = try String(contentsOf: AppModel.calendarFileURL, encoding: .utf8)
        XCTAssertTrue(written.contains("SUMMARY:In ten days (Acme LLC)"), written)
        XCTAssertFalse(written.contains("Soon"), "what is more than a year or so off is not in the file yet")
        s.calendarFile = false
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertFalse(FileManager.default.fileExists(atPath: AppModel.calendarFileURL.path), "switched off, the file goes: a calendar would go on showing old dates")
    }

    // MARK: UP15

    func testQuittingWhileABackupRunsAsksFirst() throws {
        let (m, _, _) = try ready()
        var asked: [String] = []
        Confirm.answer = { title, _, _ in asked.append(title); return false }
        XCTAssertTrue(m.mayQuit())
        XCTAssertEqual(asked, [])
        m.backupRunning = true
        XCTAssertFalse(m.mayQuit(), "quitting cut the backup off without a word")
        XCTAssertEqual(asked, ["A backup is running"])
        Confirm.answer = { _, _, _ in true }
        XCTAssertTrue(m.mayQuit())
        m.backupRunning = false
        XCTAssertNil(m.lastBackupWords(m.settings.backup), "no folder chosen: nothing to say")
    }

    // MARK: UP18

    func testUndoTakesTheLastChangeBackTellsEveryPageAndIsWrittenIntoTheHistory() throws {
        AppModel.undoInTests = true
        defer { AppModel.undoInTests = false }
        let (m, resource, files) = try ready()
        let journal = try XCTUnwrap(m.store?.journal)
        XCTAssertTrue(journal.isOn)
        XCTAssertNil(m.undoWords)
        try journal.step { try files.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Dockside Offices", amount: 140_000) }
        m.refreshUndo()
        XCTAssertEqual(m.undoWords, "the change to the Ledger")
        let before = m.saves[resource.id] ?? 0
        m.undoRecords()
        XCTAssertEqual(try files.transactions().count, 0)
        XCTAssertEqual(m.notice?.text, "Undone: the change to the Ledger")
        XCTAssertGreaterThan(m.saves[resource.id] ?? 0, before, "every page reads again")
        XCTAssertNil(m.undoWords)
        XCTAssertEqual(m.redoWords, "the change to the Ledger")
        XCTAssertEqual(try files.ledgerChanges().first?.what, "undone", "the history says it was undone; it is not itself undone")
        m.redoRecords()
        XCTAssertEqual(try files.transactions().map(\.counterparty), ["Dockside Offices"])
        XCTAssertEqual(m.undoWords, "the change to the Ledger")
        // with unsaved words in a window, the records are not changed under them
        let window = WindowSession()
        window.attach(m, opening: resource.id)
        window.unsaved = { true }
        m.undoRecords()
        XCTAssertEqual(try files.transactions().count, 1)
        XCTAssertEqual(m.notice?.isError, true)
        window.unsaved = nil
        // nothing to undo says so, and changes nothing
        m.undoRecords()
        m.undoRecords()
        XCTAssertEqual(m.notice?.isError, true)
        // what the app does by itself (recurring invoices at the start of a day) is not a step
        journal.clear()
        m.runRecurring()
        m.refreshUndo()
        XCTAssertNil(m.undoWords)
    }
}
