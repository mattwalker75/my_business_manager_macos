import XCTest
@testable import MyBusinessManagerCore

/// The same "random" numbers every run, so that a failure can be met again.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
    mutating func pick<T>(_ from: [T]) -> T { from[below(from.count)] }
    mutating func chance(_ outOf: Int) -> Bool { below(outOf) == 0 }
    mutating func text(_ pieces: [String], upTo count: Int) -> String { (0..<below(count + 1)).map { _ in pick(pieces) }.joined() }
}

/// Thousands of made-up inputs through the parts that read what a person types or what a file holds. Nothing here
/// knows the right answer by heart: each test holds a rule that must be true for every input (what is written
/// reads back the same, a date moves forward, nothing crashes).
final class StressTests: XCTestCase {
    // MARK: money

    func testEveryAmountOfCentsSurvivesTheFileAndTheBox() throws {
        var dice = Dice(1)
        var amounts = Array(-30_000...30_000)
        amounts += (0..<20_000).map { _ in dice.below(2_000_000_000_00) - 1_000_000_000_00 }
        amounts += [Int(Int32.max), 999_999_999_999_99, -999_999_999_999_99]
        for cents in amounts {
            let inFile = JSON.compact(.object([("amount", Cents.json(cents))]))
            XCTAssertEqual(Cents.from(try JSON.parse(inFile)["amount"]), cents, inFile)
            XCTAssertEqual(Cents.parse(Cents.plain(cents)), cents, Cents.plain(cents))
        }
    }

    func testAnAmountTypedAnyOldWayNeverCrashesAndReadsTheSameTwice() {
        var dice = Dice(2)
        let pieces = ["0", "1", "2", "5", "9", "9", "00", ".", ",", "-", "+", "$", "(", ")", " ", "DR", "CR", "e", "E", "x", "٣", "½", "£", "\t", "999999999", ".5", "1e308", "nan", "inf", "0x1F", "_"]
        for _ in 0..<60_000 {
            let typed = dice.text(pieces, upTo: 9)
            guard let cents = Cents.parse(typed) else { continue }
            XCTAssertEqual(Cents.parse(Cents.plain(cents)), cents, typed)
        }
        // far more than any money there is: refused, not a crash
        for huge in ["99999999999999999999", "1" + String(repeating: "0", count: 40), "-123456789012345678901234567890.12", "(98765432109876543210)"] {
            XCTAssertNil(Cents.parse(huge), huge)
        }
        XCTAssertNil(Cents.from(.double(1e30)))
        XCTAssertNil(Cents.from(.double(-1e30)))
        XCTAssertNil(Cents.from(.double(.infinity)))
        XCTAssertNil(Cents.from(.double(.nan)))
        XCTAssertEqual(Cents.from(.double(19.99)), 1999)
        XCTAssertEqual(Cents.from(.int(42)), 4200)
        // a figure worked out from what was typed (a quantity times a price, a rate) is never what stops the app
        XCTAssertEqual(LineItem.amount(quantity: 1e300, unitPriceCents: 500), Cents.most)
        XCTAssertEqual(LineItem.amount(quantity: -.infinity, unitPriceCents: 500), -Cents.most)
        XCTAssertEqual(LineItem.amount(quantity: .nan, unitPriceCents: 500), 0)
        XCTAssertEqual(LineItem.amount(quantity: 2.5, unitPriceCents: 1999), 4998)
        XCTAssertEqual((0.5).nearestWhole, 1)
        XCTAssertEqual((-2.4).nearestWhole, -2)
    }

    // MARK: files

    private func value(_ dice: inout Dice, depth: Int) -> JSONValue {
        let words = ["", "a", "Acme LLC", "naïve café", "日本語", "😀👍🏽", "line\nbreak", "tab\there", "quote\"s", "back\\slash", "/slash/", "\u{0}\u{1}\u{1F}", "\u{2028}", "é", "{\"x\":1}", "null", "true", " lead", "trail "]
        switch dice.below(depth > 3 ? 6 : 8) {
        case 0: return .null
        case 1: return .bool(dice.chance(2))
        case 2: return .int(dice.below(2_000_000) - 1_000_000)
        case 3: return Cents.json(dice.below(10_000_000) - 5_000_000)
        case 4, 5: return .string(dice.text(words, upTo: 3))
        case 6: return .array((0..<dice.below(5)).map { _ in value(&dice, depth: depth + 1) })
        default:
            var pairs: [(String, JSONValue)] = []
            for k in 0..<dice.below(6) { pairs.append(("\(dice.pick(words))\(k)", value(&dice, depth: depth + 1))) }
            return .object(pairs)
        }
    }

