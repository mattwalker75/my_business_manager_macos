// Meeting Minutes: the page's folders and the meetings on the left, one meeting on the right — read as a finished
// record, or edited as a form (who was there, the notes, motions and votes, action items). A meeting can be saved
// as a PDF. Save and Delete ask first; leaving a meeting with unsaved changes asks too.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

@MainActor
final class MinutesState: ObservableObject {
    @Published var all: [Minutes] = []
    @Published var folders: [Folder] = []
    @Published var folder: Int?
    @Published var filter = ""
    /// the meeting as saved (nil while a new one is being written)
    @Published var selected: Minutes?
    /// the meeting as it is being written
    @Published var draft = Minutes()
    /// whether anything is shown on the right
    @Published var open = false
    @Published var editing = false
    @Published var owners: [String] = []
    @Published var board: [String: String?] = [:]
    @Published var preview: URL?

    var dirty: Bool { open && editing && MinutesState.asSaved(draft) != MinutesState.asSaved(selected ?? blank) }
    /// A new meeting that was never saved: Save is offered for it even when nothing in it was changed (a meeting
    /// with only its day and the time it was called to order is a meeting).
    var isNew: Bool { open && editing && selected == nil }
    /// What counts when asking "was anything changed": the Guests box hands over an empty name for every empty
    /// line (one letter typed and taken out again, or Return after the last name), and Save leaves those out.
    static func asSaved(_ m: Minutes) -> Minutes {
        var out = m
        out.guests = m.guests.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return out
    }
    /// The meeting in front was saved in another window while it is being changed here.
    @Published var changedElsewhere = false
    private var blank = Minutes()

    /// something the page has to say after a load (the meeting in front was deleted somewhere else)
    var notice: String?
    /// files that were given a number of their own on the last load (`repairMinutesNumbers`); the page says so once
    var renumbered: [String] = []

    func load(_ files: ResourceStore) throws {
        folders = try files.folders(.minutes)
        // (two files with one number are put right before the list is read; a failure here is not a reason
        // not to show the meetings)
        renumbered += (try? files.repairMinutesNumbers()) ?? []
        all = try files.minutes()
        owners = files.ownerNames()
        board = files.boardRoles()
        if let f = folder, !folders.contains(where: { $0.id == f }) { folder = nil }
        if let s = selected {
            // (the same file first: a copy that was just given a number of its own is still the one in front)
            if let fresh = all.first(where: { $0.id == s.id && $0.filePath == s.filePath }) ?? all.first(where: { $0.filePath == s.filePath }) ?? all.first(where: { $0.id == s.id }) {
                if !editing { selected = fresh; draft = fresh }
                else if fresh.id != s.id { selected?.id = fresh.id; draft.id = fresh.id }
                // (saved in another window while it is being changed here: Save says so first)
                else if fresh.updatedAt != s.updatedAt { changedElsewhere = true }
            } else if dirty {
                // Deleted somewhere else while it was being changed here: what is written stays, as a meeting
                // that has not been saved yet. (It used to close without a word, with what was typed.)
                notice = "The minutes of \(s.dayInWords) were deleted in another window. What is written here is still here: Save keeps it as a meeting again."
                draft.id = 0
                draft.filePath = ""
                selected = nil
                blank = Minutes()
                changedElsewhere = false
            } else {
                notice = "The minutes of \(s.dayInWords) were deleted in another window."
                close()
            }
        }
    }

    var counts: [Int: Int] {
        var out: [Int: Int] = [:]
        for m in all { if let f = m.folderID { out[f, default: 0] += 1 } }
        return out
    }

    var shown: [Minutes] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return all.filter { m in
            (folder == nil || m.folderID == folder)
                && (q.isEmpty || m.heading.lowercased().contains(q) || m.meetingDate.contains(q) || m.location.lowercased().contains(q) || m.notes.lowercased().contains(q)
                    || m.votes.contains { $0.motion.lowercased().contains(q) } || m.actionItems.contains { $0.description.lowercased().contains(q) })
        }
    }

    func show(_ m: Minutes) { selected = m; draft = m; open = true; editing = false }
    func startNew() {
        var m = Minutes()
        m.meetingDate = Clock.today()
        // called to order now, until the person says otherwise; Adjourned is set when the meeting ends (its Now button)
        m.startTime = TimeOfDay.now()
        m.folderID = folder
        blank = m
        selected = nil
        draft = m
        open = true
        editing = true
    }
    func close() { selected = nil; draft = Minutes(); open = false; editing = false; changedElsewhere = false }
}

