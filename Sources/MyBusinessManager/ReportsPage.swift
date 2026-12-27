// Budget and Reports: two pages over the same year of figures, worked out from the Ledger each time.
// Budget: what was planned, how much of it is used, whether the year is on pace, and what was spent without a
// plan. Reports: a few headline figures beside the year before, then the charts, then the tables an accountant
// asks for. A figure can be followed to the transactions behind it in the Ledger.
import SwiftUI
import AppKit
import Charts
import PDFKit
import MyBusinessManagerCore

/// What the two pages share: the year chosen, the figures, and the Ledger's categories.
@MainActor
final class FiguresState: ObservableObject {
    @Published var year = Calendar.current.component(.year, from: Clock.now())
    @Published var years: [Int] = []
    @Published var data: ReportsData?
    @Published var categories: [String] = []

    /// `ahead`: also offer next year (a budget is made before its year starts).
    func load(_ files: ResourceStore, off: Set<String>, ahead: Bool) throws {
        // read once here so a file that can't be read is said, not shown as empty
        let txns = try files.transactions()
        _ = try files.budget(year: year)
        let now = Calendar.current.component(.year, from: Clock.now())
        var all = Set(Reports.years(txns))
        if ahead {
            all.insert(now + 1)
            for row in (try? files.rows(ResourceStore.budgetFile)) ?? [] { if let y = row["year"]?.int { all.insert(y) } }
        }
        years = all.sorted(by: >)
        if !years.contains(year) { year = years.contains(now) ? now : (years.first ?? year) }
        data = ReportsData.read(files, year: year, off: off)
        var names = ((try? files.categories(.ledger)) ?? []).filter(\.enabled).map(\.name)
        for t in txns { if let c = t.category, !c.isEmpty, !names.contains(c) { names.append(c) } }
        categories = names
    }
}

/// Colours for the pieces of a chart, in the order they are used.
enum ChartColors {
    static func series(_ p: Palette) -> [Color] {
        [p.chartMain, Color(38, 166, 154), Color(232, 166, 52), Color(142, 110, 214), Color(224, 100, 120), Color(96, 170, 84), Color(226, 126, 44), Color(110, 130, 160)]
    }
    static func at(_ i: Int, _ p: Palette) -> Color { let all = series(p); return all[i % all.count] }
}

private func money(_ cents: Int) -> String { Money.text(cents, cents: true) }

// MARK: Budget

