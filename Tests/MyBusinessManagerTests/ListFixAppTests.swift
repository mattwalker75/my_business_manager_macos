import XCTest
import SwiftUI
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

/// The second group Matt picked from the review's list (December 26, 2026), the part that lives in the window:
/// B17 (the sheet's kinds), D8 (through the editor), D10, D11, D12. Version 1.1.0.
@MainActor
final class ListFixAppTests: XCTestCase {
    private func editor(_ markdown: String) -> NoteEditorController {
        let e = NoteEditorController(look: NoteLook(Palette()))
        e.load(markdown)
        return e
    }
    private func range(_ words: String, in e: NoteEditorController) -> NSRange {
        let r = (e.storage.string as NSString).range(of: words)
        XCTAssertNotEqual(r.location, NSNotFound, "\"\(words)\" is not in the note")
        return r
    }
    private func type(_ text: String, in e: NoteEditorController) { e.view.insertText(text, replacementRange: e.view.selectedRange()) }

    // MARK: D8 through the editor

    func testTheEditorKeepsACodeBlocksLanguageWordAndALinksTitle() {
        let text = "Intro\n```swift\nlet x = 1\nlet y = 2\n```\nSee [the site](https://example.com \"Our home page\") today.\n"
        let e = editor(text)
        XCTAssertEqual(e.markdown, text, "opening the note and saving it lost what the editor does not show")
        XCTAssertFalse(e.storage.string.contains("swift"), "the word is kept, not shown")
        XCTAssertFalse(e.storage.string.contains("Our home page"))
        // typing in the block, in its first line and in a later one, keeps the word
        e.view.setSelectedRange(NSRange(location: NSMaxRange(range("let x = 1", in: e)), length: 0))
        type("0", in: e)
        e.view.setSelectedRange(NSRange(location: NSMaxRange(range("let y = 2", in: e)), length: 0))
        type("\nlet z = 3", in: e)
        XCTAssertEqual(e.markdown, "Intro\n```swift\nlet x = 10\nlet y = 2\nlet z = 3\n```\nSee [the site](https://example.com \"Our home page\") today.\n")
        // typing inside the link's words keeps its title; so does making part of it bold
        e.view.setSelectedRange(NSRange(location: NSMaxRange(range("the si", in: e)), length: 0))
        type("gh", in: e)
        XCTAssertTrue(e.markdown.contains("[the sighte](https://example.com \"Our home page\")"), e.markdown)
        // another address: the title that went with the old one goes
        e.view.setSelectedRange(NSRange(location: range("sighte", in: e).location + 1, length: 0))
        e.link("https://example.org", name: "the sighte")
        XCTAssertTrue(e.markdown.contains("[the sighte](https://example.org)"), e.markdown)
        XCTAssertFalse(e.markdown.contains("Our home page"))
        // a code block turned back into ordinary words takes no word with it
        let block = editor("```sh\nls\n```\n")
        block.view.setSelectedRange(NSRange(location: 0, length: 2))
        block.set(.code)                                     // what they all are already: back to ordinary text
        XCTAssertEqual(block.markdown, "ls\n")
        block.view.setSelectedRange(NSRange(location: 0, length: 2))
        block.set(.code)
        XCTAssertEqual(block.markdown, "```\nls\n```\n", "the word came back with a new block")
    }

    /// Whatever a note file holds of these, opening it in the editor and saving it changes nothing.
    func testOpeningAndSavingAnyNoteWithTitlesAndCodeWordsChangesNothing() {
        var dice = SmallDice(8)
        let words = ["word", "two words", "a", "é", "1.5", "x_y"]
        let links: [String?] = [nil, nil, "https://example.com", "ftp://files.example.com/pub", "mailto:x@example.com"]
        let titles: [String?] = [nil, "Home", "Our \"home\" page", "ends with \\", "it's (here)"]
        let infos: [String?] = [nil, "swift", "sh", "python title=\"main.py\""]
        for round in 0..<400 {
            var doc: [NotePara] = []
            for _ in 0..<(1 + dice.below(6)) {
                switch dice.below(6) {
                case 0:
                    let info = infos[dice.below(infos.count)]
                    for line in 0..<(1 + dice.below(3)) { doc.append(NotePara(.code, text: words[dice.below(words.count)], info: line == 0 ? info : nil)) }
                    doc.append(NotePara(.body, text: "after the block"))
                case 1: doc.append(NotePara(.bullet, indent: dice.below(3), text: words[dice.below(words.count)]))
                default:
                    var runs: [NoteRun] = []
                    for i in 0..<(1 + dice.below(4)) {
                        let link = links[dice.below(links.count)]
                        runs.append(NoteRun((i > 0 ? " " : "") + words[dice.below(words.count)] + " \(i)", bold: dice.below(4) == 0, italic: dice.below(4) == 0, link: link, title: link == nil ? nil : titles[dice.below(titles.count)]))
                    }
                    doc.append(NotePara(.body, runs))
                }
            }
            let written = NoteMarkup.write(NoteMarkup.tidy(doc)) + "\n"
            let e = editor(written)
            XCTAssertEqual(e.markdown, written, "round \(round)")
            if e.markdown != written { return }
        }
    }

