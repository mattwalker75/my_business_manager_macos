// History: what was deleted lately, to put back, and earlier versions of notes and records, to look at and to
// restore. What is kept and how is in the core (History.swift); it lives in the app's own folder on this Mac.
import SwiftUI
import MyBusinessManagerCore

struct HistoryPage: View {
    enum Tab: Hashable { case deleted, versions }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var tab = Tab.deleted
    @State private var deleted: [DeletedGroup] = []
    @State private var versions: [HistoryEntry] = []
    @State private var filter = ""
    /// only the versions of this one file (the Notes page's Versions button), with the name to say
    @State private var only: (path: String, name: String)?
    @State private var noteTitles: [String: String] = [:]
    @State private var room = 0

    private var files: ResourceStore? { model.files(of: resource) }
    private var isOn: Bool { model.store?.history.isOn == true }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "History", subtitle: "What was deleted lately, and how things were before they were changed") {
                Button { clear() } label: { Label("Clear History…", systemImage: "trash") }.buttonStyle(.app).disabled(deleted.isEmpty && versions.isEmpty)
            }
            HStack(spacing: 12) {
                Switcher(choices: [(Tab.deleted, "Recently deleted"), (Tab.versions, "Earlier versions")], choice: $tab)
                TextField(tab == .deleted ? "Filter by a word" : "Filter by a word, like a name or Invoice", text: $filter).fieldBox().frame(maxWidth: Z(300))
                Spacer(minLength: 0)
                Text(room > 0 ? "Kept with the records: \(Files.size(room))" : "").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 14) {
                    if tab == .deleted { deletedCard } else { versionsCard }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear { follow(session.errand); files?.tidyHistory(); reload() }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
    }

    /// "versions|<path>": the earlier versions of one file (a note), from that page's own button.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("versions|") else { return }
        session.errand = nil
        let path = String(errand.dropFirst(9))
        tab = .versions
        only = (path, History.fileTitleForPage(path))
        reload()
    }

    private func reload() {
        guard let files else { return }
        deleted = files.recentlyDeleted()
        versions = files.earlierVersions()
        var titles: [String: String] = [:]
        for note in (try? files.notes(takingIn: false)) ?? [] { titles[note.filePath] = note.title }
        noteTitles = titles
        room = files.historySize()
    }

    private func matches(_ words: [String]) -> Bool {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || words.contains { $0.lowercased().contains(q) }
    }

    /// What a version is called: a note's file goes by the note's title.
    private func name(_ entry: HistoryEntry) -> String { entry.isRow ? entry.title : (noteTitles[entry.path] ?? entry.title) }

    // MARK: recently deleted

    private var deletedCard: some View {
        let shown = deleted.filter { group in matches([group.title, group.what] + group.entries.map(\.title)) }
        return VStack(alignment: .leading, spacing: 0) {
            Text("Deleted in the last \(History.keepDeletedDays) days").font(.system(size: Z(15), weight: .bold)).padding(.bottom, 6)
            if shown.isEmpty {
                EmptyHint(symbol: "trash", title: deleted.isEmpty ? "Nothing was deleted lately" : "Nothing matches",
                          detail: deleted.isEmpty ? (isOn ? "What you delete on any page shows here for \(History.keepDeletedDays) days, to put back. Logins & Secrets never do." : "History is not being kept in this run.") : "No deleted thing has that word.").frame(height: Z(170))
            }
            ForEach(shown) { group in
                HStack(alignment: .top, spacing: 10) {
                    Chip(text: group.what)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(group.title.isEmpty ? group.what : group.title).fontWeight(.semibold).lineLimit(1)
                        Text("Deleted \(Says.moment(group.at))\(group.others > 0 ? ", with \(group.others) more thing\(group.others == 1 ? "" : "s") that went with it" : "")").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                    Spacer(minLength: 8)
                    Button("Look") { look(group.lead, group: group) }.buttonStyle(.appCompact)
                    Button("Put Back") { putBack(group) }.buttonStyle(.appCompact)
                }
                .padding(.vertical, 8)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
        }
        .card(padding: 18)
    }

    private func putBack(_ group: DeletedGroup) {
        guard let files else { return }
        guard Confirm.ask("Put \"\(group.title)\" back?", message: "It returns to \(group.page?.label(for: resource.type) ?? "its page") as it was\(group.others > 0 ? ", with the \(group.others) thing\(group.others == 1 ? "" : "s") that went with it" : "").", button: "Put Back") else { return }
        do {
            let result = try files.putBack(group)
            model.saved(in: resource)
            reload()
            if result.back == 0 { model.say("\"\(group.title)\" is there already: nothing had to be put back.") }
            else { model.say("\"\(group.title)\" is back") }
        } catch { model.say("\(error)", isError: true) }
    }

    // MARK: earlier versions

    private var versionsCard: some View {
        let shown = versions.filter { entry in (only == nil || entry.path == only?.path) && matches([name(entry), entry.what]) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(only.map { "Earlier versions of \"\(noteTitles[$0.path] ?? $0.name)\"" } ?? "Earlier versions, the last \(History.keepVersionsDays) days").font(.system(size: Z(15), weight: .bold))
                Spacer(minLength: 8)
                if only != nil { Button("Show Everything") { only = nil }.buttonStyle(.appCompact) }
            }
            .padding(.bottom, 6)
            if shown.isEmpty {
                EmptyHint(symbol: "clock.arrow.circlepath", title: versions.isEmpty ? "No earlier versions yet" : "Nothing matches",
                          detail: versions.isEmpty ? (isOn ? "When a note or a record is changed, how it was before is kept here, to look at and to restore." : "History is not being kept in this run.") : (only != nil ? "This one has not been changed since history began to be kept." : "No version has that word.")).frame(height: Z(170))
            }
            ForEach(shown) { entry in
                HStack(alignment: .top, spacing: 10) {
                    Chip(text: entry.what)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name(entry)).fontWeight(.semibold).lineLimit(1)
                        Text("As it was until \(Says.moment(entry.at))").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                    Spacer(minLength: 8)
                    Button("Look") { look(entry, group: nil) }.buttonStyle(.appCompact)
                    Button("Restore") { restore(entry) }.buttonStyle(.appCompact)
                }
                .padding(.vertical, 8)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
        }
        .card(padding: 18)
    }

    private func restore(_ entry: HistoryEntry) {
        guard let files else { return }
        // (some things are only looked at here: an invoice, a paid bill. Said before anything is asked.)
        if let why = files.whyNotRestored(entry) { model.say(why, isError: true); return }
        guard Confirm.ask("Make \"\(name(entry))\" as it was \(Says.moment(entry.at))?", message: "How it is now becomes an earlier version, so this can be taken back.", button: "Restore") else { return }
        do {
            try files.restoreVersion(entry)
            model.saved(in: resource)
            reload()
            model.say("\"\(name(entry))\" is as it was \(Says.moment(entry.at))")
        } catch { model.say("\(error)", isError: true) }
    }

    private func look(_ entry: HistoryEntry, group: DeletedGroup?) {
        guard let files else { return }
        session.sheet = .panel(Panel(HistoryLookSheet(files: files, entry: entry, group: group, name: name(entry))))
    }

    private func clear() {
        guard let files else { return }
        guard Confirm.ask("Clear the history of \(resource.name)?", message: "Every earlier version and everything under Recently deleted is forgotten for good. Your records as they are now are not touched.", button: "Clear History", danger: true) else { return }
        files.clearHistory()
        reload()
        model.say("The history of \(resource.name) was cleared")
    }
}

