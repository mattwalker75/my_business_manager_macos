// The budget and the reports. Budget lines are a table file with the web version's name, Financials/budget.json
// (all years in one file). Every report is worked out from the ledger each time it is shown; nothing of a report
// is stored, except the tax rate used for the estimate (Financials/report_settings.json).
import Foundation

/// What is planned for a year: for a kind of transaction, and for one category of it when one is named.
public struct BudgetEntry: Identifiable, Equatable {
    public var id: Int
    public var year: Int
    /// "Income" or "Expense"
    public var typeKey: String
    public var category: String?
    public var plannedCents: Int
    public var notes: String?

    init?(_ row: JSONObject) {
        guard let id = row["budget_entry_id"]?.int, let year = row["year"]?.int else { return nil }
        self.id = id
        self.year = year
        typeKey = row["type_key"]?.string ?? LedgerType.expense.key
        category = row["category"]?.string
        plannedCents = Cents.from(row["planned"]) ?? row["planned_cents"]?.int ?? 0
        notes = row["notes"]?.string
    }

    var row: JSONObject {
        JSONObject([("budget_entry_id", .int(id)), ("year", .int(year)), ("type_key", .string(typeKey)), ("category", .optional(category)),
                    ("planned", Cents.json(plannedCents)), ("notes", .optional(notes))])
    }
}

public struct ProfitAndLoss: Equatable {
    public struct Line: Equatable, Identifiable {
        public var typeKey: String
        public var totalCents: Int
        public var count: Int
        public var id: String { typeKey }
    }
    public var year: Int
    public var byType: [Line]
    public var incomeCents: Int
    /// money out, as a minus amount
    public var expenseCents: Int
    public var netCents: Int
    /// an owner's money put in: not income
    public var equityCents: Int
}

public struct MonthFigures: Equatable, Identifiable {
    /// 1 to 12
    public var month: Int
    public var label: String
    public var incomeCents: Int
    /// as a plus amount
    public var expenseCents: Int
    public var id: Int { month }
}

public struct CategoryTotal: Equatable, Identifiable {
    public var name: String
    public var totalCents: Int
    public var id: String { name }
}

public struct Payee: Equatable, Identifiable {
    public var counterparty: String
    public var totalCents: Int
    public var count: Int
    public var overThreshold: Bool
    /// whether a W-9 is on file for them: true or false as their entry under Vendors says; nil when they are
    /// not among the vendors at all (`ResourceStore.ten99`)
    public var w9: Bool? = nil
    public var id: String { counterparty }

    /// What still has to be got from someone who will need a 1099, in words; "" when nothing, or when no 1099 is due.
    public var missing: String {
        guard overThreshold else { return "" }
        switch w9 {
        case .some(true): return ""
        case .some(false): return "no W-9 yet"
        case .none: return "not under Vendors"
        }
    }
}

public struct Ten99: Equatable {
    public var year: Int
    public var thresholdCents: Int
    public var payees: [Payee]
    /// false for a year whose line this version of the app does not know (the latest one it knows is used)
    public var thresholdKnown = true

    /// What to say beside the list when the line is not known for its year; "" when it is.
    public var caution: String {
        thresholdKnown ? "" : "The IRS sets this line anew for every year. This version of the app knows it up to \(String(Reports.lastKnown1099Year)), so \(String(Reports.lastKnown1099Year))'s line is used for \(String(year)): check the year's own figure."
    }
}

public struct TaxSummary: Equatable {
    public var year: Int
    public var taxableIncomeCents: Int
    public var deductibleExpenseCents: Int
    public var netCents: Int
    public var mileageMiles: Double
    public var mileageDeductionCents: Int
    public var expenseByCategory: [CategoryTotal]
    public var quarterlyDueDates: [String]

    /// The year's tax at a flat rate, never below zero.
    public func estimatedTax(ratePercent: Double) -> Int { (Double(max(0, netCents)) * ratePercent / 100).nearestWhole }
}

