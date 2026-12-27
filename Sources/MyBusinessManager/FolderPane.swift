// The folders of a page (Documents, Images, Meeting Minutes): "All …" at the top, then the tree. A folder shows
// its buttons under the mouse: a folder inside it, its name and notes, delete. Things can be dropped on a folder.
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MyBusinessManagerCore

struct FolderPane: View {
    @Environment(\.palette) private var p
    let allLabel: String
    let allCount: Int
    let folders: [Folder]
    /// how many things are filed in each folder
    let counts: [Int: Int]
    /// the folder shown; nil = everything
    @Binding var selection: Int?
    let newFolder: (Int?) -> Void
    let edit: (Folder) -> Void
    let delete: (Folder) -> Void
    /// what may be dropped on a folder: this kind of thing, from this resource (`DragTag`)
    var takes: (kind: String, resource: Int)?
    /// things dragged onto a folder (their numbers), or onto "All" (nil = out of every folder)
    var dropped: (([Int], Int?) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            GroupLabel("Folders").padding(.horizontal, 10).padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    row(nil, allLabel, allCount, depth: 0, symbol: "tray.full")
                    ForEach(FolderTree.rows(folders), id: \.folder.id) { item in
                        row(item.folder, item.folder.name, counts[item.folder.id] ?? 0, depth: item.depth, symbol: "folder")
                    }
                }
            }
            Button { newFolder(nil) } label: { Label("New folder", systemImage: "plus").frame(maxWidth: .infinity) }.buttonStyle(.app).padding(.horizontal, 4).padding(.top, 6)
        }
        .padding(.horizontal, 6).padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass()
    }

    private func row(_ folder: Folder?, _ name: String, _ count: Int, depth: Int, symbol: String) -> some View {
        FolderRow(folder: folder, name: name, count: count, depth: depth, symbol: symbol, chosen: selection == folder?.id,
                  choose: { selection = folder?.id }, newFolder: newFolder, edit: edit, delete: delete, takes: takes, dropped: dropped)
    }
}

private struct FolderRow: View {
    @Environment(\.palette) private var p
    let folder: Folder?
    let name: String
    let count: Int
    let depth: Int
    let symbol: String
    let chosen: Bool
    let choose: () -> Void
    let newFolder: (Int?) -> Void
    let edit: (Folder) -> Void
    let delete: (Folder) -> Void
    let takes: (kind: String, resource: Int)?
    let dropped: (([Int], Int?) -> Void)?
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 2) {
            Button(action: choose) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: Z(12))).frame(width: Z(18)).foregroundStyle(chosen ? p.onSelection : p.muted)
                    Text(name).fontWeight(chosen ? .semibold : .regular).lineLimit(1).foregroundStyle(chosen ? p.onSelection : p.text)
                    Spacer(minLength: 4)
                    if !(hovering && folder != nil) { Text("\(count)").font(.system(size: Z(12))).foregroundStyle(p.muted) }
                }
                .padding(.leading, CGFloat(depth) * 16 + 10).padding(.trailing, 6).frame(height: Z(30))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if hovering, let folder {
                IconButton(symbol: "folder.badge.plus", label: "New folder inside \(folder.name)") { newFolder(folder.id) }
                IconButton(symbol: "pencil", label: "Rename \(folder.name), or edit its notes") { edit(folder) }
                IconButton(symbol: "trash", label: "Delete \(folder.name)", danger: true) { delete(folder) }
            }
        }
        .background(targeted ? p.accent.opacity(0.30) : (chosen ? p.selection : (hovering ? p.hover : .clear)), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering = $0 }
        .help(folder?.notes ?? "")
        .dropDestination(for: String.self) { items, _ in
            // (only what was dragged from this page of this resource: a picture's number is not a document's,
            // and words dragged in from another program are not a number at all)
            guard let dropped, let takes else { return false }
            let ids = DragTag.numbers(in: items, kind: takes.kind, resource: takes.resource)
            guard !ids.isEmpty else { return false }
            dropped(ids, folder?.id)
            return true
        } isTargeted: { targeted = $0 && dropped != nil }
    }
}

