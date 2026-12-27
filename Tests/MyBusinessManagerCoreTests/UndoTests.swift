import XCTest
@testable import MyBusinessManagerCore

/// Undo for the records (UP18, version 1.1.0): a change is taken back by putting the files it touched back.
final class UndoTests: XCTestCase {
    private func on(_ b: Bench) -> UndoJournal {
        b.store.journal.isOn = true
        return b.store.journal
    }
    /// Every file of the resource with what it holds, the numbers given out and the Ledger's history left aside.
    private func picture(_ b: Bench) -> [String: Data] {
        var out: [String: Data] = [:]
        for case let url as URL in FileManager.default.enumerator(at: b.files.folder, includingPropertiesForKeys: [.isRegularFileKey]) ?? FileManager.DirectoryEnumerator() {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, let inside = b.files.relativePath(of: url) else { continue }
            if UndoJournal.unrecorded.contains(inside) || url.lastPathComponent.hasPrefix(".") { continue }
            out[inside] = try? Data(contentsOf: url)
        }
        return out
    }

    func testAChangeIsTakenBackAndDoneAgainFileForFile() throws {
        let b = try Bench()
        let f = b.files, j = on(b)
        try f.addTransaction(date: "2026-12-01", type: "Expense", counterparty: "Before", amount: 1_000)
        XCTAssertEqual(j.undoable.count, 0, "what is done outside a step is not recorded (only the app groups by turn)")
        let start = picture(b)
        // one step: a transaction added
        let added = try j.step { try f.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Dockside Offices", amount: 140_000, category: "Rent & lease") }
        let after = picture(b)
        XCTAssertEqual(j.undoName, "the change to the Ledger")
        XCTAssertEqual(try f.transactions().count, 2)
        let step = try j.undo()
        XCTAssertTrue(step.touchedLedger)
        XCTAssertEqual(picture(b), start, "every file is as it was, the year's .csv too")
        XCTAssertEqual(try f.transactions().map(\.counterparty), ["Before"])
        XCTAssertNil(j.undoName)
        XCTAssertEqual(j.redoName, "the change to the Ledger")
        try j.redo()
        XCTAssertEqual(picture(b), after)
        XCTAssertEqual(try f.transactions().first?.id, added.id)
        // a number is never used twice, undone or not
        try j.undo()
        XCTAssertGreaterThan(try f.addTransaction(date: "2026-12-13", type: "Expense", counterparty: "Next", amount: 100).id, added.id)
        // the Ledger was changed by something that was not a step: doing the undone change again would write over it
        XCTAssertThrowsError(try j.redo()) { XCTAssertTrue("\($0)".contains("changed since"), "\($0)") }
        XCTAssertEqual(try f.transactions().map(\.counterparty).sorted(), ["Before", "Next"], "nothing was written over")
        // a new step clears what could be done again
        try j.step { try f.createNote(title: "A new step", body: "x") }
        XCTAssertNil(j.redoName)
    }

    func testDeletingChangingAndFilesComeBack() throws {
        let b = try Bench()
        let f = b.files, j = on(b)
        let doc = try f.addDocument(from: b.file("lease.pdf", "the lease"), category: "Contracts")
        let note = try f.createNote(title: "Plan", body: "first words")
        var m = Minutes()
        m.meetingDate = "2026-12-01"
        m.subtitle = "Board sync"
        let minutes = try f.saveMinutes(m)
        let start = picture(b)
        // a document deleted: its file went to the Trash, and comes back
        try j.step { try f.deleteDocuments([doc.id]) }
        XCTAssertFalse(b.exists(doc.filePath))
        XCTAssertEqual(j.undoName, "the change to Documents")
        try j.undo()
        XCTAssertEqual(picture(b), start)
        XCTAssertEqual(try String(contentsOf: f.url(doc.filePath), encoding: .utf8), "the lease")
        try j.redo()
        XCTAssertFalse(b.exists(doc.filePath))
        XCTAssertEqual(try f.documents().count, 0)
        try j.undo()
        // a note's words changed, and a document added, in one step
        try j.step {
            try f.updateNote(id: note.id, title: "Plan B", body: "other words", tags: ["x"])
            try f.addDocument(from: b.file("deed.pdf", "the deed"), category: "Contracts")
        }
        XCTAssertEqual(j.undoName, "the change to Notes and Documents")
        try j.undo()
        XCTAssertEqual(picture(b), start, "the file that was copied in is taken out again, and the note reads as before")
        XCTAssertEqual(f.body(of: note), "first words")
        // a meeting renamed (its file goes by its day): undone, the file is back under its old name
        var later = minutes
        later.meetingDate = "2026-12-08"
        try j.step { try f.saveMinutes(later) }
        XCTAssertFalse(b.exists(minutes.filePath))
        try j.undo()
        XCTAssertEqual(picture(b), start, "the meeting was lost: its new file was taken away and its old one never put back")
        // a list deleted with its items
        let list = try f.createChecklist(title: "To do")
        try f.addItem(toList: list.id, text: "one")
        let withList = picture(b)
        try j.step { try f.deleteChecklist(id: list.id) }
        XCTAssertEqual(j.undoName, "the change to Lists")
        try j.undo()
        XCTAssertEqual(picture(b), withList)
    }

    func testAnUndoIsRefusedWhenTheFileWasChangedSinceAndNothingIsHalfDone() throws {
        let b = try Bench()
        let f = b.files, j = on(b)
        let t = try j.step { try f.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Dockside", amount: 140_000) }
        try j.step { try f.createNote(title: "Later", body: "words") }
        // the Ledger is changed by something that is not in the list (a hand edit, another program)
        var rows = try f.rows(ResourceStore.ledgerFile)
        rows[0]["counterparty"] = .string("Changed by hand")
        let outside = JSON.data(.array(rows.map { .object($0) }))
        try outside.write(to: f.url(ResourceStore.ledgerFile))
        try j.undo()                                             // the note: its own files are untouched
        XCTAssertEqual(try f.notes().count, 0)
        XCTAssertThrowsError(try j.undo()) { XCTAssertTrue("\($0)".contains("changed since"), "\($0)") }
        XCTAssertEqual(try Data(contentsOf: f.url(ResourceStore.ledgerFile)), outside, "nothing was changed")
        XCTAssertEqual(j.undoable.count, 1, "the step is still there")
        XCTAssertEqual(try f.transactions().first?.id, t.id)
        // nothing to undo or redo says so
        j.clear()
        XCTAssertThrowsError(try j.undo())
        XCTAssertThrowsError(try j.redo())
    }

    func testWhatTheAppDoesByItselfAndTheLockAreNotStepsAndOnlySoManyAreKept() throws {
        let b = try Bench()
        let f = b.files, j = on(b)
        try j.unrecorded { try j.step { try f.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "By itself", amount: 100) } }
        XCTAssertEqual(j.undoable.count, 0)
        try j.step { try f.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "By hand", amount: 100) }
        XCTAssertEqual(j.undoable.count, 1)
        try f.lockBooks(through: "2025-12-31")
        XCTAssertEqual(j.undoable.count, 0, "what was done before the books were locked is not undone across the lock")
        for i in 0..<(UndoJournal.most + 5) { try j.step { try f.createNote(title: "Note \(i)", body: "x") } }
        XCTAssertEqual(j.undoable.count, UndoJournal.most)
        // off: nothing is recorded, and nothing is kept
        j.clear()
        j.isOn = false
        try j.step { try f.createNote(title: "Unrecorded", body: "x") }
        XCTAssertEqual(j.undoable.count, 0)
        // the words for a step
        XCTAssertEqual(UndoJournal.words(for: ["Invoices/invoices.json", "Financials/transactions.json", "Financials/2026/transactions.csv"]), "the change to Invoices and the Ledger")
        XCTAssertEqual(UndoJournal.words(for: ["BusinessInfo/vendors.json"]), "the change to the Info page")
        XCTAssertEqual(UndoJournal.words(for: []), "the last change")
    }
}
