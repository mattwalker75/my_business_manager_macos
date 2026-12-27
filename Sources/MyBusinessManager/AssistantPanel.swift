// The AI assistant in the window: a chat about the resource in front. It opens beside the page (a panel on the
// right) or over the window (a sheet), as Settings says. The assistant answers by looking things up; when it
// suggests a change, a card appears and nothing is saved until Apply is pressed and confirmed.
import SwiftUI
import AppKit
import MyBusinessManagerCore

extension AppModel {
    /// What is missing before the assistant can be used; nil when it is ready.
    var aiProblem: String? {
        if store == nil { return "No data folder is open." }
        if !settings.ai.enabled { return "The AI assistant is switched off. It is switched on in Settings." }
        return AIService.problem(with: settings.ai, hasKey: hasAIKey)
    }
    var aiReady: Bool { aiProblem == nil }

    /// The service as Settings describe it, with the key from the Keychain (read now, the first time it is needed).
    func aiService() throws -> AIService {
        if let aiProblem { throw AIProblem(aiProblem) }
        // (the key goes only to the service it was saved for)
        if let problem = aiKeyProblem(for: settings.ai.baseURL) { throw AIProblem(problem) }
        let key = aiKey(for: settings.ai.baseURL)
        if key.isEmpty, !AIService.isLocal(settings.ai.baseURL) { throw AIProblem("The AI key could not be read from this Mac's Keychain. Save it again in Settings.") }
        return AIService(settings: settings.ai, key: key, transport: AppModel.aiTransport)
    }

    /// Tests put a stand-in for the AI service here, so a test never reaches a real one.
    static var aiTransport: AIService.Transport?

    func vaultFolder(of resource: Resource) -> URL? { store?.vaultFolder(of: resource, settings) }

    /// The tools the assistant gets for a resource. `changes` false leaves out the ones that suggest a change.
    /// `made` is what the chat made before this question (nil where there is no chat): with the switch in
    /// Settings on, the assistant may read those files back, and no others.
    func aiTools(for resource: Resource, service: AIService, changes: Bool = true, asked: String = "", made: [MadeDocument.MadeFile]? = nil) -> AssistantTools? {
        guard let files = files(of: resource), let vault = vaultFolder(of: resource) else { return nil }
        let name = resource.name, place = documentsPlace()
        // (a page the person said the assistant may not look at is, to the assistant, a page that is turned off)
        return AssistantTools(files: files, off: offPages(for: resource).union(files.assistantHidden()), leadDays: settings.leadDays, vault: vault, web: settings.ai.internet ? WebReader() : nil,
                              service: service, changes: changes, asked: asked,
                              makeDocument: { draft in try AppModel.makeDocument(draft, resourceName: name, in: place) },
                              madeFiles: settings.ai.readsMadeFiles ? made : nil) { DocumentWords.read($0) }
    }

    /// Where a document the assistant makes is put: the folder chosen in Settings › AI assistant, or else the
    /// Downloads folder. (The SAVED settings: a folder that is only being tried in Settings is not used yet.)
    var documentsFolder: URL { MadeDocument.folder(named: settings.ai.documentsPath) ?? AppModel.downloadsFolder }

    /// The same, with what says whether a file may be made there: looked at again each time one is made, since
    /// a chosen folder can be on a disk that is not plugged in today.
    func documentsPlace(_ tried: AppSettings? = nil) -> MadeDocument.Place {
        let s = tried ?? settings
        guard let chosen = MadeDocument.folder(named: s.ai.documentsPath) else { return MadeDocument.Place(folder: AppModel.downloadsFolder, chosen: false) }
        return MadeDocument.Place(folder: chosen, chosen: true, dataFolder: store?.root, vault: store?.vaultRoot(s))
    }

    /// The person's Downloads folder: where those files go until another folder is chosen. A development run
    /// and a test keep theirs in their own scratch folder, never the real one.
    nonisolated static var downloadsFolder: URL {
        let custom = ProcessInfo.processInfo.environment[Home.environmentKey] ?? ""
        if !custom.isEmpty || Home.isTesting { return Home.folder.appendingPathComponent("Downloads", isDirectory: true) }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
    }

    /// Writes a document the assistant asked for (a PDF, a text file, an Excel workbook or a CSV file) under a
    /// new name, and says where it is. (The assistant works away from the window; the page-maker draws on the
    /// main thread.)
    nonisolated static func makeDocument(_ draft: MadeDocument.Draft, resourceName: String, in place: MadeDocument.Place) throws -> URL {
        // (a chosen folder that is not there, or is closed to these files, is said; nothing goes elsewhere instead)
        if let refusal = place.refusal { throw FileProblem(refusal) }
        let folder = place.folder, title = draft.title, content = draft.content
        if draft.isSpreadsheet { return try MadeDocument.save(MadeDocument.spreadsheet(draft), title: title, ending: draft.ending, in: folder) }
        if draft.format == "text" { return try MadeDocument.save(Data(MadeDocument.plainText(content).utf8), title: title, ending: draft.ending, in: folder) }
        var pdf = Data()
        if Thread.isMainThread { pdf = DocumentPDF.data(title: title, content: content, resourceName: resourceName) }
        else { DispatchQueue.main.sync { pdf = DocumentPDF.data(title: title, content: content, resourceName: resourceName) } }
        if pdf.isEmpty { throw FileProblem("The PDF could not be drawn.") }
        return try MadeDocument.save(pdf, title: title, ending: draft.ending, in: folder)
    }

