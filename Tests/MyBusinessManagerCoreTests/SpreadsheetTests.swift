import XCTest
@testable import MyBusinessManagerCore

/// A spreadsheet the assistant makes: what a cell is taken for, the two files, and the tool that asks for them.
final class SpreadsheetTests: XCTestCase {
    private typealias Cell = Spreadsheet.Cell

    func testACellIsANumberOnlyWhenItIsPlainlyAnAmount() throws {
        let cases: [(String, Cell)] = [
            ("1234.5", .number(1234.5)), ("42", .number(42)), ("-17", .number(-17)), ("0", .number(0)), ("0.5", .number(0.5)),
            (#""$1,234.50""#, .number(1234.5, dollars: true)), (#""-$42.10""#, .number(-42.1, dollars: true)), (#""$-42.10""#, .number(-42.1, dollars: true)),
            (#""($1,000)""#, .number(-1000, dollars: true)), (#""1,234.50""#, .number(1234.5)), (#""(42.10)""#, .number(-42.1)), (#""17""#, .number(17)),
            (#""19.99""#, .number(19.99)), (#"" 250 ""#, .number(250)),
            // what only looks like a number is kept as it was written
            (#""02134""#, .text("02134")), (#""007""#, .text("007")), (#""5551234567""#, .text("5551234567")), (#""2026-12-27""#, .text("2026-12-27")),
            (#""12.5%""#, .text("12.5%")), (#""1,23""#, .text("1,23")), (#""12/27""#, .text("12/27")), (#""INV-1001""#, .text("INV-1001")), (#""$""#, .text("$")),
            (#""=SUM(A1:A9)""#, .text("=SUM(A1:A9)")), (#""1e5""#, .text("1e5")), (#""٤٢""#, .text("٤٢")),
            ("12345678901234567", .text("12345678901234567")),
            ("null", .empty), (#""""#, .empty), (#""   ""#, .empty), ("true", .text("Yes")), ("false", .text("No")), (#"["a",1]"#, .text(#"["a",1]"#)),
        ]
        for (sent, expected) in cases { XCTAssertEqual(Spreadsheet.cell(try JSON.parse(sent)), expected, sent) }
    }

    func testRowsComeAsListsAsRecordsAsTextOrFromATable() throws {
        // lists: the first row is the headings and stays words; a short row is filled out
        let lists = try Spreadsheet.rows(try JSON.parse(#"[["Payee",2025,"2026"],["Office Depot",42.5,"$10"],["Post office"],[null,null,null]]"#))
        XCTAssertEqual(lists, [[.text("Payee"), .text("2025"), .text("2026")], [.text("Office Depot"), .number(42.5), .number(10, dollars: true)], [.text("Post office"), .empty, .empty]])
        // records: the keys are the headings, in the order they are first met
        let records = try Spreadsheet.rows(try JSON.parse(#"[{"Date":"2026-03-04","Amount":42.5},{"Date":"2026-03-09","Amount":7,"Note":"stamps"}]"#))
        XCTAssertEqual(records, [[.text("Date"), .text("Amount"), .text("Note")], [.text("2026-03-04"), .number(42.5), .empty], [.text("2026-03-09"), .number(7), .text("stamps")]])
        // sent as text, it is read; with no rows at all, the first table of the Markdown is taken
        XCTAssertEqual(try Spreadsheet.rows(.string(#"[["A"],[1]]"#)), [[.text("A")], [.number(1)]])
        let table = try Spreadsheet.rows(nil, orTableIn: "# Costs\n\n| Payee | Amount |\n|---|---|\n| **Office Depot** | $1,042.50 |\n| Post office | 7 |\n\nThat is all.")
        XCTAssertEqual(table, [[.text("Payee"), .text("Amount")], [.text("Office Depot"), .number(1042.5, dollars: true)], [.text("Post office"), .number(7)]])
        // nothing to make a sheet of is said, with what is wanted
        for (sent, content) in [(nil, nil), (JSONValue.array([]), nil), (JSONValue.string("words"), "Only words here."), (try JSON.parse(#"[["A"],"B"]"#), nil), (try JSON.parse(#"[[],[null]]"#), nil)] as [(JSONValue?, String?)] {
            XCTAssertThrowsError(try Spreadsheet.rows(sent, orTableIn: content)) { XCTAssertTrue("\($0)".contains("rows is required"), "\($0)") }
        }
        let tall = JSONValue.array(Array(repeating: .array([.int(1)]), count: Spreadsheet.mostRows + 1))
        XCTAssertThrowsError(try Spreadsheet.rows(tall)) { XCTAssertTrue("\($0)".contains("too many rows"), "\($0)") }
        let wide = JSONValue.array([.array(Array(repeating: .int(1), count: Spreadsheet.mostColumns + 1))])
        XCTAssertThrowsError(try Spreadsheet.rows(wide)) { XCTAssertTrue("\($0)".contains("too many columns"), "\($0)") }
    }

    private let sample: [[Cell]] = [
        [.text("Date"), .text("Payee"), .text("Amount"), .text("Count"), .text("Rate"), .text("ZIP")],
        [.text("2026-03-04"), .text("Office Depot, Inc."), .number(1042.5, dollars: true), .number(3), .number(0.725), .text("02134")],
        [.text("2026-03-09"), .text("He said \"hi\""), .number(-7), .number(12), .number(12.5), .text("=SUM(A1:A9)")],
        [.text("2026-03-11"), .empty, .number(19.999), .number(2026), .empty, .text("a < b & c\u{0}")],
    ]

    func testACSVFileHoldsFiguresAsPlainDigitsAndRunsNothing() throws {
        let data = Spreadsheet.csv(sample)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF], "the mark that tells Excel the file is UTF-8")
        XCTAssertEqual(String(decoding: data.dropFirst(3), as: UTF8.self), """
            Date,Payee,Amount,Count,Rate,ZIP
            2026-03-04,"Office Depot, Inc.",1042.50,3,0.725,02134
            2026-03-09,"He said ""hi\""",-7.00,12,12.5,'=SUM(A1:A9)
            2026-03-11,,19.999,2026,,a < b & c\u{0}

            """)
        // a column of money with cents lines up; a figure finer than a cent is never rounded away
        XCTAssertEqual(Spreadsheet.looks(sample), [.plain, .plain, .dollars, .plain, .plain, .plain])
        XCTAssertEqual(Spreadsheet.looks([[.text("A"), .text("B")], [.number(1.5), .number(1.005)], [.number(2), .number(2)]]), [.cents, .plain])
    }

    func testAWorkbookIsAZipExcelCanOpenAndTheAppCanReadBack() throws {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Costs.xlsx")
        try Spreadsheet.xlsx(sample, sheet: "Costs: 2026 [draft] / the very long name of a sheet").write(to: file)
        // the Mac's own unzip finds every part whole (the check sums and the squeezing are right)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-tq", file.path]
        let said = Pipe()
        unzip.standardOutput = said
        unzip.standardError = said
        try unzip.run()
        let words = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0, words)
        XCTAssertTrue(words.contains("No errors detected"), words)
        let parts = ["[Content_Types].xml", "_rels/.rels", "xl/workbook.xml", "xl/_rels/workbook.xml.rels", "xl/styles.xml", "xl/worksheets/sheet1.xml"]
        XCTAssertEqual(Zip.names(of: file), parts, "nothing but the parts a workbook names: Excel offers to repair one that holds more")
        // every part is XML that reads, and names the parts beside it
        var xml: [String: String] = [:]
        for part in parts {
            // (to the Mac's unzip a name is a pattern, and [ ] in one means "any of these letters")
            let data = try XCTUnwrap(Zip.entry(part.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]"), of: file), part)
            let parser = XMLParser(data: data)
            XCTAssertTrue(parser.parse(), "\(part): \(String(describing: parser.parserError))")
            xml[part] = String(decoding: data, as: UTF8.self)
        }
        for part in parts.dropFirst(2) where part != "xl/_rels/workbook.xml.rels" { XCTAssertTrue(xml["[Content_Types].xml"]?.contains("PartName=\"/\(part)\"") ?? false, part) }
        XCTAssertTrue(xml["xl/workbook.xml"]?.contains(#"<sheet name="Costs 2026 draft the very long" sheetId="1" r:id="rId1"/>"#) ?? false, xml["xl/workbook.xml"] ?? "")
        let sheet = try XCTUnwrap(xml["xl/worksheets/sheet1.xml"])
        for expected in [
            #"<c r="A1" s="1" t="inlineStr"><is><t xml:space="preserve">Date</t></is></c>"#,            // a heading, bold
            #"<c r="C2" s="3"><v>1042.5</v></c>"#, #"<c r="C3" s="3"><v>-7</v></c>"#,                  // dollars, as numbers
            #"<c r="D4"><v>2026</v></c>"#, #"<c r="E2"><v>0.725</v></c>"#,                              // plain numbers
            #"<c r="F2" t="inlineStr"><is><t xml:space="preserve">02134</t></is></c>"#,                 // a ZIP code keeps its zero
            #"<t xml:space="preserve">=SUM(A1:A9)</t>"#,                                                // words, never a formula
            #"<t xml:space="preserve">a &lt; b &amp; c</t>"#,                                           // marks written out, the zero byte gone
            #"<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>"#,
        ] { XCTAssertTrue(sheet.contains(expected), "\(expected) is not in \(sheet)") }
        XCTAssertFalse(sheet.contains("<f>"), "no formula is ever written")
        XCTAssertFalse(sheet.contains(#"r="B4""#), "an empty cell is left out")
        // the app's own reader (Search, the assistant) reads the sheet back row by row
        XCTAssertEqual(FileWords.read(file), """
            Date\tPayee\tAmount\tCount\tRate\tZIP
            2026-03-04\tOffice Depot, Inc.\t1042.5\t3\t0.725\t02134
            2026-03-09\tHe said "hi"\t-7\t12\t12.5\t=SUM(A1:A9)
            2026-03-11\t19.999\t2026\ta < b & c
            """)
    }

    func testTheSmallPiecesOfAWorkbook() {
        XCTAssertEqual([0, 25, 26, 27, 51, 52, 701, 702].map(Spreadsheet.column), ["A", "Z", "AA", "AB", "AZ", "BA", "ZZ", "AAA"])
        XCTAssertEqual(Spreadsheet.sheetName("  'Expenses'  "), "Expenses")
        XCTAssertEqual(Spreadsheet.sheetName("[]:*?/\\"), "Sheet1")
        XCTAssertEqual(Spreadsheet.plain(1e14), "100000000000000")
        XCTAssertEqual(Spreadsheet.plain(-0.5), "-0.5")
        XCTAssertEqual(ZipBytes.crc32(Data("123456789".utf8)), 0xCBF4_3926, "the check sum every zip reader expects")
        for (asked, kind) in [("PDF", "pdf"), ("txt", "text"), ("Excel", "xlsx"), (".xlsx", "xlsx"), ("spreadsheet", "xlsx"), ("CSV", "csv")] { XCTAssertEqual(MadeDocument.format(asked), kind, asked) }
        XCTAssertNil(MadeDocument.format("docx"))
    }

    // MARK: the tool

    private func tools(_ b: Bench) -> (AssistantTools, URL) {
        let folder = b.root.appendingPathComponent("out")
        let tools = AssistantTools(files: b.files, off: [], vault: b.store.vaultFolder(of: b.files.resource), makeDocument: { draft in
            try MadeDocument.save(draft.isSpreadsheet ? MadeDocument.spreadsheet(draft) : Data(MadeDocument.plainText(draft.content).utf8), title: draft.title, ending: draft.ending, in: folder)
        })
        return (tools, folder)
    }

    func testTheAssistantsToolMakesAWorkbookAndACSVFile() async throws {
        let b = try Bench()
        let (t, folder) = tools(b)
        let rows = #"[["Date","Payee","Amount"],["2026-03-04","Office Depot",42.5],["2026-03-09","Post office","$7.00"]]"#
        let made = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Expenses 2026","format":"xlsx","rows":\#(rows)}"#))
        XCTAssertEqual(made["created"]?.bool, true)
        XCTAssertEqual(made["verified_on_disk"]?.bool, true)
        XCTAssertEqual(made["file_name"]?.string, "Expenses 2026.xlsx")
        XCTAssertEqual(made["format"]?.string, "xlsx")
        XCTAssertEqual(made["rows_written"]?.int, 2, "the headings are not counted")
        XCTAssertEqual(made["columns"]?.int, 3)
        let workbook = URL(fileURLWithPath: try XCTUnwrap(made["absolutePath"]?.string))
        XCTAssertEqual(FileWords.read(workbook), "Date\tPayee\tAmount\n2026-03-04\tOffice Depot\t42.5\n2026-03-09\tPost office\t7")
        // CSV, asked for by another of its names, with the rows as records
        let csv = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Expenses 2026","format":"CSV","rows":[{"Payee":"Office Depot","Amount":42.5},{"Payee":"Post office","Amount":7}]}"#))
        XCTAssertEqual(csv["file_name"]?.string, "Expenses 2026.csv")
        let written = try Data(contentsOf: URL(fileURLWithPath: try XCTUnwrap(csv["absolutePath"]?.string)))
        XCTAssertEqual(String(decoding: written, as: UTF8.self), "\u{FEFF}Payee,Amount\nOffice Depot,42.50\nPost office,7.00\n")
        // "Excel" is a workbook; rows with no kind named are one too; a table written as for a PDF is taken
        let excel = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Expenses 2026","format":"Excel","rows":[["A"],[1]]}"#))
        XCTAssertEqual(excel["file_name"]?.string, "Expenses 2026 2.xlsx", "nothing that is there is replaced")
        let unnamed = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Counts","rows":[["A"],[1]]}"#))
        XCTAssertEqual(unnamed["file_name"]?.string, "Counts.xlsx")
        let fromTable = try JSON.parse(await t.run("create_document", arguments: ##"{"title":"From a table","format":"xlsx","content":"| Payee | Amount |\n|---|---|\n| Office Depot | $42.50 |"}"##))
        XCTAssertEqual(fromTable["rows_written"]?.int, 1)
        XCTAssertEqual(t.created.count, 5)
        // a spreadsheet of nothing is refused, and is never counted as made
        for bad in [#"{"title":"X","format":"xlsx"}"#, #"{"title":"X","format":"csv","rows":[]}"#, #"{"title":"X","format":"xlsx","content":"Only words."}"#, #"{"title":"X","format":"numbers","rows":[["A"]]}"#] {
            let result = await t.run("create_document", arguments: bad)
            XCTAssertTrue(result.hasPrefix(#"{"error""#), "\(bad): \(result)")
            XCTAssertFalse(result.contains(#""created":true"#))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 5)
        XCTAssertTrue(t.proposed.isEmpty, "a spreadsheet is a file of its own, never a change to the records")
        // a written document is made as before
        let text = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Note","format":"text","content":"Hello."}"#))
        XCTAssertEqual(text["file_name"]?.string, "Note.txt")
        XCTAssertNil(text["rows_written"])
    }

    func testTheModelIsToldItCanMakeSpreadsheetsAndAFalseClaimOfOneIsCaught() async throws {
        let b = try Bench()
        let (t, folder) = tools(b)
        let definition = try XCTUnwrap(t.definitions.first { $0.name == "create_document" })
        let sent = JSON.compact(definition.parameters)
        XCTAssertTrue(sent.contains(#""enum":["pdf","text","xlsx","csv"]"#), sent)
        XCTAssertTrue(sent.contains(#""rows":{"type":"array""#), sent)
        XCTAssertTrue(sent.contains(#""required":["title","format"]"#), sent)
        XCTAssertTrue(definition.description.contains("Excel workbook") && definition.description.contains("CSV"))
        let system = AssistantWords.system(for: b.files, off: [], internet: false, vault: t.vault.folder, documents: true, today: "2026-12-27")
        XCTAssertTrue(system.contains("an Excel spreadsheet or a CSV file"))
        XCTAssertTrue(AssistantWords.help(vault: "", for: b.files.resource).contains("Make a spreadsheet of this year's expenses"))
        // "it is in Downloads" about a spreadsheet nobody made is sent back once, and then the file is made
        for claim in ["Your spreadsheet is ready in your Downloads folder.", "I've created the Excel workbook.", "The CSV has been exported.", "I saved Expenses.xlsx for you."] {
            XCTAssertTrue(Assistant.claimsAction(claim), claim)
            XCTAssertTrue(Assistant.claimsFile(claim), claim)
        }
        let ai = FakeAI()
        ai.answers = [FakeAI.says("Your spreadsheet is ready in your Downloads folder."),
                      FakeAI.calls("create_document", #"{"title":"Expenses","format":"xlsx","rows":[["Payee","Amount"],["Office Depot",42.5]]}"#),
                      FakeAI.says("Done: **Expenses.xlsx** is in your Downloads folder.")]
        let reply = try await Assistant.reply(service: ai.service(), system: system, history: [ChatTurn(role: "user", content: "Make a spreadsheet of my expenses")], tools: t)
        XCTAssertEqual(ai.requests.count, 3)
        XCTAssertTrue(ai.requests[1]["messages"]?.array?.last?["content"]?.string?.hasPrefix("[CHECK BY THE APP]") ?? false)
        XCTAssertFalse(reply.unbacked)
        XCTAssertEqual(reply.created.map(\.lastPathComponent), ["Expenses.xlsx"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Expenses.xlsx").path))
    }
}