    func testWhatIsWrittenToAFileReadsBackTheSame() throws {
        var dice = Dice(3)
        for _ in 0..<4_000 {
            let made = value(&dice, depth: 0)
            XCTAssertEqual(try JSON.parse(JSON.text(made)), made, JSON.text(made))
            XCTAssertEqual(try JSON.parse(JSON.compact(made)), made, JSON.compact(made))
            // and the order of the keys is the order they were given in
            XCTAssertEqual(JSON.text(try JSON.parse(JSON.text(made))), JSON.text(made))
        }
    }

    func testABrokenFileIsRefusedNotCrashedOn() {
        var dice = Dice(4)
        let pieces = ["{", "}", "[", "]", ":", ",", "\"", "\\", "\\u", "\\uD83D", "12", "-", ".", "e", "E", "+", "true", "fals", "null", "nul", " ", "\n", "a", "\\n", "\u{0}", "😀", "1e999", "0.", "00", "\u{FEFF}"]
        var read = 0
        for _ in 0..<40_000 {
            if (try? JSON.parse(dice.text(pieces, upTo: 14))) != nil { read += 1 }
        }
        XCTAssertGreaterThan(read, 0)
        for cut in ["{\"a\":", "[1,", "\"never closed", "{\"a\":1}}", "[1] 2", "{\"a\" 1}", "\\", "\"\\uZZZZ\"", "- 1", "{'a':1}", "[1,]", "{\"a\":1,}", ""] {
            XCTAssertThrowsError(try JSON.parse(cut), cut)
        }
        // something nested absurdly deep (a file gone wrong, or an AI model's tool arguments) is refused
        for open in ["[", "{\"a\":"] {
            XCTAssertThrowsError(try JSON.parse(String(repeating: open, count: 200_000)), "deep \(open)")
        }
        let deep = String(repeating: "[", count: 200_000) + String(repeating: "]", count: 200_000)
        XCTAssertThrowsError(try JSON.parse(deep))
        XCTAssertNoThrow(try JSON.parse(String(repeating: "[", count: 60) + String(repeating: "]", count: 60)))
    }

    // MARK: notes

    /// A paragraph as the editor can hand it over: any mix of looks over words full of marks (backticks, square
    /// brackets, `<u>` typed as words, web addresses standing against other marks), in every kind of paragraph,
    /// with links as the link box makes them (http, https and mailto addresses).
    func para(_ dice: inout Dice) -> NotePara {
        let plain = ["word", " ", "  ", "*", "**", "***", "_", "\\", "(", ")", "#", "# ", "- ", "> ", "1. ", "|", "---", "é", "😀", ".", ",", "!", "&", "<", ">", "\t", "~", "=", "+"]
        let risky = ["`", "``", "```", "[", "]", "<u>", "</u>", "<U>", "https://example.com/a_(b)", "http://x.example?q=1", "mailto:a@b.example"]
        let links: [String?] = [nil, nil, nil, "https://example.com", "https://example.com/a_(b)?q=1 2", "mailto:x@example.com", "http://b.example/x", "ftp://files.example.com/pub"]
        // (a title comes only from a file written by hand; whatever one holds has to come back)
        let titles: [String?] = [nil, nil, nil, "Home", "Our \"home\" page", "it's (here)", "a\\b", "ends with \\", "*stars* and `ticks` and [brackets]", "é 😀", "'single'"]
        func run(_ dice: inout Dice) -> NoteRun {
            let link = dice.pick(links)
            let words = plain + risky
            return NoteRun(dice.text(words, upTo: 4), bold: dice.chance(3), italic: dice.chance(3), code: dice.chance(8), underline: dice.chance(5), link: link, title: link == nil ? nil : dice.pick(titles))
        }
        let kind: NoteKind = dice.pick([.body, .body, .body, .heading(1), .heading(2), .heading(3), .heading(4), .bullet, .number, .quote, .rule, .code])
        switch kind {
        case .rule: return NotePara(.rule)
        case .code: return NotePara(.code, text: dice.text(plain + risky, upTo: 5), info: dice.pick([nil, nil, "swift", "sh", "c++", "python title=\"main.py\"", "{.ruby #id}"]))
        default:
            let runs = (0..<dice.below(5)).map { _ in run(&dice) }.filter { !$0.text.isEmpty }
            return NotePara(kind, indent: kind.isList ? dice.below(NoteMarkup.deepest + 1) : 0, runs)
        }
    }