struct MinutesPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @StateObject private var state = MinutesState()

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Meeting Minutes", subtitle: state.all.count == 1 ? "1 meeting" : "\(state.all.count) meetings") {
                Button { newMinutes() } label: { Label("New minutes", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    FolderPane(allLabel: "All meetings", allCount: state.all.count, folders: state.folders, counts: state.counts, selection: $state.folder,
                               newFolder: { parent in folderSheet(nil, parent: parent) }, edit: { folderSheet($0, parent: $0.parentID) }, delete: deleteFolder)
                        .frame(height: Z(230))
                    list
                }
                .frame(width: Z(270))
                detail
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            reload()
            session.unsaved = { [weak state] in state?.dirty ?? false }
            session.mayLeave = { [weak state] in
                guard let state, state.dirty else { return true }
                return Confirm.ask("Discard unsaved changes?", message: "These minutes have changes that are not saved.", button: "Discard", danger: true)
            }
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
        guard let meeting = state.all.first(where: { $0.id == id }), mayDrop() else { return }
        state.folder = meeting.folderID
        state.filter = ""
        state.show(meeting)
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files) } catch { model.say("\(error)", isError: true) }
        if let notice = state.notice { state.notice = nil; model.say(notice, isError: true) }
        if !state.renumbered.isEmpty {
            let names = state.renumbered
            state.renumbered = []
            model.say(names.count == 1 ? "Two meeting files had the same number. \(names[0]) was given a number of its own; nothing else in it changed."
                                       : "\(names.count) meeting files shared a number with another one. Each was given a number of its own; nothing else in them changed.")
        }
    }

    private func mayDrop() -> Bool {
        !state.dirty || Confirm.ask("Discard unsaved changes?", message: "These minutes have changes that are not saved.", button: "Discard", danger: true)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Filter meetings", text: $state.filter).fieldBox().padding(.horizontal, 6)
            if state.all.isEmpty {
                EmptyHint(symbol: "list.clipboard", title: "No minutes yet", detail: "Use New minutes to record a meeting.")
            } else if state.shown.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "Nothing here", detail: "No meeting in this folder matches.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(state.shown) { m in
                            ChoiceRow(chosen: state.selected?.id == m.id, action: { if mayDrop() { state.show(m) } }) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.dayInWords).fontWeight(.semibold).lineLimit(1)
                                    Text([m.subtitle, m.attendees.isEmpty ? "" : "\(m.attendees.count) attending"].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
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

    @ViewBuilder private var detail: some View {
        if state.open {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if state.selected != nil {
                        Switcher(choices: [(false, "Read"), (true, "Edit")], choice: Binding(get: { state.editing }, set: { to in
                            if !to, !mayDrop() { return }
                            if !to, let s = state.selected { state.draft = s }
                            state.editing = to
                        }))
                    } else {
                        Text("New minutes").font(.system(size: Z(15), weight: .bold))
                    }
                    Spacer()
                    if state.dirty { Text("Not saved").font(.system(size: Z(12))).foregroundStyle(p.muted) }
                    if let saved = state.selected {
                        Menu {
                            Button("Look at the PDF") { lookAtPDF(saved) }
                            Button("Save the PDF…") { savePDF(saved) }
                        } label: { Label("PDF", systemImage: "doc.richtext") }.fixedSize()
                        Button { delete(saved) } label: { Label("Delete", systemImage: "trash") }.buttonStyle(.appDanger)
                    }
                    // closes the meeting without saving (asks first when something was changed)
                    Button(state.selected == nil ? "Cancel" : "Close") { if mayDrop() { state.close() } }.buttonStyle(.app)
                        .help(state.dirty ? "Close without saving the changes" : "Close these minutes")
                    if state.editing {
                        Button("Save") { save() }.buttonStyle(.appPrimary).disabled(!state.dirty && !state.isNew).keyboardShortcut("s", modifiers: .command)
                    }
                }
                Rectangle().fill(p.rule).frame(height: 1)
                ScrollView {
                    if state.editing {
                        MinutesForm(resource: resource, draft: $state.draft, folders: state.folders, owners: state.owners, board: state.board)
                    } else if let m = state.selected {
                        MinutesRead(minutes: m, resourceName: resource.name, folders: state.folders)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .glass()
        } else {
            EmptyHint(symbol: "list.clipboard", title: state.all.isEmpty ? "Record your first meeting" : "Choose a meeting", detail: "Minutes hold who was there, the notes, motions and votes, and action items. Each meeting can be saved as a PDF.")
                .glass()
        }
    }

    private func newMinutes() {
        guard mayDrop() else { return }
        state.startNew()
    }

    private func save() {
        guard let files, state.dirty || state.isNew else { return }
        if state.changedElsewhere {
            guard Confirm.ask("These minutes were changed in another window", message: "The minutes of \(state.draft.dayInWords) were saved somewhere else after you began changing them here. Saving now puts what is written here in place of that.",
                              button: "Save Mine", danger: true) else { return }
        } else {
            guard Confirm.ask("Save changes?", message: "Save the minutes of \(state.draft.dayInWords)?") else { return }
        }
        do {
            let saved = try files.saveMinutes(state.draft)
            state.changedElsewhere = false
            state.editing = false
            state.selected = saved
            state.draft = saved
            try state.load(files)
            model.saved(in: resource)
            model.say("Saved")
        } catch { model.say("\(error)", isError: true) }
    }

    private func delete(_ m: Minutes) {
        guard let files else { return }
        guard Confirm.ask("Delete meeting minutes?", message: "The minutes of \(m.heading) are taken away and their file is moved to the Trash.", button: "Delete", danger: true) else { return }
        do {
            try files.deleteMinutes(id: m.id, path: m.filePath)
            state.close()
            try state.load(files)
            model.saved(in: resource)
        } catch { model.say("\(error)", isError: true) }
    }

    private func lookAtPDF(_ m: Minutes) {
        guard let files else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-pdf-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(files.minutesPDFName(m))
        do { try MinutesPDF.data(m, resourceName: resource.name).write(to: url); state.preview = url } catch { model.say("The PDF could not be made: \(error.localizedDescription)", isError: true) }
    }

    private func savePDF(_ m: Minutes) {
        guard let files else { return }
        if Files.save(MinutesPDF.data(m, resourceName: resource.name), as: files.minutesPDFName(m)) { model.say("The PDF was saved") }
    }

    private func folderSheet(_ folder: Folder?, parent: Int?) {
        guard let files else { return }
        let heading = folder == nil ? (parent == nil ? "New folder" : "New folder in \"\(FolderTree.path(of: parent, in: state.folders))\"") : "Folder"
        session.sheet = .panel(Panel(FolderSheet(heading: heading, folder: folder) { name, notes in
            do {
                if let folder {
                    guard Confirm.ask("Save changes?", message: "Save changes to folder \"\(name.trimmingCharacters(in: .whitespaces))\"?") else { return "" }
                    try files.updateFolder(.minutes, id: folder.id, name: name, notes: notes)
                } else {
                    state.folder = try files.createFolder(.minutes, name: name, parent: parent, notes: notes).id
                }
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func deleteFolder(_ folder: Folder) {
        guard let files else { return }
        guard Confirm.ask("Delete folder?", message: "Delete folder \"\(folder.name)\"? It must be empty: no folders or meetings in it.", button: "Delete", danger: true) else { return }
        do {
            try files.deleteFolder(.minutes, id: folder.id, holdsThings: state.all.contains { $0.folderID == folder.id })
            try state.load(files)
            model.saved(in: resource)
        } catch { model.say("\(error)", isError: true) }
    }
}

// MARK: reading

/// A meeting as a finished record.
struct MinutesRead: View {
    @Environment(\.palette) private var p
    let minutes: Minutes
    let resourceName: String
    let folders: [Folder]

    var body: some View {
        let m = minutes
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.subtitle.isEmpty ? "Meeting Minutes" : m.subtitle).font(.system(size: Z(26), weight: .bold))
                Text("\(resourceName) · \(m.dayInWords)").foregroundStyle(p.muted)
            }
            facts(m)
            if !m.attendees.isEmpty {
                section("Attendees (\(m.attendees.count))") {
                    AttendeeList(people: m.attendeeDetails.isEmpty ? m.attendees.map { Attendee(name: $0, boardMember: false, title: nil) } : m.attendeeDetails)
                }
            }
            if !m.guests.isEmpty { section("Guests") { Text(m.guests.joined(separator: ", ")) } }
            if !m.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { section("Minutes") { MarkdownView(text: m.notes) } }
            if !m.votes.isEmpty {
                section("Motions & votes") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(m.votes.enumerated()), id: \.offset) { i, v in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("\(i + 1). \(v.motion)").fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    if !v.result.isEmpty { Chip(text: v.result.capitalized, fill: resultFill(v.result), ink: resultInk(v.result)) }
                                }
                                Text(voteLine(v)).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            if !m.actionItems.isEmpty {
                section("Action items") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(m.actionItems.enumerated()), id: \.offset) { _, a in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "circle").font(.system(size: Z(9))).foregroundStyle(p.muted)
                                Text(a.description).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text([a.owner, a.due.isEmpty ? "" : "due \(a.due)"].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted)
                            }
                        }
                    }
                }
            }
            if !m.nextMeeting.isEmpty || !m.recordedBy.isEmpty {
                Text([m.nextMeeting.isEmpty ? "" : "Next meeting: \(m.nextMeeting)", m.recordedBy.isEmpty ? "" : "Recorded by \(m.recordedBy)"].filter { !$0.isEmpty }.joined(separator: "   ·   "))
                    .font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            Text("Kept as a plain file: \(m.filePath)").font(.system(size: Z(12))).foregroundStyle(p.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func facts(_ m: Minutes) -> some View {
        let quorum = m.quorumPresent.map { $0 ? "Quorum present" : "No quorum" } ?? ""
        let pieces = [m.location, m.startTime.isEmpty ? "" : "Called to order \(m.startTime)", m.adjournTime.isEmpty ? "" : "Adjourned \(m.adjournTime)", quorum,
                      m.folderID == nil ? "" : "Folder: \(FolderTree.path(of: m.folderID, in: folders))"].filter { !$0.isEmpty }
        return Flow(spacing: 8) { ForEach(pieces, id: \.self) { Chip(text: $0) } }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupLabel(title)
            content()
        }
    }

    private func voteLine(_ v: Vote) -> String {
        var parts: [String] = []
        if !v.movedBy.isEmpty { parts.append("Moved by \(v.movedBy)") }
        if !v.secondedBy.isEmpty { parts.append("seconded by \(v.secondedBy)") }
        var counts: [String] = []
        if !v.inFavor.isEmpty { counts.append("For (\(v.inFavor.count)): \(v.inFavor.joined(separator: ", "))") }
        if !v.opposed.isEmpty { counts.append("Against (\(v.opposed.count)): \(v.opposed.joined(separator: ", "))") }
        if !v.abstained.isEmpty { counts.append("Abstained (\(v.abstained.count)): \(v.abstained.joined(separator: ", "))") }
        return (parts.isEmpty ? [] : [parts.joined(separator: ", ")]) .joined() + (parts.isEmpty || counts.isEmpty ? "" : ". ") + counts.joined(separator: " · ")
    }
    private func resultFill(_ r: String) -> Color { r == "passed" ? Color(223, 243, 234) : (r == "failed" ? Color(253, 228, 228) : Color(255, 239, 214)) }
    private func resultInk(_ r: String) -> Color { r == "passed" ? Color(19, 92, 61) : (r == "failed" ? Color(151, 27, 27) : Color(133, 71, 0)) }
}

// MARK: writing

struct MinutesForm: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    /// for AI Polish under the minutes box; nil where the form is shown without one
    var resource: Resource?
    @Binding var draft: Minutes
    let folders: [Folder]
    let owners: [String]
    let board: [String: String?]
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Labeled("Meeting date") { DayField(day: $draft.meetingDate) }
                Labeled("Subtitle (optional, for a special meeting)") { TextField("Annual meeting", text: $draft.subtitle).fieldBox() }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Location (a place, or online)") { TextField("Location", text: $draft.location).fieldBox() }
                Labeled("Folder") { FolderPicker(folders: folders, selection: $draft.folderID).frame(maxWidth: .infinity, alignment: .leading) }
                Labeled("Recorded by") { TextField("Name", text: $draft.recordedBy).fieldBox() }
            }
            // who is there comes first: attendance is taken before the meeting is called to order (Matt, December 2026)
            attendees
            Labeled("Guests (optional, one on each line)") {
                NotesBox(text: Binding(get: { draft.guests.joined(separator: "\n") }, set: { draft.guests = $0.components(separatedBy: "\n") }), height: 56)
            }
            Flow(spacing: 24) {
                Labeled("Called to order") { TimeField(time: $draft.startTime) }
                Labeled("Adjourned") { TimeField(time: $draft.adjournTime) }
                Labeled("Quorum present") {
                    HStack(spacing: 8) {
                        // (the app's own menu box, the same height as the two time boxes beside it)
                        ChoiceMenu(choices: [(value: Bool?.none, label: "Not recorded", depth: 0), (value: Bool?.some(true), label: "Yes", depth: 0), (value: Bool?.some(false), label: "No", depth: 0)],
                                   selection: $draft.quorumPresent)
                            .frame(width: Z(150))
                        if !board.isEmpty {
                            Text("\(draft.attendees.filter { board[$0] != nil }.count)/\(board.count) board").font(.system(size: Z(12))).foregroundStyle(p.muted)
                                .help("Board members present / all board members")
                        }
                    }
                }
            }
            Labeled("Minutes") {
                // (tall: this is where the notes are typed while the meeting goes on; 35 rows show, ten more than at first)
                NotesBox(text: $draft.notes, height: 560, mono: true, bullets: true)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "- a point      Tab moves it under the one above      Return starts the next      **bold**").font(.system(size: Z(11))).foregroundStyle(p.muted)
                    Spacer(minLength: 0)
                    // (tidies the wording only; the meeting's facts are yours to state)
                    if let resource { AIButtons(resource: resource, text: $draft.notes, assist: false) }
                }
            }
            motions
            actions
            HStack(alignment: .top, spacing: 12) {
                Labeled("Next meeting (optional)") { DayField(day: $draft.nextMeeting, optional: true) }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 4)
    }

    /// The people attending, with their place on the board when they have one.
    private var present: [Attendee] {
        draft.attendees.map { Attendee(name: $0, boardMember: board[$0] != nil, title: (board[$0] ?? nil)) }
    }

    private var attendees: some View {
        Labeled("Attendees (\(draft.attendees.count))") {
            if !draft.attendees.isEmpty {
                AttendeeList(people: present) { name in
                    draft.attendees.removeAll { $0 == name }
                    // someone who has left can't have moved, seconded or voted: their name stays where it was
                    // written, to be seen and taken out by hand
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(p.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.rule))
            }
            HStack(spacing: 8) {
                let missing = owners.filter { !draft.attendees.contains($0) }
                if !missing.isEmpty {
                    Menu("Add a member") {
                        ForEach(missing, id: \.self) { name in Button(board[name] != nil ? "\(name) — \((board[name] ?? nil) ?? "Board")" : name) { draft.attendees.append(name) } }
                        Divider()
                        Button("Add all") { draft.attendees.append(contentsOf: missing) }
                    }
                    .fixedSize()
                }
                TextField("Add a name", text: $newName).fieldBox().frame(maxWidth: Z(240)).onSubmit(addName)
                Button("Add", action: addName).buttonStyle(.app).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if owners.isEmpty {
                Text("People listed under the Info page's owners and members will be offered here once that page is filled in.").font(.system(size: Z(11))).foregroundStyle(p.muted)
            }
        }
    }

    private func addName() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !draft.attendees.contains(name) { draft.attendees.append(name) }
        newName = ""
    }

    // Motions and action items are shown as a short list here and written in a window of their own (Matt,
    // December 2026: easier to fill in during a meeting). The window works on a copy; Done puts it into the
    // minutes, which are saved with Save as before, in the same form in the file.

    private var motions: some View {
        Labeled("Motions & votes") {
            if !draft.votes.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(draft.votes.enumerated()), id: \.offset) { i, v in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(i + 1).").fontWeight(.semibold).monospacedDigit().frame(width: Z(22), alignment: .trailing)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(v.motion.isEmpty ? "(no words yet)" : v.motion).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                                Text(MinutesForm.summary(v)).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            if !v.result.isEmpty { Chip(text: v.result.capitalized) }
                            IconButton(symbol: "pencil", label: "Change this motion") { editMotion(i) }
                            IconButton(symbol: "trash", label: "Remove this motion", danger: true) { if draft.votes.indices.contains(i) { draft.votes.remove(at: i) } }
                        }
                        .padding(.vertical, 7)
                        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(p.rule).frame(height: 1) } }
                    }
                }
                .padding(.horizontal, 10)
                .background(p.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.rule))
            }
            Button { editMotion(nil) } label: { Label("Add a motion", systemImage: "plus") }.buttonStyle(.app)
        }
    }

    /// "Moved by Dana, seconded by Sam · For 3 · Against 1 · Abstained 0"
    static func summary(_ v: Vote) -> String {
        var who: [String] = []
        if !v.movedBy.isEmpty { who.append("Moved by \(v.movedBy)") }
        if !v.secondedBy.isEmpty { who.append((who.isEmpty ? "Seconded by " : "seconded by ") + v.secondedBy) }
        return ([who.joined(separator: ", ")] + [v.tally]).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func editMotion(_ i: Int?) {
        var start = i.flatMap { draft.votes.indices.contains($0) ? draft.votes[$0] : nil } ?? Vote()
        start.tidy()
        session.sheet = .panel(Panel(MotionSheet(heading: i == nil ? "New motion" : "Motion \((i ?? 0) + 1)", attendees: draft.attendees, board: board, vote: start) { done in
            if let i, draft.votes.indices.contains(i) { draft.votes[i] = done } else { draft.votes.append(done) }
        }))
    }

    private var actions: some View {
        Labeled("Action items") {
            if !draft.actionItems.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(draft.actionItems.enumerated()), id: \.offset) { i, a in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "circle").font(.system(size: Z(9))).foregroundStyle(p.muted)
                            Text(a.description.isEmpty ? "(no words yet)" : a.description).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text([a.owner, a.due.isEmpty ? "" : "due \(a.due)"].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                            IconButton(symbol: "pencil", label: "Change this action item") { editAction(i) }
                            IconButton(symbol: "trash", label: "Remove this action item", danger: true) { if draft.actionItems.indices.contains(i) { draft.actionItems.remove(at: i) } }
                        }
                        .padding(.vertical, 5)
                        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(p.rule).frame(height: 1) } }
                    }
                }
                .padding(.horizontal, 10)
                .background(p.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.rule))
            }
            Button { editAction(nil) } label: { Label("Add an action item", systemImage: "plus") }.buttonStyle(.app)
        }
    }

    private func editAction(_ i: Int?) {
        let start = i.flatMap { draft.actionItems.indices.contains($0) ? draft.actionItems[$0] : nil } ?? ActionItem()
        session.sheet = .panel(Panel(ActionItemSheet(heading: i == nil ? "New action item" : "Action item", attendees: draft.attendees, item: start) { done in
            if let i, draft.actionItems.indices.contains(i) { draft.actionItems[i] = done } else { draft.actionItems.append(done) }
        }))
    }
}