    /// AI Polish: the same words, tidied. Nothing but the text is sent.
    func polish(_ text: String) async throws -> String {
        try await Assistant.polish(service: try aiService(), text)
    }

    /// AI Assist: the notes back with an answer under each question, looked up in the resource (and on the
    /// internet when that is on). It can't suggest changes here.
    func assist(_ text: String, for resource: Resource) async throws -> String {
        let service = try aiService()
        guard let files = files(of: resource), let vault = vaultFolder(of: resource), let tools = aiTools(for: resource, service: service, changes: false, asked: text) else { throw AIProblem("No data folder is open.") }
        let system = AssistantWords.system(for: files, off: offPages(for: resource), hidden: files.assistantHidden(), internet: settings.ai.internet, vault: vault)
        return try await Assistant.reply(service: service, system: system, history: [ChatTurn(role: "user", content: AssistantWords.assist(text))], tools: tools).text
    }
}

/// One window's chat.
@MainActor
final class ChatState: ObservableObject {
    @Published var turns: [ChatTurn] = []
    @Published var draft = ""
    @Published var busy = false
    /// what the assistant is doing right now ("Reading the ledger…")
    @Published var step: String?
    /// changes the assistant suggested and the person has not yet applied or dismissed
    @Published var pending: [ProposedAction] = []
    @Published var problem: String?
    /// the service took no tools, so answers are given without looking anything up
    @Published var withoutTools = false
    @Published var conversation: Conversation?
    @Published var conversations: [Conversation] = []
    /// turns that are only shown here (help, "Applied"): never sent to the service or saved
    private var local = Set<UUID>()
    private var task: Task<Void, Never>?
    /// the most turns sent along as the chat so far
    static let mostHistory = 30

    func reset() {
        stop()
        turns = []; draft = ""; pending = []; problem = nil; withoutTools = false; conversation = nil; local = []
    }

    func stop() {
        task?.cancel()
        task = nil
        busy = false
        step = nil
    }

    func isLocal(_ turn: ChatTurn) -> Bool { local.contains(turn.id) }

    func readConversations(_ files: ResourceStore?) { conversations = (try? files?.conversations()) ?? [] }

    func open(_ chosen: Conversation, _ files: ResourceStore) {
        reset()
        do { turns = try files.messages(ofConversation: chosen.id); conversation = chosen } catch { problem = "\(error)" }
    }

    func delete(_ chosen: Conversation, _ files: ResourceStore, model: AppModel) {
        guard Confirm.ask("Delete this chat?", message: "\"\(chosen.title)\" is taken out of the list. Its messages are moved to the Trash.", button: "Delete", danger: true) else { return }
        do {
            try files.deleteConversation(id: chosen.id)
            if conversation?.id == chosen.id { reset() }
            readConversations(files)
        } catch { model.say("\(error)", isError: true) }
    }

    /// What the assistant is doing while it calls a tool, in words.
    static func doing(_ tool: String, for type: ResourceType) -> String {
        let info = type.infoLabel
        let words: [String: String] = [
            "get_today": "Checking the date", "list_business_info_sections": "Looking through \(info)", "get_business_info": "Reading \(info)", "get_upcoming_due_dates": "Checking what is due",
            "list_lists": "Reading your lists", "list_images": "Looking through Images", "list_image_folders": "Looking through Images", "list_resumes": "Looking at résumés", "read_resume": "Reading a résumé",
            "search": "Searching everything", "semantic_search": "Searching by meaning", "search_documents": "Searching Documents", "get_document": "Reading a document",
            "list_document_folders": "Looking through Documents", "list_notes": "Reading your notes", "get_note": "Reading a note", "list_meeting_minutes": "Looking through Meeting Minutes",
            "get_meeting_minutes": "Reading meeting minutes", "list_meeting_minutes_folders": "Looking through Meeting Minutes", "list_bookmarks": "Reading your bookmarks",
            "list_contact_folders": "Looking through Contacts", "list_contacts": "Reading your contacts", "list_products_services": "Reading Products / Services", "list_invoices": "Reading invoices",
            "list_bills": "Reading bills", "list_recurring_invoices": "Reading recurring invoices", "list_recurring_bills": "Reading recurring bills", "list_ledger_transactions": "Reading the Ledger",
            "get_current_balance": "Adding up the Ledger", "get_profit_and_loss": "Working out profit and loss", "get_budget": "Reading the budget", "get_budget_vs_actual": "Comparing the budget with what happened",
            "list_logos": "Looking at logos", "vault_list_tree": "Looking in the AI Vault", "vault_search": "Searching the AI Vault", "vault_read_file": "Reading a file in the AI Vault",
            "web_search": "Searching the internet", "web_fetch": "Reading a web page", "web_get_sitemap": "Reading a site's list of pages",
            "create_document": "Writing the document", "read_created_document": "Reading the file it made",
        ]
        return (words[tool] ?? (tool.hasPrefix("propose_") ? "Preparing a change for you to approve" : "Looking something up")) + "…"
    }

    /// A short name for a tool, for the line under an answer that says what was looked at.
    static func looked(_ tool: String, for type: ResourceType) -> String {
        if tool.hasPrefix("propose_") { return "Suggested a change" }
        if tool.hasPrefix("vault_") { return "AI Vault" }
        if tool.hasPrefix("web_") { return "Internet" }
        if tool == "search" || tool == "semantic_search" { return "Search" }
        if tool == "get_today" { return "Today's date" }
        if tool == "read_created_document" { return "A file it made" }
        if tool == "get_upcoming_due_dates" { return "Due dates" }
        if tool == "get_profit_and_loss" { return "Reports" }
        if let page = AssistantTools.pageOf(tool) { return page.label(for: type) }
        return tool
    }

