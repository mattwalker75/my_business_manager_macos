// Documents: the page's folders on the left, the documents of the chosen folder on the right. A document is a
// file you add (it is copied into the data folder under its category); the list keeps its title, category, folder,
// tags and notes. Rows can be ticked to move or delete several at once.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

@MainActor
final class DocumentsState: ObservableObject {
    @Published var docs: [Doc] = []
    @Published var folders: [Folder] = []
    @Published var categories: [MyBusinessManagerCore.Category] = []
    /// the folder shown; nil = every document
    @Published var folder: Int?
    @Published var filter = ""
    @Published var ticked: Set<Int> = []
    @Published var preview: URL?

    func load(_ files: ResourceStore) throws {
        folders = try files.folders(.documents)
        categories = try files.categories(.documents)
        docs = try files.documents()
        if let f = folder, !folders.contains(where: { $0.id == f }) { folder = nil }
        ticked = ticked.intersection(docs.map(\.id))
    }

    var counts: [Int: Int] {
        var out: [Int: Int] = [:]
        for d in docs { if let f = d.folderID { out[f, default: 0] += 1 } }
        return out
    }

    var shown: [Doc] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return docs.filter { d in
            (folder == nil || d.folderID == folder)
                && (q.isEmpty || d.title.lowercased().contains(q) || d.originalFilename.lowercased().contains(q) || d.category.lowercased().contains(q)
                    || d.tags.contains { $0.lowercased().contains(q) } || (d.notes ?? "").lowercased().contains(q))
        }
    }

    /// The categories a document can be given: those turned on, and the one it already has.
    /// (`current` also when it is no longer in the list at all: a category of your own that was deleted.)
    func choices(keeping current: String? = nil) -> [String] {
        var names = categories.filter { $0.enabled || $0.name == current }.map(\.name)
        if let current, !current.isEmpty, !names.contains(current) { names.append(current) }
        return names
    }
}