struct BudgetPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @StateObject private var state = FiguresState()
    @State private var type = LedgerType.expense.key
    @State private var category = ""
    @State private var planned = ""
    @State private var problem: String?

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Budget", subtitle: "What was planned for \(String(state.year)), and where it stands") {
                ChoiceMenu(choices: state.years.map { (value: $0, label: String($0), depth: 0) }, selection: $state.year).frame(width: Z(96))
                if state.data?.canCopyBudget == true {
                    Button { copyLastYear() } label: { Label("Copy from \(String(state.year - 1))", systemImage: "doc.on.doc") }.buttonStyle(.app)
                }
            }
            ScrollView {
                VStack(spacing: 14) {
                    if let data = state.data {
                        if compact {
                            HStack(alignment: .top, spacing: 14) {
                                BudgetGauge(title: "Expenses", data: data, out: true)
                                BudgetGauge(title: "Income", data: data, out: false)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            PaceCard(data: data)
                        } else {
                            HStack(alignment: .top, spacing: 14) {
                                BudgetGauge(title: "Expenses", data: data, out: true)
                                BudgetGauge(title: "Income", data: data, out: false)
                                PaceCard(data: data)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        if let warning = BudgetPage.warning(data) {
                            Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
                        }
                        lines(data)
                        if !data.budgetMonths.isEmpty { BudgetMonthsCard(data: data) }
                        if compact {
                            SpendingChart(data: data)
                            if !data.unbudgeted.isEmpty { unplanned(data) }
                        } else {
                            HStack(alignment: .top, spacing: 14) {
                                SpendingChart(data: data)
                                if !data.unbudgeted.isEmpty { unplanned(data).frame(width: Z(380)) }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear { reload() }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: state.year) { _, _ in reload() }
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files, off: model.offPages(for: resource), ahead: true) } catch { model.say("\(error)", isError: true) }
    }

    /// One sentence about the spending lines that are over or nearly used up; nil when none is.
    static func warning(_ data: ReportsData) -> String? {
        let over = data.budgetLines.filter(\.isOver), near = data.budgetLines.filter { $0.nearlyUsed(elapsed: data.elapsed) }
        func names(_ lines: [BudgetLine]) -> String { lines.map { $0.category ?? "All expenses" }.joined(separator: ", ") }
        var parts: [String] = []
        if !over.isEmpty { parts.append("Over budget: \(names(over)).") }
        if !near.isEmpty { parts.append("Nearly used up (nine tenths and more of the plan): \(names(near)).") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // MARK: the lines and the form

    private func lines(_ data: ReportsData) -> some View {
        ReportCard(title: "Budget lines for \(String(data.year))",
                   note: data.elapsed > 0 && data.elapsed < 1 ? "The small mark on each bar is today: \(Int((data.elapsed * 100).rounded()))% of the year has gone by." : "") {
            if data.budgetLines.isEmpty {
                Text("No budget lines for \(String(data.year)) yet. Add the first one below\(data.canCopyBudget ? ", or use Copy from \(String(data.year - 1)) at the top" : "").").foregroundStyle(p.muted)
            } else {
                VStack(spacing: 0) { ForEach(data.budgetLines) { line in BudgetRow(line: line, elapsed: data.elapsed) { delete(line) } } }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Set a budget line").font(.system(size: Z(13), weight: .semibold))
                Flow(spacing: 10) {
                    Labeled("Kind") { Switcher(choices: [(LedgerType.expense.key, "Expense"), (LedgerType.income.key, "Income")], choice: $type) }
                    Labeled("Category") {
                        ChoiceMenu(choices: [(value: "", label: "All of it, whatever the category", depth: 0)] + state.categories.map { (value: $0, label: $0, depth: 0) }, selection: $category).frame(width: Z(260))
                    }
                    Labeled("Planned for the year ($)") { TextField("0.00", text: $planned).fieldBox().multilineTextAlignment(.trailing).frame(width: Z(150)) }
                    Button("Save Budget Line") { save() }.buttonStyle(.appPrimary).disabled(planned.trimmingCharacters(in: .whitespaces).isEmpty).padding(.top, 19)
                }
                if let cents = Cents.parse(planned), cents > 0 { Text("That is about \(money(cents / 12)) a month.").font(.system(size: Z(12))).foregroundStyle(p.muted) }
                if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.dark ? Color.white.opacity(0.05) : Color(20, 33, 58, 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func unplanned(_ data: ReportsData) -> some View {
        ReportCard(title: "Spent with no budget line", note: "Categories with spending in \(String(data.year)) and no line of their own.") {
            VStack(spacing: 0) {
                ForEach(data.unbudgeted.prefix(8)) { c in
                    HStack(spacing: 8) {
                        Text(c.name).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(Money.text(c.totalCents)).fontWeight(.semibold).monospacedDigit()
                        Button("Plan It") {
                            type = LedgerType.expense.key
                            category = c.name
                            planned = Cents.plain(c.totalCents)
                        }
                        .buttonStyle(.appCompact).help("Fill the form above with this category and what was spent")
                    }
                    .font(.system(size: Z(13))).padding(.vertical, 6)
                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: what the buttons do

    private func save() {
        guard let files else { return }
        guard let cents = Cents.parse(planned), cents >= 0 else { problem = "Type the planned amount as a number, like 500 or 12,000."; return }
        let what = category.isEmpty ? "all \(type.lowercased())" : "\(type) — \(category)"
        guard Confirm.ask("Save budget line?", message: "Plan \(money(cents)) for \(what) in \(String(state.year))? A line already there for it is replaced.") else { return }
        do {
            try files.setBudget(year: state.year, typeKey: type, category: category.isEmpty ? nil : category, planned: cents)
            planned = ""
            problem = nil
            reload()
            model.saved(in: resource)
        } catch { problem = "\(error)" }
    }

    private func delete(_ line: BudgetLine) {
        guard let files else { return }
        guard Confirm.ask("Delete budget line?", message: "The \(String(state.year)) plan for \(line.category.map { "\(line.typeKey) — \($0)" } ?? "all \(line.typeKey.lowercased())") is removed. Nothing in the Ledger changes.", button: "Delete", danger: true) else { return }
        do {
            try files.deleteBudget(id: line.id)
            reload()
            model.saved(in: resource)
        } catch { model.say("\(error)", isError: true) }
    }

    private func copyLastYear() {
        guard let files else { return }
        guard Confirm.ask("Copy last year's budget?", message: "Every \(String(state.year - 1)) line that \(String(state.year)) doesn't have yet is added with the same amount. Lines already here stay as they are.", button: "Copy") else { return }
        do {
            let added = try files.copyBudget(from: state.year - 1, to: state.year)
            reload()
            model.saved(in: resource)
            model.say("\(added) budget line\(added == 1 ? "" : "s") copied from \(String(state.year - 1))")
        } catch { model.say("\(error)", isError: true) }
    }
}

/// What is planned and used for all expenses, or all income: the line for the whole kind when there is one, else
/// the category lines added up.
private func whole(_ data: ReportsData, out: Bool) -> (planned: Int, actual: Int, lines: Int) {
    let mine = data.budgetLines.filter { ((LedgerType.named($0.typeKey)?.sign ?? 1) < 0) == out }
    let actual = out ? -data.pnl.expenseCents : data.pnl.incomeCents
    if let all = mine.first(where: { $0.category == nil }) { return (all.plannedCents, actual, mine.count) }
    return (mine.reduce(0) { $0 + $1.plannedCents }, mine.isEmpty ? actual : mine.reduce(0) { $0 + $1.actualCents }, mine.count)
}

/// A ring: how much of the plan is used.
private struct BudgetGauge: View {
    @Environment(\.palette) private var p
    let title: String
    let data: ReportsData
    let out: Bool
    var body: some View {
        let w = whole(data, out: out)
        let share = w.planned > 0 ? Double(w.actual) / Double(w.planned) : 0
        let over = out && w.actual > w.planned && w.planned > 0
        let color: Color = out ? (over ? p.negative : p.chartMain) : p.positive
        HStack(spacing: 16) {
            ZStack {
                Chart {
                    SectorMark(angle: .value("Used", min(1, max(0, share))), innerRadius: .ratio(0.74), angularInset: 0).foregroundStyle(color)
                    SectorMark(angle: .value("Left", max(0, 1 - share)), innerRadius: .ratio(0.74), angularInset: 0).foregroundStyle(p.rule)
                }
                .chartLegend(.hidden)
                Text(w.planned > 0 ? "\(Int((share * 100).rounded()))%" : "—").font(.system(size: Z(17), weight: .bold)).monospacedDigit().foregroundStyle(over ? p.negative : p.text)
            }
            .frame(width: Z(84), height: Z(84))
            .accessibilityLabel(w.planned > 0 ? "\(title): \(Int((share * 100).rounded())) percent of the plan" : "\(title): no plan")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.muted)
                Text(money(w.actual)).font(.system(size: Z(22), weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                if w.planned > 0 {
                    Text("of \(money(w.planned)) planned").font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.8)
                    let left = w.planned - w.actual
                    Text(out ? (left >= 0 ? "\(money(left)) left" : "\(money(-left)) over") : (left > 0 ? "\(money(left)) to go" : "\(money(-left)) ahead"))
                        .font(.system(size: Z(12), weight: .semibold)).foregroundStyle(out ? (left >= 0 ? p.text : p.negative) : (left > 0 ? p.text : p.positive)).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Text(out ? "No expense lines yet" : "No income line yet").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .glass()
    }
}

/// Where the year will end if it goes on as it has.
private struct PaceCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        let spent = whole(data, out: true), earned = whole(data, out: false)
        VStack(alignment: .leading, spacing: 6) {
            Text(data.elapsed >= 1 ? "The year is over" : (data.elapsed <= 0 ? "The year has not started" : "At this pace")).font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.muted)
            if data.elapsed > 0.02, data.elapsed < 1 {
                line("Expenses by December 31", Int(Double(spent.actual) / data.elapsed), plan: spent.planned, out: true)
                line("Income by December 31", Int(Double(earned.actual) / data.elapsed), plan: earned.planned, out: false)
                Text("Worked out from the \(Int((data.elapsed * 100).rounded()))% of the year that has gone by.").font(.system(size: Z(11))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            } else if data.elapsed >= 1 {
                line("Expenses", spent.actual, plan: spent.planned, out: true)
                line("Income", earned.actual, plan: earned.planned, out: false)
            } else {
                Text("Set the lines now; the bars fill in as the Ledger does.").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
    }
    private func line(_ label: String, _ cents: Int, plan: Int, out: Bool) -> some View {
        let bad = plan > 0 && (out ? cents > plan : cents < plan)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.8)
                Text(Money.text(cents)).font(.system(size: Z(18), weight: .bold)).monospacedDigit().foregroundStyle(bad ? p.negative : p.text)
            }
            Spacer(minLength: 6)
            if plan > 0 { Text(bad ? (out ? "over the plan" : "under the plan") : "within the plan").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(bad ? p.negative : p.positive) }
        }
    }
}

/// One budget line: its bar, a mark for today, and where it is heading.
private struct BudgetRow: View {
    @Environment(\.palette) private var p
    let line: BudgetLine
    let elapsed: Double
    let delete: () -> Void
    var body: some View {
        let out = (LedgerType.named(line.typeKey)?.sign ?? 1) < 0
        let share = line.plannedCents > 0 ? Double(line.actualCents) / Double(line.plannedCents) : (line.actualCents > 0 ? 1 : 0)
        let bad = line.differenceCents < 0
        // money out: "left" or "over"; money in: "to go" or "ahead"
        let words: String = out ? (bad ? "\(money(-line.differenceCents)) over" : "\(money(line.differenceCents)) left")
                                : (bad ? "\(money(-line.differenceCents)) to go" : "\(money(line.differenceCents)) ahead")
        // ahead of where today's date says it should be
        let fast = out && elapsed > 0.02 && elapsed < 1 && share > elapsed + 0.05 && !bad
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                KindOfMoney(type: line.typeKey)
                Text(line.category ?? (out ? "All expenses" : "All income")).fontWeight(.semibold).lineLimit(1)
                if line.nearlyUsed(elapsed: elapsed) { Chip(text: "Nearly used up", fill: p.dark ? Color(255, 120, 100, 0.20) : Color(255, 226, 220), ink: p.dark ? Color(255, 180, 170) : Color(150, 40, 20)) }
                else if fast { Chip(text: "Ahead of pace", fill: p.dark ? Color(255, 190, 100, 0.18) : Color(255, 239, 214), ink: p.dark ? Color(255, 212, 154) : Color(133, 71, 0)) }
                Spacer(minLength: 8)
                Text("\(money(line.actualCents)) of \(money(line.plannedCents))").monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                Text(words).font(.system(size: Z(12), weight: .semibold)).monospacedDigit().foregroundStyle(out && bad ? p.negative : (!out && !bad ? p.positive : p.muted))
                    .frame(width: Z(130), alignment: .trailing).lineLimit(1).minimumScaleFactor(0.8)
                IconButton(symbol: "trash", label: "Delete the budget line for \(line.category ?? line.typeKey)", danger: true, action: delete)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.rule)
                    Capsule().fill(out ? (bad ? p.negative : p.chartMain) : p.positive).frame(width: max(share > 0 ? Z(4) : 0, geo.size.width * CGFloat(min(1, max(0, share)))))
                    if elapsed > 0, elapsed < 1 { Rectangle().fill(p.text.opacity(0.55)).frame(width: 2, height: Z(12)).offset(x: geo.size.width * CGFloat(elapsed) - 1) }
                }
                .frame(height: Z(12))
            }
            .frame(height: Z(12))
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }
}

/// Each month's spending as a bar, with a line at a twelfth of the plan.
private struct SpendingChart: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        let plan = data.spending.plan
        let spent = data.spending.months.count == 12 ? data.spending.months : data.months.map(\.expenseCents)
        let has = spent.contains { $0 != 0 }
        let note = plan <= 0 ? "" : (data.spending.onlyBudgeted
            ? "The bars are the spending of the categories that have a budget line; the line is a twelfth of what is planned for them: \(Money.text(plan)) a month."
            : "The line is a twelfth of what is planned: \(Money.text(plan)) a month.")
        ReportCard(title: data.spending.onlyBudgeted ? "Budgeted spending by month" : "Spending by month", note: note) {
            if has {
                Chart {
                    ForEach(Array(spent.enumerated()), id: \.offset) { at, cents in
                        BarMark(x: .value("Month", Reports.monthLabels[at]), y: .value("Spent", Double(cents) / 100), width: .fixed(16))
                            .foregroundStyle(plan > 0 && cents > plan ? p.negative.opacity(0.85) : p.chartMain).cornerRadius(3)
                    }
                    if plan > 0 {
                        RuleMark(y: .value("Planned", Double(plan) / 100)).foregroundStyle(p.text.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
                .chartXScale(domain: Reports.monthLabels)
                .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(p.rule)
                        AxisValueLabel { if let d = value.as(Double.self) { Text(Money.short(d)).font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                    }
                }
                .frame(minHeight: Z(190))
                .accessibilityLabel("Bar chart: spending for each month of \(String(data.year)), with a line at the planned monthly amount")
            } else {
                Text("No expenses for \(String(data.year)) yet.").foregroundStyle(p.muted).frame(maxWidth: .infinity, minHeight: Z(120))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: Reports

struct ReportsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @StateObject private var state = FiguresState()
    @State private var rate = ""

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }
    private var ledgerOn: Bool { !model.offPages(for: resource).contains(Page.ledger.rawValue) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Reports", subtitle: "\(String(state.year)) in figures, worked out from the Ledger") {
                ChoiceMenu(choices: state.years.map { (value: $0, label: String($0), depth: 0) }, selection: $state.year).frame(width: Z(96))
                Button { printPDF() } label: { Label("Print", systemImage: "printer") }.buttonStyle(.app)
                Button { savePDF() } label: { Label("Save PDF", systemImage: "arrow.down.doc") }.buttonStyle(.appPrimary)
            }
            ScrollView {
                VStack(spacing: 14) {
                    if let data = state.data {
                        Headlines(data: data)
                        pair(MonthsChartCard(data: data), CategoriesCard(data: data, show: ledgerOn ? { showLedger($0) } : nil), second: 400)
                        pair(RunningCard(data: data), SourcesCard(data: data), second: 400)
                        pair(QuartersCard(data: data), ProfitCard(data: data), second: nil)
                        if !data.receivable.isEmpty || !data.payable.isEmpty { OwedCard(data: data) { session.go($0) } }
                        if data.everyYear.count > 1 { YearsCard(data: data) }
                        Ten99Card(data: data, save: { saveTen99() }, irsFile: { ten99File() })
                        TaxLinesCard(data: data, set: { taxLines() }, save: { saveTaxLines() })
                        TaxCard(data: data, rate: $rate) { worksheet() }
                    }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear { reload(first: true); follow(session.errand) }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: state.year) { _, _ in reload() }
        .onChange(of: rate) { _, typed in saveRate(typed) }
    }

    /// Two cards side by side, or one under the other in a narrow window.
    @ViewBuilder
    private func pair<A: View, B: View>(_ a: A, _ b: B, second width: CGFloat?) -> some View {
        if compact {
            a
            b
        } else {
            HStack(alignment: .top, spacing: 14) {
                a
                if let width { b.frame(width: Z(width)) } else { b }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reload(first: Bool = false) {
        guard let files else { return }
        do {
            try state.load(files, off: model.offPages(for: resource), ahead: false)
            if let fresh = state.data, first || rate.isEmpty { rate = LineItem.quantityText(fresh.taxRate) }
        } catch { model.say("\(error)", isError: true) }
    }

    // MARK: what the buttons do

    /// Goes to the Ledger showing this year's transactions of one category.
    private func showLedger(_ category: String) {
        // (a category's figure on this page is its expenses: the Ledger is asked for that kind, so the list adds up to it)
        session.go(.ledger, errand: "show|\(state.year)|\(category)|type=\(LedgerType.expense.key)")
    }

    private func savePDF() {
        guard let data = state.data else { return }
        if Files.save(ReportsPDF.data(data), as: ReportsPDF.name(data)) { model.say("The reports for \(String(state.year)) were saved as a PDF") }
    }

    private func printPDF() {
        guard let data = state.data, let pdf = PDFDocument(data: ReportsPDF.data(data)) else { return }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        guard let job = pdf.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
        job.jobTitle = ReportsPDF.name(data)
        if let window = NSApp.keyWindow { job.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil) } else { job.run() }
    }

    private func taxLines() {
        guard let files else { return }
        session.sheet = .panel(Panel(TaxLinesSheet(files: files) { reload(); model.saved(in: resource) }))
    }
    private func saveTaxLines() {
        guard let data = state.data else { return }
        if Files.save(Reports.taxLinesCSV(data.taxLines), as: "tax-lines-\(state.year).csv") { model.say("The year by tax line was saved") }
    }
    private func worksheet() {
        guard let files else { return }
        // (other windows on this resource, the Forecast and the Check-up among them, read again too)
        session.sheet = .panel(Panel(WorksheetSheet(files: files, year: state.year) { reload(); model.saved(in: resource) }))
    }

    /// "1099file|<year>": the Check-up page's paperwork list sends the person here to make the file for the IRS.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("1099file") else { return }
        session.errand = nil
        if let year = Int(errand.dropFirst(9)), state.years.contains(year) { state.year = year }
        ten99File()
    }

    private func ten99File() {
        guard let files else { return }
        session.sheet = .panel(Panel(Ten99FileSheet(files: files, year: state.year)))
    }

    private func saveTen99() {
        guard let data = state.data else { return }
        if Files.save(Reports.ten99CSV(data.ten99), as: "1099-prep-\(state.year).csv") { model.say("The 1099 table was saved") }
    }

    /// The rate is kept as it is typed, as the web version kept it: it only changes the estimate shown.
    private func saveRate(_ typed: String) {
        guard let files, let now = state.data, let value = Double(typed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")), (0...100).contains(value), value != now.taxRate else { return }
        do {
            try files.setTaxRate(value)
            state.data?.taxRate = value
        } catch { model.say("\(error)", isError: true) }
    }
}

// MARK: the cards

/// A card of these pages: a title, perhaps a button beside it, and what it shows.
struct ReportCard<Trailing: View, Content: View>: View {
    @Environment(\.palette) private var p
    let title: String
    var note = ""
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: Z(15), weight: .bold))
                    if !note.isEmpty { Text(note).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                trailing
            }
            content
        }
        .card(padding: 18)
    }
}

extension ReportCard where Trailing == EmptyView {
    init(title: String, note: String = "", @ViewBuilder content: () -> Content) {
        self.init(title: title, note: note, trailing: { EmptyView() }, content: content)
    }
}

/// A row of a table in a card: the first cell takes the room, the others have a width and sit to the right.
private struct TableRow: View {
    @Environment(\.palette) private var p
    let cells: [String]
    let widths: [CGFloat]
    var heading = false
    var bold = false
    /// colour for the last cell, when it says something good or bad
    var lastColor: Color?
    var badge = ""
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(cells.first ?? "").lineLimit(1)
                if !badge.isEmpty { Chip(text: badge, fill: p.dark ? Color(255, 190, 100, 0.18) : Color(255, 239, 214), ink: p.dark ? Color(255, 212, 154) : Color(133, 71, 0)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(cells.dropFirst().enumerated()), id: \.offset) { i, cell in
                Text(cell).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(i == cells.count - 2 ? (lastColor ?? (heading ? p.muted : p.text)) : (heading ? p.muted : p.text))
                    .frame(width: Z(i < widths.count ? widths[i] : 100), alignment: .trailing)
            }
        }
        .font(heading ? .system(size: Z(11), weight: .semibold) : .system(size: Z(13), weight: bold ? .semibold : .regular))
        .tracking(heading ? 0.5 : 0)
        .foregroundStyle(heading ? p.muted : p.text)
        .padding(.vertical, heading ? 4 : 7)
        .overlay(alignment: .top) { if !heading { Rectangle().fill(p.rule).frame(height: 1) } }
    }
}

/// The four figures a year is judged by, each beside the year before.
private struct Headlines: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        let now = data.pnl, before = data.before
        let margin: Double? = now.incomeCents > 0 ? Double(now.netCents) / Double(now.incomeCents) * 100 : nil
        let marginBefore: Double? = before.flatMap { $0.incomeCents > 0 ? Double($0.netCents) / Double($0.incomeCents) * 100 : nil }
        HStack(alignment: .top, spacing: 14) {
            tile("Income", money(now.incomeCents), change: compare(now.incomeCents, before?.incomeCents), upIsGood: true, color: p.positive, note: was(before?.incomeCents))
            tile("Expenses", money(-now.expenseCents), change: compare(-now.expenseCents, before.map { -$0.expenseCents }), upIsGood: false, color: p.negative, note: was(before.map { -$0.expenseCents }))
            tile("Net", money(now.netCents), change: compare(now.netCents, before?.netCents), upIsGood: true, color: now.netCents < 0 ? p.negative : p.text, note: was(before?.netCents))
            tile("Kept of each dollar earned", margin.map { "\(Int($0.rounded()))%" } ?? "—",
                 change: nil, upIsGood: true, color: (margin ?? 0) < 0 ? p.negative : p.text,
                 note: marginBefore.map { "\(Int($0.rounded()))% in \(String(data.year - 1))" })
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A percent is only said when it means something: the year before was above zero and the change is not absurd.
    private func compare(_ now: Int, _ before: Int?) -> Double? {
        guard let before, before > 0, let change = Reports.change(now: now, before: before), abs(change) < 500 else { return nil }
        return change
    }
    /// Otherwise the year before's own figure is said.
    private func was(_ before: Int?) -> String? { before.map { "\(Money.text($0)) in \(String(data.year - 1))" } }

    private func tile(_ label: String, _ value: String, change: Double?, upIsGood: Bool, color: Color, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.75)
            Text(value).font(.system(size: Z(24), weight: .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.55)
            if let change {
                let up = change >= 0, good = up == upIsGood
                HStack(spacing: 3) {
                    Image(systemName: up ? "arrow.up.right" : "arrow.down.right").font(.system(size: Z(10), weight: .bold))
                    Text("\(Int(abs(change).rounded()))% \(up ? "more" : "less") than \(String(data.year - 1))").lineLimit(1).minimumScaleFactor(0.75)
                }
                .font(.system(size: Z(12), weight: .semibold)).foregroundStyle(good ? p.positive : p.negative)
            } else {
                Text(note ?? (data.before == nil ? "Nothing in \(String(data.year - 1)) to compare with" : " ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
        .accessibilityElement(children: .combine)
    }
}

/// Income and expenses as two bars a month, with what was left as a line over them.
private struct MonthsChartCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    private func legend(_ text: String, _ color: Color, line: Bool = false) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: line ? Z(14) : Z(9), height: line ? 3 : Z(9))
            Text(text).font(.system(size: Z(12))).foregroundStyle(p.muted)
        }
    }
    var body: some View {
        let has = data.months.contains { $0.incomeCents != 0 || $0.expenseCents != 0 }
        let net = p.dark ? Color.white.opacity(0.85) : Color(20, 33, 58)
        ReportCard(title: "Income and expenses by month", trailing: {
            HStack(spacing: 12) { legend("Income", p.chartMain); legend("Expenses", p.chartSecond); legend("Net", net, line: true) }
        }) {
            if has {
                Chart {
                    ForEach(data.months) { m in
                        BarMark(x: .value("Month", m.label), y: .value("Dollars", Double(m.incomeCents) / 100), width: .fixed(9))
                            .foregroundStyle(p.chartMain).position(by: .value("Kind", "Income"), axis: .horizontal, span: .fixed(22)).cornerRadius(3)
                        BarMark(x: .value("Month", m.label), y: .value("Dollars", Double(m.expenseCents) / 100), width: .fixed(9))
                            .foregroundStyle(p.chartSecond).position(by: .value("Kind", "Expenses"), axis: .horizontal, span: .fixed(22)).cornerRadius(3)
                    }
                    ForEach(data.months) { m in
                        LineMark(x: .value("Month", m.label), y: .value("Net", Double(m.incomeCents - m.expenseCents) / 100))
                            .foregroundStyle(net).lineStyle(StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                    }
                }
                .chartXScale(domain: Reports.monthLabels)
                .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(p.rule)
                        AxisValueLabel { if let d = value.as(Double.self) { Text(Money.short(d)).font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                    }
                }
                .chartLegend(.hidden)
                .frame(minHeight: Z(210))
                .accessibilityLabel("Chart: income and expenses as bars and the net as a line, for each month of \(String(data.year))")
            } else {
                Text("No transactions for \(String(data.year)) yet.").foregroundStyle(p.muted).frame(maxWidth: .infinity, minHeight: Z(120))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The year's expenses as a ring, and each category beside last year. A category can be followed to the Ledger.
private struct CategoriesCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    /// goes to the Ledger's transactions of a category; nil when the Ledger page is off
    let show: ((String) -> Void)?
    private struct Slice: Identifiable {
        let id: Int
        let name: String
        let cents: Int
    }
    var body: some View {
        let total = data.categories.reduce(0) { $0 + $1.totalCents }
        // the six largest by name; what is left over as one piece
        var slices = data.categories.prefix(6).enumerated().map { Slice(id: $0, name: $1.name, cents: $1.totalCents) }
        let rest = data.categories.dropFirst(6).reduce(0) { $0 + $1.totalCents }
        if rest > 0 { slices.append(Slice(id: 7, name: "Everything else", cents: rest)) }
        return ReportCard(title: "Expenses by category", note: show != nil && !slices.isEmpty ? "Click a category to see its transactions." : "") {
            if slices.isEmpty {
                Text("No expenses for \(String(data.year)) yet.").foregroundStyle(p.muted).frame(maxWidth: .infinity, minHeight: Z(120))
            } else {
                VStack(spacing: 12) {
                    ZStack {
                        Chart(slices) { s in
                            SectorMark(angle: .value("Spent", s.cents), innerRadius: .ratio(0.62), angularInset: 1.2).foregroundStyle(ChartColors.at(s.id, p)).cornerRadius(3)
                        }
                        .chartLegend(.hidden)
                        VStack(spacing: 0) {
                            Text(Money.text(total)).font(.system(size: Z(15), weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            Text("spent").font(.system(size: Z(11))).foregroundStyle(p.muted)
                        }
                        .frame(width: Z(74))
                    }
                    .frame(width: Z(136), height: Z(136))
                    .accessibilityLabel("Ring chart: the year's expenses by category")
                    VStack(spacing: 5) { ForEach(slices) { s in line(s, of: total) } }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private func line(_ s: Slice, of total: Int) -> some View {
        let before = data.categoriesBefore[s.name]
        let change = before.flatMap { Reports.change(now: s.cents, before: $0) }
        let row = HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(ChartColors.at(s.id, p)).frame(width: Z(9), height: Z(9))
            Text(s.name).lineLimit(1)
            Spacer(minLength: 4)
            if let change, abs(change) >= 1 {
                Text("\(change > 0 ? "+" : "−")\(abs(change) >= 1000 ? "999+" : String(Int(abs(change).rounded())))%").font(.system(size: Z(11), weight: .semibold))
                    .foregroundStyle(change > 0 ? p.negative : p.positive).help("Beside \(String(data.year - 1))")
            }
            Text("\(total > 0 ? Int((Double(s.cents) / Double(total) * 100).rounded()) : 0)%").font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(34), alignment: .trailing)
            Text(Money.text(s.cents)).fontWeight(.semibold).monospacedDigit().frame(width: Z(66), alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: Z(13))).contentShape(Rectangle())
        return Group {
            if let show, s.name != "Everything else" {
                Button { show(s.name) } label: { row }.buttonStyle(.plain).help("Show the \(String(data.year)) transactions of \(s.name) in the Ledger")
            } else { row }
        }
    }
}

/// What was left, added up month after month, beside the year before.
private struct RunningCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    private struct Point: Identifiable {
        let id: String
        let month: String
        let year: String
        let dollars: Double
    }
    private func line(_ months: [MonthFigures], year: Int, upTo: Int) -> [Point] {
        var sum = 0, out: [Point] = []
        for m in months where m.month <= upTo {
            sum += m.incomeCents - m.expenseCents
            out.append(Point(id: "\(year)-\(m.month)", month: m.label, year: String(year), dollars: Double(sum) / 100))
        }
        return out
    }
    var body: some View {
        let cal = Calendar.current
        // this year's line stops at this month; a past year's runs to December
        let last = data.year == cal.component(.year, from: Clock.now()) ? cal.component(.month, from: Clock.now()) : 12
        let now = line(data.months, year: data.year, upTo: last), before = line(data.monthsBefore, year: data.year - 1, upTo: 12)
        let has = data.months.contains { $0.incomeCents != 0 || $0.expenseCents != 0 }
        ReportCard(title: "Net so far, month by month", note: "Income less expenses, added up through the year\(before.isEmpty ? "" : "; the grey line is \(String(data.year - 1))").") {
            if has {
                Chart {
                    ForEach(before) { pt in
                        LineMark(x: .value("Month", pt.month), y: .value("Net", pt.dollars), series: .value("Year", pt.year))
                            .foregroundStyle(p.chartSecond).lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3])).interpolationMethod(.monotone)
                    }
                    ForEach(now) { pt in
                        AreaMark(x: .value("Month", pt.month), y: .value("Net", pt.dollars), series: .value("Year", pt.year))
                            .foregroundStyle(LinearGradient(colors: [p.chartMain.opacity(0.26), p.chartMain.opacity(0.02)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone)
                        LineMark(x: .value("Month", pt.month), y: .value("Net", pt.dollars), series: .value("Year", pt.year))
                            .foregroundStyle(p.chartMain).lineStyle(StrokeStyle(lineWidth: 2.2)).interpolationMethod(.monotone)
                    }
                    RuleMark(y: .value("Zero", 0)).foregroundStyle(p.rule)
                }
                .chartXScale(domain: Reports.monthLabels)
                .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(p.rule)
                        AxisValueLabel { if let d = value.as(Double.self) { Text(Money.short(d)).font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                    }
                }
                .chartLegend(.hidden)
                .frame(minHeight: Z(190))
                .accessibilityLabel("Line chart: the net added up month by month through \(String(data.year))")
            } else {
                Text("No transactions for \(String(data.year)) yet.").foregroundStyle(p.muted).frame(maxWidth: .infinity, minHeight: Z(120))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Who the income came from.
private struct SourcesCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        let total = data.sources.reduce(0) { $0 + $1.totalCents }
        let most = data.sources.first?.totalCents ?? 1
        ReportCard(title: "Where the income came from") {
            if data.sources.isEmpty {
                Text("No income for \(String(data.year)) yet.").foregroundStyle(p.muted).frame(maxWidth: .infinity, minHeight: Z(120))
            } else {
                VStack(spacing: 9) {
                    ForEach(data.sources.prefix(7)) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(s.name).lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(total > 0 ? Int((Double(s.totalCents) / Double(total) * 100).rounded()) : 0)%").font(.system(size: Z(12))).foregroundStyle(p.muted)
                                Text(Money.text(s.totalCents)).fontWeight(.semibold).monospacedDigit().frame(width: Z(78), alignment: .trailing)
                            }
                            .font(.system(size: Z(13)))
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(p.rule)
                                    Capsule().fill(p.positive).frame(width: max(Z(4), geo.size.width * CGFloat(min(1, Double(s.totalCents) / Double(max(1, most))))))
                                }
                            }
                            .frame(height: Z(5))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if data.sources.count > 7 { Text("and \(data.sources.count - 7) more").font(.system(size: Z(12))).foregroundStyle(p.muted).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct QuartersCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        ReportCard(title: "By quarter") {
            VStack(spacing: 0) {
                TableRow(cells: ["QUARTER", "INCOME", "EXPENSES", "NET"], widths: [104, 104, 104], heading: true)
                ForEach(data.quarters) { q in
                    TableRow(cells: ["Q\(q.quarter)  \(["Jan – Mar", "Apr – Jun", "Jul – Sep", "Oct – Dec"][q.quarter - 1])", money(q.incomeCents), money(q.expenseCents), money(q.netCents)], widths: [104, 104, 104],
                             lastColor: q.netCents < 0 ? p.negative : nil)
                }
                TableRow(cells: ["The year", money(data.pnl.incomeCents), money(-data.pnl.expenseCents), money(data.pnl.netCents)], widths: [104, 104, 104], bold: true,
                         lastColor: data.pnl.netCents < 0 ? p.negative : nil)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct ProfitCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        let pnl = data.pnl
        ReportCard(title: "Profit and loss", note: pnl.equityCents != 0 ? "Money an owner put in is shown apart: it is not income." : "") {
            if pnl.byType.isEmpty {
                Text("No transactions for \(String(data.year)) yet.").foregroundStyle(p.muted)
            } else {
                VStack(spacing: 0) {
                    TableRow(cells: ["KIND", "COUNT", "TOTAL"], widths: [64, 120], heading: true)
                    ForEach(pnl.byType) { row in
                        TableRow(cells: [row.typeKey, String(row.count), Money.signed(row.totalCents)], widths: [64, 120], lastColor: row.totalCents < 0 ? p.negative : nil)
                    }
                    TableRow(cells: ["Net (income less expenses)", "", Money.signed(pnl.netCents)], widths: [64, 120], bold: true, lastColor: pnl.netCents < 0 ? p.negative : nil)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// What customers owe and what is owed to vendors today, by how late.
private struct OwedCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    let go: (Page) -> Void
    var body: some View {
        ReportCard(title: "Owed today", note: "What is open right now, whatever year is chosen above.") {
            HStack(alignment: .top, spacing: 22) {
                if !data.receivable.isEmpty { side("Owed to you", data.receivable, page: .invoices) }
                if !data.payable.isEmpty { side("You owe", data.payable, page: .bills) }
            }
        }
    }
    private func side(_ label: String, _ buckets: [AgingBucket], page: Page) -> some View {
        let total = buckets.reduce(0) { $0 + $1.cents }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                Text(money(total)).font(.system(size: Z(18), weight: .bold)).monospacedDigit()
                Spacer(minLength: 4)
                Button(page == .invoices ? "Open Invoices" : "Open Bills") { go(page) }.buttonStyle(.plain).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.accentText)
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(buckets.enumerated()), id: \.offset) { i, b in
                        if b.cents > 0 { AgingStrip.color(i, p).frame(width: max(Z(6), (geo.size.width - Z(8)) * CGFloat(b.cents) / CGFloat(max(1, total)))) }
                    }
                    if total == 0 { p.rule }
                }
                .clipShape(Capsule())
            }
            .frame(height: Z(8))
            ForEach(Array(buckets.enumerated()), id: \.offset) { i, b in
                if b.cents > 0 {
                    HStack(spacing: 6) {
                        Circle().fill(AgingStrip.color(i, p)).frame(width: Z(8), height: Z(8))
                        Text(b.label).font(.system(size: Z(12)))
                        Spacer()
                        Text(money(b.cents)).font(.system(size: Z(12), weight: .semibold)).monospacedDigit()
                    }
                }
            }
            if total == 0 { Text("Nothing is open.").font(.system(size: Z(12))).foregroundStyle(p.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Every year the ledger has: the net as bars, and the figures under them.
private struct YearsCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    var body: some View {
        ReportCard(title: "Every year") {
            Chart(data.everyYear, id: \.year) { y in
                BarMark(x: .value("Year", String(y.year)), y: .value("Income", Double(y.incomeCents) / 100), width: .fixed(14))
                    .foregroundStyle(p.chartMain).position(by: .value("Kind", "Income"), axis: .horizontal, span: .fixed(34)).cornerRadius(3)
                BarMark(x: .value("Year", String(y.year)), y: .value("Expenses", Double(-y.expenseCents) / 100), width: .fixed(14))
                    .foregroundStyle(p.chartSecond).position(by: .value("Kind", "Expenses"), axis: .horizontal, span: .fixed(34)).cornerRadius(3)
            }
            .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: Z(11))).foregroundStyle(p.muted) } }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(p.rule)
                    AxisValueLabel { if let d = value.as(Double.self) { Text(Money.short(d)).font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                }
            }
            .chartLegend(.hidden)
            .frame(height: Z(120))
            .accessibilityLabel("Bar chart: income and expenses for every year")
            VStack(spacing: 0) {
                TableRow(cells: ["YEAR", "INCOME", "EXPENSES", "NET"], widths: [130, 130, 130], heading: true)
                ForEach(data.everyYear.reversed(), id: \.year) { y in
                    TableRow(cells: [String(y.year), money(y.incomeCents), money(-y.expenseCents), money(y.netCents)], widths: [130, 130, 130], bold: y.year == data.year,
                             lastColor: y.netCents < 0 ? p.negative : nil)
                }
            }
        }
    }
}

private struct Ten99Card: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    let save: () -> Void
    var irsFile: () -> Void = {}
    var body: some View {
        let t = data.ten99
        ReportCard(title: "1099-NEC prep",
                   note: t.payees.isEmpty ? "" : "Everyone paid in \(String(data.year)). Those paid \(Money.text(t.thresholdCents)) or more, the reporting line for \(String(data.year)), are marked. Corporations and card or payment-app payments are generally exempt; your CPA makes the final call.\(t.caution.isEmpty ? "" : " " + t.caution)",
                   trailing: {
                       HStack(spacing: 6) {
                           Button { irsFile() } label: { Label("File for the IRS…", systemImage: "building.columns") }.buttonStyle(.appCompact).disabled(t.payees.isEmpty)
                               .help("Make the file the IRS's own website takes, with each payee's tax number and address")
                           Button { save() } label: { Label("CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.appCompact).disabled(t.payees.isEmpty)
                       }
                   }) {
            if t.payees.isEmpty {
                Text("Nobody was paid in \(String(data.year)) yet.").foregroundStyle(p.muted)
            } else {
                VStack(spacing: 0) {
                    TableRow(cells: ["PAID TO", "PAYMENTS", "PAID"], widths: [110, 130], heading: true)
                    ForEach(t.payees) { payee in
                        TableRow(cells: [payee.counterparty, String(payee.count), money(payee.totalCents)], widths: [110, 130],
                                 badge: payee.overThreshold ? (payee.missing.isEmpty ? "1099" : "1099 · \(payee.missing)") : "")
                    }
                }
                let chase = t.payees.filter { !$0.missing.isEmpty }
                if !chase.isEmpty {
                    Label("\(chase.count == 1 ? "\(chase[0].counterparty) will" : "\(chase.count) of them will") need a 1099 and \(chase.count == 1 ? "has" : "have") no W-9 on file here. Ask for it now rather than in January: tick \"W-9 on file?\" on the vendor's entry on the Info page once you have it.",
                          systemImage: "exclamationmark.triangle").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
            }
        }
    }
}

private struct TaxCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    @Binding var rate: String
    var worksheet: () -> Void = {}
    var body: some View {
        let tax = data.tax
        let yearly = tax.estimatedTax(ratePercent: data.taxRate)
        let quarter = Int((Double(yearly) / 4).rounded())
        let today = Clock.today()
        ReportCard(title: "Tax estimate for \(String(data.year))", note: "An estimate only; confirm it with your CPA. Income here leaves out money an owner put in.",
                   trailing: { Button { worksheet() } label: { Label("Worksheet…", systemImage: "list.bullet.rectangle") }.buttonStyle(.appCompact)
                       .help("Work the estimate out the way Form 1040-ES does, and keep track of the payments you made") }) {
            if let sheet = data.worksheet, sheet.totalCents > 0 {
                Label("By the worksheet: about \(money(sheet.totalCents)) for the year (\(money(sheet.selfEmploymentTaxCents)) self-employment tax, \(money(sheet.incomeTaxCents)) income tax)\(sheet.paidCents > 0 ? "; \(money(sheet.paidCents)) paid, \(money(sheet.stillToPayCents)) still to pay" : "").",
                      systemImage: "list.bullet.rectangle").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.accentText).fixedSize(horizontal: false, vertical: true)
            }
            Flow(spacing: 28) {
                figure("Taxable income", money(tax.taxableIncomeCents))
                figure("Deductible expenses", money(tax.deductibleExpenseCents))
                if tax.mileageMiles > 0 { figure("Mileage (\(LineItem.quantityText(tax.mileageMiles)) mi)", money(tax.mileageDeductionCents)) }
                figure("Net to be taxed", money(tax.netCents), bad: tax.netCents < 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Rate (%)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    TextField("25", text: $rate).fieldBox().multilineTextAlignment(.trailing).frame(width: Z(70))
                }
                figure("Estimated tax for the year", money(yearly), strong: true)
            }
            Text("Quarterly estimated payments, about \(money(quarter)) each").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted).padding(.top, 4)
            Flow(spacing: 10) {
                ForEach(Array(tax.quarterlyDueDates.enumerated()), id: \.offset) { i, due in
                    // the next one to come is picked out
                    let next = due >= today && (i == 0 || tax.quarterlyDueDates[i - 1] < today)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text("Q\(i + 1)").fontWeight(.bold)
                            if next { Chip(text: "Next", fill: p.selection, ink: p.accentText) }
                        }
                        Text(due < today ? "was due \(Says.shortDay(due))" : "due \(Says.shortDay(due))").font(.system(size: Z(12))).foregroundStyle(p.muted)
                        Text(money(quarter)).monospacedDigit()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9).frame(width: Z(158), alignment: .leading)
                    .background(p.dark ? Color.white.opacity(0.06) : Color(20, 33, 58, 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(next ? p.accent.opacity(0.6) : .clear, lineWidth: 1.5))
                }
            }
            if !tax.expenseByCategory.isEmpty {
                VStack(spacing: 0) {
                    TableRow(cells: ["DEDUCTIBLE EXPENSES BY CATEGORY", "TOTAL"], widths: [130], heading: true)
                    ForEach(tax.expenseByCategory) { c in TableRow(cells: [c.name, money(c.totalCents)], widths: [130]) }
                }
                .padding(.top, 4)
            }
        }
    }
    private func figure(_ label: String, _ value: String, bad: Bool = false, strong: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            Text(value).font(.system(size: Z(20), weight: .bold)).monospacedDigit().foregroundStyle(bad ? p.negative : (strong ? p.accentText : p.text))
        }
    }
}