extension History {
    /// A name for a file until a better one is known (a note's title is looked up by the page).
    static func fileTitleForPage(_ path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    }
}

/// What a kept thing held, beside how it is now.
struct HistoryLookSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let entry: HistoryEntry
    let group: DeletedGroup?
    let name: String

    /// the fields of an entry of a list, or of a single record kept as a whole file
    private var then: JSONObject? {
        if let row = entry.row { return row }
        guard entry.path.lowercased().hasSuffix(".json"), let text = files.words(of: entry), let json = try? JSON.parse(Data(text.utf8)) else { return nil }
        return json.object
    }
    private var now: JSONObject? {
        if entry.isRow { return files.currentRow(for: entry) }
        guard entry.path.lowercased().hasSuffix(".json"), let bytes = try? Data(contentsOf: files.url(entry.path)), let json = try? JSON.parse(bytes) else { return nil }
        return json.object
    }

    static func words(_ value: JSONValue?) -> String {
        switch value {
        case .none, .some(.null): return "—"
        case .some(.string(let s)): return s.isEmpty ? "—" : s
        case .some(.bool(let b)): return b ? "Yes" : "No"
        case .some(.int(let i)): return String(i)
        case .some(let other): return JSON.compact(other)
        }
    }
    /// Keys that hold money, in dollars, as the files keep it.
    static let moneyKeys: Set<String> = ["amount", "total", "subtotal", "tax", "cost", "premium", "planned", "unit_price", "price", "renewal_cost", "current_balance",
                                         "original_principal", "value", "purchase_price", "current_value", "hourly_rate", "opening_balance"]

    /// A value as a person reads it, by what its key says it is: a time in this Mac's own hours, money with its sign.
    static func words(_ value: JSONValue?, key: String) -> String {
        if key.hasSuffix("_at"), let stamp = value?.string, Clock.date(fromStamp: stamp) != nil { return Says.moment(stamp) }
        if moneyKeys.contains(key), let dollars = value?.double, let cents = Cents.whole(dollars) { return Money.text(cents, cents: true) }
        return words(value)
    }

    static func label(_ key: String) -> String {
        let plain = key.replacingOccurrences(of: "_", with: " ")
        return plain.prefix(1).uppercased() + plain.dropFirst()
    }

    var body: some View {
        SheetBox(title: "\(entry.what): \(name)", width: 700) {
            Text(entry.kind == .deleted ? "As it was when it was deleted, \(Says.moment(entry.at))." : "As it was until it was changed, \(Says.moment(entry.at)). What differs from now is marked.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            if let then {
                let current = entry.kind == .changed ? now : nil
                let keys = then.keys.filter { !History.hidden.contains($0) }
                HStack(spacing: 10) {
                    Text("").frame(width: Z(170), alignment: .leading)
                    Text(entry.kind == .deleted ? "IT HELD" : "THEN").frame(maxWidth: .infinity, alignment: .leading)
                    if current != nil { Text("NOW").frame(maxWidth: .infinity, alignment: .leading) }
                }
                .font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(keys, id: \.self) { key in
                            let differs = current != nil && current?[key] != then[key]
                            HStack(alignment: .top, spacing: 10) {
                                Text(HistoryLookSheet.label(key)).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted).frame(width: Z(170), alignment: .leading)
                                Text(HistoryLookSheet.words(then[key], key: key)).fontWeight(differs ? .semibold : .regular).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                                if let current { Text(HistoryLookSheet.words(current[key], key: key)).foregroundStyle(differs ? p.accentText : p.muted).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                            }
                            .padding(.vertical, 5).padding(.horizontal, 4)
                            .background(differs ? p.accent.opacity(0.08) : Color.clear)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(maxHeight: Z(380))
            } else if let text = files.words(of: entry), isWords {
                ScrollView {
                    Text(text.isEmpty ? "(It was empty.)" : text).font(.system(size: Z(13), design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .frame(maxHeight: Z(380))
                .background(p.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text("A file: \(entry.title), \(Files.size(entry.bytes)). Put it back to look at it.").foregroundStyle(p.muted)
            }
            if let group, group.others > 0 {
                Text("Deleted with it: \(group.entries.filter { $0.id != entry.id }.prefix(6).map { "\($0.what) \"\($0.title)\"" }.joined(separator: ", "))\(group.others > 6 ? "…" : "").")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Close") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
    }

    /// whether the kept file is words to read (a note, minutes) and not a picture or a PDF
    private var isWords: Bool { ["md", "txt", "json", "csv"].contains((entry.path as NSString).pathExtension.lowercased()) }
}

extension History {
    /// Keys of an entry that mean nothing to a person looking at it.
    static let hidden: Set<String> = ["byte_size", "sort_order", "slug"]
}