    func testWhateverTheEditorCanMakeIsReadBackAsItWasWritten() {
        var dice = Dice(5)
        for round in 0..<6_000 {
            let doc = (0..<(1 + dice.below(6))).map { _ in para(&dice) }
            let written = NoteMarkup.write(doc)
            let back = NoteMarkup.read(written)
            XCTAssertEqual(back, NoteMarkup.tidy(doc), "round \(round): \(written.debugDescription)")
            XCTAssertEqual(NoteMarkup.write(back), written, "round \(round): writing a second time changes it: \(written.debugDescription)")
            if back != NoteMarkup.tidy(doc) || NoteMarkup.write(back) != written { return }      // one is enough to read
        }
    }

    /// What the note format got wrong until version 1.1.0 (N1 to N6, D4, D8 and D9 of the review of December 26,
    /// 2026): one of each, held right.
    func testWhatTheNoteFormatUsedToGetWrong() {
        func settles(_ line: String) -> Bool {
            let first = NoteMarkup.read(line), saved = NoteMarkup.write(first)
            return NoteMarkup.read(saved) == first && NoteMarkup.write(NoteMarkup.read(saved)) == saved
        }
        func comesBack(_ runs: [NoteRun]) -> Bool {
            let doc = [NotePara(.body, runs)], file = NoteMarkup.write(doc)
            return NoteMarkup.read(file) == NoteMarkup.tidy(doc) && NoteMarkup.write(NoteMarkup.read(file)) == file
        }
        func links(_ line: String) -> [String] { NoteMarkup.read(line).flatMap(\.runs).compactMap(\.link) }
        // N1: a link whose words hold a square bracket
        XCTAssertTrue(comesBack([NoteRun("see [1", link: "https://example.com")]))
        XCTAssertTrue(comesBack([NoteRun("Form [draft] v2", link: "https://example.com"), NoteRun(" and ]["), NoteRun("a]`b", code: true, link: "https://example.com")]))
        // N2: a web address with marks in it or right against it
        for line in ["https://x.example/a*b", "https://x.example/a[1]", "https://x.example/**", "https://x.example\\", "https://x.example/path/**bold**",
                     "(http://a.example)***      - ", "https://example.com/x.[a](b)", "see https://x.example…", "<https://x.example>", "\"https://x.example\""] {
            XCTAssertTrue(settles(line), line)
        }
        XCTAssertEqual(links("https://x.example/a*b"), ["https://x.example/a"], "a star is not part of an address")
        XCTAssertEqual(links("**https://x.example/path**"), ["https://x.example/path"])
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("https://x.example/**")), "https://x.example/\\*\\*")
        // an address is written back as it was typed even with a mark or a link right after it
        for same in ["see https://x.example[1] and (https://y.example).", "https://x.example`code`", "https://x.example<u>under</u>", "https://x.example**bold**", "https://x.example[named](https://y.example)"] {
            XCTAssertEqual(NoteMarkup.write(NoteMarkup.read(same)), same)
        }
        // N4: brackets that belong to an address
        XCTAssertEqual(links("https://en.wikipedia.org/wiki/Foo_(bar)"), ["https://en.wikipedia.org/wiki/Foo_%28bar%29"])
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("See https://en.wikipedia.org/wiki/Foo_(bar).")), "See https://en.wikipedia.org/wiki/Foo_(bar).")
        XCTAssertEqual(links("(see https://en.wikipedia.org/wiki/Foo_(bar))"), ["https://en.wikipedia.org/wiki/Foo_%28bar%29"])
        XCTAssertEqual(links("(http://example.com/a_b)"), ["http://example.com/a_b"], "the bracket that ends the sentence still does")
        XCTAssertEqual(links("[wiki](https://en.wikipedia.org/wiki/Foo_(bar)) after"), ["https://en.wikipedia.org/wiki/Foo_%28bar%29"])
        XCTAssertEqual(NoteMarkup.read("[wiki](https://en.wikipedia.org/wiki/Foo_(bar)) after")[0].text, "wiki after")
        XCTAssertTrue(settles("[wiki](https://en.wikipedia.org/wiki/Foo_(bar)) after"))
        // a link written by hand whose words are an address keeps its own address
        XCTAssertEqual(links("[https://irs.gov](https://irs.gov/payments) is the page"), ["https://irs.gov/payments"])
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("[https://irs.gov](https://irs.gov/payments) is the page")), "[https://irs.gov](https://irs.gov/payments) is the page")
        // N5: words marked as code that hold backticks, at the start of a paragraph, are not the start of a block
        XCTAssertTrue(comesBack([NoteRun("``two ticks", code: true)]))
        XCTAssertTrue(comesBack([NoteRun("```three", code: true), NoteRun(" after")]))
        XCTAssertEqual(NoteMarkup.read("``` ``two ticks ```\nnext").map(\.kind), [.body, .body])
        // N6: a line of code may itself start with three backticks, or be nothing but backticks
        for block in [["```not the end", "still code"], ["```", "after three"], ["````", "```", ""], ["  ```swift", "x"]] {
            let doc = block.map { NotePara(.code, text: $0) } + [NotePara(.body, text: "after")]
            XCTAssertEqual(NoteMarkup.read(NoteMarkup.write(doc)), NoteMarkup.tidy(doc), NoteMarkup.write(doc))
        }
        XCTAssertEqual(NoteMarkup.read("```swift\nlet x = 1\n```\nafter").map(\.kind), [.code, .body], "a word after the three backticks is what the code is, as before")
        // …and the everyday lines hold as they did
        for line in ["**Site: https://x.example/login**", "Visit (https://x.example/path).", "- https://x.example/a_b_c", "[site](https://x.example) and https://y.example.", "*An italic sentence with a **bold** word in it.*"] {
            XCTAssertTrue(settles(line), line)
        }
    }

    /// D4: numbered lines keep their numbers.
    func testNumberedListsKeepTheirNumbers() {
        // unchanged by opening and saving
        for same in ["1. a\n\n2. b\n\n3. c", "1. a\n2. b\n3. c", "1. a\n\n\n2. b", "5. five\n6. six", "15. April is the deadline", "2026. A year, not an item",
                     "1. one\n2. two\n\nSome words\n\n1. again\n2. and again", "1. a\n   1. inner\n   2. inner\n\n2. b", "1. a\n\n1. a new list\n2. b",
                     "- bullet\n\n1. first", "1. a\n\ntext\n\n2. not an item: the list ended at the text", "Step\n3. three"] {
            XCTAssertEqual(NoteMarkup.write(NoteMarkup.read(same)), same, same.debugDescription)
        }
        XCTAssertEqual(NoteMarkup.numbers(of: NoteMarkup.read("1. a\n\n2. b\n\n3. c")).compactMap { $0 }, [1, 2, 3], "it was 1, 1, 1")
        XCTAssertEqual(NoteMarkup.read("1. a\n\n2. b").map(\.continues), [false, false, true])
        XCTAssertEqual(NoteMarkup.read("5. five").map(\.kind), [.body], "a number that is not the list's next one is just how the line begins")
        XCTAssertEqual(NoteMarkup.read("5. five")[0].text, "5. five")
        XCTAssertEqual(NoteMarkup.read("15. April is the deadline")[0].text, "15. April is the deadline")
        // a list written 1. 1. 1. is a list, numbered as it is read
        XCTAssertEqual(NoteMarkup.write(NoteMarkup.read("1. a\n1. b\n1. c")), "1. a\n2. b\n3. c")
        // in the editor an empty line still ends a list: the next one starts at 1 (it is not marked as counting on)
        let typed = [NotePara(.number, text: "a"), NotePara(.number, text: "b"), NotePara(.body), NotePara(.number, text: "new list")]
        XCTAssertEqual(NoteMarkup.write(typed), "1. a\n2. b\n\n1. new list")
        XCTAssertEqual(NoteMarkup.numbers(of: typed).compactMap { $0 }, [1, 2, 1])
        // plain words that begin like the list's next item are kept as words
        let words = [NotePara(.number, text: "a"), NotePara(.body, text: "2. not an item"), NotePara(.body, text: "7. nor this"), NotePara(.body, text: "1. nor this")]
        XCTAssertEqual(NoteMarkup.write(words), "1. a\n2\\. not an item\n7. nor this\n1\\. nor this")
        XCTAssertEqual(NoteMarkup.read(NoteMarkup.write(words)), NoteMarkup.tidy(words))
        // "counts on" with nothing to count on from is dropped
        XCTAssertEqual(NoteMarkup.tidy([NotePara(.number, text: "a", continues: true)])[0].continues, false)
        XCTAssertEqual(MadeDocument.plainText("1. a\n\n2. b\n\n3. c"), "1. a\n\n2. b\n\n3. c\n")
    }

    func testANoteWrittenByHandSettlesAfterOneSaveAndKeepsItsWords() {
        var dice = Dice(6)
        let pieces = ["word", "two words", " ", "  ", "\n", "\n", "\n\n", "*", "**", "***", "_", "__", "`", "```", "```swift", "\\", "[", "]", "(", ")", "[a](b)", "[a](https://x.example)", "![pic](p.png)", "<u>", "</u>", "<b>", "# ", "## ", "#### ", "##### ", "#", "- ", "* ", "+ ", "  - ", "    - ", "\t- ", "1. ", "10. ", "1) ", "- [ ] ", "- [x] ", "> ", ">> ", "---", "***", "___", "| a | b |", "|---|---|", "https://example.com/x.", "(http://a.example)", "https://en.example/wiki/A_(b)", "é", "😀", "\r\n", "\t", "  \n", "\\\n", "&amp;", "<!-- c -->", "2. ", "3) "]
        for round in 0..<8_000 {
            let byHand = dice.text(pieces, upTo: 16)
            let first = NoteMarkup.read(byHand)
            let saved = NoteMarkup.write(first)
            let second = NoteMarkup.read(saved)
            XCTAssertEqual(second, first, "round \(round): opening and saving changed what it means: \(byHand.debugDescription) → \(saved.debugDescription)")
            XCTAssertEqual(NoteMarkup.write(second), saved, "round \(round): a second save changes the file: \(byHand.debugDescription)")
            if second != first || NoteMarkup.write(second) != saved { return }
            // the reader for showing a note, and an answer in the chat, take the same text without falling over
            _ = Markdown.blocks(byHand, rich: false)
            _ = Markdown.blocks(byHand, rich: true)
            _ = MadeDocument.plainText(byHand)
        }
    }

    // MARK: dates

    func testAStepAlwaysLandsOnARealLaterDayAndAMonthEndComesBack() {
        let calendar = Calendar(identifier: .gregorian)
        var day = calendar.date(from: DateComponents(year: 2023, month: 1, day: 1))!
        let format = DateFormatter()
        format.calendar = calendar
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        for _ in 0..<(366 * 6) {
            let iso = format.string(from: day)
            for frequency in [Frequency.weekly, .monthly, .quarterly, .yearly] {
                for every in 1...3 {
                    let next = Recurring.advance(iso, frequency, every: every)
                    XCTAssertTrue(Clock.isRealDay(next), "\(iso) + \(every) \(frequency) = \(next)")
                    XCTAssertGreaterThan(next, iso, "\(iso) + \(every) \(frequency)")
                    let anchor = Int(iso.suffix(2))!
                    let anchored = Recurring.advanceAnchored(iso, frequency, every: every, anchorDay: 31)
                    XCTAssertTrue(Clock.isRealDay(anchored), anchored)
                    XCTAssertGreaterThan(anchored, iso)
                    if frequency != .weekly { XCTAssertLessThanOrEqual(Int(next.suffix(2))!, anchor, "\(iso) → \(next): never a later day of the month") }
                }
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        // a template on the 31st: February, then back to the 31st
        var at = "2027-01-31", days: [String] = []
        for _ in 0..<5 { at = Recurring.advanceAnchored(at, .monthly, anchorDay: 31); days.append(at) }
        XCTAssertEqual(days, ["2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31", "2027-06-30"])
        XCTAssertEqual(Recurring.advance("2028-02-29", .yearly), "2029-02-28")
        // nonsense in a file stays what it was, it does not crash or loop
        for bad in ["", "soon", "2026-13-40", "2026-02-30", "0000-00-00", "2026-1-5", "99999-01-01"] { _ = Recurring.advance(bad, .monthly) }
    }

    // MARK: statements and tables

    /// What a cell holds once written: one that a spreadsheet would run as a formula gets a ' in front.
    private func shown(_ cell: String) -> String {
        if let first = cell.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first), Double(cell) == nil { return "'" + cell }
        return cell
    }

    func testATableWrittenForASpreadsheetIsReadBackCellForCell() {
        var dice = Dice(7)
        let pieces = ["a", "word", "1,234.50", "\"", "\"\"", ",", "\n", "\r\n", " ", "=SUM(A1)", "+1", "-1", "@x", "é", "😀", ";", "\t"]
        for _ in 0..<3_000 {
            let columns = 1 + dice.below(4)
            let rows = (0..<(1 + dice.below(4))).map { _ in (0..<columns).map { _ in dice.text(pieces, upTo: 3) } }
            let header = (0..<columns).map { "h\($0)" }
            let back = Statement.lines(CSV.text(header: header, rows: rows))
            XCTAssertEqual(back.first, header)
            // (a row of nothing but empty cells is a blank line, which a reader may drop)
            // (the statement reader gives a line break inside a cell as one plain line break)
            let kept = rows.filter { !$0.allSatisfy(\.isEmpty) }.map { $0.map { shown($0).replacingOccurrences(of: "\r\n", with: "\n") } }
            XCTAssertEqual(Array(back.dropFirst()).filter { !$0.allSatisfy(\.isEmpty) }, kept, CSV.text(header: header, rows: rows).debugDescription)
            if Array(back.dropFirst()).filter({ !$0.allSatisfy(\.isEmpty) }) != kept { return }
        }
    }

    func testAStatementOfNonsenseIsRefusedNotCrashedOn() {
        var dice = Dice(8)
        let pieces = ["Date", "Amount", "Description", "Debit", "Credit", "Balance", ",", ",", "\n", "\n", "\"", "12/31/2026", "2026-12-31", "31/12/2026", "13/13/2026", "1,234.50", "(45.00)", "-", "$", "OFXHEADER:100", "<OFX>", "<STMTTRN>", "</STMTTRN>", "<DTPOSTED>20261231", "<DTPOSTED>2026", "<TRNAMT>-12.50", "<TRNAMT>x", "<FITID>abc", "<NAME>Shop", "<MEMO>", "\r\n", "\u{FEFF}", "😀", ";", "\t", "99999999999999999999"]
        var understood = 0
        for _ in 0..<20_000 {
            let text = dice.text(pieces, upTo: 30)
            if let reading = try? Statement.read(text, existing: []) {
                understood += 1
                _ = Statement.compared(reading, with: [])
            }
        }
        XCTAssertGreaterThan(understood, 0)
    }

    // MARK: names

    func testANameForAFileNeverLeavesItsFolder() {
        var dice = Dice(9)
        let pieces = ["a", "Report", " ", ".", "..", "/", "\\", ":", "*", "?", "\"", "<", ">", "|", "\n", "\t", "\u{0}", "~", "é", "😀", "CON", ".pdf", "-", "_", String(repeating: "long", count: 30)]
        for _ in 0..<20_000 {
            let title = dice.text(pieces, upTo: 8)
            for ending in ["pdf", "txt"] {
                let name = MadeDocument.fileName(title, ending: ending)
                XCTAssertFalse(name.contains("/") || name.contains("\\") || name.contains("\n") || name.contains("\u{0}"), name.debugDescription)
                XCTAssertFalse(name.hasPrefix("."), "never a hidden file: \(name)")
                XCTAssertTrue(name.hasSuffix("." + ending) && name.count > ending.count + 1 && name.count <= 81 + ending.count, name)
                XCTAssertEqual(URL(fileURLWithPath: "/tmp/out").appendingPathComponent(name).deletingLastPathComponent().path, "/tmp/out", name)
            }
            if let kept = try? Naming.fileOrFolderName(title) {
                XCTAssertFalse(kept.contains("/") || kept.contains("\\") || kept == "." || kept == ".." || kept.isEmpty || kept.contains("\u{0}"), kept.debugDescription)
            }
            _ = Naming.slug(title, fallback: "resource")
            _ = Assistant.claimsAction(title)
            _ = AssistantLink(title)
            _ = AssistantLink("mbm-nav:/" + title)
        }
    }
}