public struct BudgetLine: Equatable, Identifiable {
    public var id: Int
    public var typeKey: String
    public var category: String?
    public var plannedCents: Int
    /// what really came in or went out, as a plus amount
    public var actualCents: Int
    /// Income: how far above the plan. Expense: how much of the plan is left. Below zero is the bad side of both.
    public var differenceCents: Int
}

public struct QuarterFigures: Equatable, Identifiable {
    /// 1 to 4
    public var quarter: Int
    public var incomeCents: Int
    /// as a plus amount
    public var expenseCents: Int
    public var netCents: Int { incomeCents - expenseCents }
    public var id: Int { quarter }
}

/// A trip from the Info page's mileage log.
public struct Trip: Equatable {
    public var date: String
    public var miles: Double
    /// cents for each mile
    public var rateCents: Double
}

/// The reports, worked out from a list of transactions.
public enum Reports {
    public static let monthLabels = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    public enum Side { case income, expense, equity }

    /// Which side of the books a kind of transaction is on. A kind the app doesn't know goes by its sign:
    /// money in is income, money out an expense. Reports, the Dashboard and the tax figures all ask here, so
    /// that they agree (the Dashboard left such a transaction out, and the tax figures ignored it when it was
    /// money in, while Reports counted it).
    public static func side(_ typeKey: String, cents: Int) -> Side {
        guard let kind = LedgerType.named(typeKey) else { return cents >= 0 ? .income : .expense }
        if kind.sign < 0 { return .expense }
        return kind.isIncomeForTax ? .income : .equity
    }

    /// The years to offer: every year the ledger has anything in, and this year, the latest first.
    public static func years(_ txns: [Txn], thisYear: Int = Calendar.current.component(.year, from: Clock.now())) -> [Int] {
        Array(Set(txns.map(\.year)).union([thisYear])).sorted(by: >)
    }

    public static func profitAndLoss(_ txns: [Txn], year: Int) -> ProfitAndLoss {
        var totals: [String: (total: Int, count: Int)] = [:], order: [String] = []
        for t in txns where t.year == year {
            if totals[t.type] == nil { order.append(t.type) }
            totals[t.type, default: (0, 0)].total += t.amountCents
            totals[t.type, default: (0, 0)].count += 1
        }
        // the app's own kinds in their usual order, any other after them
        let known = LedgerType.all.map(\.key)
        let keys = known.filter { totals[$0] != nil } + order.filter { !known.contains($0) }.sorted()
        let byType = keys.map { ProfitAndLoss.Line(typeKey: $0, totalCents: totals[$0]!.total, count: totals[$0]!.count) }
        let sum: (Side) -> Int = { side in byType.filter { Reports.side($0.typeKey, cents: $0.totalCents) == side }.reduce(0) { $0 + $1.totalCents } }
        return ProfitAndLoss(year: year, byType: byType, incomeCents: sum(.income), expenseCents: sum(.expense), netCents: sum(.income) + sum(.expense), equityCents: sum(.equity))
    }

    /// One profit and loss for every year the ledger has, the earliest first.
    public static func everyYear(_ txns: [Txn]) -> [ProfitAndLoss] {
        Set(txns.map(\.year)).sorted().map { profitAndLoss(txns, year: $0) }
    }

    /// Income and expenses for each month of a year. An owner's money in is neither.
    public static func months(_ txns: [Txn], year: Int) -> [MonthFigures] {
        var out = monthLabels.enumerated().map { MonthFigures(month: $0 + 1, label: $1, incomeCents: 0, expenseCents: 0) }
        for t in txns where t.year == year {
            guard let m = Int(t.date.dropFirst(5).prefix(2)), (1...12).contains(m) else { continue }
            switch side(t.type, cents: t.amountCents) {
            case .income: out[m - 1].incomeCents += t.amountCents
            case .expense: out[m - 1].expenseCents += -t.amountCents
            case .equity: break
            }
        }
        return out
    }

