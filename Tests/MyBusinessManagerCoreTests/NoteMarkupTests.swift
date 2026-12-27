import XCTest
@testable import MyBusinessManagerCore

final class NoteMarkupTests: XCTestCase {
    private func r(_ t: String, b: Bool = false, i: Bool = false, c: Bool = false, u: Bool = false, l: String? = nil) -> NoteRun { NoteRun(t, bold: b, italic: i, code: c, underline: u, link: l) }

    func testAFileWrittenByHandIsReadAsTheWebVersionDrewIt() {
        let doc = NoteMarkup.read("""
            # Before December 31
            - Send the **last two** invoices
               - Check the amount with the *CPA* first
            * a star bullet
            1. first
            2. second
            > Keep `mileage.csv` up to date
            ---
            See [the IRS page](https://www.irs.gov) today.

            ```
            let x = *not italic*
            ```
            ### Small heading
            """)
        XCTAssertEqual(doc.map(\.kind), [.heading(1), .bullet, .bullet, .bullet, .number, .number, .quote, .rule, .body, .body, .code, .heading(3)])
        XCTAssertEqual(doc[1].runs, [r("Send the "), r("last two", b: true), r(" invoices")])
        XCTAssertEqual(doc[2].indent, 1)
        XCTAssertEqual(doc[2].runs, [r("Check the amount with the "), r("CPA", i: true), r(" first")])
        XCTAssertEqual(doc[6].runs, [r("Keep "), r("mileage.csv", c: true), r(" up to date")])
        XCTAssertEqual(doc[8].runs, [r("See "), r("the IRS page", l: "https://www.irs.gov"), r(" today.")])
        XCTAssertEqual(doc[9].runs, [])
        XCTAssertEqual(doc[10].text, "let x = *not italic*")
        // written back it is the same note, in the app's own spelling
        XCTAssertEqual(NoteMarkup.write(doc), """
            # Before December 31
            - Send the **last two** invoices
               - Check the amount with the *CPA* first
            - a star bullet
            1. first
            2. second
            > Keep `mileage.csv` up to date
            ---
            See [the IRS page](https://www.irs.gov) today.

            ```
            let x = *not italic*
            ```
            ### Small heading
            """)
    }

