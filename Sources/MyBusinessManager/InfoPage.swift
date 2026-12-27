// The Info page (Business Info, Project Info, Personal Info): the groups and their sections on the left, the
// section chosen on the right. A section is a list of rows or one single record; both are shown and edited by the
// same views, from the section's fields. Logos (and, for a personal workspace, résumés) are files kept here too.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

@MainActor
final class InfoState: ObservableObject {
    @Published var groups: [InfoGroup] = []
    @Published var sections: [InfoSection] = []
    @Published var counts: [String: Int] = [:]
    /// a section's name, or "logos" / "resumes"
    @Published var chosen = ""
    @Published var rows: [JSONObject] = []
    @Published var record: JSONObject?
    @Published var logos: [InfoFile] = []
    @Published var resumes: [InfoFile] = []
    @Published var find = ""
    @Published var preview: URL?

    func load(_ files: ResourceStore, off: Set<String>) throws {
        let type = files.resource.type
        groups = InfoRegistry.groups(for: type).filter { !off.contains($0.featureKey) }
        let shown = Set(groups.map(\.key))
        sections = InfoRegistry.sections(for: type).filter { shown.contains($0.groupKey) }
        counts = files.infoCounts(sections)
        logos = shown.contains("Business Information") ? try files.infoFiles(.logos) : []
        resumes = type == .personal && shown.contains("Career") ? try files.infoFiles(.resumes) : []
        if chosen.isEmpty || (section == nil && chosen != "logos" && chosen != "resumes") { chosen = sections.first?.name ?? "" }
        try read(files)
    }

    func read(_ files: ResourceStore) throws {
        rows = []
        record = nil
        guard let section else { return }
        if section.isSingleton { record = try files.infoRecord(section) } else { rows = try files.infoRows(section) }
    }

    var section: InfoSection? { sections.first { $0.name == chosen } }

