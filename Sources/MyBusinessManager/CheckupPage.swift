// Check-up: closing a month or a year with a checklist and a "books health check", and the tax paperwork of
// January to April. The checks and what is kept are in the core (Checkup.swift). Which checks count is chosen
// in a sheet here; the whole page is switched on and off under Settings › Features.
import SwiftUI
import MyBusinessManagerCore

struct CheckupPage: View {
    enum Tab: Hashable { case month, year, paperwork }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var tab = Tab.month
    @State private var month = Checkup.lastMonth(before: Clock.today())
    @State private var year = Int(Clock.today().prefix(4)) ?? 2026
    @State private var taxYear = ResourceStore.paperworkYear(on: Clock.today())
    @State private var checkup: Checkup?
    @State private var paperwork: [PaperworkItem] = []
    @State private var years: [Int] = []
    @State private var adding = false
    @State private var newTitle = ""
    @State private var newDue = ""

    private var files: ResourceStore? { model.files(of: resource) }
    private var off: Set<String> { model.offPages(for: resource) }

    /// the last eighteen months, this one first
    private var months: [String] {
        var out: [String] = [], current = String(Clock.today().prefix(7))
        for _ in 0..<18 { out.append(current); current = Checkup.lastMonth(before: current + "-01") }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Check-up", subtitle: subtitle) {
                if tab != .paperwork { Button { whatCounts() } label: { Label("What Counts…", systemImage: "slider.horizontal.3") }.buttonStyle(.app).help("Choose which checks decide that the books are healthy, and your own steps") }
            }
            HStack(spacing: 12) {
                Switcher(choices: [(Tab.month, "Month"), (Tab.year, "Year"), (Tab.paperwork, "Tax paperwork")], choice: $tab)
                switch tab {
                case .month: ChoiceMenu(choices: months.map { (value: $0, label: Checkup.name(of: $0), depth: 0) }, selection: $month).frame(width: Z(190))
                case .year: ChoiceMenu(choices: years.map { (value: $0, label: String($0), depth: 0) }, selection: $year).frame(width: Z(110))
                case .paperwork: ChoiceMenu(choices: paperworkYears.map { (value: $0, label: "Tax year \($0)", depth: 0) }, selection: $taxYear).frame(width: Z(160))
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 14) {
                    if tab == .paperwork { paperworkCard } else if let checkup { health(checkup); books(checkup); steps(checkup) }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear {
            let txns = (try? files?.transactions()) ?? []
            years = Reports.years(txns)
            if !years.contains(year) { year = years.first ?? year }
            follow(session.errand)
            reload()
        }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: tab) { _, _ in reload() }
        .onChange(of: month) { _, _ in reload() }
        .onChange(of: year) { _, _ in reload() }
        .onChange(of: taxYear) { _, _ in reload() }
        .onChange(of: model.day) { _, _ in reload() }
    }

    /// A reminder of the tax paperwork (the Dashboard, the Calendar) leads to that tab.
    private func follow(_ errand: String?) {
        // "paperwork", "section|paperwork", or with the tax year the reminder is of: "section|paperwork|2026"
        guard let errand else { return }
        let parts = errand.split(separator: "|").map(String.init).filter { $0 != "section" }
        guard parts.first == "paperwork" else { return }
        session.errand = nil
        tab = .paperwork
        taxYear = parts.count > 1 ? (Int(parts[1]) ?? ResourceStore.paperworkYear(on: Clock.today())) : ResourceStore.paperworkYear(on: Clock.today())
    }

    private var subtitle: String {
        switch tab {
        case .month, .year: return "Close a month or a year, and see whether the books look healthy"
        case .paperwork: return "What to gather, send and file for a tax year"
        }
    }
    private var paperworkYears: [Int] {
        let now = Int(Clock.today().prefix(4)) ?? taxYear
        return Array(Set([now, now - 1, now - 2, taxYear])).sorted(by: >)
    }

    private func reload() {
        guard let files else { return }
        do {
            switch tab {
            case .month: checkup = try files.checkup(period: month, off: off, lastBackup: lastBackup)
            case .year: checkup = try files.checkup(period: String(year), off: off, lastBackup: lastBackup)
            case .paperwork: paperwork = try files.taxPaperwork(year: taxYear, off: off)
            }
        } catch { model.say("\(error)", isError: true) }
    }

