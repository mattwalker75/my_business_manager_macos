// Notes: the list on the left (by month, with a filter box and tags to narrow it), the note on the right, read
// (Preview) or written (Edit). Save saves at once; Delete asks first, and so does leaving a note with unsaved words.
import SwiftUI
import AppKit
import MyBusinessManagerCore

/// What the Notes page of one window holds.
@MainActor
final class NotesState: ObservableObject {
    @Published var notes: [Note] = []
    @Published var selected: Note?
    @Published var title = ""
    @Published var tags = ""
    /// the note's words as Markdown: what the editor shows, and what Save writes
    @Published var text = ""
    @Published var filter = ""
    @Published var tag: String?
    /// the words as last read or saved, to tell whether anything was changed
    private var savedText = ""

    var dirty: Bool {
        guard let s = selected else { return false }
        return title != s.title || Tags.parse(tags) != s.tags || wordsChanged
    }

    /// Whether the words mean something other than what was last read or saved. (The editor writes Markdown its
    /// own way: a note only opened and looked at must not count as changed, so it is what the words MEAN that
    /// is compared.) The page asks several times for every key pressed, and reading a long note is not cheap:
    /// what was saved is read once, and the answer for the words as they are now is kept until they change.
    /// Before, every key in a 2,800-word note cost about a fifth of a second.
    private var wordsChanged: Bool {
        if text == savedText { return false }
        if let last = lastCompared, last.text == text, last.saved == savedText { return last.changed }
        if savedRead?.text != savedText { savedRead = (savedText, NoteMarkup.read(savedText)) }
        let changed = NoteMarkup.read(text) != savedRead!.doc
        lastCompared = (text, savedText, changed)
        return changed
    }
    private var savedRead: (text: String, doc: [NotePara])?
    private var lastCompared: (text: String, saved: String, changed: Bool)?

    var allTags: [String] {
        var seen: [String: String] = [:]
        for n in notes { for t in n.tags where seen[t.lowercased()] == nil { seen[t.lowercased()] = t } }
        return seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var shown: [Note] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return notes.filter { n in
            (tag == nil || n.tags.contains { $0.lowercased() == tag!.lowercased() })
                && (q.isEmpty || n.title.lowercased().contains(q) || n.tags.contains { $0.lowercased().contains(q) })
        }
    }

    /// The notes shown, month by month.
    var months: [(key: String, label: String, notes: [Note])] {
        var out: [(key: String, label: String, notes: [Note])] = []
        for n in shown {
            let key = "\(n.year)-\(n.month)"
            if out.last?.key == key { out[out.count - 1].notes.append(n) } else { out.append((key, Says.month(n.year, n.month), [n])) }
        }
        return out
    }

    func load(_ files: ResourceStore) throws {
        notes = try files.notes()
        if let s = selected {
            guard let fresh = notes.first(where: { $0.id == s.id }) else {
                // Deleted somewhere else (another window). With nothing unsaved here it closes, and the page says
                // why. With words that were not saved yet it stays open: they are all there is left of the note,
                // and Save keeps them as a new one. (It used to close without a word, unsaved words included.)
                if dirty, !deletedElsewhere {
                    deletedElsewhere = true
                    notice = "\"\(s.title)\" was deleted in another window. What you wrote here is still here: Save keeps it as a new note."
                } else if !deletedElsewhere {
                    notice = "\"\(s.title)\" was deleted in another window."
                    show(nil, files)
                }
                return
            }
            if fresh.updatedAt == s.updatedAt {
                selected = fresh
            } else if dirty {
                // It was saved somewhere else (another window) while something is being written here: what is
                // being written is kept, and Save says first that it will take the place of the other words.
                changedElsewhere = true
            } else {
                // …and with nothing unsaved here, the note is simply shown as it is now. (It used to stay as it
                // was opened, and the next Save here wrote the old words back over the newer ones.)
                show(fresh, files)
            }
        }
    }