/// The sheet for a folder's name and notes: a new one, or one being changed.
struct FolderSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let heading: String
    let folder: Folder?
    /// gets the name and the notes; gives back what went wrong, or nil
    let save: (String, String) -> String?
    @State private var name = ""
    @State private var notes = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        SheetBox(title: heading) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Folder name").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                TextField("Folder name", text: $name).fieldBox().focused($focused).onSubmit(go)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Notes (optional)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                TextEditor(text: $notes).font(.system(size: Z(13))).scrollContentBackground(.hidden).padding(6).frame(height: Z(80))
                    .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(folder == nil ? "Create" : "Save", action: go).buttonStyle(.appPrimary).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { name = folder?.name ?? ""; notes = folder?.notes ?? ""; focused = true }
    }

    private func go() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        problem = save(name, notes)
        if problem == nil { session.sheet = nil }
    }
}

/// A label over a box in a form.
struct Labeled<Content: View>: View {
    @Environment(\.palette) private var p
    let label: String
    @ViewBuilder var content: Content
    init(_ label: String, @ViewBuilder content: () -> Content) { self.label = label; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            content
        }
    }
}

/// Choosing one of a few things in a form: a box showing the choice, and a list under it when pressed. It is drawn
/// by the app itself, so its words are always in the app's own colours (the Mac's own menu button drew white words
/// on a light sheet when the Mac itself was in dark mode).
struct ChoiceMenu<Value: Hashable>: View {
    @Environment(\.palette) private var p
    let choices: [(value: Value, label: String, depth: Int)]
    @Binding var selection: Value
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 6) {
                Text(choices.first { $0.value == selection }?.label ?? "Choose…").lineLimit(1).truncationMode(.middle).foregroundStyle(p.text)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: Z(10), weight: .semibold)).foregroundStyle(p.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                        Button { selection = choice.value; showing = false } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark").font(.system(size: Z(10), weight: .bold)).opacity(choice.value == selection ? 1 : 0)
                                Text(choice.label).lineLimit(1)
                                Spacer(minLength: 12)
                            }
                            .padding(.leading, CGFloat(choice.depth) * 14 + 8).padding(.trailing, 10).padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            .frame(minWidth: Z(220), maxHeight: Z(320))
        }
    }
}

/// Choosing a folder in a form: "In no folder", then the tree.
struct FolderPicker: View {
    let folders: [Folder]
    @Binding var selection: Int?
    var none = "In no folder"
    var body: some View {
        ChoiceMenu(choices: [(value: Int?.none, label: none, depth: 0)] + FolderTree.rows(folders).map { (value: Int?.some($0.folder.id), label: $0.folder.name, depth: $0.depth + 1) },
                   selection: $selection)
    }
}

/// A box for several lines of text in a form. `bullets`: Tab and Return work as in the web version's minutes box
/// (Tab indents three spaces, Return after a "- " line starts the next point).
struct NotesBox: View {
    @Environment(\.palette) private var p
    @Binding var text: String
    var height: CGFloat = 70
    var mono = false
    var bullets = false
    /// for a secret: kept letter for letter as typed (the Mac's own box "corrects" quotes, dashes and spelling)
    var exact = false
    var body: some View {
        Group {
            if bullets || exact {
                BulletTextBox(text: $text, ink: NSColor(p.text), caret: NSColor(p.accent), exact: exact).padding(.horizontal, 6).padding(.vertical, 8)
            } else {
                TextEditor(text: $text).font(.system(size: Z(13), design: mono ? .monospaced : .default)).scrollContentBackground(.hidden).padding(6)
            }
        }
        .frame(minHeight: Z(height))
        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
    }
}

/// The Mac's own text view, with Tab, Shift-Tab and Return handled by `BulletKeys`.
struct BulletTextBox: NSViewRepresentable {
    @Binding var text: String
    var ink: NSColor
    var caret: NSColor
    /// A box for a secret: nothing the Mac would change by itself is on (curly quotes, long dashes, text
    /// replacements, spelling correction, smart copy and paste, links), nothing is checked for spelling, and
    /// Tab and Return are just Tab and Return. A password typed as it's--"ok" was kept with curly quotes and a
    /// long dash by the Mac's own text box.
    var exact = false

    func makeCoordinator() -> Keys { Keys(text: $text, exact: exact) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .monospacedSystemFont(ofSize: Z(13), weight: .regular)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        if exact { BulletTextBox.makeExact(view) }
        view.textContainerInset = NSSize(width: 0, height: 0)
        view.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != text { view.string = text }
        view.textColor = ink
        view.insertionPointColor = caret
    }

