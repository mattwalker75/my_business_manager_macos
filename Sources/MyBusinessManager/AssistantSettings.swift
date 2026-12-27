// Settings for the AI assistant. For every resource: whether it is on, the service that answers, the key (kept in
// the Keychain, saved by its own button), whether it may use the internet, where the AI Vault is, and where the
// files it makes are put. For the open
// resource: the index for search by meaning.
import SwiftUI
import AppKit
import MyBusinessManagerCore

struct AICard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    /// the settings being tried out
    let draft: AppSettings
    let change: ((inout AppSettings) -> Void) -> Void
    @State private var key = ""
    @State private var models: [String] = []
    @State private var busy: String?
    @State private var tried: (text: String, good: Bool)?

    private func text(_ path: WritableKeyPath<AppSettings, String>) -> Binding<String> {
        Binding(get: { draft[keyPath: path] }, set: { typed in change { $0[keyPath: path] = typed } })
    }
    private func flag(_ path: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { draft[keyPath: path] }, set: { on in change { $0[keyPath: path] = on } })
    }
    private var local: Bool { AIService.isLocal(draft.ai.baseURL) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(p.accentText)
                Text("AI assistant").font(.system(size: Z(15), weight: .bold))
            }
            Text("A chat that answers questions about the resource you have open by looking things up in it, and AI Polish / AI Assist for notes. What you ask, and what it looks up to answer, is sent to the AI service named here. Nothing is sent while this is off. Logins & Secrets are never sent.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: flag(\.ai.enabled)) { Text("Use the AI assistant").fontWeight(.semibold) }.toggleStyle(.switch)

            Group {
                HStack(alignment: .bottom, spacing: 10) {
                    Labeled("The AI service's address") { TextField(AISettings.defaultBaseURL, text: text(\.ai.baseURL)).fieldBox() }
                    Labeled("Model") { TextField(AISettings.defaultModel, text: text(\.ai.model)).fieldBox() }.frame(width: Z(210))
                    Menu {
                        if models.isEmpty { Text("Press Get the List first") }
                        ForEach(models, id: \.self) { name in Button(name) { change { $0.ai.model = name } } }
                        Divider()
                        Button("Get the List") { listModels() }
                    } label: { Text("Choose…") }
                    .menuStyle(.borderlessButton).fixedSize().padding(.bottom, 6)
                }
                Text(verbatim: "Any service that speaks the OpenAI chat format works: OpenAI itself, or a model running on this Mac (for example http://localhost:1234/v1 for LM Studio, http://localhost:11434/v1 for Ollama). The model has to support tools to look things up.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Key").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    HStack(spacing: 8) {
                        SecureField(model.hasAIKey ? "Paste a new key to replace the saved one" : "Paste the key from your AI service", text: $key).fieldBox()
                        Button("Save Key") { if model.saveAIKey(key, for: draft.ai.baseURL) { key = "" } }.buttonStyle(.app).disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if model.hasAIKey { Button("Remove") { model.removeAIKey() }.buttonStyle(.appDanger) }
                    }
                    Label(model.hasAIKey ? "A key is saved in this Mac's Keychain\(keyHostWords). It is sent to that service only, never written into your data folder or a backup."
                            : (local ? "No key is saved. A model on this Mac usually needs none." : "No key is saved yet. It will be kept in this Mac's Keychain, never in your data folder."),
                          systemImage: model.hasAIKey ? "checkmark.seal.fill" : "key")
                        .font(.system(size: Z(12))).foregroundStyle(model.hasAIKey ? p.positive : p.muted).fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    Button { tryIt() } label: { Label("Try It", systemImage: "bolt") }.buttonStyle(.app).disabled(busy != nil)
                        .help("Sends one short question to the service with the address, model and key shown here")
                    if let busy { ProgressView().controlSize(.small); Text(busy).font(.system(size: Z(12))).foregroundStyle(p.muted) }
                    if let tried, busy == nil {
                        Label(tried.text, systemImage: tried.good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: Z(12))).foregroundStyle(tried.good ? p.positive : p.negative).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("The chat opens").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    Switcher(choices: [(true, "Beside the page"), (false, "In its own window")], choice: flag(\.ai.beside))
                    Text(draft.ai.beside ? "A panel on the right of the page, about the resource that window has open."
                            : "A separate window you can put anywhere. It says which resource it is about, and you choose another there; the assistant looks at one resource at a time.")
                        .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                }

                Rectangle().fill(p.rule).frame(height: 1)
                Toggle(isOn: flag(\.ai.internet)) { Text("Let the assistant use the internet").fontWeight(.semibold) }.toggleStyle(.switch)
                Text("With this on, the assistant can search the internet (through DuckDuckGo, which needs no account) and read public web pages, for things like tax deadlines or a vendor's prices. The words it searches for leave this Mac. It can't reach this Mac or your home network that way.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)

                Rectangle().fill(p.rule).frame(height: 1)
                vault

                Rectangle().fill(p.rule).frame(height: 1)
                madeFiles

                Rectangle().fill(p.rule).frame(height: 1)
                Labeled("Model for search by meaning") { TextField(AISettings.defaultEmbeddingsModel, text: text(\.ai.embeddingsModel)).fieldBox().frame(width: Z(300)) }
                Text("Used when you build the index for search by meaning (further down, under the resource's own settings). A model on this Mac needs one of its own, for example nomic-embed-text.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            .disabled(!draft.ai.enabled)
            .opacity(draft.ai.enabled ? 1 : 0.5)
        }
        .card(padding: 20)
    }

    private var vault: some View {
        let root = model.store?.vaultRoot(draft)
        return VStack(alignment: .leading, spacing: 6) {
            Text("AI Vault").font(.system(size: Z(13), weight: .semibold))
            Text("A folder of your own files that only the assistant reads: old minutes, reports, flyers, anything you want it to know without adding it to Documents. Inside it there is one folder per resource, named like the resource.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(root.map { Paths.short($0) } ?? "").lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                Button("Show in Finder") { showVault() }.buttonStyle(.app)
                Button("Choose…") {
                    guard let picked = Paths.chooseFolder(startingAt: root, message: "Choose the folder that is, or will be, your AI Vault.") else { return }
                    // any folder but the data folder itself: with that one, each resource's vault would be
                    // its own folder of records, where Logins & Secrets are kept
                    if let data = model.store?.root, !DataStore.mayBeVault(picked, dataFolder: data) {
                        model.say("That is your data folder itself, so it can't be the AI Vault: the assistant must not read where your records and logins are kept. Choose any other folder.", isError: true)
                        return
                    }
                    // (the assistant only reads the vault: the folder its own files go to can't end up inside it)
                    if let made = MadeDocument.folder(named: draft.ai.documentsPath), MadeDocument.folderProblem(made, dataFolder: nil, vault: picked) != nil {
                        model.say("The files the assistant makes are set to go into \"\(made.lastPathComponent)\", which is that folder or inside it. The assistant only reads the AI Vault and never writes there, so choose another folder for one of the two.", isError: true)
                        return
                    }
                    change { $0.ai.vaultPath = picked.path }
                }
                .buttonStyle(.app)
                if !draft.ai.vaultPath.isEmpty { Button("Use the Data Folder's") { change { $0.ai.vaultPath = "" } }.buttonStyle(.app) }
            }
            Text("Choosing another folder moves nothing: the assistant simply reads there from then on.").font(.system(size: Z(12))).foregroundStyle(p.muted)
        }
    }

    /// Where a file the assistant makes is put (Matt, December 27, 2026: "make that configurable in the settings
    /// so that we can change where the files get put"): the Downloads folder until another is chosen.
    private var madeFiles: some View {
        let place = model.documentsPlace(draft)
        // (what is wrong with it right now, when something is: a disk that is not plugged in, most likely)
        let problem = place.problem
        return VStack(alignment: .leading, spacing: 6) {
            Text("Files the assistant makes").font(.system(size: Z(13), weight: .semibold))
            Text("Where a PDF, a text file or a spreadsheet the assistant makes for you is put: your Downloads folder, until you choose another. A new file never replaces one that is there: when its name is taken it gets the number after the highest one there.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(Paths.short(place.folder)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                Button("Show in Finder") {
                    if FileManager.default.fileExists(atPath: place.folder.path) { NSWorkspace.shared.activateFileViewerSelecting([place.folder]) }
                    else { model.say("That folder is not there right now: \(Paths.short(place.folder))", isError: true) }
                }
                .buttonStyle(.app)
                Button("Choose…") {
                    guard let picked = Paths.chooseFolder(startingAt: place.folder, message: "Choose the folder the files the assistant makes should go into.") else { return }
                    if let closed = MadeDocument.folderProblem(picked, dataFolder: model.store?.root, vault: model.store?.vaultRoot(draft)) {
                        model.say(closed, isError: true)
                        return
                    }
                    change { $0.ai.documentsPath = picked.path }
                }
                .buttonStyle(.app)
                if place.chosen { Button("Use Downloads") { change { $0.ai.documentsPath = "" } }.buttonStyle(.app) }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: Z(12))).foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            }
            Text("Choosing another folder moves nothing: files already made stay where they are, and their cards in the chat still open them.").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            // (Matt, December 27, 2026: so that a file it made can be tweaked; only its own files of that chat)
            Toggle(isOn: flag(\.ai.readsMadeFiles)) { Text("Let the assistant read back the files it made").fontWeight(.semibold) }.toggleStyle(.switch).padding(.top, 6)
            Text("With this on you can ask for a change to a file the assistant made earlier in the same chat (\"add a column for the month\", \"make the second part shorter\"): it reads that file and makes a new one with the change, and the earlier one stays as it is. It can read only the files it made in that chat, nothing else in the folder. What it reads is sent to the AI service, like everything it looks up.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Opens the vault in the Finder: the open resource's own folder in it (made now when it is missing), or the vault itself.
    private func showVault() {
        guard let store = model.store else { return }
        let fm = FileManager.default
        if let resource = session.active {
            let folder = store.vaultFolder(of: resource, draft)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: folder.path) { NSWorkspace.shared.activateFileViewerSelecting([folder]); return }
        }
        let root = store.vaultRoot(draft)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        if fm.fileExists(atPath: root.path) { NSWorkspace.shared.activateFileViewerSelecting([root]) } else { model.say("That folder is not there right now: \(Paths.short(root))", isError: true) }
    }

    /// ", for api.openai.com": the service the saved key belongs to (read here without writing anything down).
    private var keyHostWords: String {
        let host = model.prefs.aiKeyHost ?? AIService.host(of: model.settings.ai.baseURL)
        return host.isEmpty ? "" : ", for \(host)"
    }

    /// The service with what is typed here, saved or not, so that it can be tried before saving.
    private func service() throws -> AIService {
        if let problem = AIService.problem(with: draft.ai, hasKey: model.hasAIKey) { throw AIProblem(problem) }
        // (what is typed here is tried with the key only when it is the service the key was saved for)
        if let problem = model.aiKeyProblem(for: draft.ai.baseURL) { throw AIProblem(problem) }
        return AIService(settings: draft.ai, key: model.aiKey(for: draft.ai.baseURL), transport: AppModel.aiTransport)
    }

    private func tryIt() {
        tried = nil
        busy = "Asking the service…"
        Task {
            defer { busy = nil }
            do {
                let answer = try await service().chat([.object([("role", .string("user")), ("content", .string("Reply with the single word OK."))])])
                tried = ("It works. The service answered: \(String((answer["content"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)))", true)
            } catch { tried = ("\(error)", false) }
        }
    }

    private func listModels() {
        busy = "Getting the list of models…"
        Task {
            defer { busy = nil }
            do {
                models = try await service().models()
                tried = models.isEmpty ? ("The service gave no list of models. Type the model's name instead.", false) : ("\(models.count) models found. Pick one under Choose…", true)
            } catch { tried = ("\(error)", false) }
        }
    }
}