struct DocumentsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @StateObject private var state = DocumentsState()

    private var files: ResourceStore? { model.files(of: resource) }
    /// In a narrow window (or with the menu open in a small one) the size and the day added are left out of the
    /// rows, so a document's name always has room.
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Documents", subtitle: state.docs.count == 1 ? "1 document" : "\(state.docs.count) documents") {
                let past = state.docs.filter { $0.isPastKeeping() }.count
                Button { whatCanGo() } label: { Label(past > 0 ? "What can go (\(past))" : "What can go", systemImage: "tray.and.arrow.up") }.buttonStyle(.app).disabled(state.docs.isEmpty)
                    .help("Documents whose keep-until day has passed. Nothing is deleted until you choose it there.")
                Button { exportCSV() } label: { Label("Export CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(state.docs.isEmpty)
                BringInButton(picturesOnly: false) { addDropped($0) }
                Button { upload() } label: { Label("Add document", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 16) {
                FolderPane(allLabel: "All documents", allCount: state.docs.count, folders: state.folders, counts: state.counts, selection: $state.folder,
                           newFolder: { parent in folderSheet(nil, parent: parent) }, edit: { folderSheet($0, parent: $0.parentID) }, delete: deleteFolder,
                           takes: ("document", resource.id), dropped: { ids, folder in change { try $0.moveDocuments(ids, to: folder) } })
                    .frame(width: compact ? Z(220) : Z(250))
                list
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            reload()
            if session.errand == "new" { session.errand = nil; upload() }
            follow(session.errand)
        }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .quickLookPreview($state.preview)
    }

    /// A link from the assistant or Search names one thing here ("focus|12"): show it.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("focus|"), let id = Int(errand.dropFirst(6)) else { return }
        session.errand = nil
        guard let doc = state.docs.first(where: { $0.id == id }) else { return }
        // its folder is opened and the document is ticked, so it stands out
        state.folder = doc.folderID
        state.filter = ""
        state.ticked = [id]
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files) } catch { model.say("\(error)", isError: true) }
    }

    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do {
            try work(files)
            try state.load(files)
            model.saved(in: resource)
        } catch {
            model.say("\(error)", isError: true)
            // (some of several may have gone before one failed: the page shows what is there now)
            try? state.load(files)
            model.saved(in: resource)
        }
    }

    // MARK: the list

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Filter documents", text: $state.filter).fieldBox().frame(maxWidth: Z(280))
                Spacer()
                if !state.ticked.isEmpty {
                    Text("\(state.ticked.count) chosen").foregroundStyle(p.muted)
                    Menu("Move to folder…") {
                        Button("In no folder") { move(Array(state.ticked), to: nil) }
                        ForEach(FolderTree.rows(state.folders), id: \.folder.id) { item in
                            Button(String(repeating: "    ", count: item.depth) + item.folder.name) { move(Array(state.ticked), to: item.folder.id) }
                        }
                    }
                    .fixedSize()
                    Button { deleteTicked() } label: { Label("Delete", systemImage: "trash") }.buttonStyle(.appDanger)
                    Button("Clear") { state.ticked = [] }.buttonStyle(.app)
                }
            }
            if state.docs.isEmpty {
                EmptyHint(symbol: "folder", title: "No documents yet", detail: "Use Add document, or drop files here. Each file is copied into your data folder under its category.")
            } else if state.shown.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "Nothing here", detail: state.filter.isEmpty ? "This folder is empty. Drop files on it, or use Add document." : "No document matches the filter.")
            } else {
                heading
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(state.shown) { doc in
                            DocRow(doc: doc, dragTag: DragTag.text("document", resource: resource.id, id: doc.id), folders: state.folders, showFolder: state.folder == nil, compact: compact, ticked: state.ticked.contains(doc.id),
                                   tick: { if state.ticked.contains(doc.id) { state.ticked.remove(doc.id) } else { state.ticked.insert(doc.id) } },
                                   look: { look(doc) }, reveal: { reveal(doc) }, open: { open(doc) }, copy: { saveCopy(doc) },
                                   edit: { editSheet(doc) }, delete: { delete(doc) })
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
        .dropDestination(for: URL.self) { urls, _ in
            let fileURLs = urls.filter(\.isFileURL)
            guard !fileURLs.isEmpty else { return false }
            addDropped(fileURLs)
            return true
        }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: Z(22))
            Text("DOCUMENT").frame(maxWidth: .infinity, alignment: .leading)
            Text("CATEGORY").frame(width: compact ? Z(130) : Z(150), alignment: .leading)
            if !compact {
                Text("SIZE").frame(width: Z(70), alignment: .trailing)
                Text("ADDED").frame(width: Z(90), alignment: .leading)
            }
            Color.clear.frame(width: Z(118))
        }
        .font(.system(size: Z(11), weight: .semibold)).tracking(0.5).foregroundStyle(p.muted)
        .frame(height: Z(16)) // (the empty places would otherwise take all the height they are offered)
        .padding(.horizontal, 8).padding(.top, 4)
    }

    // MARK: what the buttons do

    /// The document's file, when it is still in the data folder; when it is not, that is said (Look, Open and
    /// Show in Finder used to do nothing at all, without a word).
    private func file(_ doc: Doc) -> URL? {
        guard let files else { return nil }
        let url = files.url(doc.filePath)
        return Files.isThere(url, doc.title, model) ? url : nil
    }
    private func look(_ doc: Doc) { if let url = file(doc) { state.preview = url } }
    private func reveal(_ doc: Doc) { if let url = file(doc) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    private func open(_ doc: Doc) { if let url = file(doc) { NSWorkspace.shared.open(url) } }
    private func saveCopy(_ doc: Doc) { if let url = file(doc) { Files.saveCopy(of: url, as: doc.originalFilename) { model.say($0, isError: true) } } }

    private func exportCSV() {
        guard let files else { return }
        do { if Files.save(try files.documentsCSV(), as: "documents.csv") { model.say("The list of documents was saved") } } catch { model.say("\(error)", isError: true) }
    }

    private func upload() {
        let picked = Files.choose()
        guard let first = picked.first else { return }
        if picked.count == 1 { addSheet(first) } else { addDropped(picked) }
    }

    /// Several files at once go in with the category "General" (or the first one turned on) and the folder shown.
    private func addDropped(_ urls: [URL]) {
        if urls.count == 1, let one = urls.first { addSheet(one); return }
        guard let files else { return }
        let category = state.choices().contains("General") ? "General" : (state.choices().first ?? "General")
        var added = 0, problems: [String] = []
        for url in urls {
            do { try files.addDocument(from: url, category: category, folder: state.folder); added += 1 } catch { problems.append("\(error)") }
        }
        reload()
        model.saved(in: resource)
        let said = SeveralAdded.words(added: added, noun: "document", tail: " under \(category)", problems: problems)
        model.say(said.words, isError: said.isError)
    }

    private func addSheet(_ url: URL) {
        guard let files else { return }
        let categories = state.choices()
        session.sheet = .panel(Panel(DocSheet(heading: "Add a document", fileName: url.lastPathComponent, folders: state.folders, categories: categories,
                                              title: "", category: categories.contains("General") ? "General" : (categories.first ?? ""), folder: state.folder, tags: "", notes: "", button: "Add") { title, category, folder, tags, notes in
            do {
                try files.addDocument(from: url, category: category, folder: folder, title: title, tags: Tags.parse(tags), notes: notes)
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func editSheet(_ doc: Doc) {
        guard let files else { return }
        session.sheet = .panel(Panel(DocSheet(heading: "Edit document", fileName: doc.originalFilename, folders: state.folders, categories: state.choices(keeping: doc.category),
                                              title: doc.title, category: doc.category, folder: doc.folderID, tags: doc.tags.joined(separator: ", "), notes: doc.notes ?? "", keepUntil: doc.keepUntil ?? "", button: "Save") { title, category, folder, tags, notes in
            let shownTitle = title.trimmingCharacters(in: .whitespaces)
            guard Confirm.ask("Save changes?", message: "Save changes to \"\(shownTitle.isEmpty ? doc.originalFilename : shownTitle)\"?") else { return "" }
            do {
                try files.updateDocument(id: doc.id, title: title, notes: notes, category: category, folder: folder, tags: Tags.parse(tags))
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        } keep: { until in
            do { try files.setKeepUntil(documentID: doc.id, until); try state.load(files); model.saved(in: resource); return nil } catch { return "\(error)" }
        }))
    }

    /// The documents whose keep-until day has passed, to go through and delete the ones that may really go.
    private func whatCanGo() {
        guard let files else { return }
        session.sheet = .panel(Panel(KeepSheet(files: files) {
            try? state.load(files)
            model.saved(in: resource)
        }))
    }

    private func move(_ ids: [Int], to folder: Int?) {
        guard Confirm.ask("Move documents?", message: "Move \(ids.count) document\(ids.count == 1 ? "" : "s") to \(folder == nil ? "no folder" : "\"\(FolderTree.path(of: folder, in: state.folders))\"")?", button: "Move") else { return }
        change { try $0.moveDocuments(ids, to: folder) }
        state.ticked = []
    }

    private func delete(_ doc: Doc) {
        guard Confirm.ask("Delete document?", message: "\"\(doc.originalFilename)\" is taken out of the list and its file is moved to the Trash.", button: "Delete", danger: true) else { return }
        change { try $0.deleteDocuments([doc.id]) }
    }

    private func deleteTicked() {
        guard let files else { return }
        let ids = Array(state.ticked)
        session.sheet = .ask(Ask(title: "Delete \(ids.count) document\(ids.count == 1 ? "" : "s")?", message: "They are taken out of the list and their files are moved to the Trash.", button: "Delete all", danger: true, mustType: "delete") { _ in
            do {
                try files.deleteDocuments(ids)
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch {
                // (the ones that could go are gone: the list shows what is left, and the ticks stay on those)
                try? state.load(files)
                state.ticked.formIntersection(Set(state.docs.map(\.id)))
                model.saved(in: resource)
                return "\(error)"
            }
        })
    }

    private func folderSheet(_ folder: Folder?, parent: Int?) {
        guard let files else { return }
        let heading = folder == nil ? (parent == nil ? "New folder" : "New folder in \"\(FolderTree.path(of: parent, in: state.folders))\"") : "Folder"
        session.sheet = .panel(Panel(FolderSheet(heading: heading, folder: folder) { name, notes in
            do {
                if let folder {
                    guard Confirm.ask("Save changes?", message: "Save changes to folder \"\(name.trimmingCharacters(in: .whitespaces))\"?") else { return "" }
                    try files.updateFolder(.documents, id: folder.id, name: name, notes: notes)
                } else {
                    state.folder = try files.createFolder(.documents, name: name, parent: parent, notes: notes).id
                }
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func deleteFolder(_ folder: Folder) {
        guard Confirm.ask("Delete folder?", message: "Delete folder \"\(folder.name)\"? It must be empty: no folders or documents in it.", button: "Delete", danger: true) else { return }
        change { try $0.deleteFolder(.documents, id: folder.id, holdsThings: state.docs.contains { $0.folderID == folder.id }) }
    }
}

private struct DocRow: View {
    @Environment(\.palette) private var p
    let doc: Doc
    /// what a drag of this row carries (`DragTag`)
    let dragTag: String
    let folders: [Folder]
    let showFolder: Bool
    let compact: Bool
    let ticked: Bool
    let tick: () -> Void
    let look: () -> Void
    let reveal: () -> Void
    let open: () -> Void
    let copy: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: tick) {
                Image(systemName: ticked ? "checkmark.square.fill" : "square").font(.system(size: Z(15))).foregroundStyle(ticked ? p.accent : p.muted)
                    .frame(width: Z(22), height: Z(22)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(ticked ? "Chosen: \(doc.title)" : "Choose \(doc.title)")
            HStack(spacing: 10) {
                Image(systemName: Files.symbol(for: doc.originalFilename)).font(.system(size: Z(17), weight: .light)).foregroundStyle(p.accentText).frame(width: Z(22))
                VStack(alignment: .leading, spacing: 1) {
                    Text(doc.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    let under = [doc.title != doc.originalFilename ? doc.originalFilename : "",
                                 showFolder && doc.folderID != nil ? "in \(FolderTree.path(of: doc.folderID, in: folders))" : "",
                                 doc.tags.map { "#\($0)" }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "   ")
                    if !under.isEmpty { Text(under).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).truncationMode(.tail) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Chip(text: doc.category.replacingOccurrences(of: "_", with: " ")).frame(width: compact ? Z(130) : Z(150), alignment: .leading)
            if !compact {
                Text(Files.size(doc.byteSize)).font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(70), alignment: .trailing)
                Text(Says.day(doc.createdAt)).font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(90), alignment: .leading)
            }
            HStack(spacing: 2) {
                IconButton(symbol: "eye", label: "Look at \(doc.title)", action: look)
                IconButton(symbol: "folder", label: "Show \(doc.title) in the Finder", action: reveal)
                IconButton(symbol: "pencil", label: "Edit \(doc.title)", action: edit)
                IconButton(symbol: "trash", label: "Delete \(doc.title)", danger: true, action: delete)
            }
            .frame(width: Z(118), alignment: .trailing)
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: look)
        .help([doc.notes ?? "", compact ? "\(Files.size(doc.byteSize)), added \(Says.day(doc.createdAt).lowercased())" : ""].filter { !$0.isEmpty }.joined(separator: "\n"))
        .draggable(dragTag)
        .contextMenu {
            Button("Look", action: look)
            Button("Open", action: open)
            Button("Show in Finder", action: reveal)
            Button("Save a Copy…", action: copy)
            Divider()
            Button("Edit…", action: edit)
            Button("Delete…", role: .destructive, action: delete)
        }
    }
}

/// The form for a document: its title, folder, category, tags and notes (adding one, or changing one).
struct DocSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let heading: String
    let fileName: String
    let folders: [Folder]
    let categories: [String]
    @State var title: String
    @State var category: String
    @State var folder: Int?
    @State var tags: String
    @State var notes: String
    /// how long it is kept: a day, "forever" or "" (shown only when `keep` is given: a document being edited)
    @State var keepUntil = ""
    let button: String
    /// gives back what went wrong; nil = done; "" = the person said no, stay
    let save: (String, String, Int?, String, String) -> String?
    /// saves how long it is kept, after the rest
    var keep: ((String) -> String?)?
    @State private var problem: String?

    var body: some View {
        SheetBox(title: heading) {
            Label(fileName, systemImage: Files.symbol(for: fileName)).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
            Labeled("Title (optional)") { TextField(fileName, text: $title).fieldBox() }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Folder") { FolderPicker(folders: folders, selection: $folder).frame(maxWidth: .infinity, alignment: .leading) }
                Labeled("Category") {
                    ChoiceMenu(choices: categories.map { (value: $0, label: $0.replacingOccurrences(of: "_", with: " "), depth: 0) }, selection: $category)
                }
            }
            Labeled("Tags, with commas between them") { TextField("lease, 2026", text: $tags).fieldBox() }
            Labeled("Notes (optional)") { NotesBox(text: $notes) }
            if keep != nil {
                Labeled("Keep until (optional)") {
                    HStack(spacing: 8) {
                        if keepUntil == Retention.forever {
                            Label("Forever", systemImage: "infinity").padding(.horizontal, 10).padding(.vertical, 7)
                                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                            Button("A Day Instead") { keepUntil = "" }.buttonStyle(.appCompact)
                        } else {
                            DayField(day: $keepUntil, optional: true)
                            Button("Forever") { keepUntil = Retention.forever }.buttonStyle(.appCompact)
                            ForEach([3, 7], id: \.self) { years in
                                Button("\(years) Years") { keepUntil = "\(Calendar.current.component(.year, from: Clock.now()) + years)-12-31" }.buttonStyle(.appCompact)
                            }
                        }
                    }
                }
                .help("After that day the document is listed under What Can Go. Nothing is ever deleted by itself.")
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(button) {
                    problem = save(title, category, folder, tags, notes)
                    if problem == nil, let keep { problem = keep(keepUntil) }
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).disabled(category.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// "What can go": the documents whose keep-until day has passed, each with a tick; and the rule of thumb for
/// the ones that say nothing about keeping yet.
struct KeepSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let changed: () -> Void
    @State private var past: [Doc] = []
    @State private var unsaid = 0
    @State private var ticked: Set<Int> = []
    @State private var problem: String?
    @State private var said: String?

    var body: some View {
        SheetBox(title: "What can go", width: 680) {
            Text("These documents have a keep-until day that has passed. Tick the ones that may really go and delete them: their files are moved to the Trash, so nothing is lost at once. A document's day is set in its Edit sheet. Nothing is ever deleted by itself.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            if past.isEmpty {
                EmptyHint(symbol: "checkmark.circle", title: "Nothing has to go", detail: "No document is past its keep-until day.").frame(height: Z(150))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(past) { doc in
                            HStack(spacing: 10) {
                                Button { if ticked.contains(doc.id) { ticked.remove(doc.id) } else { ticked.insert(doc.id) } } label: {
                                    Image(systemName: ticked.contains(doc.id) ? "trash.square.fill" : "square").font(.system(size: Z(15)))
                                        .foregroundStyle(ticked.contains(doc.id) ? p.negative : p.muted).frame(width: Z(22), height: Z(22)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityLabel(ticked.contains(doc.id) ? "Will be deleted: \(doc.title)" : "Kept: \(doc.title)")
                                Image(systemName: Files.symbol(for: doc.originalFilename)).foregroundStyle(p.accentText).frame(width: Z(20))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(doc.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                                    Text(doc.category.replacingOccurrences(of: "_", with: " ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text("kept until \(Says.shortDay(doc.keepUntil))").font(.system(size: Z(12))).foregroundStyle(p.muted)
                            }
                            .padding(.vertical, 6)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(height: Z(260))
            }
            if unsaid > 0 {
                HStack(spacing: 8) {
                    Text("\(unsaid) document\(unsaid == 1 ? " says" : "s say") nothing about keeping yet.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    Button("Give Them the Usual Rule") { suggest() }.buttonStyle(.appCompact)
                        .help("Tax returns, statements and 1099 papers: seven years after their year. Formation papers, licences and minutes: forever. Anything else is left for you to say.")
                }
            }
            if let said { Text(said).font(.system(size: Z(12))).foregroundStyle(p.accentText) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button { delete() } label: { Label("Delete the \(ticked.count) Ticked…", systemImage: "trash") }.buttonStyle(.appDanger).disabled(ticked.isEmpty)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        past = (try? files.documentsPastKeeping()) ?? []
        unsaid = ((try? files.documents()) ?? []).filter { $0.keepUntil == nil }.count
        ticked.formIntersection(Set(past.map(\.id)))
    }
    private func suggest() {
        guard Confirm.ask("Give them the usual rule?", message: "Documents that say nothing about keeping get the usual rule for their category, where there is one. Each can be changed in its Edit sheet.", button: "Give the Rule") else { return }
        do { let n = try files.suggestKeepUntil(); said = n == 0 ? "None of them is of a kind with a usual rule." : "\(n) document\(n == 1 ? " was" : "s were") given a rule."; load(); changed() } catch { problem = "\(error)" }
    }
    private func delete() {
        guard Confirm.ask("Delete \(ticked.count) document\(ticked.count == 1 ? "" : "s")?", message: "They are taken out of the list and their files are moved to the Trash.", button: "Delete", danger: true) else { return }
        do { try files.deleteDocuments(Array(ticked)); problem = nil } catch { problem = "\(error)" }
        ticked = []
        load()
        changed()
    }
}