    /// The rows that hold every word typed in the Find box.
    var shownRows: [JSONObject] {
        let words = find.lowercased().split(separator: " ")
        guard !words.isEmpty, let section else { return rows }
        return rows.filter { row in
            let hay = section.fields.map { InfoValue.shown(row, $0) }.joined(separator: "\n").lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
    }
}

struct InfoPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @StateObject private var state = InfoState()

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: resource.type.infoLabel, subtitle: "Everything on record about this \(resource.type.noun)")
            HStack(alignment: .top, spacing: 14) {
                menu.frame(width: compact ? Z(224) : Z(256))
                content
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            follow(session.errand)
            reload()
        }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: model.offPages(for: resource)) { _, _ in reload() }
        .onChange(of: state.chosen) { _, _ in state.find = ""; reread() }
        .quickLookPreview($state.preview)
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files, off: model.offPages(for: resource)) } catch { model.say("\(error)", isError: true) }
    }
    /// "section|domains": show that section (from Search, a reminder, the calendar).
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("section|") else { return }
        session.errand = nil
        state.chosen = String(errand.dropFirst(8))
    }
    private func reread() {
        guard let files else { return }
        do { try state.read(files) } catch { model.say("\(error)", isError: true) }
    }
    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files) } catch { model.say("\(error)", isError: true) }
        reload()
        model.saved(in: resource)
    }

    // MARK: the groups and sections

    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(state.groups) { group in
                    GroupLabel(group.label).padding(.horizontal, 10).padding(.top, group.id == state.groups.first?.id ? 0 : 12).padding(.bottom, 4)
                    ForEach(state.sections.filter { $0.groupKey == group.key }) { section in
                        row(section.name, section.label, section.symbol, state.counts[section.name] ?? 0, single: section.isSingleton)
                    }
                    if group.key == "Business Information" { row("logos", "Logos & images", "photo.on.rectangle", state.logos.count, single: false) }
                    if group.key == "Career", resource.type == .personal { row("resumes", "Résumés", "doc.richtext", state.resumes.count, single: false) }
                }
                if state.groups.isEmpty { Text("Every group of this page is turned off in Settings › Features.").font(.system(size: Z(12))).foregroundStyle(p.muted).padding(10) }
            }
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass()
    }

    private func row(_ name: String, _ label: String, _ symbol: String, _ count: Int, single: Bool) -> some View {
        ChoiceRow(chosen: state.chosen == name, action: { state.chosen = name }) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: Z(12), weight: .medium)).foregroundStyle(state.chosen == name ? p.accentText : p.muted).frame(width: Z(18))
                Text(label).lineLimit(1).foregroundStyle(state.chosen == name ? p.accentText : p.text).fontWeight(state.chosen == name ? .semibold : .regular)
                Spacer(minLength: 4)
                if single { if count > 0 { Image(systemName: "checkmark").font(.system(size: Z(10), weight: .bold)).foregroundStyle(p.muted) } }
                else if count > 0 { Text("\(count)").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted) }
            }
        }
    }

    // MARK: the section chosen

    @ViewBuilder
    private var content: some View {
        if state.chosen == "logos" {
            filesPanel(.logos, state.logos, title: "Logos & images", symbol: "photo.on.rectangle", blurb: "Logos and other pictures of the brand. One is the main logo.")
        } else if state.chosen == "resumes" {
            filesPanel(.resumes, state.resumes, title: "Résumés", symbol: "doc.richtext", blurb: "Your résumé in the forms you send it in.")
        } else if let section = state.section {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: section.symbol).font(.system(size: Z(16), weight: .medium)).foregroundStyle(p.accentText)
                    Text(section.label).font(.system(size: Z(18), weight: .bold)).lineLimit(1)
                    if !section.isSingleton, state.rows.count > 0 { Text("\(state.rows.count)").font(.system(size: Z(13))).foregroundStyle(p.muted) }
                    Spacer(minLength: 8)
                    if !section.isSingleton, state.rows.count > 6 {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass").font(.system(size: Z(11), weight: .medium)).foregroundStyle(p.muted)
                            TextField("Find", text: $state.find).textFieldStyle(.plain)
                        }
                        .padding(.horizontal, 9).frame(width: Z(170), height: Z(29))
                        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                    }
                    if section.isSingleton {
                        Button { form(section, row: state.record) } label: { Label("Edit", systemImage: "pencil") }.buttonStyle(.appPrimary)
                    } else {
                        Button { form(section, row: nil) } label: { Label("Add", systemImage: "plus") }.buttonStyle(.appPrimary)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
                if section.isSingleton { single(section) } else { list(section) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .glass()
        } else {
            EmptyHint(symbol: "building.2", title: "Nothing to show", detail: "Turn a group on in Settings › Features.").glass()
        }
    }

    private func single(_ section: InfoSection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(section.fields) { field in
                    HStack(alignment: .top, spacing: 12) {
                        Text(field.label).foregroundStyle(p.muted).frame(width: Z(190), alignment: .leading)
                        Text(InfoValue.shown(state.record, field)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 8)
                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                }
                if state.record == nil { Text("Nothing is filled in yet. Use Edit.").font(.system(size: Z(12))).foregroundStyle(p.muted).padding(.top, 10) }
            }
            .padding(.horizontal, 18).padding(.bottom, 16)
        }
    }

    private func list(_ section: InfoSection) -> some View {
        let columns = section.summaryFields
        let shown = state.shownRows
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                ForEach(Array(columns.enumerated()), id: \.offset) { i, field in
                    Text(InfoPage.short(field.label).uppercased()).frame(maxWidth: .infinity, alignment: i == 0 || !InfoPage.isNumber(field) ? .leading : .trailing).lineLimit(1)
                }
                Text("").frame(width: Z(62))
            }
            .font(.system(size: Z(11), weight: .semibold)).tracking(0.5).foregroundStyle(p.muted)
            .padding(.horizontal, 18).padding(.vertical, 6)
            if state.rows.isEmpty {
                EmptyHint(symbol: section.symbol, title: "Nothing here yet", detail: "Use Add to make the first entry of \(section.label).")
            } else if shown.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "Nothing matches", detail: "No entry has \"\(state.find)\" in it.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, row in
                            InfoRow(section: section, columns: columns, row: row, open: { detail(section, row) }, edit: { form(section, row: row) }, delete: { delete(section, row) })
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
        .padding(.bottom, 8)
    }

    /// "Ownership (e.g. 33.33%, 1/3, 100/300 shares)" → "Ownership" for a column's heading.
    static func short(_ label: String) -> String { label.split(separator: "(").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? label }
    static func isNumber(_ field: InfoField) -> Bool { [.cents, .int, .real].contains(field.kind) }

    // MARK: what the buttons do

    private func form(_ section: InfoSection, row: JSONObject?) {
        guard let files else { return }
        let isMileage = section.name == "mileage"
        session.sheet = .panel(Panel(InfoFormSheet(section: section, row: row, save: { typed in
            do {
                if section.isSingleton {
                    guard Confirm.ask("Save changes?", message: "Save the changes to \(section.label)?") else { return "" }
                    try files.saveInfoRecord(section, typed)
                } else if let id = row?[section.pk]?.int {
                    guard Confirm.ask("Save changes?", message: "Save the changes to this entry of \(section.label)?") else { return "" }
                    try files.saveInfoRow(section, id: id, typed)
                } else {
                    try files.saveInfoRow(section, id: nil, typed)
                }
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }, savedTrips: isMileage ? ((try? files.savedTrips()) ?? []) : [],
           ownRates: isMileage ? (model.store?.ownMileageRates() ?? []) : [],
           keepTrip: isMileage ? { name, destination, purpose, miles in
               do { try files.saveTrip(name: name, destination: destination, purpose: purpose, miles: miles); return nil } catch { return "\(error)" }
           } : nil)))
    }

    private func detail(_ section: InfoSection, _ row: JSONObject) {
        guard let files else { return }
        // (Edit takes the entry as it is NOW: what was done in this sheet since it opened, a value added, is in it)
        let now: () -> JSONObject = { ((try? files.infoRows(section)) ?? []).first { $0[section.pk]?.int == row[section.pk]?.int } ?? row }
        session.sheet = .panel(Panel(InfoDetailSheet(section: section, row: row, files: files, edit: { form(section, row: now()) }, delete: { delete(section, row) },
                                                      changed: { reload(); model.saved(in: resource) })))
    }

    private func delete(_ section: InfoSection, _ row: JSONObject) {
        guard let id = row[section.pk]?.int else { return }
        let name = section.fields.first.map { InfoValue.shown(row, $0) } ?? "this entry"
        guard Confirm.ask("Delete this entry?", message: "\"\(name)\" is removed from \(section.label).", button: "Delete", danger: true) else { return }
        session.sheet = nil
        change { try $0.deleteInfoRow(section, id: id) }
    }

    // MARK: logos and résumés

    private func filesPanel(_ kind: InfoFileKind, _ list: [InfoFile], title: String, symbol: String, blurb: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: Z(16), weight: .medium)).foregroundStyle(p.accentText)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: Z(18), weight: .bold))
                    Text(blurb).font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                Spacer(minLength: 8)
                Button {
                    let picked = Files.choose(pictures: kind == .logos)
                    if !picked.isEmpty { change { store in for u in picked { try store.addInfoFile(kind, from: u) } } }
                } label: { Label(kind == .logos ? "Add pictures" : "Add a file", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
            if list.isEmpty {
                EmptyHint(symbol: symbol, title: "Nothing here yet", detail: kind == .logos ? "Add the logo and any other pictures of the brand." : "Add your résumé as a PDF or a Word file.")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Z(190), maximum: Z(260)), spacing: 14)], alignment: .leading, spacing: 14) {
                        ForEach(list) { file in
                            InfoFileTile(file: file, url: files?.url(file.filePath), isPicture: kind == .logos, hasPrimary: kind.hasPrimary,
                                         look: { if let url = files?.url(file.filePath), Files.isThere(url, (file.label ?? "").isEmpty ? file.originalFilename : (file.label ?? ""), model) { state.preview = url } },
                                         makeMain: { change { try $0.updateInfoFile(kind, id: file.id, label: file.label, primary: true) } },
                                         rename: { relabel(kind, file) },
                                         delete: {
                                             guard Confirm.ask("Delete this file?", message: "\"\(file.originalFilename)\" is moved to the Trash.", button: "Delete", danger: true) else { return }
                                             change { try $0.deleteInfoFile(kind, id: file.id) }
                                         })
                        }
                    }
                    .padding(.horizontal, 18).padding(.bottom, 16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glass()
    }

    private func relabel(_ kind: InfoFileKind, _ file: InfoFile) {
        session.sheet = .ask(Ask(title: "Label", message: "A few words to tell this file from the others.", label: "Label", initial: file.label ?? "", button: "Save") { typed in
            guard Confirm.ask("Save changes?", message: "Save the label of \"\(file.originalFilename)\"?") else { return "" }
            guard let files else { return "" }
            do {
                try files.updateInfoFile(kind, id: file.id, label: typed)
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        })
    }
}