    /// what the note in front links to, and the notes that link to it (read when it is opened and when it is saved)
    @Published var linksOut: [SearchHit] = []
    @Published var linksIn: [NoteLink] = []
    func readLinks(_ files: ResourceStore, off: Set<String> = []) {
        guard let note = selected else { linksOut = []; linksIn = []; return }
        linksOut = files.recordsLinked(from: text, off: off)
        linksIn = files.notesLinking(to: AssistantLink.to(.notes, focus: note.id), except: note.id)
    }

    /// The note in front was saved in another window while words here were not saved yet.
    @Published var changedElsewhere = false
    /// The note in front was deleted in another window while words here were not saved yet: Save makes a new note.
    @Published var deletedElsewhere = false
    /// something the page has to say after a load (the note in front was deleted somewhere else)
    var notice: String?

    /// Why the note that was clicked could not be opened (its file is there but can't be read); the page says it.
    @Published var problem: String?

    func show(_ note: Note?, _ files: ResourceStore) {
        var words = ""
        if let note {
            // a note that can't be read is not opened at all: an empty editor would be saved over its file
            do { words = try files.readBody(of: note) } catch { problem = "\(error)"; return show(nil, files) }
        }
        selected = note
        title = note?.title ?? ""
        tags = note?.tags.joined(separator: ", ") ?? ""
        savedText = words
        text = savedText
        changedElsewhere = false
        deletedElsewhere = false
        readLinks(files)
    }

    func saved(_ note: Note) {
        changedElsewhere = false
        deletedElsewhere = false
        selected = note
        title = note.title
        tags = note.tags.joined(separator: ", ")
        savedText = text
    }
}