/// The people at a meeting as a list in two columns: a name, and the person's place on the board when they
/// have one. `remove` adds a small button to take a person out (while the minutes are being written).
struct AttendeeList: View {
    @Environment(\.palette) private var p
    let people: [Attendee]
    var remove: ((String) -> Void)?

    var body: some View {
        // down the first column, then down the second, as a list is read
        let half = (people.count + 1) / 2
        let columns = people.count > 3 ? [Array(people.prefix(half)), Array(people.dropFirst(half))] : [people]
        HStack(alignment: .top, spacing: 28) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                VStack(spacing: 0) {
                    ForEach(Array(column.enumerated()), id: \.element.name) { i, a in
                        HStack(spacing: 8) {
                            Image(systemName: a.boardMember ? "person.fill" : "person").font(.system(size: Z(12))).foregroundStyle(a.boardMember ? p.accentText : p.muted).frame(width: Z(16))
                            Text(a.name).fontWeight(.medium).lineLimit(1)
                            if a.boardMember { Text(a.title ?? "Board member").font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1) }
                            Spacer(minLength: 4)
                            if let remove {
                                Button { remove(a.name) } label: { Image(systemName: "xmark").font(.system(size: Z(10), weight: .bold)).foregroundStyle(p.muted).frame(width: Z(20), height: Z(20)).contentShape(Rectangle()) }
                                    .buttonStyle(.plain).help("Take \(a.name) off the list").accessibilityLabel("Remove \(a.name)")
                            }
                        }
                        .padding(.vertical, 5)
                        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(p.rule).frame(height: 1) } }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if columns.count == 1 { Spacer(minLength: 0).frame(maxWidth: .infinity) }
        }
    }
}

