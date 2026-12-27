import XCTest
import SwiftUI
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

/// The note editor, driven the way the bar and the keys drive it. What matters each time is the Markdown that
/// would be saved.
@MainActor
final class NoteEditorTests: XCTestCase {
    private func editor(_ markdown: String) -> NoteEditorController {
        let e = NoteEditorController(look: NoteLook(Palette()))
        e.load(markdown)
        return e
    }
    /// Selects the first place `words` are found (the whole of them, or only the place before them).
    private func select(_ words: String, in e: NoteEditorController, caretOnly: Bool = false, after: Bool = false) {
        let r = (e.storage.string as NSString).range(of: words)
        XCTAssertNotEqual(r.location, NSNotFound, "\"\(words)\" is not in the note")
        e.view.setSelectedRange(caretOnly ? NSRange(location: after ? NSMaxRange(r) : r.location, length: 0) : r)
    }
    private func type(_ text: String, in e: NoteEditorController) { e.view.insertText(text, replacementRange: e.view.selectedRange()) }

    func testANoteIsShownAndComesBackAsTheSameMarkdown() {
        let text = "# Plan\n- one **bold** and *italic* and `code`\n   - deeper [link](https://example.com)\n1. first\n2. second\n> quoted\n---\n```\nlet x = 1\n```\nlast line\n"
        let e = editor(text)
        XCTAssertEqual(NoteMarkup.write(NoteRich.doc(from: e.storage)), text)
        XCTAssertEqual(e.markdown, text)
        XCTAssertFalse(e.storage.string.contains("**"), "the marks are not shown")
        XCTAssertTrue(e.storage.string.hasSuffix("\n"))
        // showing a note is not changing it
        var told = 0
        e.changed = { _ in told += 1 }
        e.load(text)
        XCTAssertEqual(told, 0)
        // the looks really are on the words
        let bold = (e.storage.string as NSString).range(of: "bold")
        XCTAssertTrue((e.storage.attribute(.font, at: bold.location, effectiveRange: nil) as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) ?? false)
        let heading = e.storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertEqual(heading?.pointSize, 24)
    }

    /// Second review, D1: a character typed at the very first place of a paragraph becomes its first
    /// character, and that is where the editor reads what a paragraph keeps without showing it.
    func testTypingAtTheVeryStartOfAParagraphKeepsWhatTheParagraphDoesNotShow() {
        // a numbered list with empty lines between its items counts on
        let list = "1. first\n\n2. second\n\n3. third"
        var e = editor(list)
        XCTAssertEqual(e.markdown, list)
        select("second", in: e, caretOnly: true)
        type("X", in: e)
        XCTAssertEqual(e.markdown, "1. first\n\n2. Xsecond\n\n3. third")
        // typed after its words it was always kept; still is
        select("third", in: e, caretOnly: true, after: true)
        type("!", in: e)
        XCTAssertEqual(e.markdown, "1. first\n\n2. Xsecond\n\n3. third!")
        // the word after a code block's backticks
        let code = "Intro\n```swift\nlet x = 1\nlet y = 2\n```"
        e = editor(code)
        XCTAssertEqual(e.markdown, code)
        select("let x", in: e, caretOnly: true)
        type(" ", in: e)
        XCTAssertEqual(e.markdown, "Intro\n```swift\n let x = 1\nlet y = 2\n```")
        // (and a later line of the block has no word of its own to carry)
        select("let y", in: e, caretOnly: true)
        type(" ", in: e)
        XCTAssertEqual(e.markdown, "Intro\n```swift\n let x = 1\n let y = 2\n```")
    }

    func testBoldItalicAndCodeAreTurnedOnAndOffForTheWordsSelected() {
        let e = editor("plain words here")
        // (in a window that is never shown, so that there is an Undo to ask)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = e.scroll
        defer { window.contentView = nil }
        var saved = ""
        e.changed = { saved = $0 }
        select("words", in: e)
        e.toggle(.noteBold)
        XCTAssertEqual(saved, "plain **words** here")
        XCTAssertTrue(e.format.bold)
        e.toggle(.noteItalic)
        XCTAssertEqual(saved, "plain ***words*** here")
        e.toggle(.noteBold)
        XCTAssertEqual(saved, "plain *words* here")
        select("here", in: e)
        e.toggle(.noteCode)
        XCTAssertEqual(saved, "plain *words* `here`")
        XCTAssertTrue(e.format.code)
        XCTAssertFalse(e.format.italic)
        // Undo takes changes of look back (here all of them at once: the Mac makes one step of everything done
        // between two events, and a test is one event; each press of a button is a step of its own)
        XCTAssertNotNil(e.view.undoManager)
        e.view.undoManager?.undo()
        XCTAssertEqual(e.markdown, "plain words here")
        e.view.undoManager?.redo()
        XCTAssertEqual(e.markdown, "plain *words* `here`")
        // … and the words wrap to the width of the place they are shown in, never wider
        XCTAssertEqual(e.view.frame.width, e.scroll.contentSize.width)
    }

    func testWithNothingSelectedTheLookIsForWhatIsTypedNext() {
        let e = editor("start ")
        select("start ", in: e, caretOnly: true, after: true)
        e.toggle(.noteBold)
        XCTAssertTrue(e.format.bold)
        type("loud", in: e)
        e.toggle(.noteBold)
        type(" quiet", in: e)
        XCTAssertEqual(e.markdown, "start **loud** quiet")
    }

