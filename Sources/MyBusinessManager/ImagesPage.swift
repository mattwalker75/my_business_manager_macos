// Images: a picture library. Folders on the left, small pictures of the chosen folder on the right. A click looks
// at a picture full size; a picture can be dragged onto a folder to file it there (that saves at once, without
// asking), and its name, tags and notes are changed in a sheet.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

@MainActor
final class ImagesState: ObservableObject {
    @Published var pictures: [PictureEntry] = []
    @Published var folders: [Folder] = []
    @Published var folder: Int?
    @Published var filter = ""
    @Published var preview: URL?

    func load(_ files: ResourceStore) throws {
        folders = try files.folders(.images)
        pictures = try files.pictures()
        if let f = folder, !folders.contains(where: { $0.id == f }) { folder = nil }
    }

    var counts: [Int: Int] {
        var out: [Int: Int] = [:]
        for pic in pictures { if let f = pic.folderID { out[f, default: 0] += 1 } }
        return out
    }

    var shown: [PictureEntry] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return pictures.filter { pic in
            (folder == nil || pic.folderID == folder)
                && (q.isEmpty || pic.title.lowercased().contains(q) || pic.originalFilename.lowercased().contains(q)
                    || pic.tags.contains { $0.lowercased().contains(q) } || (pic.notes ?? "").lowercased().contains(q))
        }
    }
}

