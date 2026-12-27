import XCTest
@testable import MyBusinessManagerCore

/// The assistant reads back a file it made earlier in the same chat, to answer about it or to make a changed
/// one: only its own files of that chat, as they were made or as the person changed them since.
final class ReadBackTests: XCTestCase {
    /// The tools of one question: `before` is what the chat made before it (nil: reading back is switched off).
    private func tools(_ b: Bench, in folder: URL, before: [MadeDocument.MadeFile]? = []) -> AssistantTools {
        AssistantTools(files: b.files, off: [], vault: b.store.vaultFolder(of: b.files.resource), makeDocument: { draft in
            try MadeDocument.save(draft.isSpreadsheet ? MadeDocument.spreadsheet(draft) : Data(MadeDocument.plainText(draft.content).utf8), title: draft.title, ending: draft.ending, in: folder)
        }, madeFiles: before)
    }
    private func folder(_ b: Bench) -> URL { b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-made", isDirectory: true) }
    private func clear(_ b: Bench) { try? FileManager.default.removeItem(at: folder(b)) }
    /// What a chat keeps of one tool call, as `Assistant.reply` writes it.
    private func record(_ arguments: String, _ result: String) -> ToolRecord { ToolRecord(name: "create_document", arguments: arguments, result: result) }

    func testTheToolIsOfferedOnlyWhenReadingBackIsOn() throws {
        let b = try Bench()
        defer { clear(b) }
        XCTAssertTrue(tools(b, in: folder(b)).definitions.contains { $0.name == "read_created_document" }, "on, with nothing made yet: it may make one and read it in the same answer")
        XCTAssertFalse(tools(b, in: folder(b), before: nil).definitions.contains { $0.name == "read_created_document" })
        XCTAssertTrue(tools(b, in: folder(b), before: nil).definitions.contains { $0.name == "create_document" }, "making files does not depend on it")
        let definition = try XCTUnwrap(AssistantTools.all.first { $0.name == "read_created_document" })
        XCTAssertFalse(definition.write)
        XCTAssertFalse(definition.web)
        XCTAssertEqual(definition.parameters["required"]?.array?.count, 0, "with no name it reads the file made last")
        for said in ["earlier in this conversation", "no other file in that folder", "WHOLE document", "never replaced"] { XCTAssertTrue(definition.description.contains(said), said) }
    }

    func testASpreadsheetComesBackAsTheRowsItWasMadeFromAndAChangedOneIsANewFile() async throws {
        let b = try Bench()
        defer { clear(b) }
        let out = folder(b), t = tools(b, in: out)
        let nothing = await t.run("read_created_document", arguments: "{}")
        XCTAssertTrue(nothing.contains("No file was made in this conversation yet"), nothing)
        let rows = ##"[["Date","Payee","Amount","ZIP","Receipt"],["2026-03-04","Office Depot",42.5,"02134","yes"],["2026-03-09","Post office","$1,240.50","97201",null],["2026-04-01","Refund",-17,"00501",""]]"##
        let made = try JSON.parse(await t.run("create_document", arguments: ##"{"title":"Expenses 2026","format":"xlsx","rows":\##(rows)}"##))
        XCTAssertEqual(made["file_name"]?.string, "Expenses 2026.xlsx")

        let back = try JSON.parse(await t.run("read_created_document", arguments: #"{"file_name":"Expenses 2026.xlsx"}"#))
        XCTAssertEqual(back["file_name"]?.string, "Expenses 2026.xlsx")
        XCTAssertEqual(back["folder"]?.string, out.lastPathComponent)
        XCTAssertEqual(back["format"]?.string, "xlsx")
        XCTAssertEqual(back["title"]?.string, "Expenses 2026")
        XCTAssertEqual(back["still_as_made"]?.bool, true)
        XCTAssertTrue(back["text_is"]?.string?.hasPrefix("The rows the file was made from, one JSON list per line") ?? false)
        XCTAssertNil(back["next_offset"], "a short file comes whole")
        let lines = try XCTUnwrap(back["text"]?.string).components(separatedBy: "\n")
        XCTAssertEqual(lines, [#"["Date","Payee","Amount","ZIP","Receipt"]"#, #"["2026-03-04","Office Depot",42.5,"02134","yes"]"#, #"["2026-03-09","Post office","$1240.50",97201,null]"#, #"["2026-04-01","Refund",-17,"00501",null]"#],
                       "a figure comes back as a figure, one written in dollars with its $, a ZIP code keeps its zeros, an empty cell stays empty")
        // sent again as they came, the rows make the same sheet: nothing is lost on the way round
        let again = try Spreadsheet.rows(try JSON.parse("[" + lines.joined(separator: ",") + "]"), orTableIn: nil)
        XCTAssertEqual(again, try Spreadsheet.rows(try JSON.parse(rows), orTableIn: nil))

        // the change: the whole sheet again with one more column, under the same title: a NEW file with the next number
        let changed = ##"[["Date","Payee","Amount","ZIP","Receipt","Month"],["2026-03-04","Office Depot","$42.50","02134","yes","March"],["2026-03-09","Post office","$1240.50","97201",null,"March"],["2026-04-01","Refund","-$17.00","00501",null,"April"]]"##
        let first = try Data(contentsOf: out.appendingPathComponent("Expenses 2026.xlsx"))
        let second = try JSON.parse(await t.run("create_document", arguments: ##"{"title":"Expenses 2026","format":"xlsx","rows":\##(changed)}"##))
        XCTAssertEqual(second["file_name"]?.string, "Expenses 2026 2.xlsx")
        XCTAssertEqual(second["columns"]?.int, 6)
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("Expenses 2026.xlsx")), first, "the earlier file is as it was")
        XCTAssertTrue(FileWords.read(out.appendingPathComponent("Expenses 2026 2.xlsx"))?.contains("April") ?? false)
        // with no name, the one made last
        let last = try JSON.parse(await t.run("read_created_document", arguments: "{}"))
        XCTAssertEqual(last["file_name"]?.string, "Expenses 2026 2.xlsx")
        XCTAssertTrue(last["text"]?.string?.contains(#""Month""#) ?? false)
        // a name written with other capitals, or with its folder in front, is the same file
        for name in ["expenses 2026.XLSX", out.appendingPathComponent("Expenses 2026.xlsx").path] {
            let found = try JSON.parse(await t.run("read_created_document", arguments: JSON.compact(.object([("file_name", .string(name))]))))
            XCTAssertEqual(found["file_name"]?.string, "Expenses 2026.xlsx", name)
        }
    }

    func testADocumentComesBackAsItsMarkdownAndALongOneInPages() async throws {
        let b = try Bench()
        defer { clear(b) }
        let out = folder(b), t = tools(b, in: out)
        let content = "# Year end\n\nIncome was **$3,200**.\n\n| Month | Income |\n|---|---|\n| March | $3,200 |\n\n- Send 1099s"
        _ = await t.run("create_document", arguments: JSON.compact(.object([("title", .string("Year end")), ("format", .string("text")), ("content", .string(content))])))
        let back = try JSON.parse(await t.run("read_created_document", arguments: #"{"file_name":"Year end.txt"}"#))
        XCTAssertEqual(back["text"]?.string, content, "the Markdown itself, with its headings and its table: the file's own words have neither any more")
        XCTAssertEqual(back["format"]?.string, "text")
        XCTAssertEqual(back["text_is"]?.string, "The Markdown the file was made from. Send it again as `content`.")
        XCTAssertNotEqual(try String(contentsOf: out.appendingPathComponent("Year end.txt"), encoding: .utf8), content)

        // a long one comes a page at a time, and all of it
        let long = (1...1500).map { "Line \($0) of the long report, with some words after it." }.joined(separator: "\n")
        XCTAssertGreaterThan(long.count, AssistantTools.pageOfText * 2)
        _ = await t.run("create_document", arguments: JSON.compact(.object([("title", .string("Long report")), ("format", .string("text")), ("content", .string(long))])))
        var read = "", offset: Int? = 0, pages = 0
        while let at = offset, pages < 20 {
            let page = try JSON.parse(await t.run("read_created_document", arguments: #"{"file_name":"Long report.txt","offset":\#(at)}"#))
            read += page["text"]?.string ?? ""
            offset = page["next_offset"]?.int
            pages += 1
            XCTAssertNotNil(page["note"], "what to do with it is said under every page: a result is not cut before its end")
        }
        XCTAssertEqual(read, long)
        XCTAssertGreaterThan(pages, 2)
    }

    func testAFileThePersonChangedIsReadAsItIsNow() async throws {
        let b = try Bench()
        defer { clear(b) }
        let out = folder(b), t = tools(b, in: out)
        _ = await t.run("create_document", arguments: ##"{"title":"Costs","format":"csv","rows":[["Payee","Amount"],["Office Depot",42.5]]}"##)
        _ = await t.run("create_document", arguments: ##"{"title":"Plan","format":"text","content":"# Plan\n\nFirst part."}"##)
        let csv = out.appendingPathComponent("Costs.csv"), plan = out.appendingPathComponent("Plan.txt")
        let fresh = try JSON.parse(await t.run("read_created_document", arguments: #"{"file_name":"Costs.csv"}"#))
        XCTAssertEqual(fresh["still_as_made"]?.bool, true)
        // the person adds a line in a spreadsheet program and saves
        try Data("Payee,Amount\nOffice Depot,42.50\nCoastal Fiber,89.00\n".utf8).write(to: csv)
        let now = try JSON.parse(await t.run("read_created_document", arguments: #"{"file_name":"Costs.csv"}"#))
        XCTAssertEqual(now["still_as_made"]?.bool, false)
        XCTAssertTrue(now["text_is"]?.string?.hasPrefix("The words in the file as it is NOW") ?? false)
        XCTAssertTrue(now["text"]?.string?.contains("Coastal Fiber,89.00") ?? false, "what the person put there is read")
        XCTAssertEqual(now["title"]?.string, "Costs")
        // the same size but written to later: also not as made (one letter was changed)
        var words = try String(contentsOf: plan, encoding: .utf8)
        words = words.replacingOccurrences(of: "First", with: "Final")
        try Data(words.utf8).write(to: plan)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: plan.path)
        let typed = try JSON.parse(await t.run("read_created_document", arguments: #"{"file_name":"Plan.txt"}"#))
        XCTAssertEqual(typed["still_as_made"]?.bool, false)
        XCTAssertTrue(typed["text"]?.string?.contains("Final part.") ?? false)
        XCTAssertFalse(typed["text"]?.string?.contains("First part.") ?? true)
    }

    func testTheNextQuestionOfTheChatReadsWhatAnEarlierOneMade() async throws {
        let b = try Bench()
        defer { clear(b) }
        let out = folder(b), first = tools(b, in: out)
        let arguments = ##"{"title":"Costs","format":"xlsx","rows":[["Payee","Amount"],["Office Depot",42.5]]}"##
        let result = await first.run("create_document", arguments: arguments)
        // what the chat keeps: the call as the model wrote it and what the app answered
        let kept = [ToolRecord(name: "list_ledger_transactions", arguments: "{}", result: "[]"), record(arguments, result),
                    record(#"{"title":"Lost","format":"pdf","content":"x"}"#, #"{"error":"The PDF could not be drawn."}"#),
                    record("{}", JSON.compact(.object([("created", .bool(true)), ("absolutePath", .string(out.appendingPathComponent("Noted.txt").path)), ("file_name", .string("Noted.txt"))]))),
                    record("not json", #"{"created":true,"absolutePath":"relative/Odd.txt"}"#), record("{}", "…[truncated]")]
        let made = MadeDocument.madeFiles(in: kept)
        XCTAssertEqual(made.map(\.url.lastPathComponent), ["Costs.xlsx", "Noted.txt"], "only what was really made, by the app's own word")
        XCTAssertEqual(made[0].draft?.title, "Costs")
        XCTAssertEqual(made[0].draft?.rows.count, 2)
        XCTAssertEqual(made[0].bytes, try JSON.parse(result)["bytes"]?.int)
        XCTAssertNil(made[1].draft, "a card the app added by itself says only where the file is")
        // the next question has its own tools, and is handed that list
        try Data("A note of the app's own.\n".utf8).write(to: out.appendingPathComponent("Noted.txt"))
        let next = tools(b, in: out, before: made)
        let back = try JSON.parse(await next.run("read_created_document", arguments: #"{"file_name":"Costs.xlsx"}"#))
        XCTAssertEqual(back["still_as_made"]?.bool, true)
        XCTAssertEqual(back["text"]?.string, "[\"Payee\",\"Amount\"]\n[\"Office Depot\",42.5]")
        // one whose making is not known any more is read by its words
        let noted = try JSON.parse(await next.run("read_created_document", arguments: #"{"file_name":"Noted.txt"}"#))
        XCTAssertEqual(noted["still_as_made"]?.bool, false)
        XCTAssertTrue(noted["text"]?.string?.contains("A note of the app's own.") ?? false)
        XCTAssertNil(noted["title"])
    }

    func testNothingButItsOwnFilesOfThisChatIsRead() async throws {
        let b = try Bench()
        defer { clear(b) }
        let out = folder(b), fm = FileManager.default, t = tools(b, in: out)
        _ = await t.run("create_document", arguments: ##"{"title":"Costs","format":"csv","rows":[["Payee","Amount"],["Office Depot",42.5]]}"##)
        // other files in the same folder: a statement that was downloaded, a file another chat made
        try Data("Date,Amount\n2026-03-04,-9999.00 SECRETBALANCE\n".utf8).write(to: out.appendingPathComponent("Bank statement.csv"))
        try Data("From another chat. OTHERCHAT\n".utf8).write(to: out.appendingPathComponent("Old report.txt"))
        var everything = ""
        for name in ["Bank statement.csv", "Old report.txt", "../" + b.root.lastPathComponent + "/resources.json", out.appendingPathComponent("Bank statement.csv").path, "*", ".", ""] {
            let said = await t.run("read_created_document", arguments: JSON.compact(.object([("file_name", .string(name))])))
            everything += said
            if !name.isEmpty { XCTAssertTrue(said.hasPrefix(#"{"error""#), "\(name): \(said)") }
            if !name.isEmpty { XCTAssertTrue(said.contains(#"The ones that can be read back: \"Costs.csv\""#), said) }
        }
        XCTAssertFalse(everything.contains("SECRETBALANCE") || everything.contains("OTHERCHAT"))

        // the file is taken away: said, not guessed
        try fm.removeItem(at: out.appendingPathComponent("Costs.csv"))
        let gone = await t.run("read_created_document", arguments: "{}")
        XCTAssertTrue(gone.contains("is no longer in the folder") && gone.contains("moved, renamed or deleted"), gone)
        // a link put in its place, to a file of the data folder: not followed
        let ledger = b.files.folder.appendingPathComponent("Financials/transactions.json")
        try fm.createDirectory(at: ledger.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"[{"counterparty":"LEDGERSECRET"}]"#.utf8).write(to: ledger)
        try fm.createSymbolicLink(at: out.appendingPathComponent("Costs.csv"), withDestinationURL: ledger)
        let linked = await t.run("read_created_document", arguments: "{}")
        XCTAssertTrue(linked.contains("is not a file the assistant can read back"), linked)
        XCTAssertFalse(linked.contains("LEDGERSECRET"))

        // a chat file changed by hand to name other files as "made": a record is not enough
        try Data("user,secret\nme,hunter2\n".utf8).write(to: out.appendingPathComponent("login_data.csv"))
        try Data("#!/bin/sh\necho SCRIPTWORDS\n".utf8).write(to: out.appendingPathComponent("run.sh"))
        try Data("Payee,Amount\nINSIDEDATA,1\n".utf8).write(to: b.files.folder.appendingPathComponent("made up.csv"))
        let forged = [ledger, out.appendingPathComponent("login_data.csv"), out.appendingPathComponent("run.sh"), b.files.folder.appendingPathComponent("made up.csv"), out]
            .map { MadeDocument.MadeFile(url: $0, draft: MadeDocument.Draft(title: "x", format: "text", content: "x"), bytes: 1) }
        let other = tools(b, in: out, before: forged)
        for file in forged {
            let said = await other.run("read_created_document", arguments: JSON.compact(.object([("file_name", .string(file.url.lastPathComponent))])))
            XCTAssertTrue(said.contains("is not a file the assistant can read back"), "\(file.url.lastPathComponent): \(said)")
            for secret in ["LEDGERSECRET", "hunter2", "SCRIPTWORDS", "INSIDEDATA"] { XCTAssertFalse(said.contains(secret), said) }
        }
        // switched off: the tool is not there at all
        let off = await tools(b, in: out, before: nil).run("read_created_document", arguments: "{}")
        XCTAssertTrue(off.contains("is not available"), off)
    }

    func testTheModelIsToldToReadAFileBeforeChangingItAndThePersonIsToldItCan() throws {
        let b = try Bench()
        let on = AssistantWords.system(for: b.files, off: [], internet: false, vault: b.root, documents: true, readsBack: true, today: "2026-12-27")
        for said in ["A FILE YOU MADE EARLIER in this conversation can be read back with `read_created_document`", "READ IT FIRST and never rebuild it from memory", "the WHOLE document including the change",
                     "The earlier file is never replaced", "no other file in that folder", "- Reading back a file you made in this conversation: ON"] {
            XCTAssertTrue(on.contains(said), said)
        }
        let off = AssistantWords.system(for: b.files, off: [], internet: false, vault: b.root, documents: true, today: "2026-12-27")
        XCTAssertTrue(off.contains("You can't read back a file you made") && off.contains("- Reading back a file you made in this conversation: OFF"))
        XCTAssertFalse(off.contains("READ IT FIRST"))
        let none = AssistantWords.system(for: b.files, off: [], internet: false, vault: b.root, documents: false, readsBack: true, today: "2026-12-27")
        XCTAssertTrue(none.contains("- Reading back a file you made in this conversation: OFF"), "with no files to make there is nothing to read back")
        XCTAssertTrue(AssistantWords.help(vault: "", readsBack: true, for: b.files.resource).contains("I read the file I made in this chat and make a new one with the change"))
        XCTAssertFalse(AssistantWords.help(vault: "", for: b.files.resource).contains("I read the file I made"))
        XCTAssertFalse(AssistantWords.help(vault: "", for: b.files.resource).contains("\n\n\n"), "the help has no hole where the line would be")
        // the switch is kept in the settings file, and is on in a file from before
        var s = AppSettings(json: try JSON.parse("{}"))
        XCTAssertTrue(s.ai.readsMadeFiles)
        XCTAssertEqual(s.json["aiDocuments"]?["readBack"]?.bool, true)
        s.ai.readsMadeFiles = false
        XCTAssertEqual(AppSettings(json: s.json).ai.readsMadeFiles, false)
    }
}