    /// What "Spending by month" draws: each month's spending and the planned amount for a month, like with
    /// like. With a budget line for ALL expenses the bars are all spending. With lines for some categories
    /// only, the bars are the spending of THOSE categories and the line is a twelfth of their plans (all
    /// spending against the plan of a few categories showed every month red while the budget was kept).
    public static func spendingByMonth(_ txns: [Txn], budget: [BudgetEntry], year: Int) -> (months: [Int], plan: Int, onlyBudgeted: Bool) {
        let txns = txns.flatMap(\.pieces)
        let lines = budget.filter { $0.year == year && (LedgerType.named($0.typeKey)?.sign ?? 1) < 0 }
        let all = months(txns, year: year).map(\.expenseCents)
        if let whole = lines.first(where: { ($0.category ?? "").isEmpty }) { return (all, whole.plannedCents / 12, false) }
        guard !lines.isEmpty else { return (all, 0, false) }
        let budgeted = Set(lines.compactMap { $0.category?.lowercased() })
        var out = [Int](repeating: 0, count: 12)
        for t in txns where t.year == year && side(t.type, cents: t.amountCents) == .expense && budgeted.contains((t.category ?? "").lowercased()) {
            guard let m = Int(t.date.dropFirst(5).prefix(2)), (1...12).contains(m) else { continue }
            out[m - 1] += -t.amountCents
        }
        return (out, lines.reduce(0) { $0 + $1.plannedCents } / 12, true)
    }

    /// The year's expenses by category, the largest first. One with no category counts as "Uncategorized".
    public static func expensesByCategory(_ txns: [Txn], year: Int) -> [CategoryTotal] {
        var totals: [String: Int] = [:]
        for t in txns.flatMap(\.pieces) where t.year == year && side(t.type, cents: t.amountCents) == .expense {
            totals[(t.category?.isEmpty == false ? t.category! : "Uncategorized"), default: 0] += -t.amountCents
        }
        return totals.filter { $0.value > 0 }.map { CategoryTotal(name: $0.key, totalCents: $0.value) }.sorted { $0.totalCents != $1.totalCents ? $0.totalCents > $1.totalCents : $0.name < $1.name }
    }

    /// The last year whose 1099-NEC line the app knows.
    public static let lastKnown1099Year = 2027

    /// The reporting line for a 1099-NEC, by the year the payments were MADE (not the year the form is filed).
    /// $600 up to 2025. $2,000 for 2026 (the One Big Beautiful Bill Act, section 70433). From 2027 it follows
    /// inflation and the IRS names it each autumn: $2,100 for 2027 (Rev. Proc. 2026-35, section 3.52, read in
    /// the IRS's own text on December 26, 2026: "For payments made in calendar year 2027, the reporting
    /// threshold for payments described in § 6041(a) is $2,100"). A later year has no
    /// figure yet: the last known one is used and marked as not known, and the page says so. Add each new
    /// year's figure here when it is published.
    public static func ten99Line(_ year: Int) -> (cents: Int, known: Bool) {
        if year <= 2025 { return (60_000, true) }
        if year == 2026 { return (200_000, true) }
        return (210_000, year == lastKnown1099Year)
    }

