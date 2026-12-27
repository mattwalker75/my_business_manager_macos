// The Tools pages: the Calendar (everything with a date, and events of your own), Search (one box over
// everything the resource holds, except Logins & Secrets), and Backup (this resource as a .zip, a year-end
// package for an accountant, the whole data folder, and making a resource again from a backup).
import SwiftUI
import UniformTypeIdentifiers
import AppKit
import PDFKit
import MyBusinessManagerCore

// MARK: Calendar

/// A colour for a kind of reminder on the calendar.
private func reminderColor(_ r: Reminder, _ p: Palette) -> Color {
    if r.isOverdue { return p.negative }
    switch r.kind {
    case "invoice": return p.chartMain
    case "bill", "loan", "recurring_expense": return Color(226, 126, 44)
    case "calendar_event": return Color(142, 110, 214)
    case "action_item", "milestone": return Color(38, 166, 154)
    default: return Color(96, 150, 84)
    }
}

struct CalendarPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var year = Calendar.current.component(.year, from: Clock.now())
    @State private var month = Calendar.current.component(.month, from: Clock.now())
    @State private var reminders: [Reminder] = []

    private var files: ResourceStore? { model.files(of: resource) }
    private var calendar: Calendar { Calendar.current }

    /// The 42 days shown: the month, with the days of the weeks it starts and ends in.
    private var days: [String] {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1, hour: 12)) else { return [] }
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0 - lead, to: first).map { Clock.today($0) } }
    }

    var body: some View {
        let shown = days
        let today = Clock.today()
        let byDay = Dictionary(grouping: reminders, by: \.dueDate)
        VStack(spacing: 0) {
            PageHeader(title: "Calendar", subtitle: "Everything with a date, from every page") {
                Button("Today") { year = calendar.component(.year, from: Clock.now()); month = calendar.component(.month, from: Clock.now()) }.buttonStyle(.app)
                Button { editEvent(nil, on: today) } label: { Label("Add event", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    IconButton(symbol: "chevron.left", label: "The month before") { step(-1) }
                    Text(Says.month(year, month)).font(.system(size: Z(18), weight: .bold)).frame(minWidth: Z(170))
                    IconButton(symbol: "chevron.right", label: "The month after") { step(1) }
                    Spacer()
                    let count = reminders.filter { $0.dueDate.hasPrefix(String(format: "%04d-%02d", year, month)) }.count
                    Text("\(count) this month · drag one onto another day to move it").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(calendar.shortWeekdaySymbols[(i + calendar.firstWeekday - 1) % 7].uppercased()).font(.system(size: Z(11), weight: .semibold)).tracking(0.5).foregroundStyle(p.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { week in
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { d in
                                let day = shown.indices.contains(week * 7 + d) ? shown[week * 7 + d] : ""
                                DayCell(day: day, inMonth: day.hasPrefix(String(format: "%04d-%02d", year, month)), isToday: day == today, reminders: byDay[day] ?? [],
                                        resource: resource.id, open: { openDay(day) }, dropped: { id in move(id, to: day) })
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .glass()
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            follow(session.errand)
            reload()
        }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: month) { _, _ in reload() }
        .onChange(of: year) { _, _ in reload() }
    }

    private func step(_ by: Int) {
        var m = month + by, y = year
        if m < 1 { m = 12; y -= 1 } else if m > 12 { m = 1; y += 1 }
        year = y
        month = m
    }

    private func reload() {
        guard let files, let from = days.first, let to = days.last else { return }
        reminders = files.reminders(from: from, to: to, off: model.offPages(for: resource), snoozed: model.snoozed[resource.id] ?? [])
    }

    /// "day|2026-12-29": show that day's month and open the day.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("day|") else { return }
        session.errand = nil
        let day = String(errand.dropFirst(4))
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return }
        year = parts[0]
        month = parts[1]
        reload()
        openDay(day)
    }

    private func move(_ id: String, to day: String) {
        guard let r = reminders.first(where: { $0.id == id }), !day.isEmpty else { return }
        model.reschedule(r, to: day, in: resource)
    }

    private func openDay(_ day: String) {
        guard !day.isEmpty, let files else { return }
        session.sheet = .panel(Panel(DaySheet(day: day, resource: resource, files: files, addEvent: { editEvent(nil, on: day) }, editEvent: { editEvent($0, on: day) })))
    }

    private func editEvent(_ event: CalendarEvent?, on day: String) {
        guard let files else { return }
        session.sheet = .panel(Panel(EventSheet(event: event, day: day) { title, date, time, notes in
            do {
                if event != nil, !Confirm.ask("Save changes?", message: "Save the changes to \"\(title.trimmingCharacters(in: .whitespaces))\"?") { return "" }
                try files.saveEvent(id: event?.id, title: title, date: date, time: time, notes: notes)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        } delete: {
            guard let event, Confirm.ask("Delete event?", message: "\"\(event.title)\" is removed from the calendar.", button: "Delete", danger: true) else { return }
            do { try files.deleteEvent(id: event.id) } catch { model.say("\(error)", isError: true) }
            session.sheet = nil
            model.saved(in: resource)
        }))
    }
}

private struct DayCell: View {
    @Environment(\.palette) private var p
    let day: String
    let inMonth: Bool
    let isToday: Bool
    let reminders: [Reminder]
    /// the resource these reminders are of: a drag says so, and a day takes only its own (`DragTag`)
    let resource: Int
    let open: () -> Void
    let dropped: (String) -> Void
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(String(Int(day.suffix(2)) ?? 0)).font(.system(size: Z(12), weight: isToday ? .bold : .medium))
                .foregroundStyle(isToday ? Color.white : (inMonth ? p.text : p.muted.opacity(0.6)))
                .frame(width: Z(22), height: Z(22)).background(isToday ? p.accent : .clear, in: Circle())
            ForEach(reminders.prefix(3)) { r in
                HStack(spacing: 4) {
                    Circle().fill(reminderColor(r, p)).frame(width: Z(6), height: Z(6))
                    Text(r.title).font(.system(size: Z(11))).lineLimit(1).foregroundStyle(inMonth ? p.text : p.muted)
                }
                .padding(.horizontal, 5).padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(reminderColor(r, p).opacity(p.dark ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .draggable(DragTag.text("reminder", resource: resource, id: r.id))
                .help("\(r.kindLabel): \(r.title)")
            }
            if reminders.count > 3 { Text("+\(reminders.count - 3) more").font(.system(size: Z(10), weight: .semibold)).foregroundStyle(p.muted).padding(.leading, 5) }
            Spacer(minLength: 0)
        }
        .padding(5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(targeted ? p.selection : (hovering ? p.hover : (inMonth ? (p.dark ? Color.white.opacity(0.04) : Color.white.opacity(0.45)) : .clear)), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(isToday ? p.accent.opacity(0.7) : p.rule, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = DragTag.ids(in: ids, kind: "reminder", resource: resource).first else { return false }
            dropped(id)
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(day), \(reminders.count) item\(reminders.count == 1 ? "" : "s")")
    }
}

/// One day: what is due on it, each with Complete, Snooze, Move and Open; and Add event.
struct DaySheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let day: String
    let resource: Resource
    let files: ResourceStore
    let addEvent: () -> Void
    let editEvent: (CalendarEvent) -> Void
    @State private var list: [Reminder] = []
    @State private var moving: String?
    @State private var newDay = ""

    private func read() { list = files.reminders(from: day, to: day, off: model.offPages(for: resource), snoozed: model.snoozed[resource.id] ?? []) }

    var body: some View {
        SheetBox(title: DaySheet.words(day), width: 620) {
            if list.isEmpty { Text("Nothing is due on this day.").foregroundStyle(p.muted).padding(.vertical, 6) }
            VStack(spacing: 0) {
                ForEach(list) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Circle().fill(reminderColor(r, p)).frame(width: Z(9), height: Z(9))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.title).fontWeight(.semibold).lineLimit(1)
                                Text([r.kindLabel, r.detail].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Button("Complete") { if model.complete(r, in: resource) { read() } }.buttonStyle(.appCompact)
                            Button("Snooze") { model.snooze(r, in: resource); read() }.buttonStyle(.appCompact).help("Put aside until the app is opened again")
                            Button("Move…") { moving = moving == r.id ? nil : r.id; newDay = r.dueDate }.buttonStyle(.appCompact)
                            Button("Open") { open(r) }.buttonStyle(.appCompact)
                        }
                        if moving == r.id {
                            HStack(spacing: 8) {
                                Text("Move to").font(.system(size: Z(12))).foregroundStyle(p.muted)
                                DayField(day: $newDay)
                                Button("Move") { if model.reschedule(r, to: newDay, in: resource) { moving = nil; read() } }.buttonStyle(.app).disabled(newDay == r.dueDate)
                            }
                            .padding(.leading, 19)
                        }
                    }
                    .padding(.vertical, 7)
                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                }
            }
            HStack {
                Button { addEvent() } label: { Label("Add an Event on This Day", systemImage: "plus") }.buttonStyle(.app)
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.cancelAction)
            }
        }
        .onAppear { read() }
    }

    /// An event of your own is changed here; anything else is opened where it is kept.
    private func open(_ r: Reminder) {
        if r.kind == "calendar_event", let id = Int(r.sourceID), let event = (try? files.events())?.first(where: { $0.id == id }) { editEvent(event); return }
        session.sheet = nil
        session.go(r.page, errand: r.section.map { "section|\($0)" })
    }

    /// "Tuesday, December 29, 2026"
    static func words(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return day }
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d, yyyy"
        return f.string(from: date)
    }
}