    func testStarsPairUpAndLonelyOnesStayStars() {
        XCTAssertEqual(NoteMarkup.inline("***both*** and **bold *both* bold** and *it*"),
                       [r("both", b: true, i: true), r(" and "), r("bold ", b: true), r("both", b: true, i: true), r(" bold", b: true), r(" and "), r("it", i: true)])
        XCTAssertEqual(NoteMarkup.read("5 * 3 * 2 = 30")[0].runs, [r("5 * 3 * 2 = 30")], "stars with spaces round them are just stars")
        XCTAssertEqual(NoteMarkup.read("a **b")[0].runs, [r("a **b")])
        XCTAssertEqual(NoteMarkup.read("2*3*4")[0].runs, [r("2"), r("3", i: true), r("4")], "as the web version read it")
        XCTAssertEqual(NoteMarkup.read(#"2\*3\*4 and C:\Users and \[x\]"#)[0].runs, [r(#"2*3*4 and C:\Users and [x]"#)])
        XCTAssertEqual(NoteMarkup.read("[not a link](somewhere) [x]")[0].runs, [r("[not a link](somewhere) [x]")])
        XCTAssertEqual(NoteMarkup.read("a `` b`c `` d")[0].runs, [r("a "), r("b`c", c: true), r(" d")])
        XCTAssertEqual(NoteMarkup.read("[**bold** link](https://x.example/a)")[0].runs, [r("bold", b: true, l: "https://x.example/a"), r(" link", l: "https://x.example/a")])
    }

    /// Whatever the editor can make comes back exactly as it was after being written to a file and read again.
    func testWhatTheEditorMakesComesBackTheSame() {
        let tricky: [NotePara] = [
            NotePara(.heading(2), [r("Plan "), r("for", i: true), r(" 2027")]),
            NotePara(.body, [r("plain "), r("bold", b: true), r("both", b: true, i: true), r("italic", i: true), r(" end")]),
            NotePara(.body, [r("italic", i: true), r("both", b: true, i: true), r("bold", b: true)]),
            NotePara(.body, [r("both", b: true, i: true), r("italic", i: true), r("x"), r("y", b: true), r("z", i: true)]),
            NotePara(.body, [r("a "), r(" spaced bold ", b: true), r("b"), r("  ", i: true), r("c")]),
            NotePara(.body, [r("stars * and ** and `ticks` and \\ and \\* and [brackets](not) and a\\")]),
            NotePara(.body, [r("code with `tick` inside", c: true), r(" "), r("`edge`", c: true), r(" "), r(" padded ", c: true)]),
            NotePara(.body, [r("a "), r("link (one)", l: "https://example.com/a_(b)?q=1 2"), r("next", b: true, l: "https://example.com/a_(b)?q=1 2"), r(" [literal](https://not.a.link)")]),
            NotePara(.body, [r("bold into ", b: true), r("a link", b: true, l: "mailto:x@example.com"), r(" and out", b: true)]),
            NotePara(.body, [r("under", u: true), r("lined bold", b: true, u: true), r(" plain "), r("italic under", i: true, u: true), r(" and a literal <u> and </U> typed")]),
            NotePara(.body, [r("an underlined "), r("link", u: true, l: "https://example.com"), r(" and "), r("under across ", u: true), r("a link", u: true, l: "https://example.org"), r(" end", u: true)]),
            NotePara(.body, [r("go to "), r("https://example.com/page?x=1", l: "https://example.com/page?x=1"), r(" now, or "), r("https://b.example", b: true, l: "https://b.example"), r(".")]),
            NotePara(.body, [r("named "), r("https://shown.example", l: "https://other.example"), r(" and (https://in.brackets.example) end")]),
            NotePara(.body, text: "# not a heading"), NotePara(.body, text: "- not a bullet"), NotePara(.body, text: "   - nor this"),
            NotePara(.body, text: "> not a quote"), NotePara(.body, text: "12. not a number"), NotePara(.body, text: "---"), NotePara(.body, text: "```"),
            NotePara(.body, text: "  leading spaces and trailing  "), NotePara(.body), NotePara(.body, text: "| a | table | by hand |"),
            NotePara(.bullet, indent: 0, text: "one"), NotePara(.bullet, indent: 2, [r("deep "), r("bold", b: true)]), NotePara(.bullet, indent: 0, text: ""),
            NotePara(.number, indent: 0, text: "first"), NotePara(.number, indent: 1, text: "inner a"), NotePara(.number, indent: 1, text: "inner b"), NotePara(.number, indent: 0, text: "second"),
            NotePara(.quote, [r(" said "), r("she", i: true)]), NotePara(.rule),
            NotePara(.code, text: "  if x * y { `z` }"), NotePara(.code, text: ""), NotePara(.code, text: "# still code"),
            NotePara(.body, text: "after the code"), NotePara(.code, text: "a block at the end"),
        ]
        let written = NoteMarkup.write(tricky)
        XCTAssertEqual(NoteMarkup.read(written), NoteMarkup.tidy(tricky), written)
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read(written)), written, "writing it a second time changes nothing")
        XCTAssertTrue(written.contains("1. first\n   1. inner a\n   2. inner b\n2. second"), written)
        // every paragraph on its own as well, so that one can't hide another's mistake
        for para in tricky where para.kind != .code {
            XCTAssertEqual(NoteMarkup.read(NoteMarkup.write([para])), NoteMarkup.tidy([para]), NoteMarkup.write([para]))
        }
    }

    func testUnderliningAndAddressesWrittenOut() {
        XCTAssertEqual(NoteMarkup.read("a <u>b **c**</u> d")[0].runs, [r("a "), r("b ", u: true), r("c", b: true, u: true), r(" d")])
        XCTAssertEqual(NoteMarkup.write([NotePara(.body, [r("a "), r("b", u: true), r("c", b: true, u: true), r(" d")])]), "a <u>b**c**</u> d")
        XCTAssertEqual(NoteMarkup.read("never <u>closed")[0].runs, [r("never <u>closed")])
        XCTAssertEqual(NoteMarkup.read("stray </u> end")[0].runs, [r("stray </u> end")])
        // an address typed out is a link to itself, and is written back as it was typed
        let doc = NoteMarkup.read("See https://www.irs.gov/payments. Or (http://example.com/a_b), not xhttps://no.example and not https://")
        XCTAssertEqual(doc[0].runs, [r("See "), r("https://www.irs.gov/payments", l: "https://www.irs.gov/payments"), r(". Or ("), r("http://example.com/a_b", l: "http://example.com/a_b"),
                                     r("), not xhttps://no.example and not https://")])
        XCTAssertEqual(NoteMarkup.write(doc), "See https://www.irs.gov/payments. Or (http://example.com/a_b), not xhttps://no.example and not https://")
        XCTAssertEqual(NoteMarkup.write([NotePara(.body, [r("typed https://x.example", l: nil)])]), "typed https://x.example")
        XCTAssertEqual(NoteMarkup.tidy([NotePara(.body, [r("typed https://x.example")])])[0].runs, [r("typed "), r("https://x.example", l: "https://x.example")])
        // a name for an address keeps its brackets
        XCTAssertEqual(NoteMarkup.write([NotePara(.body, [r("the IRS", l: "https://www.irs.gov")])]), "[the IRS](https://www.irs.gov)")
    }