struct NotesPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @StateObject private var state = NotesState()
    @StateObject private var editor = NoteEditorController(look: NoteLook(Palette()))

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Notes", subtitle: state.notes.count == 1 ? "1 note" : "\(state.notes.count) notes") {
                Button { newNote() } label: { Label("New note", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 16) {
                list.frame(width: Z(300))
                noteView
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            reload()
            // a link in a note to a record of the app is followed here; the bar's button offers the records
            // (leaving a note with unsaved words asks first, as any other way of leaving it does)
            editor.followRecord = { link in go(link.page, link.errand) }
            editor.pickRecord = { pickRecord() }
            session.unsaved = { [weak state] in state?.dirty ?? false }
            session.mayLeave = { [weak state] in
                guard let state, state.dirty else { return true }
                return Confirm.ask("Discard unsaved changes?", message: "\"\(state.selected?.title ?? "This note")\" has changes that are not saved.", button: "Discard", danger: true)
            }
            if session.errand == "new" { session.errand = nil; newNote() }
            follow(session.errand)
        }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: state.problem) { _, problem in
            if let problem { model.say(problem, isError: true); state.problem = nil }
        }
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files) } catch { model.say("\(error)", isError: true) }
        if let notice = state.notice { state.notice = nil; model.say(notice, isError: true) }
    }

    /// A link from the assistant or Search names one thing here ("focus|12"): show it.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("focus|"), let id = Int(errand.dropFirst(6)) else { return }
        session.errand = nil
        if let note = state.notes.first(where: { $0.id == id }) { state.filter = ""; state.tag = nil; select(note) }
    }

    // MARK: the list

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Filter notes", text: $state.filter).fieldBox().padding(.horizontal, 6)
            if !state.allTags.isEmpty {
                Flow {
                    tagButton("All", chosen: state.tag == nil) { state.tag = nil }
                    ForEach(state.allTags, id: \.self) { t in
                        tagButton(t, chosen: state.tag?.lowercased() == t.lowercased()) { state.tag = state.tag?.lowercased() == t.lowercased() ? nil : t }
                    }
                }
                .padding(.horizontal, 6)
            }
            if state.notes.isEmpty {
                EmptyHint(symbol: "note.text", title: "No notes yet", detail: "Use New note to write the first one.")
            } else if state.shown.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "No note matches", detail: "Clear the filter or choose All.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(state.months, id: \.key) { month in
                            GroupLabel(month.label).padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 3)
                            ForEach(month.notes) { note in
                                ChoiceRow(chosen: state.selected?.id == note.id, action: { select(note) }) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(note.title).fontWeight(.semibold).lineLimit(1)
                                        Text(([Says.day(note.updatedAt)] + note.tags.map { "#\($0)" }).joined(separator: "  "))
                                            .font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass()
    }

    private func tagButton(_ text: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Chip(text: text, fill: chosen ? p.selection : nil, ink: chosen ? p.onSelection : nil) }.buttonStyle(.plain)
    }

    // MARK: the note

    /// The note: its title and tags, the bar, and the words as they read. There is no separate "edit" view: the
    /// note is changed where it is read, and saved with Save.
    @ViewBuilder private var noteView: some View {
        if let note = state.selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Created \(Says.fullDay(note.createdAt)) · Saved \(Says.moment(note.updatedAt))").font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                    Spacer()
                    if state.dirty { Text("Not saved").font(.system(size: Z(12))).foregroundStyle(p.muted) }
                    if !model.offPages(for: resource).contains(Page.history.rawValue) {
                        Button { session.go(.history, errand: "versions|\(note.filePath)") } label: { Label("Versions", systemImage: "clock.arrow.circlepath") }.buttonStyle(.app)
                            .help("How this note was before it was changed, to look at and to restore")
                    }
                    Button { delete(note) } label: { Label("Delete", systemImage: "trash") }.buttonStyle(.appDanger)
                    // closes the note without saving (asks first when something was changed)
                    Button("Close") { close() }.buttonStyle(.app).help(state.dirty ? "Close without saving the changes" : "Close this note")
                    Button("Save") { save(note) }.buttonStyle(.appPrimary).disabled(!state.dirty)
                        .keyboardShortcut("s", modifiers: .command)
                }
                TextField("Title", text: $state.title).textFieldStyle(.plain).font(.system(size: Z(26), weight: .bold))
                HStack(spacing: 6) {
                    Image(systemName: "tag").font(.system(size: Z(11))).foregroundStyle(p.muted)
                    TextField("Tags, with commas between them: ideas, tax, 2026", text: $state.tags).textFieldStyle(.plain).font(.system(size: Z(12.5))).foregroundStyle(p.muted)
                }
                NoteBar(editor: editor)
                NoteEditorView(controller: editor, text: $state.text, noteID: note.id, look: NoteLook(p))
                    .padding(.horizontal, 4)
                    .background(p.field.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.rule))
                if !state.linksOut.isEmpty || !state.linksIn.isEmpty { linksStrip }
                HStack(spacing: 8) {
                    Text("Kept as a plain file: \(note.filePath)").font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                    Spacer(minLength: 0)
                    Button("Save as a Template…") { saveTemplate() }.buttonStyle(.appCompact).fixedSize().help("Keep these words to start new notes from")
                    AIButtons(resource: resource, text: $state.text).fixedSize()
                    Button("Show in Finder") { if let files, Files.isThere(files.url(note.filePath), note.title, model) { NSWorkspace.shared.activateFileViewerSelecting([files.url(note.filePath)]) } }.buttonStyle(.appCompact).fixedSize()
                }
            }
            .padding(.horizontal, 26).padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .glass()
        } else {
            EmptyHint(symbol: "note.text", title: state.notes.isEmpty ? "Write your first note" : "Choose a note", detail: state.notes.isEmpty ? "New note asks for a title and opens it here." : "Pick one on the left, or use New note.")
                .glass()
        }
    }

    // MARK: what the buttons do

    private func select(_ note: Note) {
        guard let files, note.id != state.selected?.id else { return }
        if state.dirty, !Confirm.ask("Discard unsaved changes?", message: "\"\(state.selected?.title ?? "")\" has changes that are not saved. Discard them and open \"\(note.title)\"?", button: "Discard", danger: true) { return }
        state.show(note, files)
    }

    /// Closes the note in front without saving it.
    private func close() {
        guard let files else { return }
        if state.dirty, !Confirm.ask("Close without saving?", message: "\"\(state.selected?.title ?? "This note")\" has changes that are not saved. They will be lost.", button: "Close Without Saving", danger: true) { return }
        state.show(nil, files)
    }

    private func newNote() {
        guard let files else { return }
        if state.dirty, !Confirm.ask("Discard unsaved changes?", message: "\"\(state.selected?.title ?? "")\" has changes that are not saved.", button: "Discard", danger: true) { return }
        session.sheet = .panel(Panel(NewNoteSheet(templates: files.noteTemplates(), create: { title, template in
            do {
                let made = try files.createNote(title: title, body: template?.body ?? "")
                try state.load(files)
                state.show(made, files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }, delete: { template in
            guard Confirm.ask("Delete the template \"\(template.name)\"?", message: "Its file is moved to the Trash. Notes that were started from it stay as they are.", button: "Delete", danger: true) else { return false }
            do { try files.deleteNoteTemplate(name: template.name); return true } catch { model.say("\(error)", isError: true); return false }
        })))
    }

    /// The words of the note in front, kept to start new notes from.
    private func saveTemplate() {
        guard let files else { return }
        let words = state.text
        session.sheet = .ask(Ask(title: "Save as a template", message: "A new note can then start with these words. The template is a plain file in the folder Note_Templates.", label: "Template name",
                                 initial: state.title, button: "Save the Template") { name in
            // (one of that name is there: it is only replaced after a yes)
            let there = files.hasNoteTemplate(named: name)
            if there, !Confirm.ask("Replace the template \"\(name.trimmingCharacters(in: .whitespacesAndNewlines))\"?", message: "There is a template of that name already. Its words are replaced by this note's. (History keeps the old ones for a while.)", button: "Replace", danger: true) {
                return "There is a template of that name already. Type another name, or press Save the Template again to replace it."
            }
            do { try files.saveNoteTemplate(name: name, body: words, replacing: there); model.say("The template \"\(name.trimmingCharacters(in: .whitespaces))\" was saved"); return nil } catch { return "\(error)" }
        })
    }

    /// The records this note links to, and the notes that link to it: each a click away.
    private var linksStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !state.linksOut.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Links to").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).frame(width: Z(72), alignment: .leading)
                    Flow(spacing: 6) {
                        ForEach(state.linksOut) { hit in
                            Button { go(hit.page, hit.errand) } label: { Chip(text: "\(hit.kind): \(hit.title)") }.buttonStyle(.plain).help("Open \(hit.title)")
                        }
                    }
                }
            }
            if !state.linksIn.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Linked from").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).frame(width: Z(72), alignment: .leading)
                    Flow(spacing: 6) {
                        ForEach(state.linksIn) { link in
                            Button { go(.notes, "focus|\(link.noteID)") } label: { Chip(text: link.title) }.buttonStyle(.plain).help("Open the note \"\(link.title)\"")
                        }
                    }
                }
            }
        }
    }

    /// Follows a link to a record: another note opens here; anything else is on its own page.
    private func go(_ page: Page, _ errand: String?) {
        if page == .notes, let errand, errand.hasPrefix("focus|"), let id = Int(errand.dropFirst(6)), let note = state.notes.first(where: { $0.id == id }) { select(note); return }
        if page == .notes { model.say("That note is no longer there.", isError: true); return }
        if model.offPages(for: resource).contains(page.rawValue) { model.say("\(page.label(for: resource.type)) is turned off for this \(resource.type.noun) (Settings, Features).", isError: true); return }
        session.go(page, errand: errand)
    }

    /// The bar's "link to a record" button: the records to choose from, found as in Search.
    private func pickRecord() {
        guard let files else { return }
        let off = model.offPages(for: resource), own = state.selected.map { "note-\($0.id)" }
        session.sheet = .panel(Panel(RecordPicker(find: { words in files.search(words, off: off, limit: 40).filter { $0.id != own } }) { hit in
            let draft = editor.linkDraft()
            editor.focus()
            editor.link(ResourceStore.address(of: hit), name: draft.name.isEmpty ? hit.title : draft.name)
        }))
    }

    private func save(_ note: Note) {
        guard let files, state.dirty || state.deletedElsewhere else { return }
        if state.deletedElsewhere {
            // the note is gone from the list (deleted in another window): what is written here becomes a new one
            do {
                let made = try files.createNote(title: state.title.trimmingCharacters(in: .whitespaces).isEmpty ? note.title : state.title, body: state.text, tags: Tags.parse(state.tags))
                state.saved(made)
                try state.load(files)
                model.saved(in: resource)
                model.say("Saved as a new note")
            } catch { model.say("\(error)", isError: true) }
            return
        }
        // Save saves at once, with no question (Matt, December 2026): pressing Save is already the decision.
        // The one exception: the note was saved in another window in the meantime, and this Save would undo that.
        if state.changedElsewhere, !Confirm.ask("This note was changed in another window", message: "\"\(note.title)\" was saved somewhere else after you opened it here. Saving now puts what is written here in place of that.",
                                                button: "Save Mine", danger: true) { return }
        do {
            let saved = try files.updateNote(id: note.id, title: state.title, body: state.text, tags: Tags.parse(state.tags))
            state.saved(saved)
            state.readLinks(files, off: model.offPages(for: resource))
            try state.load(files)
            model.saved(in: resource)
            model.say("Saved")
        } catch { model.say("\(error)", isError: true) }
    }

    private func delete(_ note: Note) {
        guard let files else { return }
        guard Confirm.ask("Delete \"\(note.title)\"?", message: "The note is taken out of the list and its file is moved to the Trash.", button: "Delete", danger: true) else { return }
        do {
            try files.deleteNote(id: note.id)
            state.show(nil, files)
            try state.load(files)
            model.saved(in: resource)
            model.say("\"\(note.title)\" was deleted. Its file is in the Trash.")
        } catch { model.say("\(error)", isError: true) }
    }
}