    /// the day of the latest backup the app made by itself, when it makes them
    private var lastBackup: String? {
        let folder = model.settings.backup.folder
        guard !folder.isEmpty, let store = model.store else { return nil }
        return store.keptBackups(in: URL(fileURLWithPath: (folder as NSString).expandingTildeInPath, isDirectory: true)).first?.day
    }

    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files); model.saved(in: resource) } catch { model.say("\(error)", isError: true) }
        reload()
    }

    // MARK: a month or a year

    private func health(_ c: Checkup) -> some View {
        let closed = c.closedAt != nil
        let counted = c.checks.filter { $0.state != .waits }.count
        return HStack(alignment: .center, spacing: 14) {
            Image(systemName: c.checks.isEmpty ? "questionmark.circle" : (c.healthy ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"))
                .font(.system(size: Z(30))).foregroundStyle(c.checks.isEmpty ? p.muted : (c.healthy ? p.positive : p.negative))
            VStack(alignment: .leading, spacing: 2) {
                Text(headline(c)).font(.system(size: Z(17), weight: .bold))
                Text(c.checks.isEmpty ? "No check is switched on. Choose them under What Counts."
                     : "\(counted - c.failing.count) of \(counted) checks are fine\(c.waiting.isEmpty ? "" : ", \(c.waiting.count) wait\(c.waiting.count == 1 ? "s" : "")")\(c.steps.isEmpty ? "" : "; \(c.steps.count - c.stepsLeft.count) of \(c.steps.count) of your steps are ticked").\(closed ? " Marked closed \(Says.day(c.closedAt ?? "").lowercased())." : "")")
                    .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if closed {
                Button("Open It Again") { reopen(c) }.buttonStyle(.app)
            } else {
                Button { close(c) } label: { Label("Mark \(c.name) Closed", systemImage: "checkmark.circle") }.buttonStyle(.appPrimary)
            }
        }
        .card(padding: 18)
    }

    private func headline(_ c: Checkup) -> String {
        if c.checks.isEmpty { return "\(c.name): nothing is being checked" }
        if c.healthy { return c.waiting.isEmpty ? "The books for \(c.name) look healthy" : "The books for \(c.name) look healthy so far" }
        return "\(c.name): \(c.failing.count) thing\(c.failing.count == 1 ? "" : "s") to look at"
    }

    private func books(_ c: Checkup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("The books").font(.system(size: Z(15), weight: .bold)).padding(.bottom, 6)
            if c.checks.isEmpty { Text("Nothing is switched on.").foregroundStyle(p.muted) }
            ForEach(c.checks) { check in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: check.state == .passes ? "checkmark.circle.fill" : (check.state == .fails ? "exclamationmark.circle.fill" : "clock"))
                        .font(.system(size: Z(16))).foregroundStyle(check.state == .passes ? p.positive : (check.state == .fails ? p.negative : p.muted)).frame(width: Z(20))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(check.key.title).fontWeight(.semibold)
                        Text(check.state == .waits ? "Waits: \(check.detail)" : check.detail).font(.system(size: Z(12))).foregroundStyle(check.state == .fails ? p.negative : p.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if check.state != .passes, let page = check.page, !off.contains(page.rawValue) {
                        Button("Show") { session.go(page, errand: check.errand) }.buttonStyle(.appCompact).help("Go to \(page.label(for: resource.type)) to put it right")
                    }
                }
                .padding(.vertical, 8)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
        }
        .card(padding: 18)
    }

    private func steps(_ c: Checkup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your steps").font(.system(size: Z(15), weight: .bold)).padding(.bottom, 6)
            if c.steps.isEmpty { Text("No steps for a \(c.isYear ? "year" : "month"). Add your own under What Counts.").foregroundStyle(p.muted) }
            ForEach(c.steps) { step in
                let on = c.ticked.contains(step.id)
                Button { change { try $0.tickStep(period: c.period, id: step.id, on: !on) } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: Z(16))).foregroundStyle(on ? p.accent : p.muted).frame(width: Z(20))
                        Text(step.title).foregroundStyle(on ? p.muted : p.text).strikethrough(on)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
        }
        .card(padding: 18)
    }

    private func close(_ c: Checkup) {
        var open: [String] = []
        if !c.failing.isEmpty { open.append("\(c.failing.count) check\(c.failing.count == 1 ? "" : "s") found something") }
        if !c.waiting.isEmpty { open.append("\(c.waiting.count) still wait\(c.waiting.count == 1 ? "s" : "")") }
        if !c.stepsLeft.isEmpty { open.append("\(c.stepsLeft.count) of your steps \(c.stepsLeft.count == 1 ? "is" : "are") not ticked") }
        let message = (open.isEmpty ? "Everything on the list is done." : "Still open: \(open.joined(separator: "; ")).") + " Marking it closed is a note that you went through it; it locks nothing."
        guard Confirm.ask("Mark \(c.name) closed?", message: message, button: "Mark Closed") else { return }
        change { try $0.closePeriod(c.period) }
    }

    private func reopen(_ c: Checkup) {
        guard Confirm.ask("Open \(c.name) again?", message: "The note that it was closed is taken away. Its ticks stay.", button: "Open It Again") else { return }
        change { try $0.closePeriod(c.period, closed: false) }
    }

    private func whatCounts() {
        guard let files else { return }
        session.sheet = .panel(Panel(WhatCountsSheet(files: files) { model.saved(in: resource); reload() }))
    }

    // MARK: tax paperwork

    private var paperworkCard: some View {
        let today = Clock.today()
        let left = paperwork.filter { !$0.done }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paperwork for tax year \(String(taxYear))").font(.system(size: Z(15), weight: .bold))
                    Text(left.isEmpty ? "All of it is done." : "\(left.count) of \(paperwork.count) still to do.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                Spacer(minLength: 8)
                Button { adding.toggle(); newTitle = ""; newDue = "" } label: { Label("Add Your Own…", systemImage: "plus") }.buttonStyle(.app)
            }
            .padding(.bottom, 8)
            if adding {
                HStack(alignment: .bottom, spacing: 10) {
                    Labeled("What has to be done") { TextField("Send the state's annual report", text: $newTitle).fieldBox() }
                    Labeled("By (optional)") { DayField(day: $newDue, optional: true) }
                    Button("Add") {
                        guard Confirm.ask("Add this to the list?", message: newTitle.trimmingCharacters(in: .whitespaces), button: "Add") else { return }
                        change { try $0.addPaperwork(year: taxYear, title: newTitle, due: newDue.isEmpty ? nil : newDue) }
                        adding = false
                    }.buttonStyle(.appPrimary).disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.bottom, 10)
            }
            ForEach(paperwork) { item in
                HStack(alignment: .top, spacing: 10) {
                    Button { if !item.automatic { change { try $0.tickPaperwork(year: taxYear, key: item.key, on: !item.done) } } } label: {
                        Image(systemName: item.done ? (item.automatic ? "checkmark.circle.fill" : "checkmark.square.fill") : (item.automatic ? "circle.dashed" : "square"))
                            .font(.system(size: Z(16))).foregroundStyle(item.done ? (item.automatic ? p.positive : p.accent) : p.muted).frame(width: Z(20))
                    }
                    .buttonStyle(.plain).disabled(item.automatic).help(item.automatic ? "The app works this one out by itself" : (item.done ? "Not done after all" : "Mark as done"))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).fontWeight(.semibold).foregroundStyle(item.done ? p.muted : p.text).strikethrough(item.done && !item.automatic).fixedSize(horizontal: false, vertical: true)
                        if !item.detail.isEmpty { Text(item.detail).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 8)
                    if let due = item.due {
                        let late = !item.done && due < today
                        Text(late ? "Was due \(Says.plainDay(due))" : "By \(Says.plainDay(due))").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(late ? p.negative : p.muted).lineLimit(1).fixedSize()
                    }
                    if let page = item.page { Button("Show") { session.go(page, errand: item.errand) }.buttonStyle(.appCompact) }
                    if item.own { IconButton(symbol: "trash", label: "Remove \(item.title) from the list") {
                        if Confirm.ask("Remove this from the list?", message: item.title, button: "Remove", danger: true) { change { try $0.removePaperwork(year: taxYear, key: item.key) } }
                    } }
                }
                .padding(.vertical, 8)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
            if paperwork.isEmpty, resource.type == .project {
                Text("A project files no tax return of its own, so this list starts empty. Add Your Own… puts a line on it, with a date if it has one.").foregroundStyle(p.muted).padding(.vertical, 8)
            }
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(get: { files?.paperworkReminds() ?? true }, set: { on in change { try $0.setPaperworkReminds(on) } })).toggleStyle(.switch).labelsHidden().controlSize(.small)
                Text("Show the dates that are not ticked on the Dashboard and the Calendar, as reminders").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            .padding(.top, 10)
            Text("The dates are the usual federal ones, moved to the Monday when they land on a weekend. A holiday can move one by a day, and your state has dates of its own: check them against the year's own instructions, or with your accountant.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
        }
        .card(padding: 18)
    }
}