    /// A payee's name as it is compared: capitals, spaces and marks don't count ("Smith Consulting, LLC" is
    /// "Smith Consulting LLC").
    static func payeeKey(_ name: String) -> String { name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") }

    /// Who was paid in a year and how much, the most first, with those at or above the year's line marked.
    public static func ten99(_ txns: [Txn], year: Int) -> Ten99 {
        let line = ten99Line(year), threshold = line.cents
        // One payee is one name whatever its capitals, spaces and marks (`payeeKey`, as the W-9 and the tax
        // details are found). Added up by the exact spelling, "Jane Doe" $1,500 and "Jane doe" $900 were two
        // payees, each under the line, and the form that was due was never shown (second review, C7 / B22).
        var totals: [String: (total: Int, count: Int, names: [String: Int])] = [:]
        for t in txns where t.year == year && t.amountCents < 0 {
            let loose = payeeKey(t.counterparty), key = loose.isEmpty ? t.counterparty : loose
            totals[key, default: (0, 0, [:])].total += -t.amountCents
            totals[key, default: (0, 0, [:])].count += 1
            totals[key, default: (0, 0, [:])].names[t.counterparty, default: 0] += 1
        }
        // (shown under the spelling used most; of two used as often, the first by the alphabet)
        let payees = totals.values.map { sum -> Payee in
            let name = sum.names.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? ""
            return Payee(counterparty: name, totalCents: sum.total, count: sum.count, overThreshold: sum.total >= threshold)
        }
            .sorted { $0.totalCents != $1.totalCents ? $0.totalCents > $1.totalCents : $0.counterparty < $1.counterparty }
        return Ten99(year: year, thresholdCents: threshold, payees: payees, thresholdKnown: line.known)
    }

    /// The table for an accountant: payee, payments, total_paid, over_threshold.
    public static func ten99CSV(_ data: Ten99) -> Data {
        // (the W-9 column only when the list was held against the vendors: without them it would say "unknown" on every line)
        let checked = data.payees.contains { $0.w9 != nil }
        return CSV.data(header: ["payee", "payments", "total_paid", "over_threshold"] + (checked ? ["w9_on_file"] : []),
                        rows: data.payees.map { [$0.counterparty, String($0.count), Cents.plain($0.totalCents), $0.overThreshold ? "yes" : "no"] + (checked ? [$0.w9 == true ? "yes" : ($0.w9 == false ? "no" : "not a vendor")] : []) })
    }

    /// The figures a tax estimate starts from. Income is only what counts as income; every category's money out is
    /// a deductible expense; the mileage log's deduction comes off as well.
    public static func taxSummary(_ txns: [Txn], year: Int, trips: [Trip] = []) -> TaxSummary {
        var groups: [String: Int] = [:], kinds: [String: (type: String, category: String?)] = [:]
        for t in txns.flatMap(\.pieces) where t.year == year {
            let key = "\(t.type)\u{1}\(t.category ?? "")"
            groups[key, default: 0] += t.amountCents
            kinds[key] = (t.type, t.category)
        }
        var income = 0, expense = 0, byCategory: [String: Int] = [:]
        for (key, total) in groups {
            guard let kind = kinds[key] else { continue }
            if total > 0 {
                if side(kind.type, cents: total) == .income { income += total }
            } else if total < 0 {
                expense += -total
                byCategory[(kind.category?.isEmpty == false ? kind.category! : "Uncategorized"), default: 0] += -total
            }
        }
        let ofYear = trips.filter { $0.date.hasPrefix(String(year)) }
        let miles = ofYear.reduce(0) { $0 + $1.miles }
        let deduction = ofYear.reduce(0) { $0 + ($1.miles * $1.rateCents).nearestWhole }
        return TaxSummary(year: year, taxableIncomeCents: income, deductibleExpenseCents: expense, netCents: income - expense - deduction, mileageMiles: miles,
                          mileageDeductionCents: deduction,
                          expenseByCategory: byCategory.map { CategoryTotal(name: $0.key, totalCents: $0.value) }.sorted { $0.totalCents != $1.totalCents ? $0.totalCents > $1.totalCents : $0.name < $1.name },
                          quarterlyDueDates: TaxWorksheet.dueDates(year))   // (the worksheet's own four: moved off a weekend, so the two never differ)
    }

    /// Income, expenses and what was left for each quarter of a year.
    public static func quarters(_ txns: [Txn], year: Int) -> [QuarterFigures] {
        let m = months(txns, year: year)
        return (0..<4).map { q in
            let three = m[(q * 3)..<(q * 3 + 3)]
            return QuarterFigures(quarter: q + 1, incomeCents: three.reduce(0) { $0 + $1.incomeCents }, expenseCents: three.reduce(0) { $0 + $1.expenseCents })
        }
    }

    /// Who the year's income came from, the most first.
    public static func incomeSources(_ txns: [Txn], year: Int) -> [CategoryTotal] {
        var totals: [String: Int] = [:]
        for t in txns where t.year == year && side(t.type, cents: t.amountCents) == .income { totals[t.counterparty, default: 0] += t.amountCents }
        return totals.filter { $0.value > 0 }.map { CategoryTotal(name: $0.key, totalCents: $0.value) }.sorted { $0.totalCents != $1.totalCents ? $0.totalCents > $1.totalCents : $0.name < $1.name }
    }

    /// How much more (or less) `now` is than `before`, in percent; nil when there was nothing before.
    public static func change(now: Int, before: Int) -> Double? {
        before == 0 ? nil : (Double(now - before) / Double(abs(before)) * 100)
    }

    /// How much of a year has gone by today: 0 before it starts, 1 once it is over.
    public static func yearElapsed(_ year: Int, today: String = Clock.today()) -> Double {
        let start = "\(year)-01-01"
        guard let gone = Aging.days(from: start, to: today), let whole = Aging.days(from: start, to: "\(year + 1)-01-01"), whole > 0 else { return 1 }
        return min(1, max(0, Double(gone + 1) / Double(whole)))
    }

    /// The year's expense categories that have spending and no budget line of their own, the largest first.
    public static func unbudgeted(_ txns: [Txn], budget: [BudgetEntry], year: Int) -> [CategoryTotal] {
        let planned = Set(budget.filter { $0.year == year && (LedgerType.named($0.typeKey)?.sign ?? 1) < 0 }.compactMap(\.category))
        return expensesByCategory(txns, year: year).filter { $0.name != "Uncategorized" && !planned.contains($0.name) }
    }

    /// Each budget line beside what really happened.
    public static func budgetVsActual(_ txns: [Txn], budget: [BudgetEntry], year: Int) -> [BudgetLine] {
        var byType: [String: Int] = [:], byBoth: [String: Int] = [:]
        for t in txns.flatMap(\.pieces) where t.year == year {
            byType[t.type, default: 0] += t.amountCents
            if let c = t.category, !c.isEmpty { byBoth["\(t.type)\u{1}\(c)", default: 0] += t.amountCents }
        }
        return budget.filter { $0.year == year }.map { b in
            let signed = b.category.map { byBoth["\(b.typeKey)\u{1}\($0)"] ?? 0 } ?? (byType[b.typeKey] ?? 0)
            let moneyOut = (LedgerType.named(b.typeKey)?.sign ?? 1) < 0
            let planned = abs(b.plannedCents), actual = moneyOut ? -signed : signed
            return BudgetLine(id: b.id, typeKey: b.typeKey, category: b.category, plannedCents: planned, actualCents: actual, differenceCents: moneyOut ? planned - actual : actual - planned)
        }
    }
}

extension ResourceStore {
    public static let budgetFile = "Financials/budget.json"
    static let reportSettingsFile = "Financials/report_settings.json"

