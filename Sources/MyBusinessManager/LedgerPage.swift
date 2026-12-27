// The Ledger: the current balance, a year and a kind to narrow the list, and every transaction with a running
// balance. A transaction is added or changed in a sheet; its receipts are files kept beside it. A bank statement
// saved as .csv can be read in and reviewed before anything is added.
import SwiftUI
import Charts
import AppKit
import QuickLook
import MyBusinessManagerCore

@MainActor
final class LedgerState: ObservableObject {
    @Published var all: [Txn] = []
    @Published var categories: [MyBusinessManagerCore.Category] = []
    @Published var receipts: [Int: Int] = [:]
    /// the transactions an invoice, a payment or a bill wrote, with what wrote them
    @Published var linked: [Int: String] = [:]
    @Published var filter = LedgerFilter()
    @Published var preview: URL?
    /// the last day the books are locked through, when they are
    @Published var lockedThrough: String?
    private var chosenPeriod = false

    func load(_ files: ResourceStore) throws {
        lockedThrough = files.lockedThrough()
        all = try files.transactions()
        categories = try files.categories(.ledger)
        receipts = files.receiptCounts(all)
        linked = files.linkedTransactions()
        // the page opens on this year when it has anything, else on everything
        if !chosenPeriod {
            let now = Calendar.current.component(.year, from: Clock.now())
            filter.period = all.contains { $0.year == now } ? .thisYear : .all
            chosenPeriod = true
        }
    }
    func choose(_ period: LedgerPeriod) { filter.period = period; chosenPeriod = true }

    /// Shows what a report pointed at: a year, perhaps one category of it, and perhaps one kind (a report's
    /// figure for a category is of one kind, expenses say; without it the list also held the income filed
    /// under the same category, or under none, and did not add up to the figure clicked).
    func show(year: Int, category: String?, type: String? = nil) {
        filter = LedgerFilter()
        filter.period = year == Calendar.current.component(.year, from: Clock.now()) ? .thisYear : .year(year)
        filter.category = category
        if let type, LedgerType.named(type) != nil { filter.type = type }
        chosenPeriod = true
    }

    /// Reads the errand a report sends: `show|<year>|<category>` or `show|<year>|<category>|type=<kind>`. The
    /// category is everything between: it may itself hold a "|".
    static func shown(_ errand: String) -> (year: Int, category: String?, type: String?)? {
        var parts = errand.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, parts[0] == "show", let year = Int(parts[1]) else { return nil }
        var type: String?
        if let last = parts.last, parts.count > 3, last.hasPrefix("type=") { type = String(last.dropFirst(5)); parts.removeLast() }
        let category = parts.dropFirst(2).joined(separator: "|")
        return (year, category == "*" ? nil : (category == "Uncategorized" ? "" : category), type)
    }

    var balance: Int { all.reduce(0) { $0 + $1.amountCents } }
    var shown: [Txn] { all.filter { filter.matches($0) } }
    var uncategorized: Int { all.filter { $0.categories.contains("") && $0.type != LedgerType.capital.key }.count }

    /// The stretches of days to offer: the usual ones, then each earlier year the ledger has.
    var periods: [LedgerPeriod] {
        let now = Calendar.current.component(.year, from: Clock.now())
        let older = Set(all.map(\.year)).filter { $0 < now - 1 }.sorted(by: >)
        return [.all, .thisMonth, .lastMonth, .thisQuarter, .thisYear, .lastYear] + older.map { .year($0) }
    }

    /// The balance after each transaction, counting every transaction ever recorded in the order it happened.
    var running: [Int: Int] {
        var out: [Int: Int] = [:], sum = 0
        for t in all.reversed() { sum += t.amountCents; out[t.id] = sum }
        return out
    }
    func choices(keeping current: String? = nil) -> [String] {
        var names = categories.filter(\.enabled).map(\.name)
        for t in all { for c in t.categories where !c.isEmpty && !names.contains(c) { names.append(c) } }
        if let current, !current.isEmpty, !names.contains(current) { names.append(current) }
        return names
    }
}