private struct InfoRow: View {
    @Environment(\.palette) private var p
    let section: InfoSection
    let columns: [InfoField]
    let row: JSONObject
    let open: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(columns.enumerated()), id: \.offset) { i, field in
                let number = InfoPage.isNumber(field)
                Group {
                    if field.kind == .bool {
                        if InfoValue.typed(row, field) == "true" { Chip(text: InfoPage.short(field.label), fill: p.selection, ink: p.accentText) } else { Text("") }
                    } else {
                        Text(InfoValue.shown(row, field)).fontWeight(i == 0 ? .semibold : .regular).foregroundStyle(i == 0 ? p.text : p.text.opacity(0.85)).lineLimit(1).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: i == 0 || !number ? .leading : .trailing)
            }
            HStack(spacing: 2) {
                IconButton(symbol: "pencil", label: "Edit this entry", action: edit)
                IconButton(symbol: "trash", label: "Delete this entry", danger: true, action: delete)
            }
            .frame(width: Z(62), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .contextMenu {
            Button("Open", action: open)
            Button("Edit…", action: edit)
            Divider()
            Button("Delete…", role: .destructive, action: delete)
        }
    }
}

/// A tick box drawn by the app.
struct CheckBox: View {
    @Environment(\.palette) private var p
    let label: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 7) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: Z(16))).foregroundStyle(on ? p.accent : p.muted)
                Text(label).foregroundStyle(p.text)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(on ? "\(label): yes" : "\(label): no")
    }
}