    /// Sends what was typed. "help" is answered here, with nothing sent anywhere.
    func send(_ typed: String, model: AppModel, resource: Resource) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        draft = ""
        problem = nil
        let question = ChatTurn(role: "user", content: text)
        if text.lowercased() == "help" {
            let help = ChatTurn(role: "assistant", content: AssistantWords.help(vault: model.vaultFolder(of: resource).map { Paths.short($0) } ?? "the AI Vault folder", documents: MadeDocument.placeWords(model.documentsFolder), readsBack: model.settings.ai.readsMadeFiles, for: resource))
            local.insert(question.id); local.insert(help.id)
            turns += [question, help]
            return
        }
        turns.append(question)
        let service: AIService
        do { service = try model.aiService() } catch { problem = "\(error)"; return }
        guard let files = model.files(of: resource), let vault = model.vaultFolder(of: resource), let tools = model.aiTools(for: resource, service: service, asked: turns.filter(\.isUser).map(\.content).joined(separator: "\n"), made: MadeDocument.madeFiles(in: turns.flatMap(\.tools))) else { problem = "No data folder is open."; return }
        let system = AssistantWords.system(for: files, off: model.offPages(for: resource), hidden: files.assistantHidden(), internet: model.settings.ai.internet, vault: vault,
                                           documents: tools.definitions.contains { $0.name == "create_document" }, documentsIn: MadeDocument.placeWords(model.documentsFolder),
                                           readsBack: tools.definitions.contains { $0.name == "read_created_document" })
        var history = Array(turns.filter { !local.contains($0.id) }.suffix(ChatState.mostHistory))
        // the question goes out with its forced source spelled out (vault:, web:, bookmark:); the chat shows it as typed
        if !history.isEmpty { history[history.count - 1].content = AssistantWords.forced(text) }
        let type = resource.type
        busy = true
        step = nil
        task = Task { [weak self] in
            do {
                let reply = try await Assistant.reply(service: service, system: system, history: history, tools: tools) { name in
                    Task { @MainActor in if self?.busy == true { self?.step = ChatState.doing(name, for: type) } }
                }
                guard let self, !Task.isCancelled else { return }
                self.busy = false
                self.step = nil
                let answer = ChatTurn(role: "assistant", content: reply.text.isEmpty ? "I have prepared this for you to approve:" : reply.text, tools: reply.tools)
                self.turns.append(answer)
                self.pending += reply.proposed
                self.withoutTools = reply.toolsUnavailable
                // (the resource may have been renamed while the answer was on its way: the chat is kept where the resource is now)
                let now = model.resources.first { $0.id == resource.id }.flatMap { model.files(of: $0) } ?? files
                self.keep([question, answer], now, model: model)
                // the log that stays: what was asked, what was looked at, what was suggested
                now.logAssistant("asked", text, tools: reply.tools.map(\.name), proposed: reply.proposed.map(\.summary), unbacked: reply.unbacked)
                // the answer says something was done that no tool did: the person is told, in the app's own words
                if reply.unbacked {
                    let words = reply.unbackedFile
                        ? "**A note from the app, not the assistant:** in the answer above the assistant made no document (it did prepare the change shown on the card below). If it says a file was created or saved, **that did not happen.** Ask again if you still want it."
                        : "**A note from the app, not the assistant:** in the answer above the assistant made no document and prepared no change to your records. If it says something was created, saved, added or changed just now, **that did not happen.** Ask again if you still want it."
                    let note = ChatTurn(role: "assistant", content: words)
                    self.local.insert(note.id)
                    self.turns.append(note)
                }
            } catch is CancellationError {
                // (Stop was pressed) a document made before that is on the disk all the same: it is shown
                self?.showWhatWasMade(by: tools, because: "The answer was stopped")
            } catch {
                guard let self else { return }
                self.showWhatWasMade(by: tools, because: "The answer was not finished")
                guard !Task.isCancelled else { return }
                self.busy = false
                self.step = nil
                self.problem = "\(error)"
            }
        }
    }

    /// A document the assistant made is written at once; when the answer then fails, runs out or is stopped, the
    /// answer is dropped, and the document used to be left in Downloads with no card (asked again, a second one
    /// was made). It gets its card here, under a line of the app's own.
    private func showWhatWasMade(by tools: AssistantTools, because why: String) {
        let made = tools.created.filter { url in !turns.contains { ChatBubble.documents(of: $0).contains(url) } }
        guard !made.isEmpty else { return }
        let records = made.map { ToolRecord(name: "create_document", arguments: "{}", result: JSON.compact(.object([("created", .bool(true)), ("absolutePath", .string($0.path)), ("file_name", .string($0.lastPathComponent))]))) }
        let note = ChatTurn(role: "assistant", content: "\(why), but \(made.count == 1 ? "this document was" : "these documents were") already made and \(made.count == 1 ? "is" : "are") in your \(MadeDocument.placeWords(made[0].deletingLastPathComponent())):", tools: records)
        local.insert(note.id)
        turns.append(note)
    }

    /// Saves an exchange in the chat's file (the first one starts the chat's file).
    private func keep(_ exchange: [ChatTurn], _ files: ResourceStore, model: AppModel) {
        func write() throws {
            if conversation == nil { conversation = try files.createConversation() }
            if let id = conversation?.id { try files.append(exchange, toConversation: id) }
        }
        do {
            do { try write() } catch {
                // The chat this window was writing into is gone (deleted from another window): what was just
                // said starts a chat of its own, so that it is kept. (Every later exchange used to fail with
                // "could not be saved" until New chat was pressed.)
                guard let id = conversation?.id, !((try? files.conversations()) ?? []).contains(where: { $0.id == id }) else { throw error }
                conversation = nil
                try write()
            }
            readConversations(files)
            if let id = conversation?.id { conversation = conversations.first { $0.id == id } ?? conversation }
        } catch { model.say("This chat could not be saved: \(error)", isError: true) }
    }

    /// Carries out a suggested change, after the person agrees once more.
    func apply(_ action: ProposedAction, model: AppModel, resource: Resource) {
        guard let files = model.files(of: resource) else { return }
        let details = action.details.map { $0.count > 400 ? String($0.prefix(400)) + "…" : $0 }
        let all = ([action.summary] + (details.isEmpty ? [] : [""] + details)).joined(separator: "\n")
        guard Confirm.ask("Apply this change?", message: "\(all)\n\nIt is saved in \(action.page.label(for: resource.type)).", button: "Apply") else { return }
        do {
            try files.apply(action)
            pending.removeAll { $0.id == action.id }
            files.logAssistant("applied", action.summary)
            model.saved(in: resource)
            let done = ChatTurn(role: "assistant", content: "Applied: \(action.summary). It is in [\(action.page.label(for: resource.type))](\(AssistantLink.to(action.page))).")
            local.insert(done.id)
            turns.append(done)
        } catch { model.say("\(error)", isError: true) }
    }

    func dismiss(_ action: ProposedAction) { pending.removeAll { $0.id == action.id } }
    /// Turned down by the person: it goes from the chat, and the log says so.
    func dismiss(_ action: ProposedAction, in files: ResourceStore?) {
        dismiss(action)
        files?.logAssistant("dismissed", action.summary)
    }

    /// The pages an answer was read from, in order, each once: what "Looked at" names, with where a click goes
    /// (nil for what is not a page: the AI Vault, the internet, today's date).
    static func sources(of turn: ChatTurn, for type: ResourceType) -> [(label: String, page: Page?)] {
        var out: [(label: String, page: Page?)] = []
        for tool in turn.tools where !tool.name.hasPrefix("propose_") && tool.name != "create_document" {
            let label = looked(tool.name, for: type)
            if out.contains(where: { $0.label == label }) { continue }
            var page = AssistantTools.pageOf(tool.name)
            if tool.name == "search" || tool.name == "semantic_search" { page = .search }
            if tool.name == "get_upcoming_due_dates" { page = .calendar }
            if tool.name == "get_profit_and_loss" { page = .reports }
            out.append((label, page))
        }
        return out
    }
}

