import XCTest
import SwiftUI
import PDFKit
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

/// The assistant in the window, against a stand-in service: nothing in these tests leaves the Mac or touches the Keychain.
@MainActor
final class AssistantAppTests: XCTestCase {
    private var folder: URL!
    private var requests: [JSONValue] = []
    private var answers: [String] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-ai-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = { _, _, _ in true }
        AIKey.remove()
        requests = []
        answers = []
        AppModel.aiTransport = { [weak self] request in
            let body = (try? JSON.parse(request.httpBody ?? Data("null".utf8))) ?? .null
            let next: String = await MainActor.run {
                self?.requests.append(body)
                return self?.answers.isEmpty == false ? self!.answers.removeFirst() : #"{"choices":[{"message":{"role":"assistant","content":"(no more answers)"}}]}"#
            }
            return (Data(next.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = nil
        AppModel.aiTransport = nil
        AIKey.remove()
    }

    private func says(_ text: String) -> String { JSON.compact(.object([("choices", .array([.object([("message", .object([("role", .string("assistant")), ("content", .string(text))]))])]))])) }
    private func calls(_ name: String, _ arguments: String) -> String {
        let call = JSONValue.object([("id", .string("c1")), ("type", .string("function")), ("function", .object([("name", .string(name)), ("arguments", .string(arguments))]))])
        return JSON.compact(.object([("choices", .array([.object([("message", .object([("role", .string("assistant")), ("content", .null), ("tool_calls", .array([call]))]))])]))]))
    }

    private func ready() throws -> (AppModel, WindowSession, Resource) {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent("data"))
        let made = try m.addResource(name: "Acme LLC", type: .business)
        var s = m.settings
        s.ai.enabled = true
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertTrue(m.saveAIKey("sk-test-only"))
        let window = WindowSession()
        window.attach(m, opening: made.id)
        return (m, window, made)
    }

    private func wait(for chat: ChatState) async {
        for _ in 0..<400 where chat.busy { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(chat.busy, "the assistant never finished")
    }

    func testTheAssistantIsOffUntilItIsSwitchedOnAndHasAKeyAndTheKeyIsNeverInTheSettingsFile() throws {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent("data"))
        XCTAssertEqual(m.aiProblem, "The AI assistant is switched off. It is switched on in Settings.")
        var s = m.settings
        s.ai.enabled = true
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertEqual(m.aiProblem, "No AI key is saved yet. Add it in Settings.")
        XCTAssertThrowsError(try m.aiService())
        XCTAssertTrue(m.saveAIKey("  sk-test-only\n"))
        XCTAssertTrue(m.aiReady)
        XCTAssertEqual(try m.aiService().key, "sk-test-only")
        let file = try String(contentsOf: m.store!.settingsURL, encoding: .utf8)
        XCTAssertFalse(file.contains("sk-test-only"))
        XCTAssertFalse(file.lowercased().contains("apikey"))
        XCTAssertTrue(file.contains("\"enabled\": true"))
        m.removeAIKey()
        XCTAssertFalse(m.aiReady)
        // a model on this Mac needs no key
        s.ai.baseURL = "http://localhost:1234/v1"
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertTrue(m.aiReady)
        XCTAssertEqual(try m.aiService().key, "")
    }

    func testAQuestionIsAnsweredFromTheLedgerAndTheChatIsKept() async throws {
        let (m, window, resource) = try ready()
        let files = try XCTUnwrap(m.files(of: resource))
        try files.addTransaction(date: "\(Clock.today().prefix(4))-02-01", type: "Income", counterparty: "Pinecrest Dental", amount: 120_000)
        _ = try files.saveLogin(id: nil, description: "Bank", url: nil, secret: "hunter2-SECRET", folder: nil)
        answers = [calls("get_current_balance", "{}"), says("Your balance is $1,200.00. See [Finances → Ledger](mbm-nav:/ledger).")]
        let chat = window.chat
        chat.send("vault: what is my balance?", model: m, resource: resource)
        XCTAssertTrue(chat.busy)
        await wait(for: chat)
        XCTAssertNil(chat.problem)
        XCTAssertEqual(chat.turns.map(\.role), ["user", "assistant"])
        XCTAssertEqual(chat.turns[0].content, "vault: what is my balance?", "the chat shows the question as it was typed")
        XCTAssertTrue(chat.turns[1].content.contains("$1,200.00"))
        XCTAssertEqual(chat.turns[1].tools.map(\.name), ["get_current_balance"])
        XCTAssertEqual(requests.count, 2)
        let sent = requests[0]["messages"]?.array ?? []
        XCTAssertTrue(sent.last?["content"]?.string?.hasPrefix("[VAULT REQUIRED]") ?? false, "the service gets the forced source spelled out")
        XCTAssertTrue(sent.first?["content"]?.string?.contains("- Name: Acme LLC") ?? false)
        XCTAssertFalse(requests.map { JSON.compact($0) }.joined().contains("hunter2"))
        XCTAssertFalse(requests.map { JSON.compact($0) }.joined().contains("sk-test-only"), "the key travels in a header, never in what is said")
        // kept, and named after the question
        XCTAssertEqual(try files.conversations().map(\.title), ["vault: what is my balance?"])
        XCTAssertEqual(try files.messages(ofConversation: 1).count, 2)
        XCTAssertEqual(chat.conversation?.id, 1)
        // a second question goes into the same chat, with the first exchange as history
        answers = [says("You're welcome.")]
        chat.send("Thanks", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertEqual(requests.last?["messages"]?.array?.count, 4)
        XCTAssertEqual(try files.messages(ofConversation: 1).count, 4)
        // an earlier chat can be opened again, and deleted
        chat.reset()
        XCTAssertTrue(chat.turns.isEmpty)
        chat.readConversations(files)
        chat.open(try XCTUnwrap(chat.conversations.first), files)
        XCTAssertEqual(chat.turns.count, 4)
        chat.delete(try XCTUnwrap(chat.conversations.first), files, model: m)
        XCTAssertTrue(chat.conversations.isEmpty)
        XCTAssertTrue(chat.turns.isEmpty)
    }

    func testAChatDeletedInAnotherWindowDoesNotStopThisOneFromBeingKept() async throws {
        let (m, window, resource) = try ready()
        let files = try XCTUnwrap(m.files(of: resource))
        let chat = window.chat
        answers = [says("One.")]
        chat.send("First question", model: m, resource: resource)
        await wait(for: chat)
        let first = try XCTUnwrap(chat.conversation?.id)
        // deleted from Earlier chats in another window, while this one still shows it
        try files.deleteConversation(id: first)
        m.notice = nil
        answers = [says("Two.")]
        chat.send("Second question", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertNotEqual(m.notice?.isError, true, "every later exchange said \"could not be saved\": \(m.notice?.text ?? "")")
        let kept = try files.conversations()
        XCTAssertEqual(kept.count, 1, "what was said after the delete starts a chat of its own")
        XCTAssertNotEqual(kept.first?.id, first)
        XCTAssertEqual(chat.conversation?.id, kept.first?.id)
        XCTAssertEqual(try files.messages(ofConversation: try XCTUnwrap(kept.first?.id)).map(\.content), ["Second question", "Two."])
        // and the next one goes into that same chat
        answers = [says("Three.")]
        chat.send("Third question", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertEqual(try files.conversations().count, 1)
        XCTAssertEqual(try files.messages(ofConversation: try XCTUnwrap(kept.first?.id)).count, 4)
        XCTAssertEqual(chat.turns.count, 6, "the window still shows everything that was said in it")
    }

    /// Version 1.1.0: what the assistant may look at is chosen page by page, what it did is logged for good, and
    /// each place an answer was read from is named so that it can be opened.
    func testTheAssistantSeesOnlyWhatItMayAndEverythingItDoesIsLogged() async throws {
        let (m, window, resource) = try ready()
        let files = try XCTUnwrap(m.files(of: resource))
        try files.addTransaction(date: "\(Clock.today().prefix(4))-02-01", type: "Income", counterparty: "Pinecrest Dental", amount: 120_000)
        try files.createNote(title: "Pinecrest plan", body: "words about Pinecrest")
        let service = try m.aiService()
        func names() throws -> [String] { try XCTUnwrap(m.aiTools(for: resource, service: service)).definitions.map(\.name) }
        XCTAssertTrue(try names().contains("get_current_balance"))
        XCTAssertTrue(try names().contains("list_notes"))
        // the Ledger is taken from it: no tool reads it, and Search for the assistant leaves its words out
        try files.setAssistantMayLook(at: .ledger, false)
        XCTAssertEqual(files.assistantHidden(), ["ledger"])
        XCTAssertFalse(try names().contains("get_current_balance"), "a page the assistant may not look at still had its tools")
        XCTAssertFalse(try names().contains { $0.contains("transaction") })
        XCTAssertTrue(try names().contains("list_notes"), "the other pages are as they were")
        let found = try await XCTUnwrap(m.aiTools(for: resource, service: service)).run("search", arguments: #"{"query":"Pinecrest"}"#)
        XCTAssertTrue(found.contains("Pinecrest plan"), found)
        XCTAssertFalse(found.contains("1200") || found.contains("Transaction"), "the Ledger's line came back through Search: \(found)")
        XCTAssertEqual(m.offPages(for: resource), [], "for the person the page is as it was")
        try files.setAssistantMayLook(at: .ledger, true)
        XCTAssertTrue(try names().contains("get_current_balance"))
        // a question, an answer with a suggested change: the log has what was asked, looked at and suggested
        answers = [calls("list_notes", "{}"), calls("propose_add_transaction", #"{"date":"2026-12-03","type":"Expense","counterparty":"Staples","amountDollars":19.99}"#), says("I prepared the expense for you to approve.")]
        let chat = window.chat
        chat.send("Add a $19.99 expense for Staples", model: m, resource: resource)
        await wait(for: chat)
        var log = try files.assistantLog()
        XCTAssertEqual(log.map(\.what), ["asked"])
        XCTAssertEqual(log[0].words, "Add a $19.99 expense for Staples")
        XCTAssertEqual(log[0].tools, ["list_notes", "propose_add_transaction"])
        XCTAssertEqual(log[0].proposed.count, 1)
        XCTAssertTrue(log[0].proposed[0].contains("Staples"), log[0].proposed[0])
        XCTAssertEqual(AssistantLogSheet.looked(log[0].tools, for: .business), ["Notes"])
        // where the answer was read from, each a place to open
        let sources = ChatState.sources(of: try XCTUnwrap(chat.turns.last), for: .business)
        XCTAssertEqual(sources.map(\.label), ["Notes"])
        XCTAssertEqual(sources.first?.page, .notes)
        // turned down, then asked again and applied: both are in the log
        chat.dismiss(try XCTUnwrap(chat.pending.first), in: files)
        answers = [calls("propose_add_transaction", #"{"date":"2026-12-03","type":"Expense","counterparty":"Staples","amountDollars":19.99}"#), says("Here it is again.")]
        chat.send("Again please", model: m, resource: resource)
        await wait(for: chat)
        chat.apply(try XCTUnwrap(chat.pending.first), model: m, resource: resource)
        log = try files.assistantLog()
        XCTAssertEqual(log.map(\.what), ["applied", "asked", "dismissed", "asked"], "the latest first")
        XCTAssertTrue(log[0].words.contains("Staples"))
        XCTAssertEqual(try files.transactions().filter { $0.counterparty == "Staples" }.count, 1)
        // the log is the resource's own file, private, and holds no key
        let raw = try String(contentsOf: files.url(ResourceStore.assistantLogFile), encoding: .utf8)
        XCTAssertFalse(raw.contains("sk-test-only"))
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: files.url(ResourceStore.assistantLogFile).path)[.posixPermissions] as? Int), 0o600)
    }

    func testHelpIsAnsweredHereAndNothingIsSent() async throws {
        let (m, window, resource) = try ready()
        window.chat.send(" Help ", model: m, resource: resource)
        XCTAssertFalse(window.chat.busy)
        XCTAssertEqual(window.chat.turns.count, 2)
        XCTAssertTrue(window.chat.turns[1].content.contains("AI_Vault/Acme_LLC"))
        XCTAssertTrue(requests.isEmpty)
        XCTAssertTrue(try m.files(of: resource)!.conversations().isEmpty, "help is not kept as a chat")
        // … and it is not sent along as history with the next question
        answers = [says("Fine.")]
        window.chat.send("How are things?", model: m, resource: resource)
        await wait(for: window.chat)
        XCTAssertEqual(requests.last?["messages"]?.array?.count, 2)
    }

    func testASuggestedChangeWaitsForApplyAndIsNotMadeWhenTheAnswerIsNo() async throws {
        let (m, window, resource) = try ready()
        let files = try XCTUnwrap(m.files(of: resource))
        let chat = window.chat
        answers = [calls("propose_add_transaction", #"{"date":"2026-12-03","type":"Expense","counterparty":"Staples","amountDollars":19.99}"#), says("Staged for your approval.")]
        chat.send("Add a $19.99 expense for Staples on Dec 3", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertEqual(chat.pending.map(\.summary), ["Add Expense of $19.99 — Staples (2026-12-03)"])
        XCTAssertTrue(try files.transactions().isEmpty, "nothing is saved by the assistant itself")
        Confirm.answer = { _, _, _ in false }
        chat.apply(chat.pending[0], model: m, resource: resource)
        XCTAssertTrue(try files.transactions().isEmpty)
        XCTAssertEqual(chat.pending.count, 1, "saying no leaves the card where it is")
        Confirm.answer = { _, _, _ in true }
        let before = m.saves[resource.id] ?? 0
        chat.apply(chat.pending[0], model: m, resource: resource)
        XCTAssertEqual(try files.transactions().map(\.amountCents), [-1999])
        XCTAssertTrue(chat.pending.isEmpty)
        XCTAssertEqual(m.saves[resource.id], before + 1, "other windows on the resource read again")
        XCTAssertTrue(chat.turns.last?.content.hasPrefix("Applied: Add Expense") ?? false)
        XCTAssertTrue(chat.isLocal(chat.turns.last!))
        // Dismiss drops a card without doing anything
        answers = [calls("propose_create_note", #"{"title":"Idea","body":"x"}"#), says("Staged.")]
        chat.send("Write a note", model: m, resource: resource)
        await wait(for: chat)
        chat.dismiss(chat.pending[0])
        XCTAssertTrue(chat.pending.isEmpty)
        XCTAssertTrue(try files.notes().isEmpty)
    }

    func testAProblemIsSaidInTheChatAndAnotherResourceStartsAnEmptyChat() async throws {
        let (m, window, resource) = try ready()
        AppModel.aiTransport = { request in
            (Data(#"{"error":{"message":"Incorrect API key provided"}}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        window.chat.send("Hello", model: m, resource: resource)
        await wait(for: window.chat)
        XCTAssertTrue(window.chat.problem?.contains("did not accept the key") ?? false)
        XCTAssertEqual(window.chat.turns.count, 1, "the question stays; no answer is made up")
        XCTAssertTrue(try m.files(of: resource)!.conversations().isEmpty)
        // the panel opens beside the page, or over the window, as Settings say
        window.openAssistant()
        XCTAssertTrue(window.chatOpen)
        let other = try m.addResource(name: "Household", type: .personal)
        window.open(other)
        XCTAssertFalse(window.chatOpen)
        XCTAssertTrue(window.chat.turns.isEmpty)
        XCTAssertNil(window.chat.problem)
        var s = m.settings
        s.ai.beside = false
        XCTAssertTrue(m.saveSettings(s))
        window.openAssistant()
        XCTAssertFalse(window.chatOpen)
        XCTAssertNil(window.sheet, "nothing is put over the main window any more")
        XCTAssertEqual(m.desk.resourceID, other.id, "its own window comes up about the resource in front")
        XCTAssertEqual(m.desk.shown, 1)
    }

    func testTheAssistantsOwnWindowIsAboutOneResourceAndCanBePointedAtAnother() async throws {
        let (m, window, acme) = try ready()
        var s = m.settings
        s.ai.beside = false
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertEqual(try String(contentsOf: m.store!.settingsURL, encoding: .utf8).contains("\"chatLayout\": \"window\""), true)
        let home = try m.addResource(name: "Household", type: .personal)
        window.openAssistant()
        XCTAssertEqual(m.desk.resourceID, acme.id)
        // its chat is its own, apart from the panel beside a page
        answers = [says("Acme's answer.")]
        m.desk.chat.send("A question about Acme", model: m, resource: acme)
        await wait(for: m.desk.chat)
        XCTAssertEqual(m.desk.chat.turns.count, 2)
        XCTAssertTrue(window.chat.turns.isEmpty)
        XCTAssertTrue(requests.last?["messages"]?.array?.first?["content"]?.string?.contains("- Name: Acme LLC") ?? false)
        // asked for again about the same resource, the chat stays; pointed at another, it starts empty
        window.openAssistant()
        XCTAssertEqual(m.desk.chat.turns.count, 2)
        m.desk.choose(home)
        XCTAssertEqual(m.desk.resourceID, home.id)
        XCTAssertTrue(m.desk.chat.turns.isEmpty, "a chat is about one resource")
        answers = [says("Home's answer.")]
        m.desk.chat.send("A question about home", model: m, resource: home)
        await wait(for: m.desk.chat)
        XCTAssertTrue(requests.last?["messages"]?.array?.first?["content"]?.string?.contains("- Name: Household") ?? false)
        XCTAssertFalse(JSON.compact(requests.last ?? .null).contains("A question about Acme"), "nothing of the other resource's chat is sent along")
        // what was said about Acme is kept with Acme
        XCTAssertEqual(try m.files(of: acme)!.conversations().map(\.title), ["A question about Acme"])
        XCTAssertEqual(try m.files(of: home)!.conversations().map(\.title), ["A question about home"])
        // a link in an answer is shown in a main window: the one there is opens the resource and goes to the page
        XCTAssertEqual(window.active?.id, acme.id)
        XCTAssertTrue(m.show(.ledger, errand: "find|rent", of: home))
        XCTAssertEqual(window.active?.id, home.id)
        XCTAssertEqual(window.page, .ledger)
        XCTAssertEqual(window.errand, "find|rent")
        // another data folder: the window is about nothing until a resource is chosen
        try m.useDataFolder(folder.appendingPathComponent("other"))
        XCTAssertNil(m.desk.resourceID)
        XCTAssertTrue(m.desk.chat.turns.isEmpty)
        // the web version's "dialog" means the same as "window"
        XCTAssertFalse(AppSettings(json: try JSON.parse(#"{"ai":{"chatLayout":"dialog"}}"#)).ai.beside)
        XCTAssertFalse(AppSettings(json: try JSON.parse(#"{"ai":{"chatLayout":"window"}}"#)).ai.beside)
        XCTAssertTrue(AppSettings(json: try JSON.parse(#"{"ai":{"chatLayout":"drawer"}}"#)).ai.beside)
    }

    func testPolishSendsOnlyTheWordsAndAssistCannotSuggestChanges() async throws {
        let (m, _, resource) = try ready()
        answers = [says("The meeting began at nine."), says("- Who is the CPA?\n   - Answer: (not found)\n   - Source: my records")]
        let polished = try await m.polish("the meeting begun at nine")
        XCTAssertEqual(polished, "The meeting began at nine.")
        XCTAssertNil(requests[0]["tools"])
        XCTAssertEqual(requests[0]["messages"]?.array?.count, 2)
        let assisted = try await m.assist("- Who is the CPA?", for: resource)
        XCTAssertTrue(assisted.contains("Answer:"))
        let offered = (requests[1]["tools"]?.array ?? []).compactMap { $0["function"]?["name"]?.string }
        XCTAssertTrue(offered.contains("list_contacts"))
        XCTAssertFalse(offered.contains { $0.hasPrefix("propose_") })
        XCTAssertFalse(offered.contains { $0.hasPrefix("web_") }, "the internet is off until it is switched on")
    }

    func testWithTheInternetSwitchedOnTheWebToolsAreSentAndTheModelIsToldItHasThem() async throws {
        let (m, window, resource) = try ready()
        var s = m.settings
        s.ai.internet = true
        XCTAssertTrue(m.saveSettings(s))
        answers = [says("Yes, I can search the web.")]
        window.chat.send("Do you have internet access?", model: m, resource: resource)
        await wait(for: window.chat)
        let offered = (requests[0]["tools"]?.array ?? []).compactMap { $0["function"]?["name"]?.string }
        for tool in ["web_search", "web_fetch", "web_get_sitemap"] { XCTAssertTrue(offered.contains(tool), tool) }
        let told = requests[0]["messages"]?.array?.first?["content"]?.string ?? ""
        XCTAssertTrue(told.contains("Internet access: ON"))
        XCTAssertTrue(told.contains("NEVER say that you can't browse"))
    }

    func testTheMinutesBoxTakesTabAndReturnAsTheWebVersionDid() {
        var words = "- first point"
        let keys = BulletTextBox.Keys(text: Binding(get: { words }, set: { words = $0 }))
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        view.delegate = keys
        view.string = words
        view.setSelectedRange(NSRange(location: 13, length: 0))
        XCTAssertTrue(keys.textView(view, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(view.string, "- first point\n- ")
        XCTAssertEqual(words, view.string, "what is typed reaches the form")
        XCTAssertEqual(view.selectedRange().location, 16)
        XCTAssertTrue(keys.textView(view, doCommandBy: #selector(NSResponder.insertTab(_:))))
        XCTAssertEqual(view.string, "- first point\n   - ")
        XCTAssertTrue(keys.textView(view, doCommandBy: #selector(NSResponder.insertBacktab(_:))))
        XCTAssertEqual(view.string, "- first point\n- ")
        XCTAssertTrue(keys.textView(view, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(view.string, "- first point\n", "Return on an empty point ends the list")
        XCTAssertFalse(keys.textView(view, doCommandBy: #selector(NSResponder.insertNewline(_:))), "an ordinary line is left to the Mac")
        XCTAssertFalse(keys.textView(view, doCommandBy: #selector(NSResponder.moveUp(_:))))
    }

    func testTheAssistantMakesAPDFAndATextFileAndTheChatShowsThem() async throws {
        let (m, window, resource) = try ready()
        let out = AppModel.downloadsFolder
        XCTAssertTrue(out.path.hasPrefix(Home.folder.path), "a test never writes into the real Downloads folder")
        XCTAssertNotEqual(out.path, FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path)
        try? FileManager.default.removeItem(at: out)
        defer { try? FileManager.default.removeItem(at: out) }
        let content = "# Year end summary\n\nIncome was **$3,200** and costs *$42.50*.\n\n| Month | Income |\n|---|---|\n| March | $3,200 |\n\n- Send 1099s\n- File the report\n\n1. First\n2. Second"
        answers = [calls("create_document", JSON.compact(.object([("title", .string("Year end summary")), ("format", .string("pdf")), ("content", .string(content))]))),
                   says("**Year end summary.pdf** is in your Downloads folder.")]
        let chat = window.chat
        chat.send("Make a PDF of my year end summary", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertNil(chat.problem)
        XCTAssertEqual(chat.turns.map(\.role), ["user", "assistant"], "a true claim gets no note from the app")
        XCTAssertTrue(requests[0]["tools"]?.array?.contains { $0["function"]?["name"]?.string == "create_document" } ?? false)
        XCTAssertTrue(requests[0]["messages"]?.array?.first?["content"]?.string?.contains("Making documents: ON") ?? false)
        let made = ChatBubble.documents(of: chat.turns[1])
        XCTAssertEqual(made.map(\.lastPathComponent), ["Year end summary.pdf"])
        let pdf = try XCTUnwrap(PDFDocument(url: made[0]))
        XCTAssertEqual(pdf.pageCount, 1)
        let words = pdf.string ?? ""
        for expected in ["Year end summary", "Income was $3,200 and costs $42.50.", "Month Income", "March $3,200", "•Send 1099s", "2. Second", "Acme LLC — Year end summary"] { XCTAssertTrue(words.contains(expected), "\(expected) is not in: \(words)") }
        XCTAssertFalse(words.contains("**") || words.contains("|") || words.contains("# "), "the marks are not printed: \(words)")
        XCTAssertTrue(chat.pending.isEmpty, "a document is not a change that waits for Apply")
        // a text file, and the same title again takes a new name
        answers = [calls("create_document", JSON.compact(.object([("title", .string("Year end summary")), ("format", .string("text")), ("content", .string(content))]))), says("Done.")]
        chat.send("And as text", model: m, resource: resource)
        await wait(for: chat)
        let text = try XCTUnwrap(ChatBubble.documents(of: chat.turns[3]).first)
        XCTAssertEqual(text.lastPathComponent, "Year end summary.txt")
        XCTAssertTrue(try String(contentsOf: text, encoding: .utf8).hasPrefix("YEAR END SUMMARY\n"))
        answers = [calls("create_document", JSON.compact(.object([("title", .string("Year end summary")), ("format", .string("pdf")), ("content", .string("Again."))]))), says("Done.")]
        chat.send("Once more", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertEqual(ChatBubble.documents(of: chat.turns[5]).map(\.lastPathComponent), ["Year end summary 2.pdf"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(), ["Year end summary 2.pdf", "Year end summary.pdf", "Year end summary.txt"])
        // nothing was written into the resource's own folder for it
        XCTAssertTrue(try XCTUnwrap(m.files(of: resource)).documents().isEmpty)
    }

    func testTheFilesTheAssistantMakesGoToTheFolderChosenInSettings() async throws {
        let (m, window, resource) = try ready()
        let fm = FileManager.default
        let downloads = AppModel.downloadsFolder
        try? fm.removeItem(at: downloads)
        defer { try? fm.removeItem(at: downloads) }
        // until a folder is chosen: Downloads (in a test, the test's own)
        XCTAssertEqual(m.documentsFolder.path, downloads.path)
        XCTAssertFalse(m.documentsPlace().chosen)
        let chosen = folder.appendingPathComponent("Made by the assistant", isDirectory: true)
        try fm.createDirectory(at: chosen, withIntermediateDirectories: true)
        var s = m.settings
        s.ai.documentsPath = chosen.path
        // (a folder that is only being tried in Settings is not used yet)
        XCTAssertTrue(m.documentsPlace(s).chosen)
        XCTAssertEqual(m.documentsFolder.path, downloads.path)
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertEqual(m.documentsFolder.path, chosen.path)

        answers = [calls("create_document", #"{"title":"Plan","format":"text","content":"Words."}"#), says(#"**Plan.txt** is in your folder "Made by the assistant"."#)]
        let chat = window.chat
        chat.send("Write the plan up as a text file", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertNil(chat.problem)
        XCTAssertEqual(chat.turns.map(\.role), ["user", "assistant"], "a true claim gets no note from the app")
        XCTAssertEqual(ChatBubble.documents(of: chat.turns[1]).map(\.path), [chosen.appendingPathComponent("Plan.txt").path])
        XCTAssertFalse(fm.fileExists(atPath: downloads.path), "nothing went to Downloads")
        // the model was told which folder, before and after
        XCTAssertTrue(requests[0]["messages"]?.array?.first?["content"]?.string?.contains(#"it is saved in the user's folder "Made by the assistant")"#) ?? false)
        XCTAssertTrue(requests[1]["messages"]?.array?.last?["content"]?.string?.contains(#""folder":"Made by the assistant""#) ?? false)
        // and so is the person who types help
        chat.send("help", model: m, resource: resource)
        XCTAssertTrue(chat.turns.last?.content.contains(#"The file goes into your folder "Made by the assistant""#) ?? false)

        // the folder goes away (a disk that is not plugged in): nothing is made, nothing goes elsewhere, and it is said
        try fm.removeItem(at: chosen)
        answers = [calls("create_document", #"{"title":"Plan","format":"text","content":"Words."}"#), says("I could not make the file: the folder chosen for it is not there right now.")]
        chat.send("Once more", model: m, resource: resource)
        await wait(for: chat)
        let told = requests.last?["messages"]?.array?.last?["content"]?.string ?? ""
        XCTAssertTrue(told.contains("The file could not be made.") && told.contains("is not there right now") && told.contains("Settings › AI assistant"), told)
        XCTAssertTrue(ChatBubble.documents(of: chat.turns.last!).isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: chosen.path), "the folder is not made up from nothing")
        XCTAssertFalse(fm.fileExists(atPath: downloads.path))
        XCTAssertTrue(m.documentsPlace().problem?.contains("is not there right now") ?? false, "Settings says the same")

        // a settings file changed by hand to name a resource's own folder, or the vault: refused as well
        let records = try XCTUnwrap(m.store).folder(of: resource), before = try fm.contentsOfDirectory(atPath: records.path).sorted()
        for closed in [records, try XCTUnwrap(m.vaultFolder(of: resource))] {
            s.ai.documentsPath = closed.path
            XCTAssertTrue(m.saveSettings(s))
            answers = [calls("create_document", #"{"title":"Plan","format":"text","content":"Words."}"#), says("I could not make the file.")]
            chat.send("And again", model: m, resource: resource)
            await wait(for: chat)
            XCTAssertTrue(requests.last?["messages"]?.array?.last?["content"]?.string?.contains("The file could not be made.") ?? false)
            XCTAssertFalse(fm.fileExists(atPath: closed.appendingPathComponent("Plan.txt").path))
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: records.path).sorted(), before, "nothing was written among the records")

        // back to Downloads
        s.ai.documentsPath = ""
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertEqual(m.documentsFolder.path, downloads.path)
        XCTAssertNil(m.documentsPlace().problem)
    }

    func testAFileMadeEarlierInTheChatIsReadBackAndChangedIntoANewOne() async throws {
        let (m, window, resource) = try ready()
        let out = AppModel.downloadsFolder, fm = FileManager.default
        try? fm.removeItem(at: out)
        defer { try? fm.removeItem(at: out) }
        let chat = window.chat
        answers = [calls("create_document", #"{"title":"Costs","format":"xlsx","rows":[["Payee","Amount"],["Office Depot",42.5]]}"#), says("**Costs.xlsx** is in your Downloads folder.")]
        chat.send("Make a spreadsheet of my costs", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertNil(chat.problem)
        let first = try Data(contentsOf: out.appendingPathComponent("Costs.xlsx"))

        // the next question of the same chat: it reads the file it made, then makes a new one with the change
        answers = [calls("read_created_document", "{}"),
                   calls("create_document", #"{"title":"Costs","format":"xlsx","rows":[["Payee","Amount","Month"],["Office Depot",42.5,"March"]]}"#),
                   says("**Costs 2.xlsx** is in your Downloads folder, with a column for the month.")]
        chat.send("Add a column for the month", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertNil(chat.problem)
        XCTAssertEqual(requests.count, 5)
        XCTAssertTrue(requests[2]["tools"]?.array?.contains { $0["function"]?["name"]?.string == "read_created_document" } ?? false)
        XCTAssertTrue(requests[2]["messages"]?.array?.first?["content"]?.string?.contains("- Reading back a file you made in this conversation: ON") ?? false)
        let read = try JSON.parse(requests[3]["messages"]?.array?.last?["content"]?.string ?? "")
        XCTAssertEqual(read["file_name"]?.string, "Costs.xlsx")
        XCTAssertEqual(read["still_as_made"]?.bool, true)
        XCTAssertEqual(read["text"]?.string, "[\"Payee\",\"Amount\"]\n[\"Office Depot\",42.5]", "the rows it was made from, although the model's own call is no longer in what is sent")
        XCTAssertEqual(chat.turns.map(\.role), ["user", "assistant", "user", "assistant"], "a true claim gets no note from the app")
        XCTAssertEqual(ChatBubble.documents(of: chat.turns[3]).map(\.lastPathComponent), ["Costs 2.xlsx"])
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("Costs.xlsx")), first, "the earlier file is as it was")
        XCTAssertTrue(FileWords.read(out.appendingPathComponent("Costs 2.xlsx"))?.contains("March") ?? false)
        XCTAssertEqual(ChatState.sources(of: chat.turns[3], for: resource.type).map(\.label), ["A file it made"])
        XCTAssertNil(ChatState.sources(of: chat.turns[3], for: resource.type).first?.page)

        // a PDF comes back as the Markdown it was drawn from
        let content = "# Year end\n\nIncome was **$3,200**.\n\n| Month | Income |\n|---|---|\n| March | $3,200 |"
        answers = [calls("create_document", JSON.compact(.object([("title", .string("Year end")), ("format", .string("pdf")), ("content", .string(content))]))), says("**Year end.pdf** is in your Downloads folder."),
                   calls("read_created_document", #"{"file_name":"Year end.pdf"}"#), says("It has one heading and a table of one month.")]
        chat.send("Make a PDF of the year end", model: m, resource: resource)
        await wait(for: chat)
        chat.send("What did you put in it?", model: m, resource: resource)
        await wait(for: chat)
        let pdf = try JSON.parse(requests.last?["messages"]?.array?.last?["content"]?.string ?? "")
        XCTAssertEqual(pdf["text"]?.string, content)
        XCTAssertEqual(pdf["format"]?.string, "pdf")
        // …and a PDF whose making is no longer known, by the words the app reads in it
        let unknown = try XCTUnwrap(m.aiTools(for: resource, service: try m.aiService(), made: [MadeDocument.MadeFile(url: out.appendingPathComponent("Year end.pdf"))]))
        let words = try JSON.parse(await unknown.run("read_created_document", arguments: "{}"))
        XCTAssertEqual(words["still_as_made"]?.bool, false)
        XCTAssertTrue(words["text"]?.string?.contains("Income was $3,200.") ?? false, words["text"]?.string ?? "")

        // the chat's file keeps what each file was made from, so the chat can be opened again another day and go on
        let kept = try XCTUnwrap(m.files(of: resource)).messages(ofConversation: 1)
        let made = MadeDocument.madeFiles(in: kept.flatMap(\.tools))
        XCTAssertEqual(made.map(\.url.lastPathComponent), ["Costs.xlsx", "Costs 2.xlsx", "Year end.pdf"])
        XCTAssertEqual(made.compactMap(\.draft).count, 3)
        // a chat with no file of its own reads none of them
        let other = try XCTUnwrap(m.aiTools(for: resource, service: try m.aiService(), made: []))
        let none = await other.run("read_created_document", arguments: #"{"file_name":"Costs.xlsx"}"#)
        XCTAssertTrue(none.contains("No file was made in this conversation yet"), none)

        // switched off in Settings: the tool is not offered, and the model is told so
        var s = m.settings
        s.ai.readsMadeFiles = false
        XCTAssertTrue(m.saveSettings(s))
        answers = [says("Reading back a file is switched off in Settings.")]
        chat.send("Add one more column", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertFalse(requests.last?["tools"]?.array?.contains { $0["function"]?["name"]?.string == "read_created_document" } ?? true)
        XCTAssertTrue(requests.last?["tools"]?.array?.contains { $0["function"]?["name"]?.string == "create_document" } ?? false)
        XCTAssertTrue(requests.last?["messages"]?.array?.first?["content"]?.string?.contains("- Reading back a file you made in this conversation: OFF") ?? false)
        // (AI Assist, which has no chat, never has it)
        s.ai.readsMadeFiles = true
        XCTAssertTrue(m.saveSettings(s))
        XCTAssertFalse(try XCTUnwrap(m.aiTools(for: resource, service: try m.aiService(), changes: false)).definitions.contains { $0.name == "read_created_document" })
    }

    func testAFileAnAnswerNamesIsPreviewedOnlyWhereTheAssistantsFilesAre() throws {
        let vault = folder.appendingPathComponent("vault/Acme_LLC", isDirectory: true), made = folder.appendingPathComponent("made", isDirectory: true), old = folder.appendingPathComponent("Downloads", isDirectory: true)
        for f in [vault.appendingPathComponent("deep"), made.appendingPathComponent("deep"), old] { try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true) }
        func may(_ url: URL) -> Bool { ChatBubble.mayPreview(url, vault: vault, made: [made, old]) }
        // anything inside the resource's vault
        XCTAssertTrue(may(vault.appendingPathComponent("flyer.pdf")))
        XCTAssertTrue(may(vault.appendingPathComponent("deep/minutes.txt")))
        // a file directly in the chosen folder, or in Downloads, where files went before another was chosen
        XCTAssertTrue(may(made.appendingPathComponent("Plan.txt")))
        XCTAssertTrue(may(old.appendingPathComponent("Plan.txt")))
        // but nothing deeper (the chosen folder may be any folder, also one that holds everything else), and nothing beside
        XCTAssertFalse(may(made.appendingPathComponent("deep/other.txt")))
        XCTAssertFalse(may(folder.appendingPathComponent("elsewhere.txt")))
        XCTAssertFalse(may(folder.appendingPathComponent("vault/Other_Resource/secret.txt")))
        XCTAssertFalse(ChatBubble.mayPreview(made.appendingPathComponent("Plan.txt"), vault: nil, made: []))
        // the line under an answer that read nothing says what it did do
        XCTAssertEqual(ChatBubble.nothingRead([ToolRecord(name: "propose_create_note", arguments: "{}", result: #"{"staged":true}"#)]), "Looked at: nothing; it prepared a change for you")
        XCTAssertEqual(ChatBubble.nothingRead([ToolRecord(name: "create_document", arguments: "{}", result: #"{"error":"The file could not be made."}"#)]), "Looked at: nothing; it tried to make a file")
        // the same folder named twice is one folder
        XCTAssertEqual(ChatBubble.unique([made, old, URL(fileURLWithPath: made.path + "/")]).count, 2)
    }

    func testTheAssistantMakesASpreadsheetAndTheChatShowsIt() async throws {
        let (m, window, resource) = try ready()
        let out = AppModel.downloadsFolder
        XCTAssertTrue(out.path.hasPrefix(Home.folder.path), "a test never writes into the real Downloads folder")
        try? FileManager.default.removeItem(at: out)
        defer { try? FileManager.default.removeItem(at: out) }
        answers = [calls("create_document", #"{"title":"Expenses 2026","format":"xlsx","rows":[["Payee","Amount"],["Office Depot",42.5],["Post office","$7.00"]]}"#),
                   says("**Expenses 2026.xlsx** is in your Downloads folder."),
                   calls("create_document", #"{"title":"Expenses 2026","format":"csv","rows":[["Payee","Amount"],["Office Depot",42.5]]}"#),
                   says("**Expenses 2026.csv** is in your Downloads folder.")]
        let chat = window.chat
        chat.send("Make a spreadsheet of my expenses", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertNil(chat.problem)
        XCTAssertEqual(chat.turns.map(\.role), ["user", "assistant"], "a true claim gets no note from the app")
        XCTAssertTrue(requests[0]["messages"]?.array?.first?["content"]?.string?.contains("an Excel spreadsheet or a CSV file") ?? false)
        let workbook = try XCTUnwrap(ChatBubble.documents(of: chat.turns[1]).first)
        XCTAssertEqual(workbook.path, out.appendingPathComponent("Expenses 2026.xlsx").path)
        XCTAssertEqual(FileWords.read(workbook), "Payee\tAmount\nOffice Depot\t42.5\nPost office\t7")
        XCTAssertEqual(Files.symbol(for: workbook.lastPathComponent), "tablecells", "the card shows it as a table")
        chat.send("And as a CSV file", model: m, resource: resource)
        await wait(for: chat)
        let csv = try XCTUnwrap(ChatBubble.documents(of: chat.turns[3]).first)
        XCTAssertEqual(csv.lastPathComponent, "Expenses 2026.csv")
        XCTAssertEqual(String(decoding: try Data(contentsOf: csv), as: UTF8.self), "\u{FEFF}Payee,Amount\nOffice Depot,42.50\n")
        // both are kinds the chat's preview shows, and nothing was written into the resource's own folder
        XCTAssertTrue(FileWords.isReadable(workbook) && FileWords.isReadable(csv))
        XCTAssertTrue(try XCTUnwrap(m.files(of: resource)).documents().isEmpty)
    }

    func testAFileIsLookedAtInAWindowOfTheAppsOwnOneAtATime() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let one = folder.appendingPathComponent("One.txt"), two = folder.appendingPathComponent("Two.txt")
        try Data("one".utf8).write(to: one)
        try Data("two".utf8).write(to: two)
        defer { FilePreviews.close() }
        FilePreviews.show(one, palette: Palette())
        let first = try XCTUnwrap(FilePreviews.window)
        XCTAssertEqual(first.title, "One.txt")
        XCTAssertEqual(FilePreviews.showing, one)
        XCTAssertFalse(first.isVisible, "a test never puts a window on the screen")
        XCTAssertEqual(first.appearance?.name, .aqua)
        // the same file again is the same window; another file takes its place
        FilePreviews.show(one, palette: Palette())
        XCTAssertTrue(FilePreviews.window === first)
        FilePreviews.show(two, palette: Palette(dark: true))
        let second = try XCTUnwrap(FilePreviews.window)
        XCTAssertFalse(second === first)
        XCTAssertEqual(second.title, "Two.txt")
        XCTAssertEqual(second.appearance?.name, .darkAqua, "the window's own parts follow the app's mode")
        XCTAssertEqual(second.frame, first.frame, "the next file is shown where the last one was left")
        // the bar says where the file is by its folder's name: the button beside it leads there
        XCTAssertEqual(FilePreviews.place(of: one), "In \(folder.lastPathComponent)")
        FilePreviews.close()
        XCTAssertNil(FilePreviews.window)
        XCTAssertNil(FilePreviews.showing)
    }

    func testAnAnswerThatClaimsWhatDidNotHappenGetsANoteFromTheApp() async throws {
        let (m, window, resource) = try ready()
        answers = [says("I've created the PDF and saved it to your Downloads folder."), says("The PDF has been saved to your Downloads folder.")]
        let chat = window.chat
        chat.send("Make a PDF", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests[1]["messages"]?.array?.last?["content"]?.string?.hasPrefix("[CHECK BY THE APP]") ?? false)
        XCTAssertEqual(chat.turns.count, 3)
        XCTAssertTrue(chat.turns[2].content.contains("that did not happen"))
        XCTAssertTrue(chat.isLocal(chat.turns[2]), "the note is shown only")
        XCTAssertTrue(ChatBubble.documents(of: chat.turns[1]).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: AppModel.downloadsFolder.path))
        // the note is not kept with the chat and not sent with the next question
        XCTAssertEqual(try XCTUnwrap(m.files(of: resource)).messages(ofConversation: 1).count, 2)
        answers = [says("Sorry about that.")]
        chat.send("Hm", model: m, resource: resource)
        await wait(for: chat)
        XCTAssertFalse(JSON.compact(requests.last ?? .null).contains("A note from the app"))
    }

    func testAVaultPathInAnAnswerBecomesALinkOnlyWhenTheFileIsThere() throws {
        let vault = folder.appendingPathComponent("vault/Acme_LLC")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("minutes"), withIntermediateDirectories: true)
        let file = vault.appendingPathComponent("minutes/2026-01 board (final).pdf")
        try Data("x".utf8).write(to: file)
        let linked = ChatBubble.linked("It is in `\(file.path)`. Another: \(vault.path)/missing.txt and more.", folder: vault)
        XCTAssertTrue(linked.hasPrefix("It is in [2026-01 board (final).pdf](file://"), linked)
        XCTAssertTrue(linked.contains("board%20%28final%29.pdf). Another: \(vault.path)/missing.txt and more."), linked)
        XCTAssertEqual(ChatBubble.linked("No path here.", folder: vault), "No path here.")
        // two folders (the vault and where documents are made): each path is linked once
        let other = folder.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: other.appendingPathComponent("Report.pdf"))
        let both = ChatBubble.linked("See \(file.path) and \(other.path)/Report.pdf.", folders: [vault, other, vault])
        XCTAssertEqual(both.components(separatedBy: "](file://").count, 3, both)
        XCTAssertTrue(both.hasSuffix("[Report.pdf](\(other.appendingPathComponent("Report.pdf").absoluteString))."), both)
        // what the reader makes of it: one link, to the file
        let runs = Markdown.runs(linked, links: Markdown.chatLinks)
        XCTAssertEqual(runs.compactMap { run -> String? in if case .link(let to) = run.style { return to } else { return nil } }.count, 1)
        // and an answer's table, numbered list and link to a page are read
        let blocks = Markdown.blocks("| a | b |\n|---|---|\n| 1 | 2 |\n\n1. first\n2. second\n[Ledger](mbm-nav:/ledger)", rich: true)
        guard case .table(let header, let rows) = blocks[0] else { return XCTFail("no table") }
        XCTAssertEqual(header.count, 2)
        XCTAssertEqual(rows.count, 1)
        guard case .numbered(_, let mark, _) = blocks[2] else { return XCTFail("no numbered line") }
        XCTAssertEqual(mark, "1.")
        XCTAssertEqual(Markdown.blocks("1. first\n| a |").count, 2, "a note is still read as the web version read it")
        guard case .paragraph = Markdown.blocks("1. first")[0] else { return XCTFail("a note has no numbered lists") }
    }
}