    func testParagraphsBecomeHeadingsListsQuotesAndCodeAndBack() {
        let e = editor("one\ntwo\nthree")
        select("one", in: e, caretOnly: true)
        e.set(.heading(2))
        XCTAssertEqual(e.markdown, "## one\ntwo\nthree")
        XCTAssertEqual(e.format.kind, .heading(2))
        e.view.setSelectedRange(NSRange(location: 4, length: 9))            // from "two" to the end
        e.set(.number)
        XCTAssertEqual(e.markdown, "## one\n1. two\n2. three")
        e.indent(by: 1)
        XCTAssertEqual(e.markdown, "## one\n   1. two\n   2. three")
        e.set(.bullet)
        XCTAssertEqual(e.markdown, "## one\n   - two\n   - three")
        e.set(.bullet)
        XCTAssertEqual(e.markdown, "## one\ntwo\nthree", "choosing what they already are makes them ordinary text")
        select("three", in: e, caretOnly: true)
        e.set(.quote)
        XCTAssertEqual(e.markdown, "## one\ntwo\n> three")
        e.set(.code)
        XCTAssertEqual(e.markdown, "## one\ntwo\n```\nthree\n```")
        e.set(.body)
        XCTAssertEqual(e.markdown, "## one\ntwo\nthree")
    }

    func testReturnBackspaceAndTabBehaveAsInAWritingApp() {
        let e = editor("- first")
        select("first", in: e, caretOnly: true, after: true)
        e.view.insertNewline(nil)
        type("second", in: e)
        XCTAssertEqual(e.markdown, "- first\n- second", "Return goes on with the list")
        e.view.insertTab(nil)
        XCTAssertEqual(e.markdown, "- first\n   - second", "Tab moves the item in")
        e.view.insertNewline(nil)
        XCTAssertEqual(e.markdown, "- first\n   - second\n   - ")
        e.view.insertNewline(nil)
        XCTAssertEqual(e.markdown, "- first\n   - second\n- ", "Return on an empty item steps it out")
        e.view.insertNewline(nil)
        XCTAssertEqual(e.markdown, "- first\n   - second\n", "… and then out of the list")
        type("after", in: e)
        XCTAssertEqual(e.markdown, "- first\n   - second\nafter")
        // Return at the end of a heading goes on in ordinary text
        let h = editor("# Title")
        select("Title", in: h, caretOnly: true, after: true)
        h.view.insertNewline(nil)
        type("words", in: h)
        XCTAssertEqual(h.markdown, "# Title\nwords")
        // Backspace at the start of a heading makes it ordinary text before it joins anything
        select("words", in: h, caretOnly: true)
        h.set(.heading(3))
        XCTAssertEqual(h.markdown, "# Title\n### words")
        h.view.deleteBackward(nil)
        XCTAssertEqual(h.markdown, "# Title\nwords")
        h.view.deleteBackward(nil)
        XCTAssertEqual(h.markdown, "# Titlewords")
    }

    func testALineAcrossThePageAndTheEndMark() {
        let e = editor("above\nbelow")
        select("above", in: e, caretOnly: true)
        e.insertRule()
        XCTAssertEqual(e.markdown, "above\n---\nbelow")
        select("below", in: e, caretOnly: true, after: true)
        e.insertRule()
        type("more", in: e)
        XCTAssertEqual(e.markdown, "above\n---\nbelow\n---\nmore")
        // the insertion point can't pass the end mark, and Select All then typing leaves one empty note
        e.view.setSelectedRange(NSRange(location: 0, length: e.storage.length))
        XCTAssertEqual(e.view.selectedRange().length, e.storage.length - 1)
        e.view.deleteBackward(nil)
        XCTAssertEqual(e.markdown, "")
        XCTAssertEqual(e.storage.string, "\n")
        e.view.deleteForward(nil)
        XCTAssertEqual(e.storage.string, "\n", "the end mark is never deleted")
        type("again", in: e)
        XCTAssertEqual(e.markdown, "again")
    }

    func testLinksAreAddedChangedAndRemoved() {
        let e = editor("see the IRS page today")
        select("the IRS page", in: e)
        e.link("irs.gov/payments")
        XCTAssertEqual(e.markdown, "see [the IRS page](https://irs.gov/payments) today")
        select("IRS", in: e, caretOnly: true)
        XCTAssertEqual(e.format.link, "https://irs.gov/payments")
        e.link("https://www.irs.gov")
        XCTAssertEqual(e.markdown, "see [the IRS page](https://www.irs.gov) today", "with the insertion point in a link, the whole link is changed")
        // typing right after a link is not part of the link
        select("page", in: e, caretOnly: true, after: true)
        type("s", in: e)
        XCTAssertEqual(e.markdown, "see [the IRS page](https://www.irs.gov)s today")
        select("IRS", in: e, caretOnly: true)
        e.link(nil)
        XCTAssertEqual(e.markdown, "see the IRS pages today")
        select("today", in: e, caretOnly: true, after: true)
        type(" ", in: e)
        e.link("example.com")
        XCTAssertEqual(e.markdown, "see the IRS pages today https://example.com", "with no name the address itself is shown, written as it is")
    }

    func testALinkCanHaveAFriendlyNameAndUnderliningIsKept() {
        let e = editor("pay at  today")
        e.view.setSelectedRange(NSRange(location: 7, length: 0))
        XCTAssertEqual(e.linkDraft().name, "")
        e.link("irs.gov/payments", name: "the IRS site")
        XCTAssertEqual(e.markdown, "pay at [the IRS site](https://irs.gov/payments) today")
        // the box opens with the name and the address that are there, and a new name replaces the words
        select("IRS", in: e, caretOnly: true)
        XCTAssertEqual(e.linkDraft().name, "the IRS site")
        XCTAssertEqual(e.linkDraft().address, "https://irs.gov/payments")
        e.link("https://irs.gov/payments", name: "IRS payments")
        XCTAssertEqual(e.markdown, "pay at [IRS payments](https://irs.gov/payments) today")
        // selected words keep being the words when no other name is given
        select("today", in: e)
        XCTAssertEqual(e.linkDraft().name, "today")
        e.link("example.com", name: "today")
        XCTAssertEqual(e.markdown, "pay at [IRS payments](https://irs.gov/payments) [today](https://example.com)")
        select("pay", in: e)
        e.toggle(.noteUnderline)
        XCTAssertTrue(e.format.underline)
        XCTAssertEqual(e.markdown, "<u>pay</u> at [IRS payments](https://irs.gov/payments) [today](https://example.com)")
        e.toggle(.noteBold)
        XCTAssertEqual(e.markdown, "<u>**pay**</u> at [IRS payments](https://irs.gov/payments) [today](https://example.com)")
        e.load(e.markdown)
        XCTAssertNotNil(e.storage.attribute(.underlineStyle, at: 0, effectiveRange: nil))
        XCTAssertEqual(NoteMarkup.write(NoteRich.doc(from: e.storage)), "<u>**pay**</u> at [IRS payments](https://irs.gov/payments) [today](https://example.com)")
    }