    /// Switches off everything by which the Mac changes or sends off what is typed.
    static func makeExact(_ view: NSTextView) {
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isAutomaticTextCompletionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.smartInsertDeleteEnabled = false
    }

    final class Keys: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        let exact: Bool
        init(text: Binding<String>, exact: Bool = false) { self.text = text; self.exact = exact }

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView, text.wrappedValue != view.string { text.wrappedValue = view.string }
        }

        /// Puts the changed words in as one step that Undo takes back, and the caret where it belongs.
        private func put(_ result: (text: String, caret: Int), into view: NSTextView) {
            let whole = NSRange(location: 0, length: (view.string as NSString).length)
            guard result.text != view.string else { return }
            if view.shouldChangeText(in: whole, replacementString: result.text) {
                view.textStorage?.replaceCharacters(in: whole, with: result.text)
                view.didChangeText()
            }
            view.setSelectedRange(NSRange(location: min(result.caret, (view.string as NSString).length), length: 0))
        }

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            if exact { return false }
            switch command {
            case #selector(NSResponder.insertTab(_:)): put(BulletKeys.tab(view.string, selection: view.selectedRange(), shift: false), into: view); return true
            case #selector(NSResponder.insertBacktab(_:)): put(BulletKeys.tab(view.string, selection: view.selectedRange(), shift: true), into: view); return true
            case #selector(NSResponder.insertNewline(_:)):
                guard let result = BulletKeys.enter(view.string, selection: view.selectedRange()) else { return false }
                put(result, into: view)
                return true
            default: return false
            }
        }
    }
}

/// The small pictures of the Images page, read and (the first time) made away from the main thread. One that
/// was read is kept for as long as the app has room for it; one that could not be made is remembered, so that
/// it is not tried again every time the page is drawn (and the picture itself, perhaps a very large one, is
/// never loaded whole to stand in for it).
@MainActor
enum Thumbs {
    private static let kept = NSCache<NSString, NSImage>()
    private static var failed = Set<String>()

    static func image(of picture: PictureEntry, in files: ResourceStore) async -> NSImage? {
        let key = files.url(picture.filePath).path + "|\(picture.byteSize)"
        if let image = kept.object(forKey: key as NSString) { return image }
        if failed.contains(key) { return nil }
        let image = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let url = files.thumbnailThere(of: picture) ?? files.makeThumbnail(of: picture) else { return nil }
            return NSImage(contentsOf: url)
        }.value
        if let image { kept.setObject(image, forKey: key as NSString) } else { failed.insert(key) }
        return image
    }
}

enum Files {
    /// Whether a file of the data folder is still there; when it is not, that is said. `what` is the name the
    /// person knows it by.
    @MainActor
    static func isThere(_ url: URL, _ what: String, _ model: AppModel) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return true }
        model.say("The file of \"\(what)\" is no longer in the data folder (\(url.lastPathComponent)). Its entry is still listed: put the file back where it was, or delete the entry.", isError: true)
        return false
    }

    /// "1.2 MB"
    static func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }

    @MainActor
    static func choose(pictures: Bool = false, many: Bool = true) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = many
        if pictures { panel.allowedContentTypes = [.image] }
        panel.prompt = "Add"
        return panel.runModal() == .OK ? panel.urls : []
    }

    /// Asks where to save and writes the bytes there. False when the person cancelled or it failed.
    @MainActor @discardableResult
    static func save(_ data: Data, as name: String) -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return (try? data.write(to: url)) != nil
    }

    /// Asks where to save a copy of a file. What went wrong is handed to `problem`; a file that was at the
    /// chosen place is only replaced once the copy is whole (`AtomicFile.copy`).
    @MainActor @discardableResult
    static func saveCopy(of file: URL, as name: String, problem: (String) -> Void) -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do { try AtomicFile.copy(file, to: url); return true } catch { problem("\(error)"); return false }
    }

    /// A symbol for a file by its ending.
    static func symbol(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "bmp": return "photo"
        case "xls", "xlsx", "csv", "numbers": return "tablecells"
        case "doc", "docx", "pages", "rtf": return "doc.text"
        case "txt", "md": return "text.alignleft"
        case "zip": return "doc.zipper"
        default: return "doc"
        }
    }
}