/// The form of any section: one box per field, of the kind the field is.
struct InfoFormSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let section: InfoSection
    let row: JSONObject?
    /// the values typed, by column → what went wrong ("" = stay), nil when saved
    let save: ([String: String]) -> String?
    /// the mileage log only: the trips kept to use again, and how one is kept (name, destination, purpose, miles → what went wrong)
    var savedTrips: [SavedTrip] = []
    /// the mileage log only: the rates the person typed in under Settings (a year the app does not have yet)
    var ownRates: [OwnMileageRate] = []
    var keepTrip: ((String, String, String, Double) -> String?)?
    @State private var typed: [String: String] = [:]
    @State private var problem: String?
    @State private var keep = false
    @State private var keepName = ""

    private func text(_ field: InfoField) -> Binding<String> { Binding(get: { typed[field.column] ?? "" }, set: { typed[field.column] = $0 }) }
    private var isNew: Bool { row == nil || (section.isSingleton && row == nil) }

    var body: some View {
        // short boxes sit two to a line; long text takes the whole width
        let lines = InfoFormSheet.lines(section.fields)
        SheetBox(title: section.isSingleton ? section.label : (row == nil ? "New entry: \(section.label)" : "Edit: \(section.label)"), width: 620) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if section.name == "mileage" { mileageExtras }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, pair in
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(pair) { field in box(field).frame(maxWidth: .infinity, alignment: .leading) }
                            if pair.count == 1, pair[0].kind != .text { Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
                        }
                    }
                }
                .padding(.trailing, 4)
            }
            .frame(maxHeight: Z(470))
            .fixedSize(horizontal: false, vertical: lines.count <= 7)
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(row == nil && !section.isSingleton ? "Add" : "Save") {
                    // (a trip to keep is checked first: the entry is not saved with the saved trip refused)
                    if keep, let keepTrip {
                        guard let miles = Double((typed["miles"] ?? "").replacingOccurrences(of: ",", with: "")), miles > 0 else { problem = "Type the miles first: they are kept with the saved trip."; return }
                        if let wrong = keepTrip(keepName, typed["destination"] ?? "", typed["purpose"] ?? "", miles) { problem = wrong; return }
                        keep = false
                    }
                    problem = save(typed)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary)
                .disabled(section.fields.contains { $0.required && (typed[$0.column] ?? "").trimmingCharacters(in: .whitespaces).isEmpty })
            }
        }
        .onAppear {
            for field in section.fields {
                typed[field.column] = row == nil ? (field.defaultValue ?? (field.kind == .bool ? "false" : "")) : InfoValue.typed(row, field)
            }
        }
    }

    /// The mileage log's own additions: a saved trip fills the form in, the day's IRS rate is said, and this
    /// trip can be kept to use again.
    @ViewBuilder private var mileageExtras: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !savedTrips.isEmpty, row == nil {
                HStack(spacing: 8) {
                    Text("Saved trips").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    Flow(spacing: 6) {
                        ForEach(savedTrips) { trip in
                            Button {
                                typed["destination"] = trip.destination
                                typed["purpose"] = trip.purpose
                                typed["miles"] = trip.miles == trip.miles.rounded() ? String(Int(trip.miles)) : String(trip.miles)
                            } label: { Chip(text: trip.name) }.buttonStyle(.plain).help("\(trip.destination.isEmpty ? "" : trip.destination + ", ")\(LineItem.quantityText(trip.miles)) miles")
                        }
                    }
                }
            }
            if let rate = MileageRates.rate(on: typed["trip_date"] ?? "", own: ownRates) {
                let typedRate = (typed["deductible_rate_cents"] ?? "").trimmingCharacters(in: .whitespaces)
                Label(rate.known
                      ? "The IRS rate for that day is \(LineItem.quantityText(rate.cents))¢ a mile\(typedRate.isEmpty ? ": leave the rate empty and it is filled in" : "")."
                      : "This version of the app has no IRS rate for that day. The last one, \(LineItem.quantityText(rate.cents))¢ a mile, is used if you leave the rate empty. Once the IRS names the year's rate, add it under Settings › Mileage rates and new trips use it.",
                      systemImage: rate.known ? "info.circle" : "exclamationmark.triangle").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            if keepTrip != nil, row == nil {
                HStack(spacing: 8) {
                    Toggle("", isOn: $keep).toggleStyle(.switch).labelsHidden().controlSize(.small)
                    Text("Keep this trip to use again").font(.system(size: Z(12)))
                    if keep { TextField("Its name, like Office to the post office and back", text: $keepName).fieldBox() }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    static func lines(_ fields: [InfoField]) -> [[InfoField]] {
        var out: [[InfoField]] = []
        for field in fields {
            if field.kind != .text, let last = out.last, last.count == 1, last[0].kind != .text { out[out.count - 1].append(field) } else { out.append([field]) }
        }
        return out
    }

    @ViewBuilder
    private func box(_ field: InfoField) -> some View {
        let label = field.label + (field.required ? " (needed)" : "")
        switch field.kind {
        case .bool:
            CheckBox(label: field.label, on: Binding(get: { typed[field.column] == "true" }, set: { typed[field.column] = $0 ? "true" : "false" })).padding(.top, 20)
        case .text:
            Labeled(label) { NotesBox(text: text(field), height: 54) }
        case .date:
            Labeled(label) { DayField(day: text(field), optional: !field.required) }
        case .string where !field.options.isEmpty:
            let now = typed[field.column] ?? ""
            let all = field.options + (now.isEmpty || field.options.contains(now) ? [] : [now])
            Labeled(label) { ChoiceMenu(choices: [(value: "", label: "—", depth: 0)] + all.map { (value: $0, label: InfoFormSheet.words($0), depth: 0) }, selection: text(field)) }
        case .cents, .int, .real:
            Labeled(InfoFormSheet.moneyLabel(label, isMoney: field.kind == .cents)) { TextField("", text: text(field)).fieldBox().multilineTextAlignment(.trailing) }
        case .string:
            Labeled(label) { TextField("", text: text(field)).fieldBox() }
        }
    }

    /// "tax_federal_estimated" → "Tax federal estimated" for a choice kept in the file as a key.
    /// A money box's label says "($)" once: some labels of the registry already end with it ("Renewal cost ($)"),
    /// and the form added it again.
    static func moneyLabel(_ label: String, isMoney: Bool) -> String {
        isMoney && !label.contains("($)") ? "\(label) ($)" : label
    }

    static func words(_ option: String) -> String {
        guard option.contains("_"), option == option.lowercased() else { return option }
        let spaced = option.replacingOccurrences(of: "_", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }
}

/// One entry read in full, with Edit and Delete; a property also shows what it was worth over time.
struct InfoDetailSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let section: InfoSection
    let row: JSONObject
    let files: ResourceStore
    let edit: () -> Void
    let delete: () -> Void
    let changed: () -> Void
    @State private var values: [JSONObject] = []
    @State private var asOf = Clock.today()
    @State private var worth = ""
    @State private var problem: String?

    var body: some View {
        SheetBox(title: section.fields.first.map { InfoValue.shown(row, $0) } ?? section.label, width: 560) {
            Text(section.label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(section.fields) { field in
                        HStack(alignment: .top, spacing: 12) {
                            Text(InfoPage.short(field.label)).foregroundStyle(p.muted).frame(width: Z(170), alignment: .leading)
                            Text(field.options.isEmpty ? InfoValue.shown(row, field) : InfoFormSheet.words(InfoValue.shown(row, field))).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 6)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                    if section.name == "properties", let id = row[section.pk]?.int { history(id) }
                }
            }
            .frame(maxHeight: Z(440))
            .fixedSize(horizontal: false, vertical: section.fields.count <= 9 && section.name != "properties")
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button { delete() } label: { Label("Delete…", systemImage: "trash") }.buttonStyle(.appDanger)
                Spacer()
                Button("Close") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button { edit() } label: { Label("Edit", systemImage: "pencil") }.buttonStyle(.appPrimary)
            }
        }
        .onAppear { read() }
    }

    private func read() {
        guard section.name == "properties", let id = row[section.pk]?.int else { return }
        values = (try? files.propertyValues(id)) ?? []
    }

    private func history(_ id: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What it was worth, over time").font(.system(size: Z(13), weight: .semibold)).padding(.top, 14)
            if values.isEmpty { Text("No value recorded yet.").font(.system(size: Z(12))).foregroundStyle(p.muted) }
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                HStack(spacing: 10) {
                    Text(value["as_of_date"]?.string ?? "").monospacedDigit().frame(width: Z(90), alignment: .leading)
                    Text(Money.text(Cents.from(value["value"]) ?? 0, cents: true)).fontWeight(.semibold).monospacedDigit().frame(width: Z(130), alignment: .trailing)
                    Text(value["notes"]?.string ?? "").foregroundStyle(p.muted).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    IconButton(symbol: "trash", label: "Delete this value", danger: true) {
                        guard let valueID = value["value_id"]?.int, Confirm.ask("Delete this value?", message: "The value of \(value["as_of_date"]?.string ?? "") is removed.", button: "Delete", danger: true) else { return }
                        run { try files.deletePropertyValue(id, valueID: valueID) }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                Labeled("As of") { DayField(day: $asOf) }
                Labeled("Worth ($)") { TextField("0.00", text: $worth).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(140))
                Button("Add Value") {
                    guard let cents = Cents.parse(worth), cents >= 0 else { problem = "Type what it was worth as a number, like 455,000."; return }
                    guard Confirm.ask("Add this value?", message: "\(Money.text(cents, cents: true)) as of \(asOf). The property's current value becomes its latest entry.", button: "Add") else { return }
                    run { try files.addPropertyValue(id, asOf: asOf, cents: cents, notes: nil); worth = "" }
                }
                .buttonStyle(.app).disabled(worth.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 4)
        }
    }

    private func run(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "\(error)" }
        read()
        changed()
    }
}

/// A logo or a résumé as a tile.
private struct InfoFileTile: View {
    @Environment(\.palette) private var p
    let file: InfoFile
    let url: URL?
    let isPicture: Bool
    let hasPrimary: Bool
    let look: () -> Void
    let makeMain: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: look) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.dark ? Color.white.opacity(0.08) : Color.white.opacity(0.7))
                    if isPicture, let url, let image = NSImage(contentsOf: url) {
                        Image(nsImage: image).resizable().scaledToFit().padding(10)
                    } else {
                        Image(systemName: Files.symbol(for: file.originalFilename)).font(.system(size: Z(34), weight: .light)).foregroundStyle(p.muted)
                    }
                }
                .frame(height: Z(118))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Look at \(file.originalFilename)")
            HStack(spacing: 6) {
                Text(file.label ?? file.originalFilename).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                if hasPrimary, file.isPrimary { Chip(text: "Main", fill: p.selection, ink: p.accentText) }
            }
            if file.label != nil { Text(file.originalFilename).font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle) }
            HStack(spacing: 2) {
                if hasPrimary, !file.isPrimary { Button("Make Main", action: makeMain).buttonStyle(.appCompact) }
                Spacer(minLength: 0)
                IconButton(symbol: "tag", label: "Label \(file.originalFilename)", action: rename)
                if let url { IconButton(symbol: "folder", label: "Show \(file.originalFilename) in the Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                IconButton(symbol: "trash", label: "Delete \(file.originalFilename)", danger: true, action: delete)
            }
        }
        .padding(10)
        .background(p.dark ? Color.white.opacity(0.05) : Color(20, 33, 58, 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