    func testAnAddressTypedOutBecomesALinkAsItIsTyped() {
        let e = editor("")
        for c in "see https://example.com/pa" { type(String(c), in: e) }
        let at = (e.storage.string as NSString).range(of: "https")
        XCTAssertEqual(e.storage.attribute(.noteLink, at: at.location, effectiveRange: nil) as? String, "https://example.com/pa")
        for c in "ge. Then more" { type(String(c), in: e) }
        var linked = NSRange()
        XCTAssertEqual(e.storage.attribute(.noteLink, at: at.location, longestEffectiveRange: &linked, in: NSRange(location: 0, length: e.storage.length)) as? String, "https://example.com/page")
        XCTAssertEqual((e.storage.string as NSString).substring(with: linked), "https://example.com/page", "the full stop and what follows are not part of the link")
        XCTAssertEqual(e.markdown, "see https://example.com/page. Then more")
        // shortened again, the link follows; a link with a name of its own is never touched
        e.view.setSelectedRange(NSRange(location: NSMaxRange(linked), length: 0))
        e.view.deleteBackward(nil); e.view.deleteBackward(nil)
        XCTAssertEqual(e.storage.attribute(.noteLink, at: at.location, effectiveRange: nil) as? String, "https://example.com/pa")
        let named = editor("[https://shown.example](https://other.example) x")
        named.view.setSelectedRange(NSRange(location: named.storage.length - 1, length: 0))
        type("y", in: named)
        XCTAssertEqual(named.markdown, "[https://shown.example](https://other.example) xy")
        // in a block of code an address is just letters
        let code = editor("```\ncurl https://example.com\n```")
        XCTAssertNil(code.storage.attribute(.noteLink, at: 6, effectiveRange: nil))
    }

    /// D2 and D3 of the review of December 26, 2026.
    func testACorrectedAddressLeadsWhereItSaysAndALinkWithItsOwnAddressKeepsIt() {
        // a misspelled address corrected in the middle: the link follows the words
        let e = editor("see https://exmaple.com/page now")
        let wrong = (e.storage.string as NSString).range(of: "ma")
        e.view.setSelectedRange(wrong)
        type("am", in: e)
        XCTAssertEqual(e.markdown, "see https://example.com/page now", "it was saved as [https://example.com/page](https://exmaple.com/page)")
        let at = (e.storage.string as NSString).range(of: "https")
        XCTAssertEqual(e.storage.attribute(.noteLink, at: at.location, effectiveRange: nil) as? String, "https://example.com/page")
        // an "s" typed into http
        let h = editor("go to http://example.com today")
        select("://", in: h, caretOnly: true)
        type("s", in: h)
        XCTAssertEqual(h.markdown, "go to https://example.com today")
        // an address with brackets of its own, typed letter by letter
        let w = editor("")
        for c in "https://en.wikipedia.org/wiki/Foo_(bar) is it" { type(String(c), in: w) }
        XCTAssertEqual(w.markdown, "https://en.wikipedia.org/wiki/Foo_(bar) is it")
        XCTAssertEqual(w.storage.attribute(.noteLink, at: 0, effectiveRange: nil) as? String, "https://en.wikipedia.org/wiki/Foo_%28bar%29")
        // the letters that made it an address taken away: it is words again
        let gone = editor("x https://a.example y")
        select("https://", in: gone)
        gone.view.deleteBackward(nil)
        XCTAssertEqual(gone.markdown, "x a.example y")
        XCTAssertNil(gone.storage.attribute(.noteLink, at: 3, effectiveRange: nil))
        // a link written by hand whose words are the start of its address keeps the address when the line is typed in
        let named = editor("[https://irs.gov](https://irs.gov/payments) is the page")
        named.view.setSelectedRange(NSRange(location: named.storage.length - 1, length: 0))
        type("!", in: named)
        XCTAssertEqual(named.markdown, "[https://irs.gov](https://irs.gov/payments) is the page!", "it lost its address: https://irs.gov is the page!")
        // …and when only the colours change (the Mac going dark) before something is typed in another paragraph
        let dark = editor("[https://irs.gov](https://irs.gov/payments)\nsecond line")
        dark.look = NoteLook(Palette(dark: true))
        dark.view.setSelectedRange(NSRange(location: dark.storage.length - 1, length: 0))
        type("!", in: dark)
        XCTAssertEqual(dark.markdown, "[https://irs.gov](https://irs.gov/payments)\nsecond line!")
        // an address put in through the link box with no name of its own follows its words too
        let box = editor("")
        box.link("example.com/a", name: nil)
        XCTAssertEqual(box.markdown, "https://example.com/a")
        type("bc", in: box)
        XCTAssertEqual(box.markdown, "https://example.com/abc")
    }