    /// A year's budget lines, by kind and then by category.
    public func budget(year: Int) throws -> [BudgetEntry] {
        try rows(ResourceStore.budgetFile).compactMap { BudgetEntry($0) }.filter { $0.year == year }
            .sorted { $0.typeKey != $1.typeKey ? $0.typeKey < $1.typeKey : ($0.category ?? "") < ($1.category ?? "") }
    }

    /// Sets what is planned for a year, a kind and (when named) a category. A line for the same three is replaced.
    /// `notes` left out keeps the notes a line already has: the Budget page has no box for them, and saving a
    /// line again there cleared them (second review, B6).
    @discardableResult
    public func setBudget(year: Int, typeKey: String, category: String?, planned: Int, notes: String? = nil) throws -> BudgetEntry {
        guard LedgerType.named(typeKey) != nil else { throw FileProblem("\"\(typeKey)\" is not a kind of transaction.") }
        guard (1900...2999).contains(year) else { throw FileProblem("\(year) is not a year.") }
        if planned < 0 { throw FileProblem("Type the planned amount without a minus sign.") }
        var rows = try self.rows(ResourceStore.budgetFile)
        let wanted = tidy(category)
        if let i = rows.firstIndex(where: { $0["year"]?.int == year && $0["type_key"]?.string == typeKey && $0["category"]?.string == wanted }), var entry = BudgetEntry(rows[i]) {
            entry.plannedCents = planned
            if let notes { entry.notes = tidy(notes) }
            rows[i] = entry.row.over(rows[i])
            try write(rows, to: ResourceStore.budgetFile)
            return entry
        }
        var entry = BudgetEntry(JSONObject([("budget_entry_id", .int(try newID("budget_entries", among: rows, key: "budget_entry_id"))), ("year", .int(year))]))!
        entry.typeKey = typeKey
        entry.category = wanted
        entry.plannedCents = planned
        entry.notes = tidy(notes)
        rows.append(entry.row)
        try write(rows, to: ResourceStore.budgetFile)
        return entry
    }