/// A note's words drawn with their marks: headings, bullets, quotes, lines, code, bold, italic and links.
struct MarkdownView: View {
    @Environment(\.palette) private var p
    let text: String
    var size: CGFloat = 14
    /// an answer in a chat: numbered lists, tables, links to places in the app
    var rich = false

    var body: some View {
        let blocks = Markdown.blocks(text, rich: rich)
        let size = Z(self.size)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let runs):
                    line(runs).font(.system(size: [size + Z(10), size + Z(6), size + Z(3), size + Z(1)][min(level, 4) - 1], weight: .bold)).padding(.top, 8)
                case .paragraph(let runs):
                    line(runs).font(.system(size: size))
                case .bullet(let depth, let runs):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").font(.system(size: size))
                        line(runs).font(.system(size: size))
                    }
                    .padding(.leading, CGFloat(depth - 1) * 20 + 4)
                case .quote(let runs):
                    line(runs).font(.system(size: size)).foregroundStyle(p.muted).padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(p.rule).frame(width: 3) }
                case .rule:
                    Rectangle().fill(p.rule).frame(height: 1).padding(.vertical, 6)
                case .code(let code):
                    Text(code).font(.system(size: size - 1, design: .monospaced)).textSelection(.enabled)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                case .blank:
                    Color.clear.frame(height: Z(4))
                case .numbered(let depth, let mark, let runs):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(mark).font(.system(size: size)).monospacedDigit().foregroundStyle(p.muted)
                        line(runs).font(.system(size: size))
                    }
                    .padding(.leading, CGFloat(depth - 1) * 20 + 2)
                case .table(let header, let rows):
                    ScrollView(.horizontal) {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                            GridRow { ForEach(Array(header.enumerated()), id: \.offset) { _, cell in line(cell).font(.system(size: size - 1, weight: .semibold)) } }
                            Rectangle().fill(p.rule).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, cell in line(cell).font(.system(size: size - 1)) } }
                            }
                        }
                        .padding(10)
                    }
                    .background(p.field.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .lineSpacing(3)
    }

    private func line(_ runs: [MarkdownRun]) -> some View {
        var out = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            switch run.style {
            case .plain: break
            case .bold: piece.inlinePresentationIntent = .stronglyEmphasized
            case .italic: piece.inlinePresentationIntent = .emphasized
            case .code: piece.inlinePresentationIntent = .code
            case .link(let target):
                piece.link = URL(string: target)
                piece.foregroundColor = p.accentText
                piece.underlineStyle = .single
            }
            out.append(piece)
        }
        return Text(out).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