/// One motion, in a window of its own: its words, who moved and seconded it, and how each person voted. The
/// mover can't second; the mover and the seconder are not asked how they voted; a person is on one side only.
struct MotionSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let heading: String
    let attendees: [String]
    let board: [String: String?]
    @State var vote: Vote
    let done: (Vote) -> Void

    private func people(forSeconder: Bool) -> [(value: String, label: String, depth: Int)] {
        [(value: "", label: "Not recorded", depth: 0)] + vote.candidates(among: attendees, forSeconder: forSeconder).map { (value: $0, label: $0, depth: 0) }
    }

    var body: some View {
        let voters = vote.voters(among: attendees)
        SheetBox(title: heading, width: 760) {
            Labeled("The motion") { NotesBox(text: $vote.motion, height: 58) }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Moved by") { ChoiceMenu(choices: people(forSeconder: false), selection: Binding(get: { vote.movedBy }, set: { vote.setMover($0) })) }
                Labeled("Seconded by") { ChoiceMenu(choices: people(forSeconder: true), selection: Binding(get: { vote.secondedBy }, set: { vote.setSeconder($0) })) }
                Labeled("Result") {
                    Switcher(choices: [("", "Not recorded"), ("passed", "Passed"), ("failed", "Failed"), ("tabled", "Tabled")], choice: $vote.result)
                }
            }
            Labeled("The vote") {
                if attendees.isEmpty && voters.isEmpty {
                    Text("Add the attendees to the minutes first; they are then listed here to record how each voted.").foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 0) {
                        // the three sides, each with its count and a way to put everyone, or no one, on it
                        HStack(spacing: 0) {
                            Text("\(voters.count) voting").font(.system(size: Z(12))).foregroundStyle(p.muted).frame(maxWidth: .infinity, alignment: .leading)
                            ForEach(VoteSide.allCases) { side in
                                VStack(spacing: 4) {
                                    Text("\(side.label) (\(vote.names(side).count))").font(.system(size: Z(13), weight: .semibold))
                                    HStack(spacing: 4) {
                                        Button("Everyone") { vote.setEveryone(side, among: attendees) }.buttonStyle(.appCompact).disabled(voters.isEmpty)
                                        Button("No One") { vote.clear(side) }.buttonStyle(.appCompact).disabled(vote.names(side).isEmpty)
                                    }
                                }
                                .frame(width: Z(170))
                            }
                        }
                        .padding(.bottom, 8)
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(voters, id: \.self) { name in
                                    HStack(spacing: 0) {
                                        HStack(spacing: 6) {
                                            Text(name).fontWeight(.medium).lineLimit(1)
                                            if let role = board[name] { Text(role ?? "Board member").font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1) }
                                            if !attendees.contains(name) { Text("not attending").font(.system(size: Z(11))).foregroundStyle(p.negative) }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        ForEach(VoteSide.allCases) { side in
                                            let on = vote.side(of: name) == side
                                            Button { vote.set(name, to: on ? nil : side) } label: {
                                                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: Z(17)))
                                                    .foregroundStyle(on ? p.accent : p.muted.opacity(0.7)).frame(width: Z(170), height: Z(26)).contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain).accessibilityLabel("\(name): \(side.label)\(on ? ", chosen" : "")")
                                        }
                                    }
                                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                                }
                            }
                        }
                        .frame(maxHeight: Z(250))
                        .fixedSize(horizontal: false, vertical: voters.count <= 9)
                    }
                    .padding(10)
                    .background(p.field.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.rule))
                    Text(MotionSheet.note(vote)).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Done") { var v = vote; v.tidy(); session.sheet = nil; done(v) }.buttonStyle(.appPrimary)
                    .disabled(vote.motion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    /// Why the mover and the seconder are not in the list.
    static func note(_ v: Vote) -> String {
        let two = [v.movedBy, v.secondedBy].filter { !$0.isEmpty }
        let lead = two.isEmpty ? "Whoever moves and seconds the motion is not listed here." : "\(two.joined(separator: " and ")) \(two.count == 1 ? "is" : "are") not listed: the one who moves a motion and the one who seconds it are not asked how they voted."
        return lead + " A click on a chosen circle clears it. Done puts the motion into the minutes; the minutes are saved with Save."
    }
}

