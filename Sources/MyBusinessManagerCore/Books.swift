// Keeping the books right (version 1.1.0): locking a finished stretch, the history of changes, rules that
// remember how bank lines are filed, checking the Ledger against a statement's closing balance, and the tax line
// each category belongs to. All of it is plain files in Financials/, like the Ledger itself.
import Foundation

// MARK: - the lock, and the history of changes

/// One line of the Ledger's history: what was done, to what, and when.
public struct LedgerChange: Identifiable, Equatable {
    public var id: Int
    /// world time, as every stamp in the files
    public var at: String
    /// "added", "changed", "deleted", "imported", "locked", "unlocked", "reconciled", "approved"
    public var what: String
    public var summary: String
    /// for a change: the transaction as it was
    public var before: String?
    public var txnID: Int?

    init?(_ row: JSONObject) {
        guard let id = row["change_id"]?.int, let what = row["what"]?.string else { return nil }
        self.id = id
        self.what = what
        at = row["at"]?.string ?? ""
        summary = row["summary"]?.string ?? ""
        before = row["before"]?.string
        txnID = row["txn_id"]?.int
    }
}

extension ResourceStore {
    public static let booksFile = "Financials/books.json"
    public static let changesFile = "Financials/ledger_changes.json"

    private func books() -> JSONObject {
        guard let bytes = try? Data(contentsOf: url(ResourceStore.booksFile)), let object = (try? JSON.parse(bytes))?.object else { return JSONObject() }
        return object
    }
    /// Why the file that holds the lock and the opening balance can't be gone by, when it is there and can't
    /// be read. A file that is not there is fine: nothing is locked and the opening balance is 0. One that is
    /// there and unreadable was taken for "not locked" (second review, B21): a transaction of a locked year
    /// could then be changed. Everything that goes by the lock or the opening balance asks this first.
    public func booksProblem() -> String? {
        let at = url(ResourceStore.booksFile)
        guard FileManager.default.fileExists(atPath: at.path) else { return nil }
        if (try? JSON.parse(Data(contentsOf: at)))?.object != nil { return nil }
        return "\(ResourceStore.booksFile) of \"\(resource.name)\" can't be read. It holds the lock on the books and the opening balance, so the app can't tell whether the books are locked."
    }
    private func setBooks(_ edit: (inout JSONObject) -> Void) throws {
        let at = url(ResourceStore.booksFile)
        if booksProblem() != nil {
            throw FileProblem("\(ResourceStore.booksFile) of \"\(resource.name)\" can't be read, so it was not changed.")
        }
        var all = books()
        edit(&all)
        try put(JSON.data(.object(all)), to: at, mode: 0o600)
    }

    /// The last day the books are locked through (YYYY-MM-DD); nil when they are open.
    public func lockedThrough() -> String? {
        books()["locked_through"]?.string.flatMap { Clock.isRealDay($0) ? $0 : nil }
    }

    /// Locks every transaction dated on or before `day`: none of them can be changed or deleted, and none can be
    /// added, until the books are unlocked again. It protects a year whose return is filed from a slip of the
    /// hand; it is not a wall (Unlock is one button away, because an accountant's correction does come later).
    public func lockBooks(through day: String) throws {
        let day = String(day.trimmingCharacters(in: .whitespaces).prefix(10))
        guard Clock.isRealDay(day) else { throw FileProblem("\"\(day)\" isn't a real date.") }
        let was = lockedThrough()
        try setBooks { $0["locked_through"] = .string(day); $0["locked_at"] = .string(Clock.stamp()) }
        // (what was done before the lock is not undone across it)
        data.journal.clear()
        // a lock moved to an EARLIER day opens what lies between: the history says so (it said "locked",
        // with no word that a year could be changed again; second review, B20)
        if let was, day < was { noteChange("unlocked", "The lock was moved back from \(was) to \(day): what is dated after \(day) can be changed again") }
        else { noteChange("locked", "The books were locked through \(day)\(was.map { $0 == day ? "" : " (they had been locked through \($0))" } ?? "")") }
    }

    public func unlockBooks() throws {
        if let problem = booksProblem() { throw FileProblem(problem + " Nothing was changed.") }
        guard let was = lockedThrough() else { return }
        try setBooks { $0["locked_through"] = nil; $0["locked_at"] = nil }
        data.journal.clear()
        noteChange("unlocked", "The books were unlocked (they had been locked through \(was))")
    }

    /// Refuses a change to a day inside the locked stretch, with words that say how to go on.
    func mustBeUnlocked(_ day: String) throws {
        if let problem = booksProblem() { throw FileProblem(problem + " Nothing was changed. Put the file right, or bring it back from a backup or from History.") }
        guard let locked = lockedThrough(), String(day.prefix(10)) <= locked else { return }
        throw FileProblem("The books are locked through \(locked), and this is dated \(day.prefix(10)). Nothing was changed. To change it, unlock the books first (Ledger, Books, Lock the Books…), and lock them again afterwards.")
    }