struct LedgerPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @StateObject private var state = LedgerState()

    private var files: ResourceStore? { model.files(of: resource) }
    /// In a narrow window the category and the notes go under the counterparty, so the amounts keep their room.
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }

    var body: some View {
        let shown = state.shown
        VStack(spacing: 0) {
            PageHeader(title: "Ledger", subtitle: "Money in and money out") {
                Button { banks() } label: { Label("Get from bank", systemImage: "building.columns") }.buttonStyle(.app)
                Button { importStatement() } label: { Label("Import statement", systemImage: "square.and.arrow.down") }.buttonStyle(.app)
                MenuButton(title: "Books", symbol: state.lockedThrough == nil ? "book.closed" : "lock", items: [
                    .init("Reconcile With a Statement…") { reconcile() },
                    .init("Rules for Bank Lines…") { rules() },
                    nil,
                    .init(state.lockedThrough == nil ? "Lock the Books…" : "Lock or Unlock the Books…") { lock() },
                    .init("History of Changes…") { history() },
                    nil,
                    .init("Export the Transactions Shown as CSV…", disabled: shown.isEmpty) { exportCSV() },
                ])
                .help(state.lockedThrough.map { "The books are locked through \(Says.shortDay($0))" } ?? "Reconcile, rules for bank lines, lock the books, the history of changes, export")
                Button { edit(nil) } label: { Label("Add transaction", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Current balance").font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.muted)
                        Text(Money.text(state.balance, cents: true)).font(.system(size: Z(30), weight: .bold)).monospacedDigit()
                            .foregroundStyle(state.balance < 0 ? p.negative : p.text).lineLimit(1).minimumScaleFactor(0.6)
                        Text("Everything ever recorded").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 14)
                    .frame(width: Z(250), alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .glass()
                    BalanceChart(points: Ledger.balanceByMonth(state.all))
                }
                .frame(height: Z(112))
                filters(shown)
                table(shown)
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            reload()
            if session.errand == "new" { session.errand = nil; edit(nil) }
            follow(session.errand)
            developmentBank()
        }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .quickLookPreview($state.preview)
        // a statement file dropped anywhere on the page is read like one chosen with Import statement
        .dropDestination(for: URL.self) { urls, _ in
            guard let file = urls.first(where: { StatementFiles.isOne($0.lastPathComponent) }) else { return false }
            readStatement(file)
            return true
        }
    }

    /// A report can send the window here to show the transactions behind a figure: "show|2026|Rent & lease".
    private func follow(_ errand: String?) {
        if let errand, errand.hasPrefix("find|") {
            // from Search: the transactions with these words, whatever the year
            session.errand = nil
            state.filter = LedgerFilter()
            state.choose(.all)
            state.filter.search = String(errand.dropFirst(5))
            return
        }
        guard let errand, errand.hasPrefix("show|") else { return }
        session.errand = nil
        guard let asked = LedgerState.shown(errand) else { return }
        state.show(year: asked.year, category: asked.category, type: asked.type)
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files) } catch { model.say("\(error)", isError: true) }
    }

    // MARK: narrowing the list

    private func filters(_ shown: [Txn]) -> some View {
        let sums = Ledger.totals(shown, category: state.filter.category)
        let none = state.uncategorized
        var cats: [(value: String?, label: String, depth: Int)] = [(value: nil, label: "Every category", depth: 0), (value: "", label: none > 0 ? "No category (\(none))" : "No category", depth: 0)]
        cats += state.choices().map { (value: String?.some($0), label: $0, depth: 0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: Z(12), weight: .medium)).foregroundStyle(p.muted)
                    TextField("Find a name, a note, an amount…", text: $state.filter.search).textFieldStyle(.plain)
                    if !state.filter.search.isEmpty { IconButton(symbol: "xmark.circle.fill", label: "Clear what was typed") { state.filter.search = "" } }
                }
                .padding(.horizontal, 10).frame(height: Z(31))
                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                .frame(minWidth: Z(150))
                ChoiceMenu(choices: state.periods.map { (value: $0, label: $0.label, depth: 0) }, selection: Binding(get: { state.filter.period }, set: { state.choose($0) })).frame(width: Z(138))
                ChoiceMenu(choices: [(value: String?.none, label: "Every kind", depth: 0)] + LedgerType.all.map { (value: String?.some($0.key), label: $0.label, depth: 0) },
                           selection: $state.filter.type).frame(width: Z(150))
                ChoiceMenu(choices: cats, selection: $state.filter.category).frame(width: Z(176))
            }
            HStack(spacing: 14) {
                Text("\(shown.count) transaction\(shown.count == 1 ? "" : "s")").foregroundStyle(p.muted)
                tally("In", sums.inCents, p.positive)
                tally("Out", -sums.outCents, p.negative)
                tally("Net", sums.inCents - sums.outCents, sums.inCents - sums.outCents < 0 ? p.negative : p.text)
                Spacer(minLength: 4)
                if none > 0, state.filter.category != "" {
                    Button { state.filter.category = "" } label: {
                        Label("\(none) with no category", systemImage: "tag.slash").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.accentText)
                    }
                    .buttonStyle(.plain).help("Show the transactions that have no category yet (reports and the budget go by category)")
                }
                if !state.filter.isOpen {
                    Button("Show Everything") { state.filter = LedgerFilter(); state.choose(.all) }.buttonStyle(.plain).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.accentText)
                }
            }
            .font(.system(size: Z(12)))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
    }

    private func tally(_ label: String, _ cents: Int, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(p.muted)
            Text(Money.signed(cents)).fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
        }
    }

    private func table(_ shown: [Txn]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("DATE").frame(width: Z(62), alignment: .leading)
                Text("KIND").frame(width: compact ? Z(84) : Z(150), alignment: .leading)
                if !compact { Text("CATEGORY").frame(width: Z(120), alignment: .leading) }
                Text("COUNTERPARTY").frame(maxWidth: .infinity, alignment: .leading)
                if !compact { Text("NOTES").frame(maxWidth: .infinity, alignment: .leading) }
                Text("AMOUNT").frame(width: Z(104), alignment: .trailing)
                Text("BALANCE").frame(width: Z(104), alignment: .trailing)
                Text("").frame(width: Z(106))
            }
            .font(.system(size: Z(11), weight: .semibold)).tracking(0.5).foregroundStyle(p.muted)
            .frame(height: Z(16)).padding(.horizontal, 10).padding(.vertical, 8)
            if state.all.isEmpty {
                EmptyHint(symbol: "book.closed", title: "No transactions yet", detail: "Use Add transaction, or Import statement to read in a bank or card statement saved as .csv.")
            } else if shown.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "Nothing matches", detail: "No transaction fits what is chosen above. Show Everything brings them all back.")
            } else {
                let running = state.running
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Ledger.months(shown, category: state.filter.category)) { month in
                            HStack(spacing: 10) {
                                Text(Says.month(month.year, month.month)).font(.system(size: Z(12), weight: .bold))
                                Spacer()
                                if month.inCents > 0 { Text("\(Money.signed(month.inCents)) in").foregroundStyle(p.positive) }
                                if month.outCents > 0 { Text("\(Money.signed(-month.outCents)) out").foregroundStyle(p.negative) }
                            }
                            .font(.system(size: Z(12))).monospacedDigit()
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(p.dark ? Color.white.opacity(0.05) : Color(20, 33, 58, 0.045), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .padding(.top, 4)
                            ForEach(month.txns) { t in
                                TxnRow(txn: t, under: state.filter.category, balance: running[t.id] ?? 0, receipts: state.receipts[t.id] ?? 0, link: state.linked[t.id], compact: compact,
                                       showReceipts: { receiptsSheet(t) }, edit: { edit(t) }, delete: { delete(t) })
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glass()
    }

    // MARK: what the buttons do

    private func exportCSV() {
        guard let files else { return }
        if Files.save(files.ledgerCSV(state.shown), as: "ledger.csv") { model.say("The transactions shown were saved") }
    }

    private func edit(_ txn: Txn?) {
        guard let files else { return }
        let all = state.all
        session.sheet = .panel(Panel(TxnSheet(txn: txn, categories: state.choices(keeping: txn?.category), names: { Ledger.counterparties(in: all, like: $0, limit: 5) },
                                              usual: { Ledger.usualCategory(for: $0, type: $1, in: all) }) { date, type, category, party, amount, notes, attach, parts in
            guard let cents = Cents.parse(amount), cents > 0 else { return "Type the amount as a number above zero, like 45 or 1,234.56." }
            do {
                if let txn {
                    guard Confirm.ask("Save changes?", message: "Save changes to this transaction with \(party.trimmingCharacters(in: .whitespaces))?") else { return "" }
                    try files.updateTransaction(id: txn.id, date: date, type: type, counterparty: party, amount: cents, category: category, notes: notes, parts: parts)
                } else {
                    let twins = try files.possibleDuplicates(date: date, type: type, counterparty: party, amount: cents)
                    if twins > 0, !Confirm.ask("Possible duplicate", message: "\(twins) transaction\(twins == 1 ? "" : "s") already ha\(twins == 1 ? "s" : "ve") this date, amount and counterparty. Add it anyway?", button: "Add Anyway") { return "" }
                    let made = try files.addTransaction(date: date, type: type, counterparty: party, amount: cents, category: category, notes: notes, parts: parts)
                    // the transaction is saved: a receipt that can't be copied is said, and does not leave the sheet
                    // open over it (Add pressed again made a second one)
                    var notAttached: [String] = []
                    for file in attach { do { try files.addReceipt(to: made, from: file) } catch { notAttached.append("\(file.lastPathComponent): \(error)") } }
                    var probe = state.filter
                    probe.search = ""
                    if !probe.matches(made) { state.filter = LedgerFilter(); state.choose(.all) }
                    if !notAttached.isEmpty {
                        try? state.load(files)
                        model.saved(in: resource)
                        model.say("The transaction was saved, but a receipt could not be attached. \(notAttached.joined(separator: "; ")). Add it from the transaction's Receipts.", isError: true)
                        return nil
                    }
                }
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    // MARK: the books: reconcile, rules, lock, history

    private func reconcile() {
        guard let files else { return }
        session.sheet = .panel(Panel(ReconcileSheet(files: files) { reload(); model.saved(in: resource) }))
    }
    private func rules() {
        guard let files else { return }
        session.sheet = .panel(Panel(RulesSheet(files: files, categories: state.choices())))
    }
    private func lock() {
        guard let files else { return }
        session.sheet = .panel(Panel(LockSheet(files: files, years: Reports.years(state.all)) { reload(); model.saved(in: resource) }))
    }
    private func history() {
        guard let files else { return }
        session.sheet = .panel(Panel(HistorySheet(changes: (try? files.ledgerChanges()) ?? [])))
    }

    private func delete(_ txn: Txn) {
        guard let files else { return }
        guard Confirm.ask("Delete transaction?", message: "\(txn.counterparty), \(Money.signed(txn.amountCents)) on \(txn.date). Its receipts are moved to the Trash.", button: "Delete", danger: true) else { return }
        do {
            try files.deleteTransaction(id: txn.id)
            try state.load(files)
            model.saved(in: resource)
        } catch { model.say("\(error)", isError: true) }
    }

    private func receiptsSheet(_ txn: Txn) {
        guard let files else { return }
        session.sheet = .panel(Panel(ReceiptsSheet(heading: "Receipts", detail: "\(txn.counterparty) · \(Money.signed(txn.amountCents)) · \(txn.date)",
                                                   list: { files.receipts(of: txn) },
                                                   add: { urls in for u in urls { try files.addReceipt(to: txn, from: u) } },
                                                   remove: { try files.deleteReceipt($0) },
                                                   changed: { reload(); model.saved(in: resource) })))
    }

    private func importStatement() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .data]
        panel.prompt = "Read"
        panel.message = "Choose a bank or card statement: a .csv file, or the Quicken format (.qfx, .ofx)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        readStatement(url)
    }

    /// Get from bank: the bank's window opens at once; when no bank is set yet, the way to Settings is shown.
    private func banks() {
        guard let files else { return }
        if let bank = (try? files.bank()) ?? nil { openBank(bank); return }
        session.sheet = .panel(Panel(NoBankSheet(chooseFile: { importStatement() }, settings: { session.go(.settings) })))
    }

    /// Shows a bank's website in its own window; a statement that comes down from it is read into the Ledger.
    private func openBank(_ bank: Bank) {
        let latest = state.all.map(\.date).max().map { Says.shortDay($0) }
        BankWindows.show(bank, latest: latest) { file, ours in
            let read = readStatement(file, from: bank)
            // the app's own copy of the bank's file is not left lying about
            if ours { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            return read
        }
    }

    /// Development runs only: `MBM_BANK=<name>` opens that bank's window, `MBM_BANK_JS=<script>` runs in its page;
    /// `MBM_STATEMENT=<file>` reads a statement file straight away.
    private func developmentBank() {
        let env = ProcessInfo.processInfo.environment
        if !(env[Home.environmentKey] ?? "").isEmpty, let path = env["MBM_STATEMENT"], !path.isEmpty { readStatement(URL(fileURLWithPath: path)) }
        guard !(env[Home.environmentKey] ?? "").isEmpty, env["MBM_BANK"] != nil, let bank = (try? files?.bank()) ?? nil else { return }
        openBank(bank)
        if let script = env["MBM_BANK_JS"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { BankWindows.last?.webView.evaluateJavaScript(script) }
        }
    }

    /// Reads a statement file, compares it with the Ledger and shows what is new for a yes or no on each line.
    /// False when the file could not be read as a statement (why is said in this window).
    @discardableResult
    private func readStatement(_ url: URL, from bank: Bank? = nil) -> Bool {
        guard let files else { return false }
        do {
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            if size > 10 * 1024 * 1024 { throw FileProblem("That file is larger than 10 MB.") }
            guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else { throw FileProblem("That file can't be read as text.") }
            try state.load(files)
            let rules = (try? files.bankRules()) ?? []
            let reading = Statement.applying(rules, to: try Statement.read(text, existing: state.all))
            // the window with the Ledger comes forward, in front of the bank's own (this window, not "the
            // first one without a sheet", which could be another resource's or the Assistant's)
            (session.window ?? NSApp.windows.first { $0.isVisible && $0.attachedSheet == nil && !($0.title.hasSuffix("get a statement")) && $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
            let name = bank.map { "\($0.name): \(url.lastPathComponent)" } ?? url.lastPathComponent
            let review = Sheet.panel(Panel(StatementSheet(fileName: name, reading: reading, categories: state.choices(), ledger: state.all, linked: state.linked, rules: rules,
                                                        remember: { words, name, category in
                                                            do { _ = try files.saveBankRule(id: nil, contains: words, name: name, category: category); return nil } catch { return "\(error)" }
                                                        }) { narrowed, rows, deleting in
                do {
                    let report = try files.applyStatement(narrowed, adding: rows, deleting: deleting, fileName: name)
                    if let bank { try? files.bankImported(id: bank.id) }
                    state.filter = LedgerFilter()
                    state.choose(.all)
                    try state.load(files)
                    model.saved(in: resource)
                    // what was done, to read before going on
                    session.sheet = .panel(Panel(ImportReportSheet(report: report, resourceName: resource.name) { state.filter.category = "" }))
                    return ""
                } catch { return "\(error)" }
            }))
            // A statement from the bank's window arrives when the bank is done, not when the person is:
            // a sheet may be open by then (a new transaction half typed, Reconcile). Setting `sheet` would
            // replace it with what was typed in it, so the review waits its turn (second review, E12).
            if session.sheet == nil { session.sheet = review }
            else {
                model.say("The statement was read. Its review opens when the sheet that is open now is closed.")
                let session = session
                Task { @MainActor in if await session.whenFree() { session.sheet = review } }
            }
            return true
        } catch {
            model.say("\(error)", isError: true)
            return false
        }
    }
}

/// The coloured word for a kind of transaction.
struct KindOfMoney: View {
    @Environment(\.palette) private var p
    let type: String
    var short = false
    var body: some View {
        let colors: (Color, Color) = {
            switch type {
            case LedgerType.income.key: return p.dark ? (Color(90, 210, 150, 0.18), Color(165, 235, 198)) : (Color(220, 242, 231), Color(15, 92, 59))
            case LedgerType.capital.key: return p.dark ? (Color(110, 170, 255, 0.20), Color(185, 214, 255)) : (Color(222, 234, 255), Color(11, 74, 174))
            default: return p.dark ? (Color.white.opacity(0.10), p.muted) : (Color(20, 33, 58, 0.09), p.muted)
            }
        }()
        Chip(text: short && type == LedgerType.capital.key ? "Capital" : type, fill: colors.0, ink: colors.1)
    }
}

private struct TxnRow: View {
    @Environment(\.palette) private var p
    let txn: Txn
    /// the category the list is narrowed to, when it is: a split then shows what of it is under that category
    var under: String? = nil
    let balance: Int
    let receipts: Int
    /// what wrote it, when an invoice, a payment or a bill did ("Invoice 1042")
    var link: String?
    let compact: Bool
    let showReceipts: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Text(TxnRow.day(txn.date)).frame(width: Z(62), alignment: .leading).lineLimit(1)
            KindOfMoney(type: txn.type, short: compact).frame(width: compact ? Z(84) : Z(150), alignment: .leading)
            if !compact { Text(txn.shownCategory ?? "").frame(width: Z(120), alignment: .leading).lineLimit(1).help(txn.splits.isEmpty ? "" : txn.splits.map { "\($0.category ?? "No category"): \(Money.text(abs($0.amountCents), cents: true))" }.joined(separator: "\n")) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(txn.counterparty).fontWeight(.semibold).lineLimit(1)
                    if let link { Image(systemName: "link").font(.system(size: Z(10), weight: .semibold)).foregroundStyle(p.muted).help("Written by: \(link)").accessibilityLabel("Written by \(link)") }
                    if let words = txn.bankDescription, !words.isEmpty {
                        Image(systemName: "building.columns").font(.system(size: Z(10), weight: .semibold)).foregroundStyle(p.muted).help("From a statement. The bank calls it: \(words)")
                            .accessibilityLabel("From a statement: \(words)")
                    }
                }
                if compact, !(txn.shownCategory ?? "").isEmpty || !(txn.notes ?? "").isEmpty {
                    Text([txn.shownCategory ?? "", txn.notes ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !compact { Text(txn.notes ?? "").foregroundStyle(p.muted).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1) }
            // (narrowed to a category, a split shows its part under that category, and says of how much)
            let part = txn.amount(under: under)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Money.signed(part)).fontWeight(.semibold).monospacedDigit().foregroundStyle(txn.amountCents < 0 ? p.negative : p.positive).lineLimit(1).minimumScaleFactor(0.7)
                if part != txn.amountCents { Text("of \(Money.signed(txn.amountCents))").font(.system(size: Z(10))).monospacedDigit().foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .frame(width: Z(104), alignment: .trailing)
            Text(Money.text(balance, cents: true)).monospacedDigit().frame(width: Z(104), alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 2) {
                Button(action: showReceipts) {
                    HStack(spacing: 2) {
                        Image(systemName: "paperclip").font(.system(size: Z(13), weight: .medium))
                        if receipts > 0 { Text("\(receipts)").font(.system(size: Z(12))) }
                    }
                    .foregroundStyle(p.muted).opacity(receipts > 0 ? 1 : 0.55).frame(minWidth: Z(34), minHeight: Z(28)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(receipts > 0 ? "Receipts (\(receipts))" : "Add a receipt")
                .accessibilityLabel(receipts > 0 ? "Receipts for \(txn.counterparty): \(receipts)" : "Add a receipt for \(txn.counterparty)")
                IconButton(symbol: "pencil", label: "Edit \(txn.counterparty), \(txn.date)", action: edit)
                IconButton(symbol: "trash", label: "Delete \(txn.counterparty), \(txn.date)", danger: true, action: delete)
            }
            .frame(width: Z(106), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: edit)
        .contextMenu {
            Button("Edit…", action: edit)
            Button("Receipts…", action: showReceipts)
            Divider()
            Button("Delete…", role: .destructive, action: delete)
        }
    }

    /// "Dec 23", or "Dec 23, 2025" for another year.
    static func day(_ iso: String) -> String {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return iso }
        let month = (DateFormatter().shortMonthSymbols ?? [])[parts[1] - 1]
        return parts[0] == Calendar.current.component(.year, from: Clock.now()) ? "\(month) \(parts[2])" : "\(month) \(parts[2]), \(String(parts[0]).suffix(2))"
    }
}

/// The form for a transaction: a new one, or one being changed.
struct TxnSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let txn: Txn?
    let categories: [String]
    /// names the ledger already has that hold what is typed
    var names: (String) -> [String] = { _ in [] }
    /// the category a name was given last time, for a kind
    var usual: (String, String) -> String? = { _, _ in nil }
    /// date, kind, category, counterparty, amount as typed, notes, files to attach, the parts of a split
    /// ([] = not split) → what went wrong ("" = stay)
    let save: (String, String, String?, String, String, String, [URL], [TxnSplit]) -> String?
    /// one part of a split as it is typed
    struct Part: Identifiable, Equatable { let id = UUID(); var category = ""; var amount = ""; var notes = "" }
    @State private var parts: [Part] = []
    private var isSplit: Bool { !parts.isEmpty }
    /// what the parts typed so far add up to, and how much of the amount is not in any part yet
    static func placed(_ parts: [Part], of amount: String) -> (sum: Int, left: Int?) {
        let sum = parts.reduce(0) { $0 + (Cents.parse($1.amount) ?? 0) }
        return (sum, Cents.parse(amount).map { $0 - sum })
    }
    @State private var date = Clock.today()
    @State private var type = LedgerType.expense.key
    @State private var category = ""
    @State private var party = ""
    @State private var amount = ""
    @State private var notes = ""
    @State private var attach: [URL] = []
    @State private var problem: String?
    /// the category was chosen by hand, so it is no longer filled in from the name
    @State private var categoryChosen = false
    @FocusState private var focused: Bool

    /// The kinds to choose from: the app's three, and the transaction's own when it is one the app does not have
    /// (brought over from elsewhere). It can be kept as it is, or changed to one of the three.
    static func kinds(keeping txn: Txn?) -> [(value: String, label: String, depth: Int)] {
        var out = LedgerType.all.map { (value: $0.key, label: $0.label, depth: 0) }
        if let txn, LedgerType.named(txn.type) == nil { out.append((value: txn.type, label: "\(txn.type) (as it is)", depth: 0)) }
        return out
    }
    /// Whether the kind chosen is money in: by the kind, or for a kind the app does not have by what the transaction is.
    static func isMoneyIn(_ type: String, of txn: Txn?) -> Bool {
        if let kind = LedgerType.named(type) { return kind.sign == 1 }
        return (txn?.amountCents ?? -1) >= 0
    }

    /// Fills the category in from what this name was given last time, until one is chosen by hand.
    private func fillCategory() {
        guard txn == nil, !categoryChosen else { return }
        category = usual(party, type).flatMap { categories.contains($0) ? $0 : nil } ?? ""
    }

    var body: some View {
        let offered = txn == nil ? names(party) : []
        SheetBox(title: txn == nil ? "New transaction" : "Edit transaction") {
            HStack(alignment: .top, spacing: 12) {
                Labeled("Date") { DayField(day: $date) }
                Labeled("Kind") { ChoiceMenu(choices: TxnSheet.kinds(keeping: txn), selection: $type) }
            }
            Labeled(txn?.bankDescription == nil ? "Counterparty (who it went to or came from)" : "Your name for it (who it went to or came from)") { TextField("Name", text: $party).fieldBox().focused($focused) }
            if let words = txn?.bankDescription, !words.isEmpty {
                Label("The bank calls it: \(words)", systemImage: "building.columns").font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(2)
                    .help("Kept so that the next statement recognises this transaction whatever you call it")
            }
            if !offered.isEmpty, !party.trimmingCharacters(in: .whitespaces).isEmpty {
                Flow(spacing: 6) {
                    ForEach(offered, id: \.self) { name in
                        Button { party = name; fillCategory() } label: { Chip(text: name) }.buttonStyle(.plain).help("Use \(name)")
                    }
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Amount ($)") { TextField("0.00", text: $amount).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(140))
                if !isSplit {
                    Labeled("Category (for taxes and the budget)") {
                        ChoiceMenu(choices: [(value: "", label: "No category", depth: 0)] + categories.map { (value: $0, label: $0, depth: 0) },
                                   selection: Binding(get: { category }, set: { category = $0; categoryChosen = true }))
                    }
                }
            }
            if isSplit { splitEditor } else {
                Button { parts = [Part(category: category, amount: ""), Part()] } label: { Label("Split over several categories…", systemImage: "arrow.triangle.branch") }
                    .buttonStyle(.plain).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.accentText)
                    .help("One payment that belongs under more than one category: a store receipt that is part supplies and part something else, a loan payment that is part interest")
            }
            Text(TxnSheet.isMoneyIn(type, of: txn) ? "Money in. Type the amount without a sign." : "Money out. Type the amount without a minus sign.").font(.system(size: Z(12))).foregroundStyle(p.muted)
            Labeled("Notes (optional)") { NotesBox(text: $notes, height: 54) }
            if txn == nil {
                HStack(spacing: 8) {
                    Button { attach += Files.choose() } label: { Label("Attach receipts…", systemImage: "paperclip") }.buttonStyle(.app)
                    if !attach.isEmpty {
                        Text(attach.map(\.lastPathComponent).joined(separator: ", ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
                        IconButton(symbol: "xmark.circle", label: "Attach nothing") { attach = [] }
                    }
                }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(txn == nil ? "Add" : "Save") {
                    var typed: [TxnSplit] = []
                    for part in parts {
                        guard let cents = Cents.parse(part.amount), cents > 0 else { problem = "Give every part of the split an amount above zero, or take the part away."; return }
                        typed.append(TxnSplit(category: part.category.isEmpty ? nil : part.category, amountCents: cents, notes: part.notes))
                    }
                    problem = save(date, type, isSplit ? nil : (category.isEmpty ? nil : category), party, amount, notes, attach, typed)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
                .disabled(party.trimmingCharacters(in: .whitespaces).isEmpty || amount.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if let txn {
                date = txn.date; type = txn.type; category = txn.category ?? ""; party = txn.counterparty
                amount = Cents.plain(abs(txn.amountCents)); notes = txn.notes ?? ""
                parts = txn.splits.map { Part(category: $0.category ?? "", amount: Cents.plain(abs($0.amountCents)), notes: $0.notes ?? "") }
            }
            focused = true
        }
        .onChange(of: party) { _, _ in fillCategory() }
        .onChange(of: type) { _, _ in fillCategory() }
    }
}

extension TxnSheet {
    /// The parts of a split: a category and an amount each, with what is still to place said underneath.
    @ViewBuilder var splitEditor: some View {
        let placed = TxnSheet.placed(parts, of: amount)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Split over categories").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                Spacer()
                Button("Don't Split") { category = parts.first?.category ?? ""; parts = [] }.buttonStyle(.appCompact)
            }
            ForEach(parts) { part in
                // (found by its id each time: a part can be taken away; see `Binding.row`)
                let bound = $parts.row(id: part.id, or: part)
                HStack(spacing: 8) {
                    ChoiceMenu(choices: [(value: "", label: "No category", depth: 0)] + categories.map { (value: $0, label: $0, depth: 0) }, selection: bound.category).frame(width: Z(190))
                    TextField("0.00", text: bound.amount).fieldBox().multilineTextAlignment(.trailing).frame(width: Z(100))
                    TextField("Note (optional)", text: bound.notes).fieldBox()
                    IconButton(symbol: "minus.circle", label: "Take this part away") { parts.removeAll { $0.id == part.id } }.disabled(parts.count <= 2)
                }
            }
            HStack(spacing: 10) {
                Button { parts.append(Part(amount: (placed.left ?? 0) > 0 ? Cents.plain(placed.left!) : "")) } label: { Label("Add a part", systemImage: "plus") }.buttonStyle(.appCompact)
                Spacer()
                if let left = placed.left {
                    Text(left == 0 ? "The parts add up to the amount." : (left > 0 ? "\(Money.text(left, cents: true)) is not in any part yet." : "The parts are \(Money.text(-left, cents: true)) more than the amount."))
                        .font(.system(size: Z(12), weight: left == 0 ? .regular : .semibold)).foregroundStyle(left == 0 ? p.muted : p.negative)
                } else {
                    Text("Type the whole amount above first.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
            }
        }
        .padding(10)
        .background(p.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(p.fieldEdge))
    }
}

/// The ledger's balance at the end of each of the last twelve months, as a line.
struct BalanceChart: View {
    @Environment(\.palette) private var p
    let points: [Int]
    var body: some View {
        let months = BalanceChart.labels(points.count)
        VStack(alignment: .leading, spacing: 4) {
            Text("Balance, last 12 months").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            if points.contains(where: { $0 != 0 }) {
                Chart(Array(points.enumerated()), id: \.offset) { i, cents in
                    AreaMark(x: .value("Month", i), y: .value("Balance", Double(cents) / 100))
                        .foregroundStyle(LinearGradient(colors: [p.chartMain.opacity(0.30), p.chartMain.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Month", i), y: .value("Balance", Double(cents) / 100))
                        .foregroundStyle(p.chartMain).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
                    if i == points.count - 1 { PointMark(x: .value("Month", i), y: .value("Balance", Double(cents) / 100)).foregroundStyle(p.chartMain).symbolSize(34) }
                }
                .chartXScale(domain: -0.25...(Double(max(1, points.count - 1)) + 0.25))
                .chartXAxis {
                    AxisMarks(values: Array(0..<points.count)) { value in
                        AxisValueLabel { if let i = value.as(Int.self), i < months.count { Text(months[i]).font(.system(size: Z(10))).foregroundStyle(p.muted) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(p.rule)
                        AxisValueLabel { if let d = value.as(Double.self) { Text(Money.short(d)).font(.system(size: Z(10))).foregroundStyle(p.muted) } }
                    }
                }
                .accessibilityLabel("Line chart: the balance at the end of each of the last twelve months")
            } else {
                Text("Nothing recorded in the last twelve months.").font(.system(size: Z(12))).foregroundStyle(p.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
    }

    /// The first letter of each of the last `count` months up to this one.
    static func labels(_ count: Int) -> [String] {
        let names = Reports.monthLabels
        let now = Calendar.current.component(.month, from: Clock.now())
        return (0..<count).map { i in String(names[((now - count + i) % 12 + 12) % 12].prefix(1)) }
    }
}

extension Money {
    /// "$15k", "$1.2M", "$640" for a chart's edge.
    static func short(_ dollars: Double) -> String {
        let a = abs(dollars), sign = dollars < 0 ? "−" : ""
        if a >= 1_000_000 { return "\(sign)$\(LineItem.quantityText((a / 100_000).rounded() / 10))M" }
        if a >= 1_000 { return "\(sign)$\(LineItem.quantityText((a / 100).rounded() / 10))k" }
        return "\(sign)$\(Int(a))"
    }
}

/// The files kept with something (a transaction's receipts; later an invoice's or a bill's attachments).
struct ReceiptsSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let heading: String
    let detail: String
    let list: () -> [Receipt]
    let add: ([URL]) throws -> Void
    let remove: (Receipt) throws -> Void
    let changed: () -> Void
    @State private var files: [Receipt] = []
    @State private var problem: String?
    @State private var preview: URL?

    var body: some View {
        SheetBox(title: heading, width: 480) {
            Text(detail).foregroundStyle(p.muted).lineLimit(2)
            if files.isEmpty { Text("No files yet.").foregroundStyle(p.muted).padding(.vertical, 6) }
            VStack(spacing: 0) {
                ForEach(files) { file in
                    HStack(spacing: 8) {
                        Image(systemName: Files.symbol(for: file.name)).foregroundStyle(p.accentText).frame(width: Z(20))
                        Text(file.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(Files.size(file.bytes)).font(.system(size: Z(12))).foregroundStyle(p.muted)
                        IconButton(symbol: "eye", label: "Look at \(file.name)") { preview = file.url }
                        IconButton(symbol: "folder", label: "Show \(file.name) in the Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                        IconButton(symbol: "trash", label: "Delete \(file.name)", danger: true) {
                            guard Confirm.ask("Delete this file?", message: "\"\(file.name)\" is moved to the Trash.", button: "Delete", danger: true) else { return }
                            run { try remove(file) }
                        }
                    }
                    .padding(.vertical, 4)
                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button { let picked = Files.choose(); if !picked.isEmpty { run { try add(picked) } } } label: { Label("Add files…", systemImage: "plus") }.buttonStyle(.app)
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { files = list() }
        .quickLookPreview($preview)
    }

    private func run(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "\(error)" }
        files = list()
        changed()
    }
}

/// The review of a statement before anything is done: what is new (to check and add), what the Ledger already
/// has, and what the Ledger has for those days that the bank's file doesn't (each can be deleted, or kept).
/// The days can be narrowed; the comparison is then made again for those days.
struct StatementSheet: View {
    enum Tab: Hashable { case new, known, ledgerOnly }
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let fileName: String
    let reading: StatementReading
    var categories: [String] = []
    /// every transaction of the Ledger, to compare again when the days are narrowed
    var ledger: [Txn] = []
    /// the transactions an invoice, a payment or a bill wrote: said beside them, for information
    var linked: [Int: String] = [:]
    /// the rules for bank lines (applied again whenever the lines are compared again)
    var rules: [BankRule] = []
    /// makes a rule from a line: the bank's words to look for, the name, the category → what went wrong
    var remember: ((String, String?, String?) -> String?)?
    /// the lines a rule was made from here, so that the button says so
    @State private var remembered: Set<Int> = []
    /// the reading as narrowed, the lines to add, the Ledger transactions to delete → what went wrong ("" = stay)
    let apply: (StatementReading, [StatementRow], [Int]) -> String?
    @State private var now = StatementReading()
    @State private var rows: [StatementRow] = []
    @State private var chosen: Set<Int> = []
    @State private var deleting: Set<Int> = []
    @State private var from = ""
    @State private var to = ""
    @State private var tab: Tab = .new
    @State private var problem: String?
    /// the file lists money out as plus amounts (many card statements do): every line is turned round
    @State private var turned = false

    /// The file as read, or turned round.
    private var source: StatementReading { Statement.applying(rules, to: turned ? Statement.flipped(reading, ledger: ledger) : reading) }

    private var newCount: Int { rows.filter { !$0.duplicate }.count }
    private var adding: [StatementRow] { rows.filter { chosen.contains($0.id) } }

    var body: some View {
        SheetBox(title: "Review the statement", width: 920) {
            Text("\(fileName). Nothing is added or deleted until you press the button at the bottom. Go through what is new; give a line a name of your own if you like (the bank's words are kept with it).")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 16) {
                tally("In the file", "\(rows.count)", p.text)
                tally("New", "\(newCount)", newCount == 0 ? p.muted : p.positive)
                tally("Already in the Ledger", "\(rows.count - newCount)", p.muted)
                tally("Only in the Ledger", "\(now.ledgerOnly.count)", now.ledgerOnly.isEmpty ? p.muted : p.negative)
                Spacer()
                Labeled("Only from") { DayField(day: $from, optional: true) }
                Labeled("to") { DayField(day: $to, optional: true) }
            }
            HStack(spacing: 8) {
                Toggle("", isOn: $turned).toggleStyle(.switch).labelsHidden().controlSize(.small)
                Text("This file lists money out as plus amounts (some card statements do): turn every line round.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            Switcher(choices: [(Tab.new, "New (\(newCount))"), (.known, "Already in the Ledger (\(rows.count - newCount))"), (.ledgerOnly, "Only in the Ledger (\(now.ledgerOnly.count))")], choice: $tab)
            Group {
                switch tab {
                case .new: lines(new: true)
                case .known: lines(new: false)
                case .ledgerOnly: onlyInLedger
                }
            }
            .frame(height: Z(330))
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text(summary).font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(buttonTitle) { go() }.buttonStyle(deleting.isEmpty ? .appPrimary : .appDanger).disabled(chosen.isEmpty && deleting.isEmpty)
            }
        }
        .onAppear {
            now = reading
            take(reading)
        }
        .onChange(of: from) { _, _ in narrow() }
        .onChange(of: to) { _, _ in narrow() }
        .onChange(of: turned) { _, _ in
            // (turned round, a line is another thing: names, kinds and ticks start again)
            now = Statement.applying(rules, to: Statement.limited(source, from: from, to: to, ledger: ledger))
            take(now)
        }
    }

    private var summary: String {
        var parts = ["\(chosen.count) to add"]
        if !deleting.isEmpty { parts.append("\(deleting.count) to delete from the Ledger") }
        if let a = now.from, let b = now.to { parts.append("\(Says.shortDay(a)) to \(Says.shortDay(b))") }
        return parts.joined(separator: " · ")
    }
    private var buttonTitle: String {
        if deleting.isEmpty { return "Add \(chosen.count) Transaction\(chosen.count == 1 ? "" : "s")" }
        return chosen.isEmpty ? "Delete \(deleting.count) From the Ledger" : "Add \(chosen.count) and Delete \(deleting.count)"
    }

    /// Starts from a comparison: what is new is ticked, what is known is not, nothing is marked for deleting.
    private func take(_ fresh: StatementReading) {
        rows = fresh.rows
        chosen = Set(fresh.rows.filter { !$0.duplicate }.map(\.id))
        deleting = []
        if fresh.newRows.isEmpty, tab == .new { tab = fresh.ledgerOnly.isEmpty ? .known : .ledgerOnly }
    }

    /// Other days: the lines are compared again, and what was already typed or ticked for a line that is still
    /// shown is kept (choosing a day used to throw every name, kind, category and tick away).
    private func narrow() {
        let before = rows, ticked = chosen, marked = deleting
        now = Statement.applying(rules, to: Statement.limited(source, from: from, to: to, ledger: ledger))
        let kept = StatementSheet.carried(from: before, ticked: ticked, to: now.rows)
        rows = kept.rows
        chosen = kept.ticked
        deleting = marked.intersection(Set(now.ledgerOnly.map(\.id)))
        if now.newRows.isEmpty, tab == .new { tab = now.ledgerOnly.isEmpty ? .known : .ledgerOnly }
    }

    /// The fresh lines with what the person had given the same lines before (name, kind and with it the sign,
    /// category), and the ticks: kept for a line that was there, the usual one (new = ticked) for the others.
    static func carried(from before: [StatementRow], ticked: Set<Int>, to fresh: [StatementRow]) -> (rows: [StatementRow], ticked: Set<Int>) {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [StatementRow] = [], ticks = Set<Int>()
        for var row in fresh {
            if let was = old[row.id] {
                row.name = was.name
                row.category = was.category
                row.setKind(was.type)
                if ticked.contains(row.id) { ticks.insert(row.id) }
            } else if !row.duplicate { ticks.insert(row.id) }
            out.append(row)
        }
        return (out, ticks)
    }

    private func go() {
        var message = "\(chosen.count) transaction\(chosen.count == 1 ? " is" : "s are") added to the Ledger."
        if !deleting.isEmpty { message += " \(deleting.count) transaction\(deleting.count == 1 ? " is" : "s are") deleted from the Ledger (receipts go to the Trash)." }
        guard Confirm.ask("Bring this statement in?", message: message, button: deleting.isEmpty ? "Add" : "Add and Delete", danger: !deleting.isEmpty) else { return }
        var narrowed = now
        narrowed.rows = rows
        problem = apply(narrowed, adding, Array(deleting))
    }

    private func tally(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted)
            Text(value).font(.system(size: Z(20), weight: .bold)).monospacedDigit().foregroundStyle(color)
        }
    }

    /// Makes a rule from a line as it stands in the review: the bank's words without their changing numbers,
    /// the name given here (when it is not just the bank's words) and the category chosen.
    private func makeRule(from row: StatementRow) {
        let words = Statement.ruleWords(for: row.description)
        let name = row.name.trimmingCharacters(in: .whitespaces)
        let ownName = name.isEmpty || name == row.description ? nil : name
        guard ownName != nil || !(row.category ?? "").isEmpty else { problem = "Give the line a name of your own or a category first: that is what the rule will remember."; return }
        guard Confirm.ask("Make this rule?", message: "From now on, a new bank line whose words contain \"\(words)\" is \([ownName.map { "named \"\($0)\"" }, row.category.flatMap { $0.isEmpty ? nil : "filed under \($0)" }].compactMap { $0 }.joined(separator: " and ")). You still see it in the review first.", button: "Make the Rule") else { return }
        if let wrong = remember?(words, ownName, row.category) { problem = wrong } else { problem = nil; remembered.insert(row.id) }
    }

    /// The lines of the file: the new ones, or the ones the Ledger already has.
    private func lines(new: Bool) -> some View {
        let shown = rows.filter { $0.duplicate != new }
        return VStack(alignment: .leading, spacing: 6) {
            if shown.isEmpty {
                EmptyHint(symbol: new ? "checkmark.circle" : "tray", title: new ? "Nothing new" : "None",
                          detail: new ? "The Ledger already has every line of this file for these days." : "No line of this file is in the Ledger yet.")
            } else {
                HStack {
                    Text(new ? "Ticked lines are added. Untick one to leave it out." : "These are in the Ledger already (the bank's number, its words on the same day, or the same amount within four days). Tick one only to add it a second time.")
                        .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    let ids = Set(shown.map(\.id)), all = ids.isSubset(of: chosen)
                    Button(all ? "Untick All" : "Tick All") { if all { chosen.subtract(ids) } else { chosen.formUnion(ids) } }.buttonStyle(.appCompact)
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            // (found by its id each time: the list is replaced when the dates are narrowed; see `Binding.row`)
                            let bound = $rows.row(id: row.id, or: row)
                            if row.duplicate != new {
                                HStack(spacing: 10) {
                                    Button { if chosen.contains(row.id) { chosen.remove(row.id) } else { chosen.insert(row.id) } } label: {
                                        Image(systemName: chosen.contains(row.id) ? "checkmark.square.fill" : "square").font(.system(size: Z(15)))
                                            .foregroundStyle(chosen.contains(row.id) ? p.accent : p.muted).frame(width: Z(22), height: Z(22)).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).accessibilityLabel(chosen.contains(row.id) ? "Will be added: \(row.description)" : "Left out: \(row.description)")
                                    Text(row.date).monospacedDigit().frame(width: Z(84), alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        TextField("Your name for it", text: bound.name).textFieldStyle(.plain).padding(.horizontal, 8).padding(.vertical, 4)
                                            .background(p.field, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(p.fieldEdge))
                                        HStack(spacing: 6) {
                                            Text("The bank: \(row.description)").font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1)
                                            if row.ruleID != nil { Text("by a rule").font(.system(size: Z(10), weight: .semibold)).foregroundStyle(p.accentText).help("One of your rules for bank lines gave this line its name or its category") }
                                            else if new, remember != nil {
                                                Button(remembered.contains(row.id) ? "Rule made" : "Always file it like this") { makeRule(from: bound.wrappedValue) }
                                                    .buttonStyle(.plain).font(.system(size: Z(10), weight: .semibold)).foregroundStyle(remembered.contains(row.id) ? p.muted : p.accentText)
                                                    .disabled(remembered.contains(row.id))
                                                    .help("Makes a rule: the next statement's lines with these words get this name and this category by themselves")
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(Money.signed(row.amountCents)).monospacedDigit().foregroundStyle(row.amountCents < 0 ? p.negative : p.positive).frame(width: Z(100), alignment: .trailing)
                                    // (a kind brings its sign with it: the amount shown, the report and the Ledger then say the same)
                                    ChoiceMenu(choices: LedgerType.all.map { (value: $0.key, label: $0.label, depth: 0) },
                                               selection: Binding(get: { bound.wrappedValue.type }, set: { bound.wrappedValue.setKind($0) })).frame(width: Z(170))
                                    ChoiceMenu(choices: [(value: "", label: "No category", depth: 0)] + categories.map { (value: $0, label: $0, depth: 0) },
                                               selection: Binding(get: { bound.wrappedValue.category ?? "" }, set: { bound.wrappedValue.category = $0.isEmpty ? nil : $0 })).frame(width: Z(170))
                                }
                                .padding(.vertical, 5)
                                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// What the Ledger has for these days that the bank's file doesn't, each with a tick to delete it.
    private var onlyInLedger: some View {
        VStack(alignment: .leading, spacing: 6) {
            if now.ledgerOnly.isEmpty {
                EmptyHint(symbol: "checkmark.circle", title: "Nothing", detail: "Everything the Ledger has for these days is in the bank's file.")
            } else {
                Text("The Ledger has these for the same days, and the bank's file doesn't: cash, or an entry made by mistake or twice. Tick the ones to delete; the rest stay as they are.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(now.ledgerOnly) { t in
                            let link = linked[t.id]
                            HStack(spacing: 10) {
                                Button { if deleting.contains(t.id) { deleting.remove(t.id) } else { deleting.insert(t.id) } } label: {
                                    Image(systemName: deleting.contains(t.id) ? "trash.square.fill" : "square").font(.system(size: Z(15)))
                                        .foregroundStyle(deleting.contains(t.id) ? p.negative : p.muted).frame(width: Z(22), height: Z(22)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(deleting.contains(t.id) ? "Will be deleted: \(t.counterparty)" : "Kept: \(t.counterparty)")
                                Text(t.date).monospacedDigit().frame(width: Z(84), alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.counterparty).lineLimit(1)
                                    if let link { Text("Written by: \(link)").font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1) }
                                    else if let notes = t.notes, !notes.isEmpty { Text(notes).font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Text(t.category ?? "").foregroundStyle(p.muted).lineLimit(1).frame(width: Z(170), alignment: .leading)
                                Text(Money.signed(t.amountCents)).monospacedDigit().foregroundStyle(t.amountCents < 0 ? p.negative : p.positive).frame(width: Z(110), alignment: .trailing)
                                Text(deleting.contains(t.id) ? "Delete" : "Keep").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(deleting.contains(t.id) ? p.negative : p.muted).frame(width: Z(52), alignment: .trailing)
                            }
                            .padding(.vertical, 6)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }
}

/// What bringing a statement in did.
struct ImportReportSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let report: ImportReport
    let resourceName: String
    /// shows the Ledger's transactions that have no category
    let showUncategorized: () -> Void

    var body: some View {
        SheetBox(title: "The statement was brought in", width: 560) {
            Text(report.fileName + (report.from.flatMap { a in report.to.map { " · \(Says.shortDay(a)) to \(Says.shortDay($0))" } } ?? "")).foregroundStyle(p.muted).lineLimit(2)
            VStack(spacing: 0) {
                line("Lines in the file for those days", "\(report.inFile)")
                line("Added to the Ledger", "\(report.added)", strong: true, color: report.added > 0 ? p.positive : p.text,
                     note: report.added > 0 ? "money in \(Money.text(report.addedInCents, cents: true)) · money out \(Money.text(report.addedOutCents, cents: true))" : nil)
                line("Already in the Ledger, left out", "\(report.alreadyThere)")
                line("New, but left out by you", "\(report.leftOut)")
                line("Lines that could not be read", "\(report.unreadable)", color: report.unreadable > 0 ? p.negative : p.text)
                line("In the Ledger but not in the bank's file", "\(report.ledgerOnly)", color: report.ledgerOnly - report.deleted > 0 ? p.negative : p.text,
                     note: report.ledgerOnly > 0 ? "deleted \(report.deleted) · kept \(report.ledgerOnly - report.deleted)" : nil)
                line("Added without a category", "\(report.uncategorized)", color: report.uncategorized > 0 ? p.negative : p.text)
                line("Balance before", Money.text(report.balanceBefore, cents: true))
                line("Balance after", Money.text(report.balanceAfter, cents: true), strong: true)
            }
            if !report.notDeleted.isEmpty {
                Label("Chosen to be deleted, and still in the Ledger: \(report.notDeleted.joined(separator: " "))", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: Z(12))).foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button { Files.save(Data(report.text(resource: resourceName).utf8), as: "statement-report-\(Clock.today()).txt") } label: { Label("Save the Report…", systemImage: "arrow.down.doc") }.buttonStyle(.app)
                if report.uncategorized > 0 { Button("Show Those With No Category") { session.sheet = nil; showUncategorized() }.buttonStyle(.app) }
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func line(_ label: String, _ value: String, strong: Bool = false, color: Color? = nil, note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).fontWeight(strong ? .semibold : .regular)
                if let note { Text(note).font(.system(size: Z(12))).foregroundStyle(p.muted) }
            }
            Spacer()
            Text(value).font(.system(size: strong ? Z(17) : Z(14), weight: .bold)).monospacedDigit().foregroundStyle(color ?? p.text)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }
}