    func testEmptyNotesBlankLinesAndTheLastLineBreakAreKept() {
        XCTAssertEqual(NoteMarkup.read(""), [NotePara(.body)])
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("")), "")
        for text in ["one\n\n\ntwo\n", "\n\nstart late", "ends with a block\n```\ncode\n```", "```\n```", "```\n\n\n```", "win\r\ndows"] {
            XCTAssertEqual(NoteMarkup.write(NoteMarkup.read(text)), text.replacingOccurrences(of: "\r\n", with: "\n"), text)
        }
        XCTAssertEqual(NoteMarkup.read("```\nnever closed\nstill code").map(\.kind), [.code, .code])
        // an empty block is read as one empty line of code, so that it can be seen and typed into, and is written
        // back as the empty block it was (until 1.1.0 it gained an empty line: D-i of the review)
        XCTAssertEqual(NoteMarkup.read("```\n```"), [NotePara(.code)])
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("```sh\n```")), "```sh\n```")
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("```\n\n```")), "```\n```", "a block of one empty line is the same thing")
        // two blocks with nothing between them stay two blocks, each with its own word; an empty line parts them
        let two = NoteMarkup.read("```python\na\n```\n```sh\nb\n```")
        XCTAssertEqual(two.map(\.kind), [.code, .body, .code])
        XCTAssertEqual(two.map(\.info), ["python", nil, "sh"])
        XCTAssertEqual(NoteMarkup.write(two), "```python\na\n```\n\n```sh\nb\n```")
        XCTAssertEqual(NoteMarkup.read(NoteMarkup.write(two)), two)
        XCTAssertEqual(NoteMarkup.read("```\na\n```\n```\n```\n```\nb\n```").map(\.kind), [.code, .body, .code, .body, .code])
    }
}

final class MotionRulesTests: XCTestCase {
    private let attending = ["Dana", "Sam", "Priya", "Marcus", "Elena"]

    func testTheMoverCannotSecondAndNeitherIsAskedHowTheyVoted() {
        var v = Vote()
        v.setMover("Dana")
        XCTAssertEqual(v.candidates(among: attending, forSeconder: true), ["Sam", "Priya", "Marcus", "Elena"])
        v.setSeconder("Dana")
        XCTAssertEqual(v.secondedBy, "", "the one who moved it can't second it")
        v.setSeconder("Sam")
        XCTAssertEqual(v.candidates(among: attending, forSeconder: false), ["Dana", "Priya", "Marcus", "Elena"])
        XCTAssertEqual(v.voters(among: attending), ["Priya", "Marcus", "Elena"])
        v.set("Dana", to: .inFavor)
        XCTAssertEqual(v.inFavor, [], "the mover is not listed")
        // choosing as mover someone who had voted, or who was the seconder, takes them out of those places
        v.set("Priya", to: .opposed)
        v.setMover("Priya")
        XCTAssertEqual(v.opposed, [])
        v.setMover("Sam")
        XCTAssertEqual(v.secondedBy, "")
    }

    func testAPersonIsOnOneSideAndEveryoneAndNoOneWork() {
        var v = Vote()
        v.setMover("Dana"); v.setSeconder("Sam")
        v.setEveryone(.inFavor, among: attending)
        XCTAssertEqual(v.inFavor, ["Priya", "Marcus", "Elena"])
        v.set("Marcus", to: .opposed)
        XCTAssertEqual(v.inFavor, ["Priya", "Elena"])
        XCTAssertEqual(v.opposed, ["Marcus"])
        XCTAssertEqual(v.side(of: "Marcus"), .opposed)
        v.set("Marcus", to: nil)
        XCTAssertNil(v.side(of: "Marcus"))
        v.setEveryone(.abstained, among: attending)
        XCTAssertEqual(v.inFavor, [])
        XCTAssertEqual(v.abstained.count, 3)
        v.clear(.abstained)
        XCTAssertEqual(v.tally, "For 0 · Against 0 · Abstained 0")
        // minutes written before these rules are put right when the motion is next opened
        var old = Vote()
        old.movedBy = "Dana"; old.secondedBy = "Sam"; old.inFavor = ["Dana", "Sam", "Priya", "Priya"]; old.opposed = ["Priya", "Elena"]
        old.tidy()
        XCTAssertEqual(old.inFavor, ["Priya"])
        XCTAssertEqual(old.opposed, ["Elena"])
        // someone recorded who is no longer attending is still listed, to be seen and taken out
        XCTAssertEqual(old.voters(among: ["Dana", "Sam"]), ["Priya", "Elena"])
    }
}