extension AssistantTools {
    static func pageOf(_ tool: String) -> Page? { page[tool] }
}

/// What the chat asks of the place it is shown in: beside a page of a main window, or in the Assistant's own window.
struct AssistantHost {
    /// closes the panel; nil where the window's own close button does that
    var close: (() -> Void)?
    /// goes to a page of the resource (a link in an answer), with what to show there
    var go: (Page, String?) -> Void
}

/// The Assistant's own window (Settings › The chat opens › In its own window): one for the whole app, about one
/// resource at a time. Which resource is chosen in the window itself, and it has a chat of its own.
@MainActor
final class AssistantDesk: ObservableObject {
    /// posted to ask a main window to bring the Assistant's window up (only a view can open a window)
    static let open = Notification.Name("mbm.assistant.open")
    @Published private(set) var resourceID: Int?
    let chat = ChatState()
    /// how often it was asked to come up (for tests)
    private(set) var shown = 0

    /// Another resource: a chat is about one resource, so it starts empty (what was said is kept with the
    /// resource it was about, under Earlier chats).
    func choose(_ resource: Resource?) {
        guard resource?.id != resourceID else { return }
        chat.reset()
        resourceID = resource?.id
    }

    /// Brings the window up for a resource.
    func show(_ resource: Resource) {
        choose(resource)
        shown += 1
        NotificationCenter.default.post(name: AssistantDesk.open, object: nil)
    }
}