    /// Brings one year's budget lines into another: every line the other year doesn't have yet (same kind and
    /// category) is added with the same amount. Lines already there are left alone. Gives back how many were added.
    @discardableResult
    public func copyBudget(from: Int, to: Int) throws -> Int {
        let there = try budget(year: to)
        var added = 0
        for line in try budget(year: from) where !there.contains(where: { $0.typeKey == line.typeKey && $0.category == line.category }) {
            try setBudget(year: to, typeKey: line.typeKey, category: line.category, planned: abs(line.plannedCents), notes: line.notes)
            added += 1
        }
        return added
    }

    public func deleteBudget(id: Int) throws {
        let rows = try self.rows(ResourceStore.budgetFile)
        guard rows.contains(where: { $0["budget_entry_id"]?.int == id }) else { return }
        try write(rows.filter { $0["budget_entry_id"]?.int != id }, to: ResourceStore.budgetFile)
    }

    /// The trips of the Info page's mileage log (BusinessInfo/mileage.json); none until that page has any.
    public func trips() -> [Trip] {
        ((try? rows("BusinessInfo/mileage.json")) ?? []).compactMap { row in
            guard let date = row["trip_date"]?.string, let miles = row["miles"]?.double else { return nil }
            // the file keeps the rate in dollars a mile (0.725); the web version's database kept cents (72.5)
            let rate = row["deductible_rate"]?.double.map { $0 * 100 } ?? row["deductible_rate_cents"]?.double ?? 0
            return Trip(date: date, miles: miles, rateCents: rate)
        }
    }

    /// The rate the tax estimate is worked out with, in percent. 25 until another is typed.
    public func taxRate() -> Double {
        guard let bytes = try? Data(contentsOf: url(ResourceStore.reportSettingsFile)), let rate = (try? JSON.parse(bytes))?["tax_rate_percent"]?.double, rate.isFinite, (0...100).contains(rate) else { return 25 }
        return rate
    }

    public func setTaxRate(_ percent: Double) throws {
        guard percent.isFinite, (0...100).contains(percent) else { throw FileProblem("The rate has to be between 0 and 100.") }
        let value: JSONValue = percent == percent.rounded() ? .int(Int(percent)) : .double(percent)
        try setReportSetting("tax_rate_percent", value)
    }

    /// What the reports keep between visits (the tax rate, the tax form, the worksheet's figures), as one object.
    func reportSettings() -> JSONObject {
        guard let bytes = try? Data(contentsOf: url(ResourceStore.reportSettingsFile)), let object = (try? JSON.parse(bytes))?.object else { return JSONObject() }
        return object
    }

    /// Sets one of them and leaves the others as they are (writing the file with one key dropped the rest).
    func setReportSetting(_ key: String, _ value: JSONValue?) throws {
        let at = url(ResourceStore.reportSettingsFile)
        if FileManager.default.fileExists(atPath: at.path), (try? JSON.parse(Data(contentsOf: at)))?.object == nil {
            throw FileProblem("\(ResourceStore.reportSettingsFile) of \"\(resource.name)\" can't be read, so it was not changed.")
        }
        var all = reportSettings()
        all[key] = value
        try put(JSON.data(.object(all)), to: at, mode: 0o600)
    }
}