struct EventSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let event: CalendarEvent?
    let day: String
    /// title, date, time, notes → what went wrong ("" = stay)
    let save: (String, String, String, String) -> String?
    let delete: () -> Void
    @State private var title = ""
    @State private var date = ""
    @State private var time = ""
    @State private var notes = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        SheetBox(title: event == nil ? "New event" : "Event", width: 480) {
            Labeled("Title") { TextField("", text: $title).fieldBox().focused($focused) }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Day") { DayField(day: $date) }
                Labeled("Time (optional)") { TimeField(time: $time) }
                Spacer(minLength: 0)
            }
            Labeled("Notes (optional)") { NotesBox(text: $notes, height: 54) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if event != nil { Button { delete() } label: { Label("Delete…", systemImage: "trash") }.buttonStyle(.appDanger) }
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(event == nil ? "Add" : "Save") {
                    problem = save(title, date, time, notes)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            // (the file keeps "14:30"; the clock shows and hands back "2:30 PM", and Save reads either)
            title = event?.title ?? ""; date = event?.date ?? day; time = event?.time.map(TimeOfDay.shown) ?? ""; notes = event?.notes ?? ""
            focused = true
        }
    }
}

// MARK: Search

/// The words inside a document's file, read once and remembered until the file changes.
@MainActor
enum DocumentWords {
    private static var known: [String: (changed: Date, words: String)] = [:]
    /// (the assistant reads files while it works, away from the window: one reader at a time)
    private static let lock = NSLock()