/// The chat.
struct AssistantPanel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @ObservedObject var chat: ChatState
    let resource: Resource
    let host: AssistantHost
    /// in the Assistant's own window: the window says which resource, and has its own close button
    var inWindow = false
    @State private var showingPast = false
    @FocusState private var typing: Bool

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(p.rule).frame(height: 1)
            if let problem = model.aiProblem, chat.turns.isEmpty {
                notReady(problem)
            } else {
                conversation
                if !chat.pending.isEmpty { pending }
                if let problem = chat.problem { problemLine(problem) }
                if chat.withoutTools { toolsLine }
                input
            }
        }
        .environment(\.openURL, OpenURLAction { url in follow(url) })
        .onAppear { chat.readConversations(files); typing = true }
    }

    // MARK: the top

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: Z(15), weight: .semibold)).foregroundStyle(p.accentText)
            VStack(alignment: .leading, spacing: 0) {
                Text("Assistant").font(.system(size: Z(15), weight: .bold))
                Text(chat.conversation?.title ?? (inWindow ? "A new chat" : "About \(resource.name)")).font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            IconButton(symbol: "square.and.pencil", label: "Start a new chat") { chat.reset(); typing = true }
                .help("Start a new chat").disabled(chat.busy)
            IconButton(symbol: "clock.arrow.circlepath", label: "Earlier chats") { chat.readConversations(files); showingPast.toggle() }
                .help("Earlier chats")
                .popover(isPresented: $showingPast, arrowEdge: .bottom) { past }
            if host.close != nil { IconButton(symbol: "xmark", label: "Close the assistant") { close() }.help("Close") }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var past: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Earlier chats about \(resource.name)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 4)
            if chat.conversations.isEmpty {
                Text("None yet. A chat is kept once the assistant has answered.").font(.system(size: Z(12))).foregroundStyle(.secondary).padding(8).frame(width: Z(300), alignment: .leading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(chat.conversations) { c in
                            HStack(spacing: 6) {
                                Button {
                                    showingPast = false
                                    if let files { chat.open(c, files) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.title).lineLimit(1)
                                        Text(Says.moment(c.updatedAt)).font(.system(size: Z(11))).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if c.id == chat.conversation?.id { Image(systemName: "checkmark").font(.system(size: Z(11), weight: .semibold)) }
                                Button { if let files { chat.delete(c, files, model: model) } } label: { Image(systemName: "trash").font(.system(size: Z(12))) }
                                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Delete this chat").accessibilityLabel("Delete the chat \(c.title)")
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                        }
                    }
                }
                .frame(width: Z(320)).frame(maxHeight: Z(320))
            }
        }
        .padding(10)
    }

    private func close() { host.close?() }

    // MARK: when it can't be used yet

    private func notReady(_ problem: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "sparkles").font(.system(size: Z(30), weight: .light)).foregroundStyle(p.muted)
            Text("The assistant is not set up yet").font(.system(size: Z(15), weight: .semibold))
            Text(problem).foregroundStyle(p.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: Z(300))
            Button("Open Settings") { close(); host.go(.settings, nil) }.buttonStyle(.appPrimary)
            Spacer()
        }
        .frame(maxWidth: .infinity).padding(20)
    }

    // MARK: the chat

    private var conversation: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if chat.turns.isEmpty { welcome }
                    ForEach(chat.turns) { turn in
                        ChatBubble(turn: turn, type: resource.type, folders: ChatBubble.unique([model.vaultFolder(of: resource), model.documentsFolder, AppModel.downloadsFolder].compactMap { $0 }), go: { host.go($0, nil) }) { FilePreviews.show($0, palette: p) }.id(turn.id)
                    }
                    if chat.busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(chat.step ?? "Thinking…").font(.system(size: Z(12))).foregroundStyle(p.muted)
                            Spacer()
                        }
                        .id("busy")
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(14)
            }
            // a new answer is shown from its first line (a long one is read downwards); a question from the end
            .onChange(of: chat.turns.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    if let last = chat.turns.last, !last.isUser { scroll.scrollTo(last.id, anchor: .top) } else { scroll.scrollTo("end", anchor: .bottom) }
                }
            }
            .onChange(of: chat.busy) { _, _ in scroll.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.pending.count) { _, _ in scroll.scrollTo("end", anchor: .bottom) }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ask about \(resource.name)").font(.system(size: Z(17), weight: .bold))
            Text("I look things up in what you keep here (everything except Logins & Secrets), and I can prepare notes, transactions, contacts and reminders for you to approve.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Flow(spacing: 6) {
                ForEach(AssistantWords.suggestions(for: resource.type), id: \.self) { s in
                    Button { chat.send(s, model: model, resource: resource) } label: {
                        Text(s).font(.system(size: Z(12), weight: .medium)).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(p.onSelection)
                            .background(p.selection, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Start a question with **vault:** to look in the AI Vault first, **web:** to search the internet, or **bookmark:** to start from a saved bookmark. Type **help** for more.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var pending: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(chat.pending) { action in
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: action.page.symbol).foregroundStyle(p.accentText).frame(width: Z(18))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(action.summary).font(.system(size: Z(12.5), weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        // everything Apply would save, not only the one line above
                        ForEach(Array(action.details.prefix(8).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: Z(11.5))).foregroundStyle(p.text.opacity(0.85)).lineLimit(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Waiting for you. Nothing is saved until you press Apply.").font(.system(size: Z(11))).foregroundStyle(p.muted)
                    }
                    Spacer(minLength: 6)
                    Button("Dismiss") { chat.dismiss(action, in: model.files(of: resource)) }.buttonStyle(.appCompact)
                    Button("Apply") { chat.apply(action, model: model, resource: resource) }.buttonStyle(AppButtonStyle(kind: .primary, compact: true))
                }
                .padding(10)
                .background(p.selection.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.accent.opacity(0.35)))
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
    }

    private func problemLine(_ problem: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.negative)
            Text(problem).font(.system(size: Z(12))).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if !model.aiReady { Button("Settings") { close(); host.go(.settings, nil) }.buttonStyle(.appCompact) }
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
    }

    private var toolsLine: some View {
        Label("This model can't look things up, so its answers are not from your records. Choose a model that supports tools in Settings.", systemImage: "info.circle")
            .font(.system(size: Z(11.5))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.bottom, 8)
    }

    private var input: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask a question… (type help for what I can do)", text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...6).font(.system(size: Z(13.5)))
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(p.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.fieldEdge))
                .focused($typing)
                .onSubmit { send() }
            // while the assistant is working, the place of Send is Stop (Matt, December 2026: by the input, where
            // the hand already is)
            if chat.busy {
                Button { chat.stop() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.fill").font(.system(size: Z(10), weight: .bold))
                        Text("Stop").font(.system(size: Z(13), weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, Z(12)).frame(height: Z(32))
                    .background(p.negative, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).help("Stop the assistant: give up on this question").accessibilityLabel("Stop the assistant")
            } else {
                Button { send() } label: {
                    Image(systemName: "arrow.up").font(.system(size: Z(13), weight: .bold)).foregroundStyle(.white)
                        .frame(width: Z(32), height: Z(32)).background(p.accent.opacity(canSend ? 1 : 0.4), in: Circle())
                }
                .buttonStyle(.plain).disabled(!canSend).help("Send").accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 12)
    }

    private var canSend: Bool { !chat.busy && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func send() { if canSend { chat.send(chat.draft, model: model, resource: resource) } }

    // MARK: links in answers

    /// A link in an answer: a place in the app is gone to; a file of the AI Vault is opened; a web address goes
    /// to the browser. Any other file is only shown in the Finder, never opened.
    private func follow(_ url: URL) -> OpenURLAction.Result {
        if let link = AssistantLink(url.absoluteString) {
            let available = Nav.pages(for: resource.type, disabled: model.offPages(for: resource))
            guard available.contains(link.page) else {
                model.say("\(link.page.label(for: resource.type)) is switched off for \(resource.name). It is switched on in Settings › Features.", isError: true)
                return .handled
            }
            host.go(link.page, link.errand)
            return .handled
        }
        if url.isFileURL {
            // a file of the AI Vault, or a document the assistant made, is looked at in the app's preview window
            // (the Mac's own drawing of it, which only shows and runs nothing, under a bar with Show in Finder);
            // any other file is only pointed at in the Finder
            let inside = ChatBubble.mayPreview(url, vault: model.vaultFolder(of: resource), made: [model.documentsFolder, AppModel.downloadsFolder])
            if inside, FileWords.isReadable(url) || FileWords.isPicture(url) { FilePreviews.show(url, palette: p) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            return .handled
        }
        let scheme = url.scheme?.lowercased() ?? ""
        return scheme == "http" || scheme == "https" ? .systemAction : .discarded
    }
}

/// One thing said: the person's on the right, the assistant's on the left with what it looked at underneath.
struct ChatBubble: View {
    @Environment(\.palette) private var p
    let turn: ChatTurn
    let type: ResourceType
    /// the folders whose files an answer may name and the chat may show: the AI Vault, and where documents are made
    let folders: [URL]
    /// goes to a page the answer was read from (nil: the names are only shown)
    var go: ((Page) -> Void)?
    let preview: (URL) -> Void
    @State private var showingTools = false

    /// The documents this answer really made: read from what the tool reported, never from the answer's words.
    static func documents(of turn: ChatTurn) -> [URL] {
        turn.tools.filter { $0.name == "create_document" }.compactMap { record in
            guard let json = try? JSON.parse(record.result), json["created"]?.bool == true, let path = json["absolutePath"]?.string else { return nil }
            return URL(fileURLWithPath: path)
        }
    }

    var body: some View {
        if turn.isUser {
            HStack {
                Spacer(minLength: 40)
                Text(turn.content).font(.system(size: Z(13.5))).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .foregroundStyle(.white)
                    .background(p.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                MarkdownView(text: ChatBubble.linked(turn.content, folders: folders), size: 13.5, rich: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(ChatBubble.documents(of: turn), id: \.path) { url in document(url) }
                // what it read; a change it prepared, or a document it made, is shown by its card, not named here
                let read = ChatBubble.unique(turn.tools.filter { !$0.name.hasPrefix("propose_") && $0.name != "create_document" }.map { ChatState.looked($0.name, for: type) })
                if !turn.tools.isEmpty, !read.isEmpty || ChatBubble.documents(of: turn).isEmpty {
                    let sources = ChatState.sources(of: turn, for: type)
                    // each place it read is a click away: the answer can be checked against the records themselves
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Button { showingTools.toggle() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: showingTools ? "chevron.down" : "chevron.right").font(.system(size: Z(9), weight: .bold))
                                Text(read.isEmpty ? ChatBubble.nothingRead(turn.tools) : "Looked at:").font(.system(size: Z(11.5))).lineLimit(1)
                            }
                            .foregroundStyle(p.muted).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Show exactly what it asked for and what came back")
                        if !read.isEmpty {
                            Flow(spacing: 5) {
                                ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                                    if let page = source.page, let go {
                                        Button { go(page) } label: { Text(source.label).font(.system(size: Z(11.5), weight: .semibold)).underline().foregroundStyle(p.accentText) }
                                            .buttonStyle(.plain).help("Open \(source.label)")
                                    } else {
                                        Text(source.label).font(.system(size: Z(11.5))).foregroundStyle(p.muted)
                                    }
                                }
                            }
                        }
                    }
                    if showingTools {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(turn.tools.enumerated()), id: \.offset) { _, tool in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tool.name + (tool.arguments == "{}" || tool.arguments.isEmpty ? "" : "  \(String(tool.arguments.prefix(300)))")).font(.system(size: Z(11), weight: .semibold, design: .monospaced)).lineLimit(2)
                                    Text(String(tool.result.prefix(400)) + (tool.result.count > 400 ? "…" : "")).font(.system(size: Z(10.5), design: .monospaced)).foregroundStyle(p.muted).lineLimit(6).textSelection(.enabled)
                                }
                            }
                        }
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.field.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .padding(.trailing, 16)
        }
    }

    /// A document the assistant made: its name, where it is, and a click to look at it.
    private func document(_ url: URL) -> some View {
        let there = FileManager.default.fileExists(atPath: url.path)
        return HStack(spacing: 10) {
            Image(systemName: Files.symbol(for: url.lastPathComponent)).font(.system(size: Z(20))).foregroundStyle(p.accentText).frame(width: Z(26))
            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent).font(.system(size: Z(13), weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(there ? "Saved in \(url.deletingLastPathComponent().lastPathComponent)" : "No longer in \(url.deletingLastPathComponent().lastPathComponent)")
                    .font(.system(size: Z(11.5))).foregroundStyle(p.muted).lineLimit(1)
            }
            Spacer(minLength: 6)
            if there {
                Button("Preview") { preview(url) }.buttonStyle(AppButtonStyle(kind: .primary, compact: true))
                IconButton(symbol: "folder", label: "Show it in the Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.help("Show it in the Finder")
            }
        }
        .padding(10)
        .background(p.field.opacity(0.8), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.fieldEdge))
        .contentShape(Rectangle())
        .onTapGesture { if there { preview(url) } }
    }

    /// Whether a file an answer names may be looked at in the preview window: anything inside the resource's
    /// AI Vault, and a file that lies DIRECTLY in a folder the assistant's files go to (the one chosen in
    /// Settings, and Downloads, where they went before). Directly, because that folder can be any folder now,
    /// also the person's home: a file made by the assistant is never deeper than the folder itself.
    static func mayPreview(_ url: URL, vault: URL?, made: [URL]) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        if let vault, path.hasPrefix(vault.resolvingSymlinksInPath().path + "/") { return true }
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        return made.contains { $0.resolvingSymlinksInPath().path == parent }
    }

    /// The line under an answer for which nothing was read: it prepared a change, or (when a file was asked
    /// for and could not be made: the folder chosen for it is not there) it only tried to make a file.
    static func nothingRead(_ tools: [ToolRecord]) -> String {
        tools.contains { $0.name.hasPrefix("propose_") } ? "Looked at: nothing; it prepared a change for you" : "Looked at: nothing; it tried to make a file"
    }

    static func unique(_ folders: [URL]) -> [URL] {
        var seen = Set<String>()
        return folders.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// A path into the AI Vault, or to a document the assistant made, written out in an answer becomes a link that
    /// shows the file. Only a path that is really there is linked; the assistant is told to write these paths as
    /// plain text, because they have spaces.
    static func linked(_ text: String, folders: [URL]) -> String { folders.reduce(text) { linked($0, folder: $1) } }

    static func linked(_ text: String, folder: URL) -> String {
        let root = folder.path
        guard text.contains(root) else { return text }
        var out = "", rest = Substring(text)
        while let found = rest.range(of: root) {
            out += rest[..<found.lowerBound]
            // (already the target of a link written by an earlier pass)
            if out.hasSuffix("](file://") || out.hasSuffix("(") && out.dropLast().hasSuffix("]") { out += rest[found]; rest = rest[found.upperBound...]; continue }
            let lineEnd = rest[found.lowerBound...].firstIndex(where: \.isNewline) ?? rest.endIndex
            var candidate = String(rest[found.lowerBound..<lineEnd]), match: String?
            while candidate.count > root.count {
                let trimmed = candidate.trimmingCharacters(in: CharacterSet(charactersIn: " `*_.,;:)]}>\"'"))
                var isFolder: ObjCBool = false
                if trimmed.count > root.count + 1, FileManager.default.fileExists(atPath: trimmed, isDirectory: &isFolder), !isFolder.boolValue { match = trimmed; break }
                guard let cut = candidate.lastIndex(of: " ") else { break }
                candidate = String(candidate[..<cut])
            }
            if let match, let whole = rest.range(of: match, range: found.lowerBound..<rest.endIndex), whole.lowerBound == found.lowerBound {
                let url = URL(fileURLWithPath: match)
                let target = url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
                // written as `code`: the marks around it go, or the link would be shown as code
                var after = rest[whole.upperBound...]
                if out.hasSuffix("`"), after.hasPrefix("`") { out.removeLast(); after = after.dropFirst() }
                out += "[\(url.lastPathComponent.replacingOccurrences(of: "]", with: "］"))](\(target))"
                rest = after
            } else {
                out += rest[found]
                rest = rest[found.upperBound...]
            }
        }
        return out + rest
    }
}