struct ImagesPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @StateObject private var state = ImagesState()

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Images", subtitle: state.pictures.count == 1 ? "1 picture" : "\(state.pictures.count) pictures") {
                BringInButton(picturesOnly: true) { add($0) }
                Button { upload() } label: { Label("Add pictures", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 16) {
                FolderPane(allLabel: "All pictures", allCount: state.pictures.count, folders: state.folders, counts: state.counts, selection: $state.folder,
                           newFolder: { parent in folderSheet(nil, parent: parent) }, edit: { folderSheet($0, parent: $0.parentID) }, delete: deleteFolder,
                           takes: ("picture", resource.id), dropped: { ids, folder in change { try $0.movePictures(ids, to: folder) } })
                    .frame(width: Z(250))
                gallery
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear { reload(); follow(session.errand) }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .quickLookPreview($state.preview)
    }

    /// A link from the assistant or Search names one thing here ("focus|12"): show it.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("focus|"), let id = Int(errand.dropFirst(6)) else { return }
        session.errand = nil
        guard let picture = state.pictures.first(where: { $0.id == id }) else { return }
        // its folder is opened and the list narrowed to it
        state.folder = picture.folderID
        state.filter = picture.title.isEmpty ? picture.originalFilename : picture.title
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

    private var gallery: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Filter pictures", text: $state.filter).fieldBox().frame(maxWidth: Z(280))
                Spacer()
                Text("Drag a picture onto a folder to file it there.").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            if state.pictures.isEmpty {
                EmptyHint(symbol: "photo", title: "No pictures yet", detail: "Use Add pictures, or drop pictures here. More ways takes one from the clipboard, from a folder, or from an iPhone's camera. Each one is copied into your data folder.")
            } else if state.shown.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "Nothing here", detail: state.filter.isEmpty ? "This folder is empty. Drag pictures onto it." : "No picture matches the filter.")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Z(150), maximum: Z(200)), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(state.shown) { pic in
                            if let files {
                                PictureTile(picture: pic, dragTag: DragTag.text("picture", resource: resource.id, id: pic.id), files: files, folders: state.folders,
                                            look: { if Files.isThere(files.url(pic.filePath), pic.title, model) { state.preview = files.url(pic.filePath) } },
                                            reveal: { if Files.isThere(files.url(pic.filePath), pic.title, model) { NSWorkspace.shared.activateFileViewerSelecting([files.url(pic.filePath)]) } },
                                            copy: { if Files.isThere(files.url(pic.filePath), pic.title, model) { Files.saveCopy(of: files.url(pic.filePath), as: pic.originalFilename) { model.say($0, isError: true) } } },
                                            move: { folder in change { try $0.movePictures([pic.id], to: folder) } },
                                            edit: { editSheet(pic) }, delete: { delete(pic) })
                            }
                        }
                    }
                    .padding(4) // room for a tile's edge when the mouse is over it
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
        .dropDestination(for: URL.self) { urls, _ in
            let fileURLs = urls.filter(\.isFileURL)
            guard !fileURLs.isEmpty else { return false }
            add(fileURLs)
            return true
        }
    }

    private func upload() {
        let picked = Files.choose(pictures: true)
        guard !picked.isEmpty else { return }
        if picked.count == 1, let one = picked.first { addSheet(one) } else { add(picked) }
    }

    /// Several pictures at once go into the folder shown, under their own names.
    private func add(_ urls: [URL]) {
        if urls.count == 1, let one = urls.first { addSheet(one); return }
        guard let files else { return }
        var added = 0, problems: [String] = []
        for url in urls {
            do { try files.addPicture(from: url, folder: state.folder); added += 1 } catch { problems.append("\(error)") }
        }
        reload()
        model.saved(in: resource)
        let said = SeveralAdded.words(added: added, noun: "picture", problems: problems)
        model.say(said.words, isError: said.isError)
    }

    private func addSheet(_ url: URL) {
        guard let files else { return }
        guard ResourceStore.isReadablePicture(url) else { model.say("\"\(url.lastPathComponent)\" isn't a picture the app can read.", isError: true); return }
        session.sheet = .panel(Panel(PictureSheet(heading: "Add a picture", fileName: url.lastPathComponent, folders: state.folders, title: "", folder: state.folder, tags: "", notes: "", button: "Add") { title, folder, tags, notes in
            do {
                try files.addPicture(from: url, folder: folder, title: title, tags: Tags.parse(tags), notes: notes)
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func editSheet(_ pic: PictureEntry) {
        guard let files else { return }
        session.sheet = .panel(Panel(PictureSheet(heading: "Edit picture", fileName: pic.originalFilename, folders: state.folders, title: pic.title == pic.originalFilename ? "" : pic.title,
                                                  folder: pic.folderID, tags: pic.tags.joined(separator: ", "), notes: pic.notes ?? "", button: "Save") { title, folder, tags, notes in
            guard Confirm.ask("Save changes?", message: "Save changes to \"\(title.trimmingCharacters(in: .whitespaces).isEmpty ? pic.originalFilename : title)\"?") else { return "" }
            do {
                try files.updatePicture(id: pic.id, title: title, notes: notes, folder: folder, tags: Tags.parse(tags))
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func delete(_ pic: PictureEntry) {
        guard Confirm.ask("Delete picture?", message: "\"\(pic.title)\" is taken out of the library and its file is moved to the Trash.", button: "Delete", danger: true) else { return }
        change { try $0.deletePictures([pic.id]) }
    }

    private func folderSheet(_ folder: Folder?, parent: Int?) {
        guard let files else { return }
        let heading = folder == nil ? (parent == nil ? "New folder" : "New folder in \"\(FolderTree.path(of: parent, in: state.folders))\"") : "Folder"
        session.sheet = .panel(Panel(FolderSheet(heading: heading, folder: folder) { name, notes in
            do {
                if let folder {
                    guard Confirm.ask("Save changes?", message: "Save changes to folder \"\(name.trimmingCharacters(in: .whitespaces))\"?") else { return "" }
                    try files.updateFolder(.images, id: folder.id, name: name, notes: notes)
                } else {
                    state.folder = try files.createFolder(.images, name: name, parent: parent, notes: notes).id
                }
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func deleteFolder(_ folder: Folder) {
        guard Confirm.ask("Delete folder?", message: "Delete folder \"\(folder.name)\"? It must be empty: no folders or pictures in it.", button: "Delete", danger: true) else { return }
        change { try $0.deleteFolder(.images, id: folder.id, holdsThings: state.pictures.contains { $0.folderID == folder.id }) }
    }
}

private struct PictureTile: View {
    @Environment(\.palette) private var p
    let picture: PictureEntry
    /// what a drag of this picture carries (`DragTag`)
    let dragTag: String
    let files: ResourceStore
    let folders: [Folder]
    let look: () -> Void
    let reveal: () -> Void
    let copy: () -> Void
    let move: (Int?) -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var image: NSImage?
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: look) {
            VStack(alignment: .leading, spacing: 6) {
                // The picture is laid OVER a box of the tile's own size, so a wide picture can't make its tile wider
                // than its place in the grid (it did: tiles ran into each other and the first was cut off on the left).
                p.field
                    .frame(height: Z(118)).frame(maxWidth: .infinity)
                    .overlay {
                        if let image { Image(nsImage: image).resizable().scaledToFill() } else { Image(systemName: "photo").font(.system(size: Z(26), weight: .light)).foregroundStyle(p.muted) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(picture.title).font(.system(size: Z(13), weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(picture.tags.isEmpty ? Files.size(picture.byteSize) : picture.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1)
            }
            .padding(8)
            .background(p.tile, in: shape)
            .overlay(shape.strokeBorder(hovering ? p.accent : p.panelEdge, lineWidth: hovering ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(picture.notes ?? picture.originalFilename)
        .draggable(dragTag)
        .contextMenu {
            Button("Look", action: look)
            Button("Show in Finder", action: reveal)
            Button("Save a Copy…", action: copy)
            Menu("Move to Folder") {
                Button("In no folder") { move(nil) }
                ForEach(FolderTree.rows(folders), id: \.folder.id) { item in
                    Button(String(repeating: "    ", count: item.depth) + item.folder.name) { move(item.folder.id) }
                }
            }
            Divider()
            Button("Edit…", action: edit)
            Button("Delete…", role: .destructive, action: delete)
        }
        .task(id: picture.filePath) { image = await Thumbs.image(of: picture, in: files) }
        .accessibilityLabel("PictureEntry: \(picture.title)")
    }
}

/// The form for a picture: its name, folder, tags and notes.
struct PictureSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let heading: String
    let fileName: String
    let folders: [Folder]
    @State var title: String
    @State var folder: Int?
    @State var tags: String
    @State var notes: String
    let button: String
    let save: (String, Int?, String, String) -> String?
    @State private var problem: String?

    var body: some View {
        SheetBox(title: heading) {
            Label(fileName, systemImage: "photo").foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
            Labeled("Name (optional)") { TextField(fileName, text: $title).fieldBox() }
            Labeled("Folder") { FolderPicker(folders: folders, selection: $folder) }
            Labeled("Tags, with commas between them") { TextField("logo, 2026", text: $tags).fieldBox() }
            Labeled("Notes (optional)") { NotesBox(text: $notes) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(button) {
                    problem = save(title, folder, tags, notes)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
    }
}