/// One action item, in a window of its own.
struct ActionItemSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let heading: String
    let attendees: [String]
    @State var item: ActionItem
    let done: (ActionItem) -> Void

    var body: some View {
        SheetBox(title: heading, width: 560) {
            Labeled("What is to be done") { NotesBox(text: $item.description, height: 58) }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Who does it") {
                    HStack(spacing: 6) {
                        TextField("A name", text: $item.owner).fieldBox()
                        if !attendees.isEmpty {
                            Menu("Attendees") { ForEach(attendees, id: \.self) { name in Button(name) { item.owner = name } } }.fixedSize()
                        }
                    }
                }
                Labeled("Due (optional)") { DayField(day: $item.due, optional: true) }
            }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Done") { session.sheet = nil; done(item) }.buttonStyle(.appPrimary).disabled(item.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

// MARK: the PDF

/// Pages of text as a PDF: US Letter, with "… · Page 1 of 3" at the foot of each.
enum PDFPages {
    /// On an empty paragraph: draw a line of this colour across the page there.
    static let rule = NSAttributedString.Key("mbm.rule")

    static func data(_ text: NSAttributedString, footer: String) -> Data {
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let inside = CGRect(x: 60, y: 56, width: 492, height: 668)
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var containers: [NSTextContainer] = []
        repeat {
            let container = NSTextContainer(size: inside.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            containers.append(container)
            layout.ensureLayout(for: container)
        } while NSMaxRange(layout.glyphRange(for: containers[containers.count - 1])) < layout.numberOfGlyphs && containers.count < 400
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData), let pdf = CGContext(consumer: consumer, mediaBox: &page, nil) else { return Data() }
        for (i, container) in containers.enumerated() {
            pdf.beginPDFPage(nil)
            pdf.saveGState()
            // the text system counts down from the top; a PDF page counts up from the bottom
            pdf.translateBy(x: 0, y: page.height)
            pdf.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
            let range = layout.glyphRange(for: container)
            layout.drawBackground(forGlyphRange: range, at: inside.origin)
            layout.drawGlyphs(forGlyphRange: range, at: inside.origin)
            // a paragraph marked as a rule is a thin line across the page, where that (empty) paragraph sits
            storage.enumerateAttribute(PDFPages.rule, in: layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)) { value, at, _ in
                guard let color = value as? NSColor else { return }
                let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: at.location), effectiveRange: nil)
                color.setStroke()
                let path = NSBezierPath()
                path.lineWidth = 0.75
                path.move(to: CGPoint(x: inside.minX, y: inside.minY + line.midY))
                path.line(to: CGPoint(x: inside.maxX, y: inside.minY + line.midY))
                path.stroke()
            }
            NSAttributedString(string: "\(footer)   ·   Page \(i + 1) of \(containers.count)", attributes: [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor(white: 0.45, alpha: 1)])
                .draw(at: CGPoint(x: inside.minX, y: page.height - 40))
            NSGraphicsContext.restoreGraphicsState()
            pdf.restoreGState()
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return out as Data
    }
}