/// AI Polish and AI Assist: the words as they are beside the words as the assistant gave them back. Nothing
/// changes until Accept.
struct AIReviewSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let title: String
    let hint: String
    let original: String
    let suggested: String
    let accept: (String) -> Void

    var body: some View {
        SheetBox(title: title, width: 900) {
            Text(hint).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                column("As it is", original)
                column("From the assistant", suggested)
            }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Accept") { session.sheet = nil; accept(suggested) }.buttonStyle(.appPrimary)
            }
        }
    }

    private func column(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            ScrollView {
                Text(text).font(.system(size: Z(12.5), design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .frame(height: Z(380))
            .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
        }
        .frame(maxWidth: .infinity)
    }
}

/// The two buttons beside a box of notes. `assist` is left out where only tidying fits (meeting minutes).
struct AIButtons: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    let resource: Resource
    @Binding var text: String
    var assist = true
    @State private var working: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        if model.settings.ai.enabled {
            HStack(spacing: 6) {
                if let working { ProgressView().controlSize(.small); Text(working).font(.system(size: Z(12))) }
                Button { run(polish: true) } label: { Label("AI Polish", systemImage: "wand.and.stars") }.buttonStyle(.appCompact)
                    .help("Tidy the wording. No fact, name, number or date is changed, and you see it before anything changes.")
                if assist {
                    Button { run(polish: false) } label: { Label("AI Assist", systemImage: "sparkles") }.buttonStyle(.appCompact)
                        .help("Answer the questions written in these notes from your records, each with its source. You see it before anything changes.")
                }
            }
            .disabled(working != nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            // (the page was left: what comes back has no box to go into any more)
            .onDisappear { task?.cancel() }
        }
    }

    private func run(polish: Bool) {
        let original = text
        working = polish ? "Polishing…" : "Thinking…"
        task = Task {
            defer { working = nil }
            do {
                let suggested = polish ? try await model.polish(original) : try await model.assist(original, for: resource)
                // A window may have been opened over the page while the assistant worked (a motion, an action
                // item). Showing the suggestion would close it and drop what was typed there, so it waits.
                if session.sheet != nil { working = "Ready. It opens when this window is closed." }
                guard await session.whenFree() else { return }
                session.sheet = .panel(Panel(AIReviewSheet(
                    title: polish ? "AI Polish: review the wording" : "AI Assist: review the answers",
                    hint: polish ? "The assistant tidied the wording and should not have changed any fact. Read it through. Nothing changes until you press Accept, and nothing is saved until you press Save."
                        : "The assistant put an answer under each question, with where it came from. Check them, most of all anything from the internet. Nothing changes until you press Accept, and nothing is saved until you press Save.",
                    original: original, suggested: suggested) { accepted in
                        // the suggestion was made from `original`: if the box holds something else by now (more
                        // was typed while the assistant worked, or another note was opened), nothing is replaced
                        guard text == original else {
                            model.say("The words changed while the assistant was working, so nothing was replaced. Press the button again.", isError: true)
                            return
                        }
                        text = accepted
                    }))
            } catch { model.say("\(error)", isError: true) }
        }
    }
}