    // MARK: D10

    func testTheLinkBoxOverTwoParagraphsIsAboutTheFirstOnly() {
        let e = editor("first words\nsecond words\n")
        let start = range("words", in: e).location
        let end = NSMaxRange(range("second", in: e))
        e.view.setSelectedRange(NSRange(location: start, length: end - start))
        let draft = e.linkDraft()
        XCTAssertEqual(draft.name, "words", "the box showed \"words second\", which was then written into the first paragraph")
        e.link("https://example.com", name: draft.name)
        XCTAssertEqual(e.markdown, "first [words](https://example.com)\nsecond words\n")
        // one paragraph, and a link the insertion point is in: as before
        let one = editor("see [the site](https://example.com) now\n")
        one.view.setSelectedRange(NSRange(location: range("site", in: one).location + 1, length: 0))
        XCTAssertEqual(one.linkDraft().name, "the site")
        XCTAssertEqual(one.linkDraft().address, "https://example.com")
        one.view.setSelectedRange(range("now", in: one))
        XCTAssertEqual(one.linkDraft().name, "now")
        XCTAssertEqual(one.linkDraft().address, "")
    }

    // MARK: D11

    func testATimeWrittenAnotherWayIsReadAndOneThatCannotBeReadIsNotATime() {
        func says(_ time: String) -> String? { TimeOfDay.parts(time).map { TimeOfDay.text(hour: $0.hour, minute: $0.minute, pm: $0.pm) } }
        for (written, means) in [("10:05 AM", "10:05 AM"), ("10:00AM", "10:00 AM"), ("10:00am", "10:00 AM"), ("6:30 p.m.", "6:30 PM"), ("6:30 P.M.", "6:30 PM"), ("10 AM", "10:00 AM"), ("7pm", "7:00 PM"),
                                 ("14:30", "2:30 PM"), ("09:05", "9:05 AM"), ("0:15", "12:15 AM"), ("00:00", "12:00 AM"), ("12:00", "12:00 PM"), ("23:59", "11:59 PM"), (" 12:00 pm ", "12:00 PM"), ("12:00 AM", "12:00 AM")] {
            XCTAssertEqual(says(written), means, written)
        }
        for notATime in ["", " ", "25:00 AM", "13:00 PM", "0:30 AM", "24:00", "10:60", "10", "noon", "about ten", "10:5:3", "1e1:00", "10:00 XM", ":30", "10:", "１０:００", "-1:00", "100:00"] {
            XCTAssertNil(TimeOfDay.parts(notATime), notATime)
        }
        // a time that can't be read is not moved by the minute buttons' rule, it is left as it is
        XCTAssertEqual(TimeOfDay.moved("about ten", by: 1), "about ten")
        XCTAssertEqual(TimeOfDay.moved("14:30", by: 1), "2:31 PM", "a time read another way is written the app's way once it is changed")
    }

    // MARK: D12

    func testSomethingThatFinishesLaterWaitsForTheOpenSheet() async throws {
        let session = WindowSession()
        session.sheet = .help(.ledger)                        // a motion's window, say: whatever is open
        var shown = false
        let task = Task { @MainActor in
            if await session.whenFree() { shown = true }
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(shown, "the suggestion took the open window's place, and what was typed there was gone")
        XCTAssertNotNil(session.sheet)
        session.sheet = nil
        await task.value
        XCTAssertTrue(shown)
        // with nothing open it does not wait
        let free = await session.whenFree()
        XCTAssertTrue(free)
        // the page was left while it waited: it is called off, and nothing is shown later
        session.sheet = .help(.ledger)
        let left = Task { @MainActor in await session.whenFree() }
        try await Task.sleep(nanoseconds: 200_000_000)
        left.cancel()
        let answer = await left.value
        XCTAssertFalse(answer)
        session.sheet = nil
    }

    // MARK: B17 in the sheet

    func testTheTransactionSheetOffersAKindTheAppDoesNotHaveOnlyToTheTransactionThatHasIt() throws {
        let odd = try XCTUnwrap(Txn(JSONObject([("txn_id", .int(1)), ("txn_date", .string("2026-12-01")), ("txn_type", .string("Owner Draw")), ("amount", .double(-500))])))
        let ordinary = try XCTUnwrap(Txn(JSONObject([("txn_id", .int(2)), ("txn_date", .string("2026-12-01")), ("txn_type", .string("Expense")), ("amount", .double(-5))])))
        XCTAssertEqual(TxnSheet.kinds(keeping: nil).map(\.value), LedgerType.all.map(\.key))
        XCTAssertEqual(TxnSheet.kinds(keeping: ordinary).map(\.value), LedgerType.all.map(\.key))
        XCTAssertEqual(TxnSheet.kinds(keeping: odd).last?.value, "Owner Draw")
        XCTAssertEqual(TxnSheet.kinds(keeping: odd).last?.label, "Owner Draw (as it is)")
        XCTAssertFalse(TxnSheet.isMoneyIn("Owner Draw", of: odd), "money out stays money out")
        XCTAssertTrue(TxnSheet.isMoneyIn("Income", of: odd))
        XCTAssertFalse(TxnSheet.isMoneyIn("Expense", of: nil))
    }
}