    /// The words of a PDF, an old Word file, a rich text file. Other kinds are read by `FileWords` itself.
    static func read(_ file: URL) -> String? {
        lock.lock(); defer { lock.unlock() }
        let changed = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date) ?? .distantPast
        if let had = known[file.path], had.changed == changed { return had.words }
        var words = ""
        switch file.pathExtension.lowercased() {
        case "pdf":
            words = PDFDocument(url: file)?.string ?? ""
            // (a scan: its pages are pictures. The words the Mac read in them in the background, once they are read.)
            if words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return ScanWords.alreadyRead(file) }
        case let picture where ScanWords.pictures.contains(picture):
            return ScanWords.alreadyRead(file)
        case "docx", "doc", "rtf", "rtfd", "odt":
            // The kind is SAID, by the file's ending, never worked out from what the file holds: left to guess,
            // the Mac takes a web page saved under the name x.doc for a web page and loads it as one, fetching
            // its pictures and style sheets from the internet (with the internet switch off, and off the main
            // thread, which the Mac's web importer is not made for). A file that is not what its name says is
            // then simply not read.
            let kinds: [String: NSAttributedString.DocumentType] = ["docx": .officeOpenXML, "doc": .docFormat, "rtf": .rtf, "rtfd": .rtfd, "odt": .openDocument]
            let kind = kinds[file.pathExtension.lowercased()] ?? .plain
            words = (try? NSAttributedString(url: file, options: [.documentType: kind], documentAttributes: nil))?.string ?? ""
        default: return nil
        }
        // enough to find a document by; not the whole of a very long one
        known[file.path] = (changed, String(words.prefix(400_000)))
        return known[file.path]?.words
    }
}