    /// D4: a list written with empty lines between its items keeps its numbers, on the screen and in the file.
    func testNumberedItemsKeepTheirNumbersAcrossEmptyLines() throws {
        let text = "1. first\n\n2. second\n\n3. third\nwords\n1. a new list"
        let e = editor(text)
        let manager = try XCTUnwrap(e.view.layoutManager as? NoteLayoutManager)
        func number(of words: String) -> Int { manager.number(ofParagraphAt: (e.storage.string as NSString).range(of: words).location, indent: 0) }
        XCTAssertEqual([number(of: "first"), number(of: "second"), number(of: "third"), number(of: "a new list")], [1, 2, 3, 1], "they were shown and saved as 1, 1, 1")
        XCTAssertEqual(e.markdown, text)
        // typing in it changes nothing about the numbers
        select("second", in: e, caretOnly: true, after: true)
        type(" item", in: e)
        XCTAssertEqual(e.markdown, "1. first\n\n2. second item\n\n3. third\nwords\n1. a new list")
        // a list typed after an empty line in the editor starts at 1, as it always did
        let typed = editor("1. one\n2. two\n\nx")
        select("x", in: typed)
        typed.set(.number)
        XCTAssertEqual(typed.markdown, "1. one\n2. two\n\n1. x")
        // a line that only begins with a number is shown as it is
        let plain = editor("15. April is the deadline\n5. five")
        XCTAssertEqual(plain.storage.string, "15. April is the deadline\n5. five\n")
        XCTAssertEqual(plain.markdown, "15. April is the deadline\n5. five")
    }

    /// D5: asking "has this note changed?" does not read the whole note again each time.
    func testAskingWhetherALongNoteChangedIsQuick() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-long-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel()
        try model.useDataFolder(folder.appendingPathComponent("data"))
        let files = try XCTUnwrap(model.files(of: try model.addResource(name: "Acme LLC", type: .business)))
        let paragraph = "This is a sentence of a long note with a link to https://example.com/page and **some bold** words in it, written out many times. "
        let long = (0..<220).map { "\($0 + 1 == 1 ? "# Title" : paragraph + paragraph)" }.joined(separator: "\n")
        XCTAssertGreaterThan(long.utf8.count, 40_000)
        let note = try files.createNote(title: "Long", body: long)
        let state = NotesState()
        try state.load(files)
        state.show(note, files)
        XCTAssertFalse(state.dirty)
        state.text = long + "\nOne more line"
        let started = Date()
        var answers = 0
        for _ in 0..<300 where state.dirty { answers += 1 }
        XCTAssertEqual(answers, 300)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0, "300 asks on a 40 KB note: each key press asks several times")
        // and the answer still follows the words: the same meaning written the editor's way is not a change
        state.text = NoteMarkup.write(NoteMarkup.read(long))
        XCTAssertFalse(state.dirty)
        state.text = long
        XCTAssertFalse(state.dirty)
        // one very long line with thousands of marks is read without stopping the window (C14)
        let quick = Date()
        _ = NoteMarkup.read(String(repeating: "[", count: 20_000) + String(repeating: "http ", count: 5_000) + String(repeating: "`", count: 4_001))
        _ = Markdown.blocks(String(repeating: "[", count: 20_000) + String(repeating: "http ", count: 5_000), rich: true)
        XCTAssertLessThan(Date().timeIntervalSince(quick), 3.0)
    }

    func testPastedWordsTakeTheLookOfWhereTheyLandAndStarsTypedStayStars() {
        let e = editor("**bold**")
        select("bold", in: e, caretOnly: true, after: true)
        type(" 2 * 3 * 4 and #1 [x]", in: e)
        XCTAssertEqual(e.markdown, #"**bold 2 \* 3 \* 4 and #1 [x]**"#)
        XCTAssertEqual(NoteMarkup.read(e.markdown)[0].text, "bold 2 * 3 * 4 and #1 [x]")
        XCTAssertEqual(e.view.readablePasteboardTypes, [.string])
        // a line typed to look like a heading stays the words it is
        let plain = editor("")
        type("# not a heading", in: plain)
        XCTAssertEqual(plain.markdown, "\\# not a heading")
        XCTAssertEqual(NoteMarkup.read(plain.markdown), [NotePara(.body, text: "# not a heading")])
    }

    func testNumbersAreCountedForTheListTheyAreIn() {
        let e = editor("1. a\n   1. inner\n   2. inner\n2. b\ntext\n1. again")
        func number(of words: String) -> Int {
            let at = (e.storage.string as NSString).range(of: words).location
            let para = (e.storage.string as NSString).paragraphRange(for: NSRange(location: at, length: 0))
            return e.layout.number(ofParagraphAt: para.location, indent: (e.storage.attribute(.noteIndent, at: para.location, effectiveRange: nil) as? Int) ?? 0)
        }
        XCTAssertEqual(number(of: "a"), 1)
        XCTAssertEqual(number(of: "b"), 2, "the deeper list in between does not break the count")
        XCTAssertEqual(number(of: "again"), 1, "ordinary text in between starts the list again")
    }
}

@MainActor
final class FormRowsTests: XCTestCase {
    struct Row: Identifiable, Equatable { let id: Int; var words: String }

    /// The crash of December 25, 2026: a row's box was read once more after its row was gone.
    func testTheBoxOfARowThatIsGoneReadsAndWritesNothing() {
        var rows = [Row(id: 1, words: "one"), Row(id: 2, words: "two")]
        let all = Binding(get: { rows }, set: { rows = $0 })
        let second = all.row(1, or: Row(id: 0, words: "gone"))
        let byID = all.row(id: 2, or: Row(id: 0, words: "gone"))
        XCTAssertEqual(second.wrappedValue.words, "two")
        byID.wrappedValue.words = "changed"
        XCTAssertEqual(rows[1].words, "changed")
        rows.removeLast()
        XCTAssertEqual(second.wrappedValue.words, "gone", "no reaching past the end of the list")
        XCTAssertEqual(byID.wrappedValue.words, "gone")
        second.wrappedValue.words = "written to nothing"
        byID.wrappedValue.words = "written to nothing"
        XCTAssertEqual(rows, [Row(id: 1, words: "one")])
        rows = []
        XCTAssertEqual(all.row(0, or: Row(id: 0, words: "gone")).wrappedValue.words, "gone")
    }
}