/// The Assistant's own window: a bar that says which resource it is about (and changes it), then the chat.
struct AssistantWindow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var systemScheme
    var body: some View {
        let palette = model.palette(systemIsDark: systemScheme == .dark)
        AssistantWindowBody(desk: model.desk)
            .environment(\.palette, palette)
            .foregroundStyle(palette.text)
            .font(.system(size: Z(13)))
            .tint(palette.accent)
            .background(palette.sheet)
            .frame(minWidth: Z(400), idealWidth: Z(480), minHeight: Z(460), idealHeight: Z(700))
            .preferredColorScheme(model.shownSettings.theme == .system ? nil : (palette.dark ? .dark : .light))
            // (another text size: drawn again at that size, like the main window)
            .id(model.shownSettings.textScale)
            .controlSize(RootView.controls(model.shownSettings.textScale))
    }
}

private struct AssistantWindowBody: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @ObservedObject var desk: AssistantDesk

    /// The window is only there while Settings say the assistant has a window of its own (the Mac brings back
    /// the windows that were open when the app was quit, and Settings may have changed since).
    private func closeIfNotWanted() {
        if model.stage == .ready, !model.settings.ai.enabled || model.settings.ai.beside { dismissWindow(id: MBMApp.assistantWindowID) }
    }

    private var all: [Resource] { ResourceType.allCases.flatMap { model.resources(of: $0) } }
    private var resource: Resource? { desk.resourceID.flatMap { id in all.first { $0.id == id } } }

    var body: some View {
        VStack(spacing: 0) {
            // the one resource the assistant is looking at, and the way to another
            HStack(spacing: 10) {
                if let resource { ResourceBadge(resource: resource, side: 26) }
                Text("About").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                ChoiceMenu(choices: [(value: Int?.none, label: "Choose a resource…", depth: 0)].filter { _ in resource == nil }
                               + all.map { (value: Int?.some($0.id), label: "\($0.name)  ·  \($0.type.label)", depth: 0) },
                           selection: Binding(get: { resource?.id }, set: { id in change(to: all.first { $0.id == id }) }))
                    .help("The assistant looks at one resource at a time. Choose another to ask about that one; a new chat starts.")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Rectangle().fill(p.rule).frame(height: 1)
            if model.stage != .ready {
                EmptyHint(symbol: "sparkles", title: "No data folder is open", detail: "Open your data folder in the main window first.")
            } else if let resource {
                AssistantPanel(chat: desk.chat, resource: resource, host: AssistantHost(close: nil, go: { page, errand in go(page, errand, in: resource) }), inWindow: true)
                    .id(resource.id)
            } else {
                EmptyHint(symbol: "sparkles", title: "Which resource?", detail: "Choose above the business, project or personal workspace to ask about.")
            }
        }
        .navigationTitle(resource.map { "Assistant · \($0.name)" } ?? "Assistant")
        .onAppear { closeIfNotWanted() }
        .onChange(of: model.settings.ai) { _, _ in closeIfNotWanted() }
    }

    private func change(to new: Resource?) {
        guard let new, new.id != desk.resourceID else { return }
        if desk.chat.busy { desk.chat.stop() }
        desk.choose(new)
    }

    /// A link in an answer: shown in a main window (one is opened when there is none).
    private func go(_ page: Page, _ errand: String?, in resource: Resource) {
        if model.show(page, errand: errand, of: resource) { return }
        openWindow(id: MBMApp.windowID, value: resource.id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { _ = model.show(page, errand: errand, of: resource) }
    }
}