    /// The Ledger's history, the latest first.
    public func ledgerChanges() throws -> [LedgerChange] {
        try rows(ResourceStore.changesFile).compactMap { LedgerChange($0) }.sorted { $0.id > $1.id }
    }

    /// Writes one line into the history. A history that can't be written never stops the change it is about:
    /// the Ledger is the record, this is the account of how it got that way.
    public func noteChange(_ what: String, _ summary: String, txn: Int? = nil, before: String? = nil) {
        guard var all = try? rows(ResourceStore.changesFile) else { return }
        let id = (all.compactMap { $0["change_id"]?.int }.max() ?? 0) + 1
        var row = JSONObject([("change_id", .int(id)), ("at", .string(Clock.stamp())), ("what", .string(what)), ("summary", .string(summary))])
        if let before { row["before"] = .string(before) }
        if let txn { row["txn_id"] = .int(txn) }
        all.append(row)
        try? write(all, to: ResourceStore.changesFile)
    }
}

// MARK: - rules for bank lines

/// "When the bank's words contain X, call it Y and file it under Z."
public struct BankRule: Identifiable, Equatable {
    public var id: Int
    /// the words to look for in the bank's own words for a line (capitals and digits don't matter)
    public var contains: String
    /// the name to give the transaction; nil leaves the name as it is
    public var name: String?
    /// the category to file it under; nil leaves the category as it is
    public var category: String?