enum MinutesPDF {
    static func data(_ m: Minutes, resourceName: String) -> Data {
        PDFPages.data(text(m, resourceName: resourceName), footer: "\(resourceName) — Meeting Minutes — \(m.dayInWords)")
    }

    static func text(_ m: Minutes, resourceName: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let ink = NSColor.black, grey = NSColor(white: 0.35, alpha: 1)
        func style(space: CGFloat = 4, before: CGFloat = 0, indent: CGFloat = 0, hang: CGFloat = 0) -> NSParagraphStyle {
            let s = NSMutableParagraphStyle()
            s.paragraphSpacing = space
            s.paragraphSpacingBefore = before
            s.firstLineHeadIndent = indent
            s.headIndent = indent + hang
            s.lineSpacing = 2
            return s
        }
        func add(_ words: String, size: CGFloat = 11, bold: Bool = false, color: NSColor = ink, paragraph: NSParagraphStyle? = nil) {
            out.append(NSAttributedString(string: words + "\n", attributes: [.font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: paragraph ?? style()]))
        }
        func heading(_ words: String) { add(words.uppercased(), size: 9.5, bold: true, color: grey, paragraph: style(space: 5, before: 14)) }

        add(resourceName, size: 20, bold: true, paragraph: style(space: 2))
        add(m.subtitle.isEmpty ? "Meeting Minutes" : "Meeting Minutes — \(m.subtitle)", size: 14, bold: true, paragraph: style(space: 2))
        add(m.dayInWords, size: 11, color: grey, paragraph: style(space: 10))
        let quorum = m.quorumPresent.map { $0 ? "Yes" : "No" }
        for (label, value) in [("Location", m.location), ("Called to order", m.startTime), ("Adjourned", m.adjournTime), ("Quorum present", quorum ?? "")] where !value.isEmpty {
            add("\(label): \(value)", paragraph: style(space: 2))
        }
        if !m.attendees.isEmpty {
            heading("Attendees")
            let details = m.attendeeDetails.isEmpty ? m.attendees.map { Attendee(name: $0, boardMember: false, title: nil) } : m.attendeeDetails
            for a in details { add("•  " + (a.boardMember ? "\(a.name) — \(a.title ?? "Board member")" : a.name), paragraph: style(space: 2, indent: 8, hang: 12)) }
        }
        if !m.guests.isEmpty {
            heading("Guests")
            add(m.guests.joined(separator: ", "))
        }
        if !m.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            heading("Minutes")
            for block in Markdown.blocks(m.notes) {
                let plain: ([MarkdownRun]) -> String = { $0.map(\.text).joined() }
                switch block {
                case .heading(_, let runs): add(plain(runs), size: 12, bold: true, paragraph: style(space: 3, before: 6))
                case .paragraph(let runs): add(plain(runs))
                case .bullet(let depth, let runs): add("•  " + plain(runs), paragraph: style(space: 2, indent: CGFloat(depth - 1) * 16 + 8, hang: 12))
                case .quote(let runs): add(plain(runs), color: grey, paragraph: style(indent: 14))
                case .code(let code): add(code, size: 10)
                case .rule, .blank, .numbered, .table: break
                }
            }
        }
        if !m.votes.isEmpty {
            heading("Motions & votes")
            for (i, v) in m.votes.enumerated() {
                add("\(i + 1). \(v.motion)" + (v.result.isEmpty ? "" : "  (\(v.result.capitalized))"), bold: true, paragraph: style(space: 2, before: 4, hang: 14))
                var lines: [String] = []
                if !v.movedBy.isEmpty || !v.secondedBy.isEmpty { lines.append([v.movedBy.isEmpty ? "" : "Moved by \(v.movedBy)", v.secondedBy.isEmpty ? "" : "Seconded by \(v.secondedBy)"].filter { !$0.isEmpty }.joined(separator: "; ")) }
                if !v.inFavor.isEmpty { lines.append("For (\(v.inFavor.count)): \(v.inFavor.joined(separator: ", "))") }
                if !v.opposed.isEmpty { lines.append("Against (\(v.opposed.count)): \(v.opposed.joined(separator: ", "))") }
                if !v.abstained.isEmpty { lines.append("Abstained (\(v.abstained.count)): \(v.abstained.joined(separator: ", "))") }
                for line in lines { add(line, size: 10.5, color: grey, paragraph: style(space: 1, indent: 14)) }
            }
        }
        if !m.actionItems.isEmpty {
            heading("Action items")
            for a in m.actionItems {
                let tail = [a.owner.isEmpty ? "" : "Owner: \(a.owner)", a.due.isEmpty ? "" : "Due: \(a.due)"].filter { !$0.isEmpty }.joined(separator: " · ")
                add("•  \(a.description)" + (tail.isEmpty ? "" : "  —  \(tail)"), paragraph: style(space: 2, indent: 8, hang: 12))
            }
        }
        if !m.nextMeeting.isEmpty { heading("Next meeting"); add(m.nextMeeting) }
        if !m.recordedBy.isEmpty { add("Recorded by \(m.recordedBy)", size: 10.5, color: grey, paragraph: style(before: 18)) }
        return out
    }
}