struct SearchPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @State private var kind: String?
    /// the search that is running, and whether one is
    @State private var looking: Task<Void, Never>?
    @State private var busy = false
    @FocusState private var focused: Bool

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        let kinds = Dictionary(grouping: hits, by: \.kind).map { (name: $0.key, count: $0.value.count) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        let shown = hits.filter { kind == nil || $0.kind == kind }
        VStack(spacing: 0) {
            PageHeader(title: "Search", subtitle: "Everything in \(resource.name), except Logins & Secrets")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: Z(15), weight: .medium)).foregroundStyle(p.muted)
                    TextField("Type a name, a word, a number…", text: $query).textFieldStyle(.plain).font(.system(size: Z(16))).focused($focused)
                    if !query.isEmpty { IconButton(symbol: "xmark.circle.fill", label: "Clear what was typed") { query = "" } }
                }
                .padding(.horizontal, 12).frame(height: Z(40))
                .background(p.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.fieldEdge))
                if !kinds.isEmpty {
                    Flow(spacing: 6) {
                        Button { kind = nil } label: { Chip(text: "Everything (\(hits.count))", fill: kind == nil ? p.selection : nil, ink: kind == nil ? p.accentText : nil) }.buttonStyle(.plain)
                        ForEach(kinds, id: \.name) { k in
                            Button { kind = kind == k.name ? nil : k.name } label: { Chip(text: "\(k.name) (\(k.count))", fill: kind == k.name ? p.selection : nil, ink: kind == k.name ? p.accentText : nil) }.buttonStyle(.plain)
                        }
                    }
                }
                if model.scansWaiting > 0 {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Reading the words in \(model.scansWaiting) scan\(model.scansWaiting == 1 ? "" : "s") and photograph\(model.scansWaiting == 1 ? "" : "s"): they can be found once they are read.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                }
                if Search.words(query).isEmpty {
                    EmptyHint(symbol: "magnifyingglass", title: "Search this \(resource.type.noun)",
                              detail: "Notes, documents (and the words inside PDFs and Word files), the Ledger, invoices, bills, contacts, the Info page, bookmarks, lists, pictures and the calendar. Every word you type has to be there.")
                } else if shown.isEmpty, busy {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking…").foregroundStyle(p.muted) }.frame(maxWidth: .infinity).padding(.top, 40)
                } else if shown.isEmpty {
                    EmptyHint(symbol: "magnifyingglass", title: "Nothing found", detail: "Nothing holds every word of \"\(query)\".")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(shown) { hit in
                                Button { session.go(hit.page, errand: hit.errand) } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: hit.page.symbol).foregroundStyle(p.accentText).frame(width: Z(22)).padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 8) {
                                                Text(hit.title).fontWeight(.semibold).lineLimit(1).foregroundStyle(p.text)
                                                Chip(text: hit.kind)
                                            }
                                            if !hit.snippet.isEmpty, hit.snippet != hit.title { Text(hit.snippet).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(2).multilineTextAlignment(.leading) }
                                        }
                                        Spacer(minLength: 6)
                                        Image(systemName: "chevron.right").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).padding(.top, 4)
                                    }
                                    .padding(.horizontal, 8).padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .glass()
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            focused = true
            if let errand = session.errand, errand.hasPrefix("find|") { session.errand = nil; query = String(errand.dropFirst(5)) }
            run()
        }
        .onChange(of: query) { _, _ in run(afterAPause: true) }
        .onChange(of: model.saves[resource.id]) { _, _ in run() }
        .onDisappear { looking?.cancel() }
    }

    /// Searches for what is typed, away from the window: every file was read again on the main thread for each
    /// key pressed (the first key also read the words of every PDF and Word file), so the box stuttered and
    /// could stop for seconds. Now the letters show at once, the search waits for a short pause in the typing,
    /// and an answer to a question that is no longer the one in the box is dropped.
    private func run(afterAPause: Bool = false) {
        looking?.cancel()
        guard let files else { return }
        let asked = query, off = model.offPages(for: resource)
        if Search.words(asked).isEmpty { hits = []; kind = nil; busy = false; return }
        busy = true
        looking = Task {
            let found = await SearchPage.find(asked, in: files, off: off, pause: afterAPause ? 0.25 : 0)
            guard let found, asked == query else { return }
            hits = found
            busy = false
            if let chosen = kind, !hits.contains(where: { $0.kind == chosen }) { kind = nil }
        }
    }

    /// The hits for `asked`, found away from the main thread; nil when the search was called off meanwhile
    /// (another key was pressed, the page was left).
    static func find(_ asked: String, in files: ResourceStore, off: Set<String>, pause: Double) async -> [SearchHit]? {
        if pause > 0 { try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000)) }
        if Task.isCancelled { return nil }
        let found = await Task.detached(priority: .userInitiated) { files.search(asked, off: off) { DocumentWords.read($0) } }.value
        return Task.isCancelled ? nil : found
    }
}

