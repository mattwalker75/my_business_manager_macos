// The bottom of Settings while a resource is open: what belongs to that resource alone. A bar marks where the
// settings for every resource end; under it are the resource's name, the pages it shows (Features), and Delete.
// (Matt, December 2026. The lists of categories for its documents, transactions and contacts join here when those
// pages are built.)
import SwiftUI
import MyBusinessManagerCore

struct ResourceSettings: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var name = ""
    @State private var problem: String?
    @State private var access = 0

    var body: some View {
        VStack(spacing: 16) {
            divider
            nameCard
            features
            CategoryCard(resource: resource, kind: .documents, title: "Document categories", symbol: "folder",
                         blurb: "The categories offered when a document is added. One that is off is no longer offered; documents already in it stay as they are. A document's file is kept in the folder of its category.")
            CategoryCard(resource: resource, kind: .ledger, title: "Transaction categories", symbol: "book.closed",
                         blurb: "The categories offered for a transaction in the Ledger, used for taxes and the budget. One that is off is no longer offered; transactions already in it keep it.")
            BanksCard(resource: resource)
            CategoryCard(resource: resource, kind: .contacts, title: "Contact categories", symbol: "person.2",
                         blurb: "The categories offered for a contact. One that is off is no longer offered; contacts already in it keep it.")
            if model.settings.ai.enabled {
                assistant.id(access)
                MeaningIndexCard(resource: resource)
            }
            delete
        }
        .onAppear { name = resource.name }
        .onChange(of: resource) { _, new in name = new.name; problem = nil }
    }

    private func title(_ text: String, _ symbol: String, danger: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(danger ? p.negative : p.accentText)
            Text(text).font(.system(size: Z(15), weight: .bold))
        }
    }

    /// The bar that says: from here down, this resource only.
    private var divider: some View {
        HStack(spacing: 12) {
            ResourceBadge(resource: resource, side: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Only for \(resource.name)").font(.system(size: Z(17), weight: .bold)).lineLimit(1)
                Text("Everything above is for every resource. Everything below belongs to this \(resource.type.noun) alone.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.accent.opacity(p.dark ? 0.22 : 0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .glass(radius: 14)
        .padding(.top, 18)
        .overlay(alignment: .top) { Rectangle().fill(p.text.opacity(0.35)).frame(height: 2).clipShape(Capsule()) }
    }

    /// What is typed, tidied; and why it can't be the name (said while typing, so Rename is only offered for a
    /// name that can be used).
    private var typed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameProblem: String? {
        typed.isEmpty || typed == resource.name ? nil : model.nameProblem(typed, renaming: resource)
    }

    private var nameCard: some View {
        let cannot = nameProblem
        let folder = (try? Naming.fileOrFolderName(typed)) ?? resource.dirName
        return VStack(alignment: .leading, spacing: 10) {
            title("Name", "character.cursor.ibeam")
            HStack(spacing: 8) {
                TextField(resource.name, text: $name).fieldBox().onSubmit(rename)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(cannot == nil ? Color.clear : p.negative, lineWidth: 1.5))
                Button("Rename", action: rename).buttonStyle(.app)
                    .disabled(typed.isEmpty || typed == resource.name || cannot != nil)
            }
            if let cannot {
                Label(cannot, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            } else if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            } else if typed.isEmpty || typed == resource.name {
                Text("Its folder in your data folder is \"\(resource.dirName)\". Renaming the resource renames the folder too.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Its folder in your data folder will be renamed from \"\(resource.dirName)\" to \"\(folder)\". Everything in it stays as it is.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 20)
        .onChange(of: name) { _, _ in problem = nil }
    }

    private func rename() {
        guard !typed.isEmpty, typed != resource.name, nameProblem == nil else { return }
        problem = model.renameResource(resource, to: typed)
    }

    private var features: some View {
        let off = model.offPages(for: resource)
        return VStack(alignment: .leading, spacing: 12) {
            title("Features", "switch.2")
            Text("Turn off the pages you don't use for this \(resource.type.noun). A switch only shows or hides the page in the menu: what the page holds stays in the data folder untouched, and is there again when you turn it back on.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(Nav.groups(for: resource.type)) { group in
                VStack(alignment: .leading, spacing: 6) {
                    GroupLabel(group.label)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24, alignment: .leading), GridItem(.flexible(), spacing: 24, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(group.pages) { page in
                            Toggle(isOn: Binding(
                                get: { !off.contains(page.rawValue) },
                                set: { on in model.setPage(page, on: on, for: resource) })) {
                                Label(page.label(for: resource.type), systemImage: page.symbol).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .toggleStyle(.switch).controlSize(.small)
                        }
                    }
                }
            }
            if !off.contains(Page.businessInfo.rawValue) {
                VStack(alignment: .leading, spacing: 6) {
                    GroupLabel("The groups of \(resource.type.infoLabel)")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24, alignment: .leading), GridItem(.flexible(), spacing: 24, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(InfoRegistry.groups(for: resource.type)) { group in
                            Toggle(isOn: Binding(get: { !off.contains(group.featureKey) }, set: { on in model.setFeature(group.featureKey, on: on, for: resource) })) {
                                Label(group.label, systemImage: "rectangle.stack").frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .toggleStyle(.switch).controlSize(.small)
                        }
                    }
                }
            }
            Text("Dashboard and Settings are always on.").font(.system(size: Z(12))).foregroundStyle(p.muted)
        }
        .card(padding: 20)
    }

    /// What the assistant may look at in this resource, and the log of what it did.
    private var assistant: some View {
        let files = model.files(of: resource)
        // (read from the file every time it is drawn: the card's own memory of it was joined in here, and a
        // page allowed again in another window stayed shown as hidden in this one; second review, E23)
        let hidden = files?.assistantHidden() ?? []
        let off = model.offPages(for: resource)
        // (Logins & Secrets are never the assistant's to see; Settings, Search, Backup and the Dashboard hold nothing of
        // their own; the assistant has no tool for Forecast, Check-up, Tax Tools or History, so a switch would promise nothing)
        let never: Set<Page> = [.logins, .settings, .dashboard, .search, .backup, .forecast, .checkup, .taxTools, .history]
        return VStack(alignment: .leading, spacing: 12) {
            title("The assistant and this \(resource.type.noun)", "sparkles")
            Text("Choose what the assistant may look at here. A page that is switched off below is, to the assistant, as if it were not there: it gets no way to read it, and what the page holds is left out of what it searches. The page itself stays as it is for you. Logins & Secrets are never shown to the assistant, whatever is chosen here.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(Nav.groups(for: resource.type)) { group in
                let pages = group.pages.filter { !never.contains($0) && !off.contains($0.rawValue) }
                if !pages.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        GroupLabel(group.label)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 24, alignment: .leading), GridItem(.flexible(), spacing: 24, alignment: .leading)], alignment: .leading, spacing: 6) {
                            ForEach(pages) { page in
                                Toggle(isOn: Binding(get: { !hidden.contains(page.rawValue) }, set: { on in setAssistant(page, on) })) {
                                    Label(page.label(for: resource.type), systemImage: page.symbol).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .toggleStyle(.switch).controlSize(.small)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button { showLog() } label: { Label("What the Assistant Did…", systemImage: "list.bullet.rectangle") }.buttonStyle(.app)
                Text("Every question, what it looked at, what it suggested and what you approved: a log that stays.").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 20)
    }

    /// (like the Features switches, these act at once: they change nothing that is kept, only what is shown to the assistant)
    private func setAssistant(_ page: Page, _ allowed: Bool) {
        guard let files = model.files(of: resource) else { return }
        do {
            try files.setAssistantMayLook(at: page, allowed)
            access += 1
            // (other windows on this resource draw their switches again)
            model.saved(in: resource)
        } catch { model.say("\(error)", isError: true) }
    }
    private func showLog() {
        guard let files = model.files(of: resource) else { return }
        session.sheet = .panel(Panel(AssistantLogSheet(entries: (try? files.assistantLog()) ?? [], type: resource.type)))
    }

    private var delete: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Delete this \(resource.type.noun)", "trash", danger: true)
            Text("\"\(resource.name)\" is taken out of the list and its whole folder — every note, document, picture and record — is moved to the Trash. You are asked to type its name first.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Button { session.sheet = .deleteResource(resource) } label: { Label("Delete \(resource.name)…", systemImage: "trash") }
                .buttonStyle(.appDanger)
        }
        .card(padding: 20)
    }
}

/// A list of categories of one resource (documents; later transactions and contacts): turn one off or on, add
/// your own, delete your own. A switch acts at once; deleting asks first.
struct CategoryCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let resource: Resource
    let kind: CategoryKind
    let title: String
    let symbol: String
    let blurb: String
    @State private var categories: [MyBusinessManagerCore.Category] = []
    @State private var newName = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(p.accentText)
                Text(title).font(.system(size: Z(15), weight: .bold))
            }
            Text(blurb).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 24, alignment: .leading), GridItem(.flexible(), spacing: 24, alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(categories) { category in
                    HStack(spacing: 6) {
                        Toggle(isOn: Binding(get: { category.enabled }, set: { on in change { try $0.setCategory(kind, id: category.id, enabled: on) } })) {
                            Text(category.name.replacingOccurrences(of: "_", with: " ")).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch).controlSize(.small)
                        if category.isDefault {
                            Color.clear.frame(width: Z(28), height: Z(28))
                        } else {
                            IconButton(symbol: "trash", label: "Delete the category \(category.name)", danger: true) {
                                if Confirm.ask("Delete the category \"\(category.name)\"?", message: "It is no longer offered. Anything already in it keeps the name.", button: "Delete", danger: true) {
                                    change { try $0.deleteCategory(kind, id: category.id) }
                                }
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("A category of your own", text: $newName).fieldBox().frame(maxWidth: Z(280)).onSubmit(add)
                Button("Add", action: add).buttonStyle(.app).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
        }
        .card(padding: 20)
        .onAppear(perform: load)
        .onChange(of: resource.id) { _, _ in load() }
    }

    private func load() {
        guard let files = model.files(of: resource) else { return }
        do { categories = try files.categories(kind) } catch { problem = "\(error)" }
    }

    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files = model.files(of: resource) else { return }
        do {
            try work(files)
            problem = nil
            categories = try files.categories(kind)
            model.saved(in: resource)
        } catch { problem = "\(error)" }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        change { try $0.addCategory(kind, name: name) }
        if problem == nil { newName = "" }
    }
}

/// The assistant's log for a resource: every question with what it looked at and suggested, and every change
/// that was applied or turned down.
struct AssistantLogSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let entries: [AssistantLogEntry]
    let type: ResourceType
    @State private var find = ""

    var body: some View {
        let words = find.lowercased().split(separator: " ")
        let shown = entries.filter { e in words.allSatisfy { (e.words + " " + e.proposed.joined(separator: " ")).lowercased().contains($0) } }
        SheetBox(title: "What the assistant did", width: 760) {
            Text("Every question asked here, what the assistant looked at to answer it, what it suggested, and what you applied or turned down. It is kept with the resource (AI/assistant_log.json) and is never sent anywhere.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            FindBox(text: $find, prompt: "Find a question or a change…", width: 300)
            if shown.isEmpty {
                EmptyHint(symbol: "list.bullet.rectangle", title: entries.isEmpty ? "Nothing yet" : "Nothing found", detail: entries.isEmpty ? "What the assistant does is written here from now on." : "No line holds every word typed.")
                    .frame(height: Z(300))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown.prefix(500)) { e in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: e.what == "asked" ? "questionmark.bubble" : (e.what == "applied" ? "checkmark.circle" : "xmark.circle"))
                                    .foregroundStyle(e.what == "applied" ? p.positive : (e.what == "dismissed" ? p.muted : p.accentText)).frame(width: Z(20)).padding(.top, 1)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.what == "asked" ? e.words : (e.what == "applied" ? "You applied: \(e.words)" : "You turned down: \(e.words)")).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                    if e.what == "asked" {
                                        let looked = AssistantLogSheet.looked(e.tools, for: type)
                                        Text(looked.isEmpty ? "It looked at nothing." : "Looked at: \(looked.joined(separator: " · "))").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                                        ForEach(e.proposed, id: \.self) { change in Text("Suggested: \(change)").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true) }
                                        if e.unbacked { Text("The app noted: the answer claimed something no step of it did.").font(.system(size: Z(12))).foregroundStyle(p.negative) }
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(Says.day(e.at)).font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(96), alignment: .trailing)
                            }
                            .padding(.vertical, 7)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(height: Z(380))
            }
            HStack {
                Text(entries.count == 1 ? "1 line" : "\(entries.count) lines").font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
    }

    /// The tools of a line as the places they read, each once.
    static func looked(_ tools: [String], for type: ResourceType) -> [String] {
        var out: [String] = []
        for tool in tools where !tool.hasPrefix("propose_") && tool != "create_document" {
            let label = ChatState.looked(tool, for: type)
            if !out.contains(label) { out.append(label) }
        }
        return out
    }
}