final class PickerTests: XCTestCase {
    func testAMonthIsSixWeeksStartingInTheWeekOfItsFirstDay() {
        let days = MonthGrid.days(year: 2026, month: 12)
        XCTAssertEqual(days.count, 42)
        XCTAssertTrue(days.contains("2026-12-01") && days.contains("2026-12-31"))
        let first = days.firstIndex(of: "2026-12-01")!
        XCTAssertLessThan(first, 7)
        XCTAssertEqual(days[first + 30], "2026-12-31")
        XCTAssertEqual(days.last?.prefix(7), "2027-01", "the days after fill the last week")
        XCTAssertEqual(MonthGrid.days(year: 2028, month: 2).filter { $0.hasPrefix("2028-02") }.count, 29)
        XCTAssertEqual(MonthGrid.weekdays.count, 7)
        XCTAssertEqual(MonthGrid.words("2026-12-10"), "Thu, Dec 10, 2026")
    }

    func testADateCanBeTypedInTheUsualWays() {
        for typed in ["12/25/2026", "12/25/26", "2026-12-25", "Dec 25 2026", "Dec 25, 2026", "December 25, 2026", " 12-25-2026 "] {
            XCTAssertEqual(MonthGrid.typed(typed), "2026-12-25", typed)
        }
        for wrong in ["", "soon", "13/45/2026", "2026-02-30", "12/25"] { XCTAssertNil(MonthGrid.typed(wrong), wrong) }
    }

    func testATimeIsKeptAsItWasAndMovesRoundTheClock() {
        XCTAssertEqual(TimeOfDay.parts("10:05 AM")?.minute, 5)
        XCTAssertEqual(TimeOfDay.parts("12:00 pm")?.pm, true)
        XCTAssertNil(TimeOfDay.parts("25:00 AM"))
        XCTAssertNil(TimeOfDay.parts(""))
        XCTAssertEqual(TimeOfDay.text(hour: 9, minute: 7, pm: true), "9:07 PM")
        XCTAssertEqual(TimeOfDay.moved("11:59 AM", by: 1), "12:00 PM")
        XCTAssertEqual(TimeOfDay.moved("12:00 AM", by: -1), "11:59 PM")
        XCTAssertEqual(TimeOfDay.moved("12:59 PM", by: 1), "1:00 PM")
        var cal = Calendar.current
        cal.timeZone = .current
        let quarterPastTwo = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 14, minute: 15))!
        XCTAssertEqual(TimeOfDay.now(quarterPastTwo), "2:15 PM")
        XCTAssertEqual(TimeOfDay.now(cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 0, minute: 3))!), "12:03 AM")
        XCTAssertNotNil(TimeOfDay.parts(TimeOfDay.now()), "the time on the clock is always one the files can hold")
    }
}