/// Choosing which checks decide that the books are healthy, and the steps ticked by hand.
struct WhatCountsSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let changed: () -> Void
    @State private var settings = CheckupSettings(on: [], receiptFromCents: 7_500, steps: [])
    @State private var receiptLine = ""
    @State private var newStep = ""
    @State private var newWhen = OwnStep.When.month
    @State private var problem: String?

    /// the checks that mean something for this kind of resource
    private var offered: [BooksCheckKey] {
        BooksCheckKey.allCases.filter { files.resource.type != .personal || ![.invoicesLate, .drafts, .w9, .taxPayments].contains($0) }
    }

    var body: some View {
        SheetBox(title: "What counts", width: 640) {
            Text("The books are called healthy when none of the checks that are switched on finds anything. Switch off what does not fit how you work. A switch acts at once.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(offered) { key in
                        HStack(alignment: .top, spacing: 10) {
                            Toggle("", isOn: Binding(get: { settings.on.contains(key) }, set: { on in set(key, on) })).toggleStyle(.switch).labelsHidden().controlSize(.small)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(key.title + (key.yearOnly ? " (year only)" : "")).fontWeight(.semibold)
                                Text(key.what).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                                if key == .receipts, settings.on.contains(.receipts) {
                                    HStack(spacing: 6) {
                                        Text("From $").font(.system(size: Z(12))).foregroundStyle(p.muted)
                                        TextField("75", text: $receiptLine).fieldBox().frame(width: Z(90)).multilineTextAlignment(.trailing).onSubmit { setLine() }
                                        Button("Set") { setLine() }.buttonStyle(.appCompact)
                                    }
                                    .padding(.top, 3)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 7)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                    Text("Your own steps").font(.system(size: Z(13), weight: .bold)).padding(.top, 14).padding(.bottom, 4)
                    Text("Ticked by hand each month or year. They are the checklist; they do not decide whether the books are healthy.").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                    ForEach(settings.steps) { step in
                        HStack(spacing: 10) {
                            Text(step.title).lineLimit(2)
                            Spacer(minLength: 8)
                            Text(step.when.label).font(.system(size: Z(12))).foregroundStyle(p.muted)
                            IconButton(symbol: "trash", label: "Remove the step \(step.title)") { remove(step) }
                        }
                        .padding(.vertical, 5)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                }
            }
            .frame(maxHeight: Z(380))
            HStack(alignment: .bottom, spacing: 10) {
                Labeled("A new step") { TextField("Pay the sales tax", text: $newStep).fieldBox() }
                Labeled("When") { ChoiceMenu(choices: OwnStep.When.allCases.map { (value: $0, label: $0.label, depth: 0) }, selection: $newWhen).frame(width: Z(170)) }
                Button("Add") { add() }.buttonStyle(.app).disabled(newStep.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        settings = files.checkupSettings()
        receiptLine = Cents.plain(settings.receiptFromCents).replacingOccurrences(of: ".00", with: "")
    }
    private func run(_ work: () throws -> Void) {
        do { try work(); problem = nil; changed() } catch { problem = "\(error)" }
        load()
    }
    private func set(_ key: BooksCheckKey, _ on: Bool) { run { try files.setCheck(key, on: on) } }
    private func setLine() {
        guard let cents = Cents.parse(receiptLine), cents >= 0 else { problem = "Type the amount as a number."; return }
        guard Confirm.ask("Ask for a receipt from \(Money.text(cents, cents: true))?", message: "The check \"Larger expenses have a receipt\" then looks at every expense of that much or more.", button: "Set") else { return }
        run { try files.setReceiptLine(cents) }
    }
    private func add() {
        let words = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.isEmpty || Confirm.ask("Add this step?", message: "\"\(words)\" joins the checklist, to be ticked by hand.", button: "Add") else { return }
        run { try files.addOwnStep(newStep, when: newWhen) }
        if problem == nil { newStep = "" }
    }
    private func remove(_ step: OwnStep) {
        guard Confirm.ask("Remove this step?", message: "\"\(step.title)\" leaves the checklist of every month and year.", button: "Remove", danger: true) else { return }
        run { try files.removeOwnStep(id: step.id) }
    }
}
