// Sheets of the Notes page since version 1.1.0: a new note from a template, and choosing a record to link to.
import SwiftUI
import MyBusinessManagerCore

/// A new note: its title, and the words it starts with.
struct NewNoteSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let templates: [NoteTemplate]
    /// title, the template chosen (nil = empty) → what went wrong, nil when made
    let create: (String, NoteTemplate?) -> String?
    /// asks, and deletes one of your own templates; true when it went
    let delete: (NoteTemplate) -> Bool
    @State private var title = ""
    @State private var chosen = ""
    @State private var gone: Set<String> = []
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        let shown = templates.filter { !gone.contains($0.id) }
        SheetBox(title: "New note", width: 520) {
            Labeled("Note title") { TextField("", text: $title).fieldBox().focused($focused) }
            VStack(alignment: .leading, spacing: 6) {
                Text("Start with").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                ChoiceRow(chosen: chosen.isEmpty, action: { chosen = "" }) { Text("An empty note") }
                ForEach(shown) { template in
                    HStack(spacing: 6) {
                        ChoiceRow(chosen: chosen == template.id, action: { chosen = template.id }) {
                            HStack(spacing: 8) {
                                Text(template.name)
                                if template.builtIn { Text("the app's").font(.system(size: Z(11))).foregroundStyle(p.muted) }
                            }
                        }
                        if !template.builtIn {
                            IconButton(symbol: "trash", label: "Delete the template \(template.name)", danger: true) { if delete(template) { gone.insert(template.id); if chosen == template.id { chosen = "" } } }
                        }
                    }
                }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("Save as a Template… under a note keeps its words as one of yours.").font(.system(size: Z(11))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Create") {
                    problem = create(title, shown.first { $0.id == chosen })
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { focused = true }
    }
}

/// Choosing a record to link a note to: typed words find it, as on the Search page.
struct RecordPicker: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let find: (String) -> [SearchHit]
    let choose: (SearchHit) -> Void
    @State private var words = ""
    @State private var hits: [SearchHit] = []
    @FocusState private var focused: Bool

    var body: some View {
        SheetBox(title: "Link to a record", width: 620) {
            Text("Find what the note should link to: another note, a contact, an invoice, a bill, a transaction, a document, a picture, meeting minutes, an entry of the Info page, a list, a bookmark, a calendar event. Logins & Secrets are never offered.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                TextField("Type a name, a number, a word…", text: $words).textFieldStyle(.plain).font(.system(size: Z(15))).focused($focused)
            }
            .padding(.horizontal, 10).frame(height: Z(36))
            .background(p.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(p.fieldEdge))
            if hits.isEmpty {
                EmptyHint(symbol: "link", title: Search.words(words).isEmpty ? "Type to find it" : "Nothing found", detail: Search.words(words).isEmpty ? "Every word you type has to be somewhere in the record." : "Nothing holds every word of \"\(words)\".")
                    .frame(height: Z(260))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(hits) { hit in
                            Button { session.sheet = nil; choose(hit) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: hit.page.symbol).foregroundStyle(p.accentText).frame(width: Z(22)).padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 8) { Text(hit.title).fontWeight(.semibold).lineLimit(1); Chip(text: hit.kind) }
                                        if !hit.snippet.isEmpty, hit.snippet != hit.title { Text(hit.snippet).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1) }
                                    }
                                    Spacer(minLength: 6)
                                }
                                .padding(.vertical, 7).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(height: Z(260))
            }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
            }
        }
        .onAppear { focused = true }
        .onChange(of: words) { _, typed in hits = find(typed) }
    }
}