@MainActor
final class TextSizeTests: XCTestCase {
    private var folder: URL!
    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-size-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = { _, _, _ in true }
    }
    override func tearDown() async throws {
        TextScale.value = 1
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = nil
    }

    func testTheTextSizeIsTriedAtOnceKeptOnSaveAndPutBack() throws {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent("data"))
        XCTAssertEqual(m.settings.textScale, 1)
        XCTAssertEqual(Z(13), 13)
        var bigger = m.settings
        bigger.textScale = 1.3
        m.preview = bigger
        m.applyLook()
        XCTAssertEqual(Z(100), 130, accuracy: 0.001, "it shows at once, before it is saved")
        XCTAssertEqual(NoteRich.size, 14 * 1.3, accuracy: 0.001, "the note editor's letters follow too")
        m.dropPreview()
        XCTAssertEqual(Z(100), 100, "Put Back puts it back")
        XCTAssertTrue(m.saveSettings(bigger))
        XCTAssertEqual(Z(100), 130, accuracy: 0.001)
        XCTAssertTrue(try String(contentsOf: m.store!.settingsURL, encoding: .utf8).contains("\"textScale\": 1.3"))
        // the next start reads it; a size out of range in the file is brought into range
        let again = AppModel()
        XCTAssertEqual(again.settings.textScale, 1.3)
        XCTAssertEqual(AppSettings(json: try JSON.parse(#"{"appearance":{"textScale":9}}"#)).textScale, 1.5)
        XCTAssertEqual(AppSettings(json: try JSON.parse(#"{"appearance":{"textScale":0.1}}"#)).textScale, 0.8)
        XCTAssertEqual(AppSettings(json: try JSON.parse("{}")).textScale, 1)
        XCTAssertEqual(RootView.controls(1.3), .large)
        XCTAssertEqual(RootView.controls(1.0), .regular)
        XCTAssertEqual(RootView.controls(0.8), .small)
    }
}

/// The Help button: it asks for the help of the page in front.
@MainActor
final class HelpButtonTests: XCTestCase {
    func testEachPagesHelpIsItsOwnSheet() {
        let ids = Set(Page.allCases.map { Sheet.help($0).id })
        XCTAssertEqual(ids.count, Page.allCases.count)
        XCTAssertNotEqual(Sheet.help(.notes), Sheet.help(.ledger))
        XCTAssertEqual(Sheet.help(.notes), Sheet.help(.notes))
        let session = WindowSession()
        session.page = .ledger
        session.sheet = .help(session.page)
        XCTAssertEqual(session.sheet?.id, "help-ledger")
    }
}

/// What the review of December 26, 2026 found in the window itself.
@MainActor
final class ReviewFixAppTests: XCTestCase {
    private final class Earlier: NSObject, NSWindowDelegate {
        var resized = 0, asked = 0, answer = true
        func windowDidResize(_ notification: Notification) { resized += 1 }
        func windowShouldClose(_ sender: NSWindow) -> Bool { asked += 1; return answer }
    }

    func testAWindowWithUnsavedWordsAsksBeforeItClosesAndBeforeTheAppQuits() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let earlier = Earlier()
        let session = WindowSession()
        let closeGuard = CloseGuard(original: earlier, session: session)
        window.delegate = closeGuard
        // nothing unsaved: the window may close, and the delegate that was there is still asked and still hears the rest
        XCTAssertTrue(closeGuard.windowShouldClose(window))
        XCTAssertEqual(earlier.asked, 1)
        XCTAssertTrue(closeGuard.responds(to: #selector(NSWindowDelegate.windowDidResize(_:))))
        XCTAssertFalse(closeGuard.responds(to: #selector(NSWindowDelegate.windowWillMiniaturize(_:))), "it does not claim what the earlier delegate does not do")
        NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: window)
        XCTAssertEqual(earlier.resized, 1, "what the window tells its delegate still reaches the one that was there")
        // unsaved words, and the person says "stay"
        var questions = 0
        session.mayLeave = { questions += 1; return false }
        XCTAssertFalse(closeGuard.windowShouldClose(window))
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(earlier.asked, 1, "the earlier delegate is not asked once the answer is no")
        // "discard": it closes
        session.mayLeave = { questions += 1; return true }
        XCTAssertTrue(closeGuard.windowShouldClose(window))
        earlier.answer = false
        XCTAssertFalse(closeGuard.windowShouldClose(window), "and the earlier delegate can still say no")
        // quitting asks every window
        let model = AppModel()
        let one = WindowSession(), two = WindowSession()
        model.register(one)
        model.register(two)
        XCTAssertTrue(model.mayQuit())
        var asked: [String] = []
        one.mayLeave = { asked.append("one"); return true }
        two.mayLeave = { asked.append("two"); return false }
        XCTAssertFalse(model.mayQuit())
        XCTAssertEqual(asked, ["one", "two"])
        two.mayLeave = { true }
        XCTAssertTrue(model.mayQuit())
    }

    /// Money findings of the review that live in the window (B7, B14, B16, B20), fixed in version 1.1.0.
    func testTheLedgerIsAskedForOneKindAndTheReviewKeepsWhatWasTyped() throws {
        // a report's figure for a category is of one kind; the category may itself hold a "|"
        XCTAssertEqual(LedgerState.shown("show|2026|Rent & lease|type=Expense")?.category, "Rent & lease")
        XCTAssertEqual(LedgerState.shown("show|2026|Rent & lease|type=Expense")?.type, "Expense")
        XCTAssertEqual(LedgerState.shown("show|2026|A|B|type=Expense")?.category, "A|B", "the name was cut at the bar")
        XCTAssertEqual(LedgerState.shown("show|2026|A|B")?.category, "A|B")
        XCTAssertNil(LedgerState.shown("show|2026|*")?.category ?? nil)
        XCTAssertEqual(LedgerState.shown("show|2026|Uncategorized|type=Expense")?.category, "")
        XCTAssertNil(LedgerState.shown("find|x"))
        let state = LedgerState()
        state.show(year: 2025, category: "", type: "Expense")
        XCTAssertEqual(state.filter.type, "Expense")
        XCTAssertEqual(state.filter.category, "")
        state.show(year: 2025, category: "Rent", type: "not a kind")
        XCTAssertNotEqual(state.filter.type, "not a kind")
        // narrowing the days keeps the names, kinds, categories and ticks of the lines still shown
        var before = try Statement.read("Date,Description,Amount\n12/04/2026,FIGMA,-45.00\n12/10/2026,TRANSFER,-450.00\n12/20/2026,RENT,-900.00\n", existing: []).rows
        before[0].name = "Figma"
        before[0].category = "Software"
        before[1].setKind("Capital Contribution")
        let fresh = Array(try Statement.read("Date,Description,Amount\n12/04/2026,FIGMA,-45.00\n12/10/2026,TRANSFER,-450.00\n12/20/2026,RENT,-900.00\n", existing: []).rows.prefix(2))
        let kept = StatementSheet.carried(from: before, ticked: [1], to: fresh)
        XCTAssertEqual(kept.rows.map(\.name), ["Figma", "TRANSFER"])
        XCTAssertEqual(kept.rows[0].category, "Software")
        XCTAssertEqual(kept.rows[1].type, "Capital Contribution")
        XCTAssertEqual(kept.rows[1].amountCents, 45_000, "the sign follows the kind that was chosen")
        XCTAssertEqual(kept.ticked, [1], "a line that was unticked stays unticked")
        XCTAssertEqual(StatementSheet.carried(from: [], ticked: [], to: fresh).ticked, [0, 1], "new lines start ticked")
        // a file in Downloads is taken only when it has stopped growing and the browser's own unfinished file is gone
        XCTAssertFalse(BankSession.isSettled("stmt.csv", size: 0, before: 0, beside: ["stmt.csv"]))
        XCTAssertFalse(BankSession.isSettled("stmt.csv", size: 900, before: nil, beside: ["stmt.csv"]), "seen once: looked at again first")
        XCTAssertFalse(BankSession.isSettled("stmt.csv", size: 900, before: 400, beside: ["stmt.csv"]), "still growing")
        XCTAssertFalse(BankSession.isSettled("stmt.csv", size: 900, before: 900, beside: ["stmt.csv", "stmt.csv.part"]))
        XCTAssertFalse(BankSession.isSettled("stmt.csv", size: 900, before: 900, beside: ["stmt.csv", "stmt.crdownload"]))
        XCTAssertTrue(BankSession.isSettled("stmt.csv", size: 900, before: 900, beside: ["stmt.csv", "other.pdf", "stmt (1).csv"]))
        // a long name in the reports PDF keeps the figures on its row's last line, in their columns
        var data = ReportsData(resourceName: "Acme LLC", year: 2026, pnl: Reports.profitAndLoss([], year: 2026), everyYear: [], months: Reports.months([], year: 2026), categories: [],
                               ten99: Ten99(year: 2026, thresholdCents: 200_000, payees: [Payee(counterparty: String(repeating: "A VERY LONG PAYEE NAME FROM THE BANK ", count: 4) + "END", totalCents: 250_000, count: 3, overThreshold: true)]),
                               tax: Reports.taxSummary([], year: 2026, trips: []), taxRate: 25, budget: [], budgetLines: [])
        data.sources = [CategoryTotal(name: "https://a-single-word-that-is-far-wider-than-its-column.example/with/a/very/long/path/that/never/ends/at/all/really", totalCents: 100)]
        let lines = ReportsPDF.text(data).string.components(separatedBy: "\n")
        let amount = try XCTUnwrap(lines.first { $0.contains("2,500.00") })
        XCTAssertTrue(amount.hasPrefix("END\t") || amount.contains("END\t"), "the amount is on the last line of the name: \(amount.debugDescription)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("A VERY LONG PAYEE NAME") && !$0.contains("\t") }, "the name's earlier lines stand alone")
        let pieces = lines.filter { $0.contains("single-word") || $0.contains("never/ends") || $0.contains("/really") }
        XCTAssertGreaterThan(pieces.count, 1, "one word wider than its column is cut by its letters")
        XCTAssertFalse(pieces.contains { $0.count > 100 }, "\(pieces)")
    }

    private func fresh(_ name: String = "fix") throws -> (AppModel, Resource, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-\(name)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        let model = AppModel()
        try model.useDataFolder(folder.appendingPathComponent("data"))
        return (model, try model.addResource(name: "Acme LLC", type: .business), folder)
    }

    /// A5: a note saved in another window.
    func testANoteSavedInAnotherWindowIsShownAsItIsNowOrSaidBeforeItIsWrittenOver() throws {
        let (model, resource, folder) = try fresh("two-windows")
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try XCTUnwrap(model.files(of: resource))
        let note = try files.createNote(title: "Plan", body: "first words")
        let here = NotesState(), there = NotesState()
        try here.load(files); here.show(note, files)
        try there.load(files); there.show(note, files)
        // saved over there, nothing unsaved here: here shows the new words (it kept the old ones, and wrote them back at its next Save)
        let saved = try files.updateNote(id: note.id, title: "Plan", body: "words from the other window", tags: [], now: Date().addingTimeInterval(5))
        there.saved(saved)
        try here.load(files)
        XCTAssertEqual(here.text, "words from the other window")
        XCTAssertFalse(here.dirty)
        XCTAssertFalse(here.changedElsewhere)
        // saved over there while something IS being written here: what is being written is kept, and Save will say so first
        here.text = "words being written here"
        _ = try files.updateNote(id: note.id, title: "Plan", body: "a second save over there", tags: [], now: Date().addingTimeInterval(10))
        try here.load(files)
        XCTAssertEqual(here.text, "words being written here")
        XCTAssertTrue(here.dirty)
        XCTAssertTrue(here.changedElsewhere)
        // minutes: the same
        var m = Minutes()
        m.meetingDate = "2026-12-26"
        let meeting = try files.saveMinutes(m)
        let minutes = MinutesState()
        try minutes.load(files)
        minutes.selected = meeting; minutes.draft = meeting; minutes.open = true; minutes.editing = true
        minutes.draft.notes = "typed here"
        var other = meeting
        other.notes = "saved over there"
        Thread.sleep(forTimeInterval: 1.1)                    // (a stamp is to the second)
        _ = try files.saveMinutes(other)
        try minutes.load(files)
        XCTAssertEqual(minutes.draft.notes, "typed here")
        XCTAssertTrue(minutes.changedElsewhere)
        minutes.close()
        XCTAssertFalse(minutes.changedElsewhere)
    }

    /// E2, E3 and E4.
    func testUnsavedWordsElsewhereAndFoldersThatHaveGone() throws {
        let (model, resource, folder) = try fresh("windows")
        defer { try? FileManager.default.removeItem(at: folder); try? FileManager.default.removeItem(at: AppPrefs.file) }
        let one = WindowSession(), two = WindowSession()
        one.attach(model, opening: resource.id)
        two.attach(model, opening: resource.id)
        XCTAssertEqual(model.windowsWithUnsavedWords(), 0)
        // the second window is typing a note
        var typing = true
        two.mayLeave = { !typing }
        two.unsaved = { typing }
        XCTAssertEqual(model.windowsWithUnsavedWords(otherThan: one), 1, "trying a text size in the first would draw the second again and drop its words")
        XCTAssertEqual(model.windowsWithUnsavedWords(otherThan: two), 0)
        XCTAssertThrowsError(try model.useDataFolder(folder.appendingPathComponent("another"))) { XCTAssertTrue("\($0)".contains("not saved"), "\($0)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("another").path))
        typing = false
        XCTAssertEqual(model.windowsWithUnsavedWords(otherThan: one), 0)
        two.mayLeave = nil
        XCTAssertNil(two.unsaved, "leaving the page clears both")
        // renamed in the first window while a form is open in the second: the form is closed, and why is said
        two.sheet = .addResource
        try model.store?.renameResource(id: resource.id, to: "Acme Holdings LLC")
        model.reload()
        two.settle(with: model.resources)
        XCTAssertNil(two.sheet)
        XCTAssertEqual(two.active?.dirName, "Acme_Holdings_LLC")
        XCTAssertTrue(model.notice?.text.contains("was renamed") ?? false, model.notice?.text ?? "nothing was said")
        // a resource whose folder is not there is listed, not opened, and not given an empty folder
        let renamed = try XCTUnwrap(model.resources.first)
        let place = try XCTUnwrap(model.store).folder(of: renamed)
        let away = folder.appendingPathComponent("moved-away")
        try FileManager.default.moveItem(at: place, to: away)
        try model.useDataFolder(try XCTUnwrap(model.store).root)                 // opened again, as at the next launch
        XCTAssertFalse(FileManager.default.fileExists(atPath: place.path), "an empty folder was started in its place")
        XCTAssertEqual(model.missingFolders, [renamed.id])
        XCTAssertNotNil(model.cannotOpen(renamed))
        let window = WindowSession()
        window.attach(model, opening: nil)
        window.open(renamed)
        XCTAssertNil(window.active, "it is not opened while its folder is away")
        XCTAssertFalse(FileManager.default.fileExists(atPath: place.path))
        // put back: it opens, and has what it held
        try FileManager.default.moveItem(at: away, to: place)
        XCTAssertNil(model.cannotOpen(renamed))
        window.open(renamed)
        XCTAssertEqual(window.active?.id, renamed.id)
        XCTAssertTrue(model.missingFolders.isEmpty)
    }

    /// E8: the box a secret is typed into keeps it letter for letter.
    func testTheSecretBoxChangesNothingThatIsTyped() {
        let view = NSTextView()
        view.isAutomaticQuoteSubstitutionEnabled = true
        view.isAutomaticDashSubstitutionEnabled = true
        view.isAutomaticTextReplacementEnabled = true
        view.isAutomaticSpellingCorrectionEnabled = true
        view.isContinuousSpellCheckingEnabled = true
        view.smartInsertDeleteEnabled = true
        BulletTextBox.makeExact(view)
        for (on, what) in [(view.isAutomaticQuoteSubstitutionEnabled, "curly quotes"), (view.isAutomaticDashSubstitutionEnabled, "long dashes"), (view.isAutomaticTextReplacementEnabled, "text replacements"),
                           (view.isAutomaticSpellingCorrectionEnabled, "spelling correction"), (view.isContinuousSpellCheckingEnabled, "spell checking"), (view.smartInsertDeleteEnabled, "smart copy and paste"),
                           (view.isAutomaticLinkDetectionEnabled, "links"), (view.isAutomaticDataDetectionEnabled, "data detection")] {
            XCTAssertFalse(on, "\(what) would change a password as it is typed")
        }
        // Tab and Return are just Tab and Return in it (the minutes box's bullet rules are not applied to a secret)
        XCTAssertFalse(BulletTextBox.Keys(text: .constant(""), exact: true).textView(view, doCommandBy: #selector(NSResponder.insertTab(_:))))
        XCTAssertFalse(BulletTextBox.Keys(text: .constant(""), exact: true).textView(view, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        view.string = "- a point"
        view.setSelectedRange(NSRange(location: 9, length: 0))
        XCTAssertTrue(BulletTextBox.Keys(text: .constant("- a point")).textView(view, doCommandBy: #selector(NSResponder.insertNewline(_:))), "the minutes box keeps its own rules")
    }

    func testAnEmptyBlockOfCodeDoesNotCostAMadeDocumentItsLastLines() {
        let text = DocumentPDF.text(title: "T", content: "Intro\n```\n```\nLast line\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nThe end").string
        for expected in ["Intro", "Last line", "a\tb", "1\t2", "The end"] { XCTAssertTrue(text.contains(expected), "\(expected.debugDescription) is missing from \(text.debugDescription)") }
        XCTAssertFalse(text.contains("|"))
        // a block with lines in it, one never closed, and two in a row
        let more = DocumentPDF.text(title: "T", content: "```\nlet x = 1\n```\nAfter\n```\n```\n```\none\n```\nBetween\n```\nnever closed").string
        for expected in ["let x = 1", "After", "one", "Between", "never closed"] { XCTAssertTrue(more.contains(expected), "\(expected) is missing from \(more.debugDescription)") }
        // whatever is thrown at it, a document is drawn and its last line is in it
        var dice = SmallDice(11)
        let pieces = ["word", " ", "\n", "\n", "```", "```\n", "| a | b |", "|---|---|", "- ", "1. ", "# ", "**", "*", "> ", "---", "<u>", "</u>", "[x](https://x.example)", "\t", "😀"]
        for _ in 0..<1_500 {
            let content = (0..<dice.below(24)).map { _ in pieces[dice.below(pieces.count)] }.joined() + "\nTHE-LAST-LINE"
            let drawn = DocumentPDF.text(title: "T", content: content).string
            let fences = content.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }.count
            if fences % 2 == 0 { XCTAssertTrue(drawn.contains("THE-LAST-LINE"), content.debugDescription) }
        }
    }

    func testANoteThatCannotBeReadIsNotOpenedInTheEditor() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-fix-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel()
        try model.useDataFolder(folder.appendingPathComponent("data"))
        let resource = try model.addResource(name: "Acme LLC", type: .business)
        let files = try XCTUnwrap(model.files(of: resource))
        let good = try files.createNote(title: "Good", body: "words")
        let bad = try files.createNote(title: "Bad", body: "x")
        try FileManager.default.removeItem(at: files.url(bad.filePath))
        try FileManager.default.createDirectory(at: files.url(bad.filePath), withIntermediateDirectories: true)
        let state = NotesState()
        try state.load(files)
        state.show(good, files)
        XCTAssertEqual(state.text, "words")
        XCTAssertNil(state.problem)
        state.show(bad, files)
        XCTAssertNil(state.selected, "nothing is open: an empty editor would have been saved over the file")
        XCTAssertTrue(state.problem?.contains("can't be read") ?? false)
        XCTAssertFalse(state.dirty)
    }
}

/// (the same numbers every run)
struct SmallDice {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func below(_ n: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(max(1, n)))
    }
}