    init?(_ row: JSONObject) {
        guard let id = row["rule_id"]?.int, let contains = row["contains"]?.string else { return nil }
        self.id = id
        self.contains = contains
        name = row["name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        category = row["category"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    }
    var row: JSONObject { JSONObject([("rule_id", .int(id)), ("contains", .string(contains)), ("name", .optional(name)), ("category", .optional(category))]) }

    /// Whether the bank's words for a line are what this rule is about.
    public func fits(_ description: String) -> Bool {
        let wanted = Ledger.wording(contains)
        // (whole words: looked for anywhere among the letters, "UBER" fitted "HUBERT'S DELI", "ATM" fitted
        // "TREATMENT CENTER" and "ACH" fitted "BEACH RENTAL"; second review, B16)
        if !wanted.isEmpty { return (" " + Ledger.wording(description) + " ").contains(" " + wanted + " ") }
        // (nothing but digits and marks: looked for as it is)
        let plain = contains.trimmingCharacters(in: .whitespaces).lowercased()
        return !plain.isEmpty && description.lowercased().contains(plain)
    }
}

extension ResourceStore {
    public static let rulesFile = "Financials/bank_rules.json"

    /// The rules, the one with the most words to look for first (the most particular one wins).
    public func bankRules() throws -> [BankRule] {
        try rows(ResourceStore.rulesFile).compactMap { BankRule($0) }.sorted { $0.contains.count != $1.contains.count ? $0.contains.count > $1.contains.count : $0.id < $1.id }
    }

    /// Adds a rule (`id` nil) or changes one.
    @discardableResult
    public func saveBankRule(id: Int?, contains: String, name: String?, category: String?) throws -> BankRule {
        let words = contains.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.count < 3 { throw FileProblem("Give the rule at least three characters of the bank's words to look for.") }
        let tidyName = name?.trimmingCharacters(in: .whitespacesAndNewlines), tidyCategory = category?.trimmingCharacters(in: .whitespaces)
        if (tidyName ?? "").isEmpty, (tidyCategory ?? "").isEmpty { throw FileProblem("Say what the rule does: a name to give the transaction, a category to file it under, or both.") }
        var all = try rows(ResourceStore.rulesFile)
        if all.contains(where: { $0["rule_id"]?.int != id && ($0["contains"]?.string ?? "").lowercased() == words.lowercased() }) {
            throw FileProblem("There is already a rule for \"\(words)\". Change that one.")
        }
        var rule: BankRule
        if let id {
            guard let i = all.firstIndex(where: { $0["rule_id"]?.int == id }), let had = BankRule(all[i]) else { throw FileProblem("That rule is no longer there.") }
            rule = had
            rule.contains = words
            rule.name = (tidyName ?? "").isEmpty ? nil : tidyName
            rule.category = (tidyCategory ?? "").isEmpty ? nil : tidyCategory
            all[i] = rule.row.over(all[i])
        } else {
            rule = BankRule(JSONObject([("rule_id", .int(try newID("bank_rules", among: all, key: "rule_id"))), ("contains", .string(words))]))!
            rule.name = (tidyName ?? "").isEmpty ? nil : tidyName
            rule.category = (tidyCategory ?? "").isEmpty ? nil : tidyCategory
            var row = rule.row
            row["created_at"] = .string(Clock.stamp())
            all.append(row)
        }
        try write(all, to: ResourceStore.rulesFile)
        return rule
    }

    public func deleteBankRule(id: Int) throws {
        var all = try rows(ResourceStore.rulesFile)
        all.removeAll { $0["rule_id"]?.int == id }
        try write(all, to: ResourceStore.rulesFile)
    }
}

extension Statement {
    /// The statement with the rules applied to its new lines: the first rule that fits (the most particular
    /// one) gives the line its name and its category. A rule is the person's own word, so it goes before what
    /// the app worked out from earlier transactions. Lines already in the Ledger are left as they are.
    public static func applying(_ rules: [BankRule], to reading: StatementReading) -> StatementReading {
        guard !rules.isEmpty else { return reading }
        var out = reading
        for i in out.rows.indices where !out.rows[i].duplicate {
            guard let rule = rules.first(where: { $0.fits(out.rows[i].description) }) else { continue }
            if let name = rule.name { out.rows[i].name = name }
            if let category = rule.category { out.rows[i].category = category }
            out.rows[i].ruleID = rule.id
        }
        return out
    }

    /// What a rule made from a line would look for: the bank's words without the numbers that change from one
    /// month to the next ("ACH DOCKSIDE OFFICES LLC 0423" → "ACH DOCKSIDE OFFICES LLC").
    public static func ruleWords(for description: String) -> String {
        description.split(separator: " ").filter { word in !word.contains(where: \.isNumber) }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - reconciling to a statement

/// One time the Ledger was checked against a statement and agreed with it.
public struct Reconciliation: Identifiable, Equatable {
    public var id: Int
    /// the statement's last day
    public var statementDate: String
    public var closingCents: Int
    public var reconciledAt: String

    init?(_ row: JSONObject) {
        guard let id = row["reconciliation_id"]?.int, let day = row["statement_date"]?.string else { return nil }
        self.id = id
        statementDate = String(day.prefix(10))
        closingCents = Cents.from(row["closing_balance"]) ?? 0
        reconciledAt = row["reconciled_at"]?.string ?? ""
    }
}

/// The Ledger held against a statement's closing balance.
public struct ReconcileCheck: Equatable {
    public var statementDate: String
    public var closingCents: Int
    /// what the account held before the first transaction in the Ledger
    public var openingCents: Int
    /// the opening balance and every transaction up to and including the statement's last day
    public var ledgerCents: Int
    /// the Ledger less the statement: 0 when they agree
    public var differenceCents: Int { ledgerCents - closingCents }
    public var agrees: Bool { differenceCents == 0 }
    /// the transactions since the last time they agreed, up to the statement's last day, the latest first
    public var lines: [Txn]
    /// the day they last agreed, if ever
    public var since: String?
    /// where a difference may come from, in words
    public var hints: [String]
}

extension ResourceStore {
    public static let reconciliationsFile = "Financials/reconciliations.json"

    /// What the bank account held before the first transaction in the Ledger (0 until it is set).
    public func openingBalance() -> Int { Cents.from(books()["opening_balance"]) ?? 0 }

    public func setOpeningBalance(_ cents: Int) throws {
        try setBooks { $0["opening_balance"] = Cents.json(cents) }
    }

    /// Every time the Ledger agreed with a statement, the latest statement first.
    public func reconciliations() throws -> [Reconciliation] {
        try rows(ResourceStore.reconciliationsFile).compactMap { Reconciliation($0) }.sorted { $0.statementDate != $1.statementDate ? $0.statementDate > $1.statementDate : $0.id > $1.id }
    }

    /// Holds the Ledger against a statement: its last day and the balance printed on it.
    public func reconcileCheck(through day: String, closing: Int) throws -> ReconcileCheck {
        let day = String(day.trimmingCharacters(in: .whitespaces).prefix(10))
        guard Clock.isRealDay(day) else { throw FileProblem("\"\(day)\" isn't a real date.") }
        if let problem = booksProblem() { throw FileProblem(problem) }
        let all = try transactions()
        let opening = openingBalance()
        let ledger = opening + all.filter { $0.date <= day }.reduce(0) { $0 + $1.amountCents }
        let since = try reconciliations().first { $0.statementDate < day }?.statementDate
        let lines = all.filter { $0.date <= day && (since == nil || $0.date > since!) }
        let difference = ledger - closing
        var hints: [String] = []
        if difference != 0 {
            // one line that is the whole difference: in the Ledger and not on the statement (or there twice)
            for t in lines.filter({ $0.amountCents == difference }).prefix(3) {
                hints.append("\(t.summary) is exactly the difference. Is it on the statement? If it is in the Ledger twice, or not on the statement, that is it.")
            }
            // one line of half the difference: entered the wrong way round (money in for money out)
            if difference % 2 == 0 {
                for t in lines.filter({ $0.amountCents == difference / 2 }).prefix(3) {
                    hints.append("\(t.summary) is half the difference. If the statement has it the other way round (money out, not in, or the reverse), that is it.")
                }
            }
            // digits swapped (54 for 45): the difference then divides by 9
            if difference % 9 == 0, hints.isEmpty { hints.append("The difference divides by 9, which is what two digits typed the wrong way round give (54.00 for 45.00). Look for an amount like that.") }
            if hints.isEmpty {
                hints.append(difference > 0
                    ? "The Ledger has $\(Cents.plain(difference)) more than the statement: money out that is on the statement and not here, or money in that is here and not on the statement."
                    : "The Ledger has $\(Cents.plain(-difference)) less than the statement: money in that is on the statement and not here, or money out that is here and not on the statement.")
            }
            if since == nil, opening == 0 { hints.append("If the account already held money before the first transaction here, set that as the opening balance.") }
        }
        return ReconcileCheck(statementDate: day, closingCents: closing, openingCents: opening, ledgerCents: ledger, lines: lines, since: since, hints: hints)
    }

    /// Records that the Ledger agrees with a statement. Refused while there is a difference.
    @discardableResult
    public func markReconciled(through day: String, closing: Int) throws -> Reconciliation {
        let check = try reconcileCheck(through: day, closing: closing)
        guard check.agrees else {
            throw FileProblem("The Ledger and the statement are $\(Cents.plain(abs(check.differenceCents))) apart, so this month is not marked as reconciled.")
        }
        var all = try rows(ResourceStore.reconciliationsFile)
        all.removeAll { $0["statement_date"]?.string == check.statementDate }
        let row = JSONObject([("reconciliation_id", .int(try newID("reconciliations", among: all, key: "reconciliation_id"))), ("statement_date", .string(check.statementDate)),
                              ("closing_balance", Cents.json(closing)), ("reconciled_at", .string(Clock.stamp()))])
        all.append(row)
        try write(all, to: ResourceStore.reconciliationsFile)
        noteChange("reconciled", "The Ledger agreed with the statement of \(check.statementDate): $\(Cents.plain(closing))")
        return Reconciliation(row)!
    }

    public func deleteReconciliation(id: Int) throws {
        var all = try rows(ResourceStore.reconciliationsFile)
        all.removeAll { $0["reconciliation_id"]?.int == id }
        try write(all, to: ResourceStore.reconciliationsFile)
    }
}

// MARK: - tax lines

/// The return a resource's figures go onto. It decides which lines a category can be tied to.
public enum TaxForm: String, CaseIterable, Identifiable {
    case scheduleC = "schedule_c", form1065 = "form_1065", form1120S = "form_1120s"
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .scheduleC: return "Schedule C (one owner)"
        case .form1065: return "Form 1065 (partnership: two or more members)"
        case .form1120S: return "Form 1120-S (S corporation)"
        }
    }
    public var short: String {
        switch self {
        case .scheduleC: return "Schedule C"
        case .form1065: return "Form 1065"
        case .form1120S: return "Form 1120-S"
        }
    }

    /// The lines of the form a category can be tied to, in the form's order. Schedule C's carry their numbers
    /// (they have been the same for years); the other two are named without, because their numbers move
    /// between years. A preparer knows them by name either way.
    public var lines: [String] {
        switch self {
        case .scheduleC:
            return ["Line 1: Gross receipts or sales", "Line 6: Other income", "Line 8: Advertising", "Line 9: Car and truck expenses", "Line 10: Commissions and fees",
                    "Line 11: Contract labor", "Line 13: Depreciation and section 179", "Line 14: Employee benefit programs", "Line 15: Insurance (other than health)",
                    "Line 16a: Mortgage interest", "Line 16b: Other interest", "Line 17: Legal and professional services", "Line 18: Office expense",
                    "Line 19: Pension and profit-sharing plans", "Line 20a: Rent or lease: vehicles, machinery, equipment", "Line 20b: Rent or lease: other business property",
                    "Line 21: Repairs and maintenance", "Line 22: Supplies", "Line 23: Taxes and licenses", "Line 24a: Travel", "Line 24b: Deductible meals",
                    "Line 25: Utilities", "Line 26: Wages", "Line 27a: Other expenses", "Line 30: Business use of your home", TaxForm.notDeductible]
        case .form1065:
            return ["Gross receipts or sales", "Other income", "Salaries and wages", "Guaranteed payments to partners", "Repairs and maintenance", "Bad debts", "Rent",
                    "Taxes and licenses", "Interest", "Depreciation", "Retirement plans", "Employee benefit programs", "Other deductions", TaxForm.notDeductible]
        case .form1120S:
            return ["Gross receipts or sales", "Other income", "Compensation of officers", "Salaries and wages", "Repairs and maintenance", "Bad debts", "Rents",
                    "Taxes and licenses", "Interest", "Depreciation", "Advertising", "Pension and profit-sharing plans", "Employee benefit programs", "Other deductions", TaxForm.notDeductible]
        }
    }
    /// The lines money IN goes on (the first two of each form: gross receipts, other income). Every other line
    /// of a form but `notDeductible` is a line of expenses.
    public var incomeLines: Set<String> { Set(lines.prefix(2)) }
    public static let notDeductible = "Not on the return (personal, or not deductible)"
    public static let unset = "No tax line yet"

    /// The line one of the app's own categories usually belongs on; nil when it depends.
    public func usual(for category: String) -> String? {
        let c = category.lowercased()
        func line(_ start: String) -> String? { lines.first { $0.lowercased().contains(start.lowercased()) } }
        switch self {
        case .scheduleC:
            if c.contains("advertis") { return line("Line 8:") }
            if c.contains("bank") || c.contains("merchant") { return line("Line 27a") }
            if c.contains("contract labor") { return line("Line 11") }
            if c.contains("equipment") { return line("Line 13") }
            if c.contains("insurance") { return line("Line 15") }
            if c.contains("legal") || c.contains("professional") { return line("Line 17") }
            if c.contains("meal") { return line("Line 24b") }
            if c.contains("office") { return line("Line 18") }
            if c.contains("rent") || c.contains("lease") { return line("Line 20b") }
            if c.contains("software") || c.contains("subscription") { return line("Line 27a") }
            if c.contains("tax") || c.contains("licens") { return line("Line 23") }
            if c.contains("travel") { return line("Line 24a") }
            if c.contains("utilit") { return line("Line 25") }
            if c.contains("vehicle") { return line("Line 9") }
            if c.contains("revenue") || c.contains("sales") { return line("Line 1:") }
        case .form1065, .form1120S:
            if c.contains("advertis") { return line("Advertising") ?? line("Other deductions") }
            if c.contains("rent") || c.contains("lease") { return line("Rent") }
            if c.contains("tax") || c.contains("licens") { return line("Taxes and licenses") }
            if c.contains("equipment") { return line("Depreciation") }
            if c.contains("revenue") || c.contains("sales") { return line("Gross receipts") }
            if ["bank", "merchant", "contract labor", "insurance", "legal", "professional", "meal", "office", "software", "subscription", "travel", "utilit", "vehicle"].contains(where: c.contains) {
                return line("Other deductions")
            }
        }
        return nil
    }
}

/// One line of the "by tax line" report.
public struct TaxLineTotal: Identifiable, Equatable {
    public var line: String
    /// what went onto it, as a plain amount
    public var totalCents: Int
    /// the categories that make it up, each with its own amount, the largest first
    public var categories: [CategoryTotal]
    public var id: String { line }
}

extension ResourceStore {
    /// The return this resource's figures go onto (Schedule C until another is chosen).
    public func taxForm() -> TaxForm { TaxForm(rawValue: reportSettings()["tax_form"]?.string ?? "") ?? .scheduleC }

    public func setTaxForm(_ form: TaxForm) throws { try setReportSetting("tax_form", .string(form.rawValue)) }

    /// The tax line each Ledger category is tied to, by the category's name. One the person has not tied
    /// yet gets the usual line for its name when there is one (shown as a suggestion, kept once confirmed).
    public func taxLines() throws -> (set: [String: String], suggested: [String: String]) {
        let form = taxForm()
        var set: [String: String] = [:], suggested: [String: String] = [:]
        _ = try categories(.ledger)                             // (the app's own categories are written the first time they are asked for)
        for row in try rows(CategoryKind.ledger.file) {
            guard let name = row["name"]?.string else { continue }
            if let line = row["tax_line"]?.string, !line.isEmpty { set[name] = line } else if let usual = form.usual(for: name) { suggested[name] = usual }
        }
        // a category that is on transactions but no longer in the list keeps its line among the report's settings
        let listed = Set(try rows(CategoryKind.ledger.file).compactMap { $0["name"]?.string })
        for (name, value) in (reportSettings()[ResourceStore.unlistedTaxLinesKey]?.object ?? JSONObject()).pairs where !listed.contains(name) {
            if let line = value.string, !line.isEmpty { set[name] = line }
        }
        for name in try unlistedLedgerCategories() where set[name] == nil { if let usual = form.usual(for: name) { suggested[name] = usual } }
        return (set, suggested)
    }

    static let unlistedTaxLinesKey = "tax_lines_unlisted"

    /// The categories that are on transactions (or on parts of a split) but not in the category list any more:
    /// deleted under Settings after they were used. They are still in every report, so they can still be given
    /// a tax line ("By tax line" told the person to give them one, and the sheet had no row for them;
    /// second review, B17).
    public func unlistedLedgerCategories() throws -> [String] {
        let listed = Set(try rows(CategoryKind.ledger.file).compactMap { $0["name"]?.string })
        let used = Set(try transactions().flatMap(\.pieces).compactMap { $0.category }.filter { !$0.isEmpty })
        return used.subtracting(listed).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Ties a category to a line of the return (nil or "" unties it).
    public func setTaxLine(category: String, line: String?) throws {
        _ = try categories(.ledger)
        var all = try rows(CategoryKind.ledger.file)
        guard let i = all.firstIndex(where: { $0["name"]?.string == category }) else {
            // not in the list, but on transactions: its line is kept among the report's settings
            guard try unlistedLedgerCategories().contains(category) else { throw FileProblem("There is no category named \"\(category)\".") }
            var kept = reportSettings()[ResourceStore.unlistedTaxLinesKey]?.object ?? JSONObject()
            let tidy = line?.trimmingCharacters(in: .whitespaces) ?? ""
            kept[category] = tidy.isEmpty ? nil : .string(tidy)
            try setReportSetting(ResourceStore.unlistedTaxLinesKey, .object(kept))
            return
        }
        let tidy = line?.trimmingCharacters(in: .whitespaces)
        all[i]["tax_line"] = (tidy ?? "").isEmpty ? nil : .string(tidy!)
        try write(all, to: CategoryKind.ledger.file)
    }
}

extension Reports {
    /// The year's money by line of the return: every category on the line it is tied to (`lines`, by the
    /// category's name), the form's own order first. What has no line yet is gathered under `TaxForm.unset`, so
    /// that nothing is left out of the total. An owner's money in is not on the return.
    public static func byTaxLine(_ txns: [Txn], year: Int, lines: [String: String], form: TaxForm) -> [TaxLineTotal] {
        // Money in and money out of one category are kept apart: added together as two plus amounts, a
        // refund entered as an expense under "Sales revenue" RAISED the line of gross receipts, and income
        // and expenses that have no category made one "Uncategorized" figure (second review, B3).
        var sums: [String: [String: (income: Int, expense: Int)]] = [:]
        for t in txns.flatMap(\.pieces) where t.year == year {
            let s = side(t.type, cents: t.amountCents)
            if s == .equity { continue }
            let category = (t.category ?? "").isEmpty ? "Uncategorized" : t.category!
            let line = lines[category] ?? TaxForm.unset
            if s == .income { sums[line, default: [:]][category, default: (0, 0)].income += abs(t.amountCents) }
            else { sums[line, default: [:]][category, default: (0, 0)].expense += abs(t.amountCents) }
        }
        let order = form.lines + [TaxForm.unset]
        let known = order.filter { sums[$0] != nil }, other = sums.keys.filter { !order.contains($0) }.sorted()
        let incomeLines = form.incomeLines, expenseLines = Set(form.lines).subtracting(incomeLines).subtracting([TaxForm.notDeductible])
        return (known + other).map { line in
            var cats: [CategoryTotal] = []
            for (name, sum) in sums[line]! {
                // on a line of income, money out under the same category takes away from it (a refund to a
                // customer); on a line of expenses, money in does (a refund from a vendor)
                if incomeLines.contains(line) { cats.append(CategoryTotal(name: name, totalCents: sum.income - sum.expense)) }
                else if expenseLines.contains(line) { cats.append(CategoryTotal(name: name, totalCents: sum.expense - sum.income)) }
                else {
                    // a line that is of neither side (no tax line yet, not on the return, a line of another
                    // form): the two sides are two figures, each said for what it is
                    let named = (sum.income != 0 && sum.expense != 0) || name == "Uncategorized"
                    if sum.income != 0 { cats.append(CategoryTotal(name: named ? "\(name) (income)" : name, totalCents: sum.income)) }
                    if sum.expense != 0 { cats.append(CategoryTotal(name: named ? "\(name) (expenses)" : name, totalCents: sum.expense)) }
                }
            }
            cats.sort { $0.totalCents != $1.totalCents ? $0.totalCents > $1.totalCents : $0.name < $1.name }
            return TaxLineTotal(line: line, totalCents: cats.reduce(0) { $0 + $1.totalCents }, categories: cats)
        }
    }

    public static func taxLinesCSV(_ lines: [TaxLineTotal]) -> Data {
        var rows: [[String]] = []
        for l in lines {
            rows.append([l.line, "", Cents.plain(l.totalCents)])
            for c in l.categories { rows.append(["", c.name, Cents.plain(c.totalCents)]) }
        }
        return CSV.data(header: ["tax_line", "category", "amount"], rows: rows)
    }
}

// MARK: - the budget, month by month

/// One budget line across the twelve months of its year.
public struct BudgetMonths: Identifiable, Equatable {
    public var id: Int
    public var typeKey: String
    public var category: String?
    /// what a month may take: a twelfth of the year's plan
    public var monthlyCents: Int
    /// what each month really took, January first
    public var actual: [Int]
    public var plannedCents: Int
    public var totalCents: Int { actual.reduce(0, +) }
    public var moneyOut: Bool
}

extension BudgetLine {
    /// How much of the plan is used, 0 and up (1 = all of it).
    public var used: Double { plannedCents > 0 ? Double(actualCents) / Double(plannedCents) : (actualCents > 0 ? 1 : 0) }
    public var isMoneyOut: Bool { (LedgerType.named(typeKey)?.sign ?? 1) < 0 }
    /// A spending line that is almost used up (nine tenths and more) while the year still has room to run.
    public func nearlyUsed(elapsed: Double) -> Bool { isMoneyOut && plannedCents > 0 && used >= 0.9 && used < 1 && elapsed < 0.98 }
    public var isOver: Bool { isMoneyOut && plannedCents > 0 && actualCents > plannedCents }
}

extension Reports {
    /// Each budget line with what every month of the year took.
    public static func budgetByMonth(_ txns: [Txn], budget: [BudgetEntry], year: Int) -> [BudgetMonths] {
        let pieces = txns.flatMap(\.pieces).filter { $0.year == year }
        return budget.filter { $0.year == year }.map { b in
            let moneyOut = (LedgerType.named(b.typeKey)?.sign ?? 1) < 0
            var months = [Int](repeating: 0, count: 12)
            for t in pieces where t.type == b.typeKey && (b.category == nil || t.category == b.category) {
                guard let m = Int(t.date.dropFirst(5).prefix(2)), (1...12).contains(m) else { continue }
                months[m - 1] += moneyOut ? -t.amountCents : t.amountCents
            }
            return BudgetMonths(id: b.id, typeKey: b.typeKey, category: b.category, monthlyCents: abs(b.plannedCents) / 12, actual: months, plannedCents: abs(b.plannedCents), moneyOut: moneyOut)
        }
    }
}

// MARK: - mileage

/// The IRS's standard rate for a business mile, by the day of the trip.
public enum MileageRates {
    /// (from, through, cents a mile). 2026 has two: the rate rose in the middle of the year.
    static let known: [(from: String, to: String, cents: Double)] = [
        ("2023-01-01", "2023-12-31", 65.5), ("2024-01-01", "2024-12-31", 67), ("2025-01-01", "2025-12-31", 70),
        ("2026-01-01", "2026-06-30", 72.5), ("2026-07-01", "2026-12-31", 76),
    ]
    /// The last day a rate is known for.
    public static var knownThrough: String { known.last!.to }

    /// The rate for a trip on `day`, and whether it is a named figure for that day (the IRS's, as this version
    /// of the app has it, or one the person typed in for that time: `own`, which goes first). A day after the
    /// last one a rate is known for gets the last rate, marked as not known (the IRS names each year's rate
    /// in December, sometimes later).
    public static func rate(on day: String, own: [OwnMileageRate] = []) -> (cents: Double, known: Bool)? {
        let day = String(day.prefix(10))
        guard Clock.isRealDay(day) else { return nil }
        if let mine = own.first(where: { day >= $0.from && day <= $0.to }) { return (mine.cents, true) }
        if let hit = known.first(where: { day >= $0.from && day <= $0.to }) { return (hit.cents, true) }
        let all = known.map { (to: $0.to, cents: $0.cents) } + own.map { (to: $0.to, cents: $0.cents) }
        if let last = all.max(by: { $0.to < $1.to }), day > last.to { return (last.cents, false) }
        if day > knownThrough { return (known.last!.cents, false) }
        return nil
    }

    /// The rates this version of the app has, for showing.
    public static var builtIn: [OwnMileageRate] { known.map { OwnMileageRate(from: $0.from, to: $0.to, cents: $0.cents) } }
}

/// A rate for a stretch of days: one of the app's own, or one the person typed in when the IRS named it.
public struct OwnMileageRate: Equatable, Identifiable {
    public var from: String
    public var to: String
    public var cents: Double
    public var id: String { from + "|" + to }
    public init(from: String, to: String, cents: Double) { self.from = from; self.to = to; self.cents = cents }
}

extension DataStore {
    /// Figures the IRS names anew and the person can add when a year's are out (the rate for a business mile).
    /// One file for the whole data folder, because the figure is the same for every resource.
    public static let taxFiguresFile = "tax_figures.json"

    /// The mileage rates the person typed in, the earliest first. None when the file is not there or can't be read.
    public func ownMileageRates() -> [OwnMileageRate] {
        guard let bytes = try? Data(contentsOf: root.appendingPathComponent(DataStore.taxFiguresFile)), let json = try? JSON.parse(bytes) else { return [] }
        return (json["mileage_rates"]?.array ?? []).compactMap { row -> OwnMileageRate? in
            guard let from = row["from"]?.string, let to = row["to"]?.string, let cents = row["cents_per_mile"]?.double,
                  Clock.isRealDay(from), Clock.isRealDay(to), from <= to, cents.isFinite, cents > 0 else { return nil }
            return OwnMileageRate(from: from, to: to, cents: cents)
        }.sorted { $0.from < $1.from }
    }

    /// Adds a rate for a stretch of days. It may not overlap another one the person typed in.
    public func addOwnMileageRate(from: String, to: String, cents: Double) throws {
        let from = String(from.trimmingCharacters(in: .whitespaces).prefix(10)), to = String(to.trimmingCharacters(in: .whitespaces).prefix(10))
        guard Clock.isRealDay(from), Clock.isRealDay(to) else { throw FileProblem("Choose the first and the last day the rate is for.") }
        if from > to { throw FileProblem("The last day is before the first one.") }
        guard cents.isFinite, cents > 0, cents <= 1000 else { throw FileProblem("Type the rate in cents a mile, like 72.5.") }
        var all = ownMileageRates()
        if let clash = all.first(where: { from <= $0.to && to >= $0.from }) { throw FileProblem("You already have a rate for \(clash.from) to \(clash.to). Remove that one first.") }
        all.append(OwnMileageRate(from: from, to: to, cents: cents))
        try writeOwnMileageRates(all)
    }

    public func removeOwnMileageRate(from: String, to: String) throws {
        try writeOwnMileageRates(ownMileageRates().filter { !($0.from == from && $0.to == to) })
    }

    private func writeOwnMileageRates(_ rates: [OwnMileageRate]) throws {
        let at = root.appendingPathComponent(DataStore.taxFiguresFile)
        var file = JSONObject()
        if FileManager.default.fileExists(atPath: at.path) {
            guard let bytes = try? Data(contentsOf: at), let object = (try? JSON.parse(bytes))?.object else { throw FileProblem("\(DataStore.taxFiguresFile) in your data folder can't be read, so it was not changed.") }
            file = object
        }
        file["mileage_rates"] = .array(rates.sorted { $0.from < $1.from }.map { r in
            .object([("from", .string(r.from)), ("to", .string(r.to)), ("cents_per_mile", r.cents == r.cents.rounded() ? .int(Int(r.cents)) : .double(r.cents))])
        })
        try AtomicFile.write(JSON.data(.object(file)), to: at, mode: 0o600)
    }
}

/// A trip that is driven again and again, kept to fill a new trip in with one click.
public struct SavedTrip: Identifiable, Equatable {
    public var id: Int
    public var name: String
    public var destination: String
    public var purpose: String
    public var miles: Double

    init?(_ row: JSONObject) {
        guard let id = row["saved_trip_id"]?.int, let name = row["name"]?.string else { return nil }
        self.id = id; self.name = name
        destination = row["destination"]?.string ?? ""
        purpose = row["purpose"]?.string ?? ""
        miles = row["miles"]?.double ?? 0
    }
}

extension ResourceStore {
    public static let savedTripsFile = "BusinessInfo/saved_trips.json"

    public func savedTrips() throws -> [SavedTrip] {
        try rows(ResourceStore.savedTripsFile).compactMap { SavedTrip($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Keeps a trip to use again. One with the same name is replaced.
    @discardableResult
    public func saveTrip(name: String, destination: String, purpose: String, miles: Double) throws -> SavedTrip {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("Give the saved trip a name, like \"Office to the post office and back\".") }
        guard miles.isFinite, miles > 0, miles < 100_000 else { throw FileProblem("Type the miles of the whole trip as a number above zero.") }
        var all = try rows(ResourceStore.savedTripsFile)
        var row: JSONObject
        if let i = all.firstIndex(where: { ($0["name"]?.string ?? "").lowercased() == name.lowercased() }) { row = all.remove(at: i) }
        else { row = JSONObject([("saved_trip_id", .int(try newID("saved_trips", among: all, key: "saved_trip_id")))]) }
        row["name"] = .string(name)
        row["destination"] = .string(destination.trimmingCharacters(in: .whitespacesAndNewlines))
        row["purpose"] = .string(purpose.trimmingCharacters(in: .whitespacesAndNewlines))
        row["miles"] = miles == miles.rounded() ? .int(Int(miles)) : .double(miles)
        all.append(row)
        try write(all, to: ResourceStore.savedTripsFile)
        return SavedTrip(row)!
    }

    public func deleteSavedTrip(id: Int) throws {
        var all = try rows(ResourceStore.savedTripsFile)
        all.removeAll { $0["saved_trip_id"]?.int == id }
        try write(all, to: ResourceStore.savedTripsFile)
    }
}

extension ResourceStore {
    /// The year's 1099 list held against the Info page's Vendors: each payee with whether a W-9 is on file.
    /// Someone paid enough to need a 1099 with no W-9 (or no vendor entry at all) is the January scramble this
    /// is there to prevent. Names are matched whatever their capitals and spaces.
    public func ten99(year: Int) throws -> Ten99 {
        var list = Reports.ten99(try transactions(), year: year)
        guard let section = InfoRegistry.section("vendors", for: resource.type) else { return list }
        func key(_ name: String) -> String { Reports.payeeKey(name) }
        var onFile: [String: Bool] = [:]
        for row in (try? rows(section.file)) ?? [] {
            guard let name = row["name"]?.string else { continue }
            let has = row["w9_on_file"]?.bool ?? ((row["w9_on_file"]?.int ?? 0) != 0)
            onFile[key(name)] = (onFile[key(name)] ?? false) || has
        }
        if onFile.isEmpty { return list }
        for i in list.payees.indices { list.payees[i].w9 = onFile[key(list.payees[i].counterparty)] }
        return list
    }
}