// MARK: Backup

struct BackupPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var year = Calendar.current.component(.year, from: Clock.now())
    @State private var years: [Int] = []
    @State private var busy = false
    @State private var withLogins = false

    private var files: ResourceStore? { model.files(of: resource) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Backup", subtitle: "Copies to keep somewhere safe, and a package for your accountant") {
                if busy { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Saving… you can keep working").font(.system(size: Z(12))).foregroundStyle(p.muted) } }
            }
            ScrollView {
                VStack(spacing: 14) {
                    card("externaldrive", "Back up \(resource.name)",
                         "Everything this \(resource.type.noun) holds, as one file: every page's records and every file kept with them. Keep it on another disk or in the cloud.\(model.settings.backup.protect ? " It is sealed with your password for backups." : "")") {
                        Button { backUp() } label: { Label("Save a Backup…", systemImage: "arrow.down.doc") }.buttonStyle(.appPrimary).disabled(busy)
                    }
                    card("doc.zipper", "Year-end package for your accountant",
                         "One .zip for a year: every transaction as a spreadsheet, the receipts, profit and loss, the reports as a PDF, the 1099 table, the mileage log, and the invoices and bills.") {
                        ChoiceMenu(choices: years.map { (value: $0, label: String($0), depth: 0) }, selection: $year).frame(width: Z(96))
                        Button { yearEnd() } label: { Label("Save the Package…", systemImage: "arrow.down.doc") }.buttonStyle(.appPrimary).disabled(busy)
                    }
                    card("arrow.uturn.backward.circle", "Restore from a backup",
                         "Makes a resource again from a backup file made here. It always comes back as a new resource under a name you give it; nothing that is here now is replaced.") {
                        Button { restore() } label: { Label("Choose a Backup…", systemImage: "folder") }.buttonStyle(.app).disabled(busy)
                    }
                    card("tray.full", "Back up the whole data folder",
                         "Every resource and the settings in one .zip. To put it back, unzip it and choose that folder as the data folder in Settings. To have this done by itself on a schedule, see Settings, Backups by themselves.") {
                        Button { backUpEverything() } label: { Label("Save Everything…", systemImage: "arrow.down.doc") }.buttonStyle(.app).disabled(busy)
                    }
                    card("lock.open", "Open a backup that has a password",
                         "A backup sealed with a password (Settings, Backups by themselves) is a .mbmbackup file. Restore takes one as it is. To get at what is inside one, or to put a whole data folder back, open it into a plain .zip here.") {
                        Button { unlock() } label: { Label("Open a Sealed Backup…", systemImage: "lock.open") }.buttonStyle(.app).disabled(busy)
                    }
                    card("square.and.arrow.up.on.square", "Export everything in standard formats",
                         "The way out: every list of every resource as a spreadsheet (.csv, opens in Numbers or Excel), and every file as it is (notes as plain text, documents, pictures, receipts), in one .zip with a READ ME. Any other program can read it, so your records never depend on this app. It is not a backup the app restores from: that is Save Everything.") {
                        Button { exportEverything() } label: { Label("Export Everything…", systemImage: "square.and.arrow.up") }.buttonStyle(.app).disabled(busy)
                        HStack(spacing: 6) {
                            Toggle("", isOn: $withLogins).toggleStyle(.switch).labelsHidden().controlSize(.small)
                            Text("Include Logins & Secrets (readable by anyone who opens the export)").font(.system(size: Z(12))).foregroundStyle(p.muted)
                        }
                    }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear {
            let txns = (try? files?.transactions()) ?? []
            years = Reports.years(txns)
            if !years.contains(year) { year = years.first ?? year }
        }
    }

    private func card<Buttons: View>(_ symbol: String, _ title: String, _ blurb: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: Z(22), weight: .light)).foregroundStyle(p.accentText).frame(width: Z(34))
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: Z(15), weight: .bold))
                Text(blurb).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) { buttons() }
            }
            Spacer(minLength: 0)
        }
        .card(padding: 20)
    }

    /// Asks where to save, then does the work away from the window (a large backup used to stop the whole app
    /// until it was done); says how it went.
    private func save(as name: String, done: String, _ work: @escaping (URL) throws -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        let model = model
        Task {
            let problem = await BackupPage.inBackground { try work(url) }
            busy = false
            if let problem { model.say(problem, isError: true) } else {
                model.say(done)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    /// Runs `work` away from the main thread; what went wrong, or nil.
    static func inBackground(_ work: @escaping () throws -> Void) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            do { try work(); return nil } catch { return "\(error)" }
        }.value
    }

    /// The password new backups get: nil when they get none. `false` when they should get one and none is saved
    /// (that is said, and nothing is made: a backup that should be sealed is never saved open).
    private func sealing() -> (ok: Bool, password: String?) {
        guard model.settings.backup.protect else { return (true, nil) }
        let saved = BackupPassword.read()
        if saved.isEmpty { model.say(DataStore.noBackupPassword, isError: true); return (false, nil) }
        return (true, saved)
    }

    private func backUp() {
        guard let files else { return }
        let seal = sealing()
        guard seal.ok else { return }
        save(as: DataStore.backupName(files.backupName(), locked: seal.password != nil), done: "The backup of \(resource.name) was saved\(seal.password != nil ? ", sealed with your password" : "")") { try files.backup(to: $0, password: seal.password) }
    }

    private func yearEnd() {
        guard let files else { return }
        let reports = ReportsData.read(files, year: year, off: model.offPages(for: resource))
        // (the PDF is drawn here, on the main thread, before the packing goes off to the background)
        let year = year, extras = [ReportsPDF.name(reports): ReportsPDF.data(reports)]
        save(as: files.yearEndName(year), done: "The \(String(year)) package was saved") {
            try files.yearEndPackage(year, to: $0, extras: extras)
        }
    }

    private func exportEverything() {
        guard let store = model.store else { return }
        let include = withLogins
        if include, !Confirm.ask("Include Logins & Secrets?", message: "Every secret will be in the export as plain text, readable by anyone who opens the file. Keep the export somewhere safe.", button: "Include Them", danger: true) { return }
        save(as: store.exportName(), done: "Everything was exported") { try store.exportEverything(to: $0, includeLogins: include) }
    }

    private func backUpEverything() {
        guard let store = model.store else { return }
        let seal = sealing()
        guard seal.ok else { return }
        save(as: DataStore.backupName(store.wholeBackupName(), locked: seal.password != nil), done: "The whole data folder was saved\(seal.password != nil ? ", sealed with your password" : "")") { try store.backupEverything(to: $0, password: seal.password) }
    }

    /// Lets the person choose a backup: a plain .zip or one with a password.
    private func chooseBackup(_ message: String, sealedOnly: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        let sealed = UTType(filenameExtension: BackupLock.fileExtension) ?? .data
        panel.allowedContentTypes = sealedOnly ? [sealed] : [.zip, sealed]
        panel.prompt = "Look"
        panel.message = message
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Does `work` with the password that opens `file`: the one saved on this Mac first, and when that is not
    /// it, one the person types (asked again until it opens or they give up). `work` gives back what went wrong.
    private func withPassword(for file: URL, _ work: @escaping (String?) -> String?) {
        guard BackupLock.isLocked(file) else {
            if let problem = work(nil) { model.say(problem, isError: true) }
            return
        }
        let saved = BackupPassword.read()
        if !saved.isEmpty {
            let problem = work(saved)
            if problem == nil { return }
            if problem != BackupLock.wrongPassword { model.say(problem ?? "", isError: true); return }
        }
        session.sheet = .panel(Panel(BackupUnlockSheet(fileName: file.lastPathComponent) { typed in
            // (the sheet closes first: what opens may put up a sheet of its own)
            let before = session.sheet
            session.sheet = nil
            guard let problem = work(typed) else { return nil }
            // the wrong password: the sheet comes back to ask again, with why
            if problem == BackupLock.wrongPassword { session.sheet = before; return problem }
            // Anything else is said in the window, not on this sheet: `work` may have shown a save panel, and
            // the sheet is gone by then. Put up again it was a NEW, empty sheet, and the reason went to the one
            // that was gone: an empty password box and not a word (second review, A21).
            model.say(problem, isError: true)
            return nil
        }))
    }

    private func restore() {
        guard let store = model.store else { return }
        guard let url = chooseBackup("Choose a backup made with Save a Backup.") else { return }
        withPassword(for: url) { password in
            do { offerRestore(try store.inspectBackup(url, password: password), store); return nil } catch { return "\(error)" }
        }
    }

    private func offerRestore(_ info: BackupInfo, _ store: DataStore) {
        let taken = Set(model.resources.map { $0.name.lowercased() })
        var offer = info.resourceName
        if taken.contains(offer.lowercased()) { offer += " (restored)" }
        let made = info.madeAt.isEmpty ? "" : " made \(Says.fullDay(info.madeAt))"
        session.sheet = .ask(Ask(title: "Restore this backup?",
                                 message: "A backup of \"\(info.resourceName)\" (a \(info.resourceType.noun))\(made), with \(info.fileCount) files, \(Files.size(info.bytes)). It comes back as a new resource; nothing that is here now is changed.",
                                 label: "Name for the restored resource", initial: offer, button: "Restore",
                                 // (looked at and not restored: the unpacked copy, its logins too, is not left lying in the temporary folder)
                                 cancelled: { store.discard(info) }) { name in
            if let problem = model.nameProblem(name) { return problem }
            do {
                let restored = try store.restore(info, as: name)
                model.reload()
                model.say("\"\(restored.name)\" was restored")
                return nil
            } catch { return "\(error)" }
        })
    }

    /// Opens a sealed backup into a plain .zip the person saves (to unzip a whole data folder's backup).
    private func unlock() {
        guard let store = model.store else { return }
        guard let url = chooseBackup("Choose a backup that has a password (.\(BackupLock.fileExtension)).", sealedOnly: true) else { return }
        guard BackupLock.isLocked(url) else { model.say("That file is not a backup with a password made by this app.", isError: true); return }
        withPassword(for: url) { password in
            // tried on a copy in the temporary folder first, so that a wrong password asks again before any save panel
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager work/\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: work) }
            do {
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let opened = work.appendingPathComponent("opened.zip")
                try store.unlockBackup(url, to: opened, password: password ?? "")
                let panel = NSSavePanel()
                panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + ".zip"
                panel.message = "The opened backup is a plain .zip: anyone who has it can read it."
                guard panel.runModal() == .OK, let to = panel.url else { return nil }
                try AtomicFile.copy(opened, to: to)
                model.say("The backup was opened and saved as a plain .zip")
                NSWorkspace.shared.activateFileViewerSelecting([to])
                return nil
            } catch { return "\(error)" }
        }
    }
}