/// Settings › Only for this resource › Search by meaning.
struct MeaningIndexCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var index: MeaningIndex?
    @State private var progress: String?
    @State private var task: Task<Void, Never>?

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass").foregroundStyle(p.accentText)
                Text("Search by meaning").font(.system(size: Z(15), weight: .bold))
            }
            Text("An index that lets the assistant find things by what they mean, not only by the exact words. Building it sends the words of everything Search can find in \(resource.name) (never Logins & Secrets, and nothing of a page that is switched off) to the AI service, which turns them into numbers; the numbers are kept in this resource's folder. It is never built by itself: build it again after you have added a lot.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if let progress {
                    ProgressView().controlSize(.small)
                    Text(progress).font(.system(size: Z(12))).foregroundStyle(p.muted)
                    Button("Stop") { task?.cancel() }.buttonStyle(.appCompact)
                } else {
                    Button(index == nil ? "Build the Index" : "Build Again") { build() }.buttonStyle(.appPrimary).disabled(!model.aiReady)
                    if index != nil { Button("Remove") { remove() }.buttonStyle(.appDanger) }
                    Text(status).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: 20)
        .onAppear { index = files?.meaningIndex() }
        .onChange(of: resource) { _, _ in index = files?.meaningIndex() }
    }

    private var status: String {
        if let index { return "Built \(Says.day(index.builtAt).lowercased()) with \(index.model): \(index.pieces.count) piece\(index.pieces.count == 1 ? "" : "s")." }
        return model.aiReady ? "Not built. The assistant uses ordinary search until it is." : (model.aiProblem ?? "")
    }

    private func build() {
        guard let files else { return }
        guard Confirm.ask("Build the index for search by meaning?", message: "The words of everything Search can find in \"\(resource.name)\" are sent to the AI service (\(model.settings.ai.baseURL)) to be turned into numbers. Logins & Secrets are never sent. With a paid service this costs a little.", button: "Build") else { return }
        let service: AIService
        do { service = try model.aiService() } catch { model.say("\(error)", isError: true); return }
        // (what the person took from the assistant is not sent to its service to be indexed either)
        let off = model.offPages(for: resource).union(files.assistantHidden())
        progress = "Reading everything…"
        task = Task {
            defer { progress = nil; task = nil }
            do {
                let built = try await files.buildMeaningIndex(service: service, off: off, documentText: { DocumentWords.read($0) }) { done, all in
                    Task { @MainActor in if progress != nil { progress = "\(done) of \(all) pieces…" } }
                }
                index = built
                model.say("The index is built: \(built.pieces.count) pieces")
            } catch is CancellationError {
                model.say("Stopped. The index was left as it was.")
            } catch { model.say("\(error)", isError: true) }
        }
    }

    private func remove() {
        guard let files, Confirm.ask("Remove the index?", message: "The assistant goes back to ordinary search for \"\(resource.name)\". Nothing else is touched; the index's file is moved to the Trash.", button: "Remove", danger: true) else { return }
        do { try files.removeMeaningIndex(); index = nil } catch { model.say("\(error)", isError: true) }
    }
}
