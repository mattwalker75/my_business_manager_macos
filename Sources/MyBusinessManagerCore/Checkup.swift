// The Check-up page: closing a month or a year with a checklist, a "books health check" the app works out by
// itself, and the tax paperwork of January to April. Which checks count is the person's choice (Matt: "lets you
// select what items you want to check to consider the books are healthy"); the whole page is switched on and
// off under Settings › Features like any other.
//
// Everything is kept in one file, Financials/checkup.json: which checks are on, the person's own steps, what
// was ticked for each month and year, and the paperwork ticks. Working a check out reads and never writes.
import Foundation

public enum BooksCheckKey: String, CaseIterable, Identifiable {
    case categorized, reconciled, receipts, duplicates, invoicesLate, drafts, billsLate, locked, backup, w9, taxPayments
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .categorized: return "Every transaction has a category"
        case .reconciled: return "The Ledger agrees with the bank's statement"
        case .receipts: return "Larger expenses have a receipt"
        case .duplicates: return "Nothing was entered twice"
        case .invoicesLate: return "No invoice is more than 30 days late"
        case .drafts: return "No invoice is still a draft"
        case .billsLate: return "No bill is past due"
        case .locked: return "The books are locked through the end of it"
        case .backup: return "A backup was made in the last week"
        case .w9: return "A W-9 is on file for everyone who gets a 1099"
        case .taxPayments: return "The estimated tax payments are up to date"
        }
    }
    /// What it looks at, in a sentence, for the sheet where the checks are chosen.
    public var what: String {
        switch self {
        case .categorized: return "A transaction with no category is left out of the tax lines and the budget."
        case .reconciled: return "The Ledger was reconciled (Ledger › Books › Reconcile) with a statement dated in the month or later."
        case .receipts: return "Money out at or above the amount below that has no receipt kept with it."
        case .duplicates: return "Two transactions on the same day for the same amount with the same name."
        case .invoicesLate: return "Customers who are more than 30 days past an invoice's due date."
        case .drafts: return "An invoice dated in the month that was never marked as sent."
        case .billsLate: return "A bill whose due date has passed and that is not marked paid."
        case .locked: return "The books are locked (Ledger › Books › Lock) through the last day, so nothing in it changes by accident."
        case .backup: return "One of the backups the app makes by itself (Settings › Backups by themselves) is less than eight days old."
        case .w9: return "For the year only: nobody paid enough for a 1099 is without a W-9 under Vendors."
        case .taxPayments: return "For the year only: the payments recorded in the tax worksheet cover the dates that have passed."
        }
    }
    /// Only looked at when a whole year is closed.
    public var yearOnly: Bool { self == .w9 || self == .taxPayments }
    /// On until the person says otherwise. Locking and scheduled backups are habits not everyone has.
    public var onAtFirst: Bool { self != .locked && self != .backup }
    /// The page a check is about: with that page turned off the check is left out.
    var needs: Page? {
        switch self {
        case .invoicesLate, .drafts: return .invoices
        case .billsLate: return .bills
        case .w9, .taxPayments: return .reports
        case .backup: return nil
        default: return .ledger
        }
    }
}

public struct BooksCheck: Identifiable, Equatable {
    public enum State: Equatable { case passes, fails, waits }
    public var key: BooksCheckKey
    public var state: State
    /// what was found, in words
    public var detail: String
    /// where to put it right
    public var page: Page?
    public var errand: String?
    public var id: String { key.rawValue }
}

/// A step the person ticks by hand.
public struct OwnStep: Identifiable, Equatable {
    public enum When: String, CaseIterable, Identifiable {
        case month, year, both
        public var id: String { rawValue }
        public var label: String { self == .month ? "Every month" : (self == .year ? "At the year's end" : "Both") }
    }
    public var id: Int
    public var title: String
    public var when: When

    public init(id: Int, title: String, when: When) { self.id = id; self.title = title; self.when = when }
    init?(_ json: JSONValue) {
        guard let id = json["id"]?.int, let title = json["title"]?.string, !title.isEmpty else { return nil }
        self.id = id; self.title = title
        when = When(rawValue: json["when"]?.string ?? "") ?? .both
    }
    var json: JSONValue { .object([("id", .int(id)), ("title", .string(title)), ("when", .string(when.rawValue))]) }

    /// The steps a checklist starts with, until the person changes the list.
    public static let starting: [OwnStep] = [
        OwnStep(id: 1, title: "Bring in the bank's statement", when: .month),
        OwnStep(id: 2, title: "File the receipts that are lying around", when: .month),
        OwnStep(id: 3, title: "Look over the profit and loss for anything odd", when: .both),
        OwnStep(id: 4, title: "Set money aside for tax", when: .month),
        OwnStep(id: 5, title: "Make the year-end package for the accountant", when: .year),
    ]
}

public struct CheckupSettings: Equatable {
    public var on: Set<BooksCheckKey>
    /// money out at or above this needs a receipt
    public var receiptFromCents: Int
    public var steps: [OwnStep]
    public init(on: Set<BooksCheckKey> = [], receiptFromCents: Int = 7_500, steps: [OwnStep] = []) { self.on = on; self.receiptFromCents = receiptFromCents; self.steps = steps }
}

/// A month ("2026-11") or a year ("2026") being closed.
public struct Checkup: Equatable {
    public var period: String
    public var from: String
    public var to: String
    public var checks: [BooksCheck]
    public var steps: [OwnStep]
    public var ticked: Set<Int>
    /// when it was marked closed; nil while it is open
    public var closedAt: String?

    public var isYear: Bool { period.count == 4 }
    public var failing: [BooksCheck] { checks.filter { $0.state == .fails } }
    public var waiting: [BooksCheck] { checks.filter { $0.state == .waits } }
    public var stepsLeft: [OwnStep] { steps.filter { !ticked.contains($0.id) } }
    /// Healthy: no check that counts found anything. (The steps ticked by hand are the checklist, not the health.)
    public var healthy: Bool { failing.isEmpty }
    /// Everything done: healthy, nothing waiting, every step ticked.
    public var complete: Bool { healthy && waiting.isEmpty && stepsLeft.isEmpty }

    /// "November 2026", "2026"
    public var name: String { Checkup.name(of: period) }
    public static func name(of period: String) -> String {
        guard period.count == 7, let year = Int(period.prefix(4)), let month = Int(period.suffix(2)), (1...12).contains(month) else { return period }
        let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        return "\(names[month - 1]) \(year)"
    }

    /// The first and last day of a period; nil when it is neither a month nor a year.
    public static func span(_ period: String) -> (from: String, to: String)? {
        if period.count == 4, let year = Int(period), (1900...2999).contains(year) { return ("\(period)-01-01", "\(period)-12-31") }
        guard period.count == 7, period.dropFirst(4).first == "-", let year = Int(period.prefix(4)), let month = Int(period.suffix(2)), (1...12).contains(month), (1900...2999).contains(year) else { return nil }
        var last = 31
        while last > 28, !Clock.isRealDay("\(period)-\(last)") { last -= 1 }
        return ("\(period)-01", "\(period)-\(last)")
    }

    /// The month before the one `day` is in: the one that is usually being closed.
    public static func lastMonth(before day: String) -> String {
        let year = Int(day.prefix(4)) ?? 2000, month = Int(day.dropFirst(5).prefix(2)) ?? 1
        return month == 1 ? String(format: "%04d-12", year - 1) : String(format: "%04d-%02d", year, month - 1)
    }
}

/// One thing on the tax-paperwork list of a year.
public struct PaperworkItem: Identifiable, Equatable {
    public var key: String
    public var title: String
    public var detail: String
    /// nil when it has no date of its own
    public var due: String?
    public var done: Bool
    /// worked out by the app (it can't be ticked by hand)
    public var automatic: Bool
    /// added by the person
    public var own: Bool
    public var page: Page?
    public var errand: String?
    /// whether its date is also a reminder on the Dashboard and the Calendar: not for a line that only some
    /// people have to do ("only if you pay estimated tax"), which would nag everyone else
    public var reminds = true
    public var id: String { key }
}

extension ResourceStore {
    public static let checkupFile = "Financials/checkup.json"

    private func checkupFile() throws -> JSONObject {
        let at = url(ResourceStore.checkupFile)
        guard FileManager.default.fileExists(atPath: at.path) else { return JSONObject() }
        guard let bytes = try? Data(contentsOf: at), let object = (try? JSON.parse(bytes))?.object else {
            throw FileProblem("\(ResourceStore.checkupFile) of \"\(resource.name)\" can't be read, so it was left as it is.")
        }
        return object
    }
    private func writeCheckup(_ change: (inout JSONObject) throws -> Void) throws {
        var all = try checkupFile()
        try change(&all)
        try put(JSON.data(.object(all)), to: url(ResourceStore.checkupFile), mode: 0o600)
    }

    // MARK: what counts

    public func checkupSettings() -> CheckupSettings {
        let file = (try? checkupFile()) ?? JSONObject()
        var on = Set(BooksCheckKey.allCases.filter(\.onAtFirst))
        for (key, value) in file["checks"]?.object?.pairs ?? [] {
            guard let check = BooksCheckKey(rawValue: key), let chosen = value.bool else { continue }
            if chosen { on.insert(check) } else { on.remove(check) }
        }
        let line = Cents.from(file["receipt_from"]) ?? 7_500
        let steps = file["steps"]?.array.map { $0.compactMap { OwnStep($0) } } ?? OwnStep.starting
        return CheckupSettings(on: on, receiptFromCents: max(0, line), steps: steps)
    }

    public func setCheck(_ key: BooksCheckKey, on: Bool) throws {
        try writeCheckup { all in
            var checks = all["checks"]?.object ?? JSONObject()
            checks[key.rawValue] = .bool(on)
            all["checks"] = .object(checks)
        }
    }

    public func setReceiptLine(_ cents: Int) throws {
        if cents < 0 { throw FileProblem("Type the amount without a minus sign.") }
        try writeCheckup { $0["receipt_from"] = Cents.json(cents) }
    }

    @discardableResult
    public func addOwnStep(_ title: String, when: OwnStep.When) throws -> OwnStep {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { throw FileProblem("Type what the step is.") }
        var steps = checkupSettings().steps
        if steps.contains(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) { throw FileProblem("That step is already on the list.") }
        var made = OwnStep(id: 0, title: String(title.prefix(200)), when: when)
        try writeCheckup { all in
            // (a number is never used twice, so a tick kept for a removed step never lands on a new one)
            let next = max(all["next_step"]?.int ?? 0, steps.map(\.id).max() ?? 0, OwnStep.starting.map(\.id).max() ?? 0) + 1
            made.id = next
            steps.append(made)
            all["next_step"] = .int(next)
            all["steps"] = .array(steps.map(\.json))
        }
        return made
    }

    public func removeOwnStep(id: Int) throws {
        let steps = checkupSettings().steps.filter { $0.id != id }
        try writeCheckup { all in
            all["next_step"] = .int(max(all["next_step"]?.int ?? 0, OwnStep.starting.map(\.id).max() ?? 0))
            all["steps"] = .array(steps.map(\.json))
        }
    }

    // MARK: a month or a year

    public func tickStep(period: String, id: Int, on: Bool) throws {
        guard Checkup.span(period) != nil else { throw FileProblem("\"\(period)\" is not a month or a year.") }
        try writeCheckup { all in
            var periods = all["periods"]?.object ?? JSONObject()
            var one = periods[period]?.object ?? JSONObject()
            var ticked = Set(one["ticked"]?.array?.compactMap(\.int) ?? [])
            if on { ticked.insert(id) } else { ticked.remove(id) }
            one["ticked"] = .array(ticked.sorted().map { .int($0) })
            periods[period] = .object(one)
            all["periods"] = .object(periods)
        }
    }

    /// Marks a month or a year closed (a note that it was looked through; it locks nothing by itself).
    public func closePeriod(_ period: String, closed: Bool = true) throws {
        guard Checkup.span(period) != nil else { throw FileProblem("\"\(period)\" is not a month or a year.") }
        try writeCheckup { all in
            var periods = all["periods"]?.object ?? JSONObject()
            var one = periods[period]?.object ?? JSONObject()
            one["closed_at"] = closed ? .string(Clock.stamp()) : .null
            periods[period] = .object(one)
            all["periods"] = .object(periods)
        }
    }

    /// The periods marked closed.
    public func closedPeriods() -> Set<String> {
        let periods = (try? checkupFile())?["periods"]?.object
        return Set((periods?.pairs ?? []).compactMap { $0.1["closed_at"]?.string == nil ? nil : $0.0 })
    }

    /// The checklist of a month or a year as things stand today. `off` are the pages turned off (their checks
    /// are left out); `lastBackup` is the day of the latest backup the app made by itself, when one is known.
    public func checkup(period: String, today: String = Clock.today(), off: Set<String> = [], lastBackup: String? = nil) throws -> Checkup {
        guard let span = Checkup.span(period) else { throw FileProblem("\"\(period)\" is not a month or a year.") }
        let settings = checkupSettings(), isYear = period.count == 4
        let file = try checkupFile()
        let kept = file["periods"]?.object?[period]
        let over = today > span.to                                  // the period has ended
        let through = min(span.to, today)
        let year = Int(period.prefix(4)) ?? 0
        let noun = isYear ? "year" : "month"
        var checks: [BooksCheck] = []
        let txns = off.contains(Page.ledger.rawValue) ? [] : try transactions().filter { $0.date >= span.from && $0.date <= through }

        func wanted(_ key: BooksCheckKey) -> Bool {
            guard settings.on.contains(key), isYear || !key.yearOnly else { return false }
            if let page = key.needs, off.contains(page.rawValue) { return false }
            if resource.type == .personal, [.invoicesLate, .drafts, .w9, .taxPayments].contains(key) { return false }
            return true
        }
        func add(_ key: BooksCheckKey, _ state: BooksCheck.State, _ detail: String, _ page: Page? = nil, _ errand: String? = nil) {
            checks.append(BooksCheck(key: key, state: state, detail: detail, page: page, errand: errand))
        }
        func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }

        if wanted(.categorized) {
            let bare = txns.filter { $0.categories.contains("") && $0.type != LedgerType.capital.key }
            add(.categorized, bare.isEmpty ? .passes : .fails, bare.isEmpty ? "All \(txns.count) have one." : "\(count(bare.count, "transaction has", "transactions have")) none.", .ledger, "show|\(year)|Uncategorized")
        }
        if wanted(.reconciled) {
            let latest = try reconciliations().map(\.statementDate).max()
            // A statement that reaches the END of the period: one dated anywhere from its first day passed,
            // so a January statement made the whole year "reconciled" (second review, C3).
            if let latest, latest >= span.to { add(.reconciled, .passes, "Reconciled with the statement of \(latest).", .ledger) }
            else if !over { add(.reconciled, .waits, "The \(noun) is not over: reconcile when its statement is in.\(latest.map { " (So far through \($0).)" } ?? "")", .ledger) }
            else { add(.reconciled, .fails, latest.map { "Last reconciled with the statement of \($0); the \(noun) runs to \(span.to)." } ?? "Never reconciled.", .ledger) }
        }
        if wanted(.receipts) {
            let large = txns.filter { $0.amountCents < 0 && -$0.amountCents >= settings.receiptFromCents && Reports.side($0.type, cents: $0.amountCents) == .expense }
            // (an expense written by Mark paid on a bill has its paper on the bill: that counts. Every bill paid
            // that way failed the check until the same file was attached a second time; second review, C5)
            var billOf: [Int: Int] = [:]
            for bill in (try? bills()) ?? [] { if let txn = bill.ledgerTxnID { billOf[txn] = bill.id } }
            let without = large.filter { t in receipts(of: t).isEmpty && (billOf[t.id].map { attachments(.bill, id: $0).isEmpty } ?? true) }
            let line = Cents.plain(settings.receiptFromCents)
            add(.receipts, without.isEmpty ? .passes : .fails,
                without.isEmpty ? (large.isEmpty ? "No expense of $\(line) or more." : "All \(large.count) of $\(line) or more have one.")
                                : "\(count(without.count, "expense", "expenses")) of $\(line) or more without one: \(without.prefix(3).map { $0.counterparty.isEmpty ? $0.date : $0.counterparty }.joined(separator: ", "))\(without.count > 3 ? "…" : "").",
                .ledger, "show|\(year)|*")
        }
        if wanted(.duplicates) {
            var groups: [String: [Txn]] = [:]
            for t in txns { groups["\(t.date)|\(t.amountCents)|\(t.counterparty.lowercased().trimmingCharacters(in: .whitespaces))", default: []].append(t) }
            // (two lines the bank itself numbers differently are two payments, not one typed twice)
            let twice = groups.values.filter { group in group.count > 1 && Set(group.compactMap(\.bankRef)).count < group.count }
            add(.duplicates, twice.isEmpty ? .passes : .fails,
                twice.isEmpty ? "No two look the same." : "\(count(twice.count, "pair looks", "pairs look")) the same: \(twice.prefix(2).compactMap { $0.first.map { "\($0.counterparty.isEmpty ? $0.type : $0.counterparty) on \($0.date)" } }.joined(separator: "; "))\(twice.count > 2 ? "…" : "").",
                .ledger, twice.first?.first.map { "find|\($0.counterparty)" })
        }
        if wanted(.invoicesLate) {
            let late = try invoices().filter { $0.isLate(today: today) && (Aging.days(from: $0.dueDate ?? today, to: today) ?? 0) > 30 }
            add(.invoicesLate, late.isEmpty ? .passes : .fails, late.isEmpty ? "None." : "\(count(late.count, "invoice is", "invoices are")) more than 30 days late: \(late.prefix(3).map(\.number).joined(separator: ", "))\(late.count > 3 ? "…" : "").", .invoices)
        }
        if wanted(.drafts) {
            let drafts = try invoices().filter { $0.status == "draft" && ($0.issueDate ?? "") >= span.from && ($0.issueDate ?? "") <= through }
            add(.drafts, drafts.isEmpty ? .passes : .fails, drafts.isEmpty ? "None." : "\(count(drafts.count, "invoice", "invoices")) dated in the \(noun) never sent: \(drafts.prefix(3).map(\.number).joined(separator: ", "))\(drafts.count > 3 ? "…" : "").", .invoices)
        }
        if wanted(.billsLate) {
            let late = try bills().filter { $0.isLate(today: today) }
            add(.billsLate, late.isEmpty ? .passes : .fails, late.isEmpty ? "None." : "\(count(late.count, "bill is", "bills are")) past due: \(late.prefix(3).map { Invoice.firstLine($0.vendorName) }.joined(separator: ", "))\(late.count > 3 ? "…" : "").", .bills)
        }
        if wanted(.w9) {
            // Who gets a 1099-NEC is someone who did work for the business, and the app is told who that is
            // by the Info page's Vendors. Everyone paid enough counted before, so a landlord, a utility or a
            // shop failed the check for good, and the only cure was a made-up vendor (second review, C4).
            let paid = Ten99Need(try ten99(year: year))
            if !paid.chase.isEmpty { add(.w9, .fails, "\(count(paid.chase.count, "payee", "payees")) still to chase: \(paid.chase.prefix(3).map(\.counterparty).joined(separator: ", "))\(paid.chase.count > 3 ? "…" : "").\(paid.othersWords)", .reports) }
            else if paid.vendors.isEmpty, !paid.others.isEmpty { add(.w9, .waits, paid.noVendorsWords, .businessInfo, "section|vendors") }
            else { add(.w9, .passes, (paid.vendors.isEmpty ? "Nobody who needs a 1099 is without one." : "All \(paid.vendors.count) under Vendors have one.") + paid.othersWords, .reports) }
        }
        if wanted(.taxPayments) {
            if !reportHasWorksheet(year: year) { add(.taxPayments, .waits, "The tax worksheet on the Reports page has not been filled in for \(year).", .reports) }
            else {
                let sheet = try taxWorksheet(year: year)
                let asked = sheet.quarters.filter { $0.due <= today }.reduce(0) { $0 + $1.amountCents }
                let behind = asked - sheet.paidCents
                add(.taxPayments, behind <= 0 ? .passes : .fails, behind <= 0 ? "What the worksheet asks for so far is paid." : "\(Cents.plain(behind)) dollars behind what the worksheet asks for by now.", .reports)
            }
        }
        if wanted(.backup) {
            if let lastBackup, let age = Aging.days(from: lastBackup, to: today), age <= 7 { add(.backup, .passes, age <= 0 ? "One was made today." : "The latest is \(age) day\(age == 1 ? "" : "s") old.", .settings) }
            else { add(.backup, .fails, lastBackup.map { "The latest the app made by itself is from \($0)." } ?? "None made by the app itself was found (Settings › Backups by themselves).", .settings) }
        }
        if wanted(.locked) {
            let locked = lockedThrough() ?? ""
            if let problem = booksProblem() { add(.locked, .fails, problem, .ledger) }
            else if locked >= span.to { add(.locked, .passes, "Locked through \(locked).", .ledger) }
            else if !over { add(.locked, .waits, "The \(noun) is not over yet.", .ledger) }
            else { add(.locked, .fails, locked.isEmpty ? "The books are not locked." : "Locked only through \(locked).", .ledger) }
        }

        let steps = settings.steps.filter { $0.when == .both || ($0.when == .year) == isYear }
        let ticked = Set(kept?["ticked"]?.array?.compactMap(\.int) ?? []).intersection(Set(steps.map(\.id)))
        return Checkup(period: period, from: span.from, to: span.to, checks: checks, steps: steps, ticked: ticked, closedAt: kept?["closed_at"]?.string)
    }

    // MARK: the tax paperwork of January to April

    /// The tax year whose paperwork is in front on `day`: last year's until the end of April, this year's after.
    public static func paperworkYear(on day: String) -> Int {
        let year = Int(day.prefix(4)) ?? 2000, month = Int(day.dropFirst(5).prefix(2)) ?? 1
        return month <= 4 ? year - 1 : year
    }

    /// What has to be gathered, sent and filed for a tax year, the dated things in the order they fall due.
    /// A date that lands on a weekend is moved to the Monday (a holiday can move one by another day).
    public func taxPaperwork(year: Int, today: String = Clock.today(), off: Set<String> = []) throws -> [PaperworkItem] {
        let file = try checkupFile()
        let kept = file["paperwork"]?.object?[String(year)]
        let ticked = Set(kept?["ticked"]?.array?.compactMap(\.string) ?? [])
        let next = year + 1
        func day(_ monthDay: String) -> String { TaxWorksheet.offTheWeekend("\(next)-\(monthDay)") }
        var items: [PaperworkItem] = []
        func hand(_ key: String, _ title: String, _ detail: String, due: String? = nil, _ page: Page? = nil, _ errand: String? = nil) {
            if let page, off.contains(page.rawValue) { items.append(PaperworkItem(key: key, title: title, detail: detail, due: due, done: ticked.contains(key), automatic: false, own: false, page: nil, errand: nil)); return }
            items.append(PaperworkItem(key: key, title: title, detail: detail, due: due, done: ticked.contains(key), automatic: false, own: false, page: page, errand: errand))
        }
        func auto(_ key: String, _ title: String, _ detail: String, done: Bool, due: String? = nil, _ page: Page? = nil) {
            items.append(PaperworkItem(key: key, title: title, detail: detail, due: due, done: done, automatic: true, own: false, page: page.flatMap { off.contains($0.rawValue) ? nil : $0 }, errand: nil))
        }

        if resource.type == .project {
            // a project files no return of its own: its list is whatever the person puts on it
        } else if resource.type == .personal {
            hand("q4", "Make the last estimated tax payment for \(year)", "Only if you pay estimated tax (Form 1040-ES).", due: day("01-15"))
            hand("forms", "Gather the forms that arrive", "W-2s, 1099s for interest and dividends, the mortgage interest statement (1098), health coverage (1095). Most are sent by the end of January, brokers' by mid-February.", due: day("02-15"))
            hand("papers", "Put the year's tax papers into Documents", "Receipts for what you deduct: donations, medical costs, property tax.", .documents)
            hand("return", "File your return for \(year), or ask for more time", "Form 1040. More time to file (Form 4868) is not more time to pay.", due: day("04-15"))
            hand("q1", "Make the first estimated tax payment for \(next)", "Only if you pay estimated tax.", due: day("04-15"))
        } else {
            let form = taxForm()
            let reportsOn = !off.contains(Page.reports.rawValue)
            hand("q4", "Make the last estimated tax payment for \(year)", "The fourth of the four. The worksheet on the Reports page says how much.", due: day("01-15"), .reports)
            if reportsOn {
                // (the forms are counted among those under Vendors: `Ten99Need` says why)
                let paid = Ten99Need(try ten99(year: year)), need = paid.vendors, chase = paid.chase
                if paid.vendors.isEmpty, paid.others.isEmpty {
                    auto("ten99", "Send 1099-NEC forms and file them with the IRS", "Nobody was paid enough in \(year) to need one.", done: true, due: day("01-31"), .reports)
                } else if need.isEmpty {
                    hand("ten99", "Send 1099-NEC forms and file them with the IRS", paid.noVendorsWords + " Reports › 1099-NEC prep makes the file for the IRS's website.", due: day("01-31"), .reports, "1099file|\(year)")
                } else {
                    auto("w9", "Have a W-9 from everyone who gets a 1099", (chase.isEmpty ? "All \(need.count) under Vendors are on file." : "Still to chase: \(chase.prefix(4).map(\.counterparty).joined(separator: ", "))\(chase.count > 4 ? "…" : "").") + paid.othersWords, done: chase.isEmpty, .reports)
                    hand("ten99", "Send \(need.count == 1 ? "the 1099-NEC form" : "\(need.count) 1099-NEC forms") and file \(need.count == 1 ? "it" : "them") with the IRS", "Each contractor gets theirs and the IRS gets a copy by the same day. Reports › 1099-NEC prep makes the file for the IRS's website." + paid.othersWords, due: day("01-31"), .reports, "1099file|\(year)")
                }
            }
            auto("books", "Close the books for \(year)", closedPeriods().contains(String(year)) ? "Marked closed on the Year tab." : "Go through the Year tab here and mark the year closed.", done: closedPeriods().contains(String(year)))
            if InfoRegistry.section("mileage", for: resource.type) != nil {
                // (the IRS names a year's rate around the end of the year before; until the app or the person has it, trips use the last one)
                let rate = MileageRates.rate(on: "\(next)-01-01", own: data.ownMileageRates())
                auto("rate", "Add the IRS's mileage rate for \(next)", rate?.known == true ? "The rate for \(next) is in: \(LineItem.quantityText(rate?.cents ?? 0))¢ a mile." : "The IRS names it around the end of December, sometimes later. Until it is added (Settings › Mileage rates), a trip in \(next) uses the last rate, \(LineItem.quantityText(rate?.cents ?? 0))¢.", done: rate?.known == true, .settings)
            }
            if InfoRegistry.section("mileage", for: resource.type) != nil { hand("mileage", "Total the year's mileage log", "Every business trip of \(year) entered; the total is in the tax estimate on the Reports page.", .businessInfo, "section|mileage") }
            if InfoRegistry.section("assets", for: resource.type) != nil { hand("assets", "Bring the depreciation schedule up to date", "Everything bought in \(year) that lasts more than a year, each with how it is written off.", .taxTools, "depreciation|\(year)") }
            if form != .form1120S { hand("home", "Work out the home-office deduction", "If part of a home is used only for the business.", .taxTools, "home|\(year)") }
            hand("package", "Make the year-end package and send it to your accountant", "Backup › Save the Package gathers the transactions, receipts, reports and the 1099 table for \(year).", .backup)
            switch form {
            case .scheduleC:
                hand("return", "File your own return for \(year), with Schedule C", "The business's figures go on Schedule C of your Form 1040. More time to file is not more time to pay.", due: day("04-15"))
            case .form1065:
                hand("return", "File the partnership return (Form 1065) and give each member a Schedule K-1", "Due two and a half months after the year ends; Form 7004 asks for six more months.", due: day("03-15"))
                hand("own", "Each member files their own return with their K-1", "", due: day("04-15"))
            case .form1120S:
                hand("return", "File the S corporation return (Form 1120-S) and give each shareholder a Schedule K-1", "Due two and a half months after the year ends; Form 7004 asks for six more months.", due: day("03-15"))
                hand("own", "Each shareholder files their own return with their K-1", "", due: day("04-15"))
            }
            hand("q1", "Make the first estimated tax payment for \(next)", "", due: day("04-15"), .reports)
            hand("state", "Check what your state asks for", "An annual report, a franchise tax, a sales tax return: each state has its own dates. Put them in the Info page's compliance calendar so they come up as reminders.", .businessInfo, "section|compliance")
        }
        for row in kept?["own"]?.array ?? [] {
            guard let id = row["id"]?.int, let title = row["title"]?.string else { continue }
            let key = "own-\(id)"
            items.append(PaperworkItem(key: key, title: title, detail: "", due: row["due"]?.string.flatMap { Clock.isRealDay($0) ? $0 : nil }, done: ticked.contains(key), automatic: false, own: true, page: nil, errand: nil))
        }
        // lines that only some people have are on the list but are not reminded of
        let quiet: Set<String> = resource.type == .personal ? ["q4", "q1"] : ["own"]
        for i in items.indices where quiet.contains(items[i].key) { items[i].reminds = false }
        // the dated ones in the order they fall due, then the rest as they were listed
        let dated = items.enumerated().filter { $0.element.due != nil }.sorted { ($0.element.due ?? "", $0.offset) < ($1.element.due ?? "", $1.offset) }.map(\.element)
        return dated + items.filter { $0.due == nil }
    }

    /// Whether the paperwork's dates are also reminders on the Dashboard and the Calendar (they are, until switched off).
    public func paperworkReminds() -> Bool { (try? checkupFile())?["paperwork_reminders"]?.bool ?? true }

    public func setPaperworkReminds(_ on: Bool) throws { try writeCheckup { $0["paperwork_reminders"] = .bool(on) } }

    public func tickPaperwork(year: Int, key: String, on: Bool) throws {
        try writeCheckup { all in
            var paperwork = all["paperwork"]?.object ?? JSONObject()
            var one = paperwork[String(year)]?.object ?? JSONObject()
            var ticked = Set(one["ticked"]?.array?.compactMap(\.string) ?? [])
            if on { ticked.insert(key) } else { ticked.remove(key) }
            one["ticked"] = .array(ticked.sorted().map { .string($0) })
            paperwork[String(year)] = .object(one)
            all["paperwork"] = .object(paperwork)
        }
    }

    public func addPaperwork(year: Int, title: String, due: String?) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { throw FileProblem("Type what has to be done.") }
        if let due, !due.isEmpty, !Clock.isRealDay(due) { throw FileProblem("\"\(due)\" isn't a real date.") }
        try writeCheckup { all in
            var paperwork = all["paperwork"]?.object ?? JSONObject()
            var one = paperwork[String(year)]?.object ?? JSONObject()
            var own = one["own"]?.array ?? []
            let next = max(one["next_own"]?.int ?? 0, own.compactMap { $0["id"]?.int }.max() ?? 0) + 1
            own.append(.object([("id", .int(next)), ("title", .string(String(title.prefix(200)))), ("due", .optional((due ?? "").isEmpty ? nil : due))]))
            one["own"] = .array(own)
            one["next_own"] = .int(next)
            paperwork[String(year)] = .object(one)
            all["paperwork"] = .object(paperwork)
        }
    }

    /// Gives a line of the person's own another date.
    public func movePaperwork(year: Int, key: String, to day: String) throws {
        guard key.hasPrefix("own-"), let id = Int(key.dropFirst(4)), Clock.isRealDay(day) else { throw FileProblem("That line can't be moved.") }
        var found = false
        try writeCheckup { all in
            var paperwork = all["paperwork"]?.object ?? JSONObject()
            var one = paperwork[String(year)]?.object ?? JSONObject()
            one["own"] = .array((one["own"]?.array ?? []).map { row in
                guard row["id"]?.int == id, var changed = row.object else { return row }
                changed["due"] = .string(day)
                found = true
                return .object(changed)
            })
            paperwork[String(year)] = .object(one)
            all["paperwork"] = .object(paperwork)
        }
        if !found { throw FileProblem("That line of the tax paperwork is no longer there.") }
    }

    public func removePaperwork(year: Int, key: String) throws {
        guard key.hasPrefix("own-"), let id = Int(key.dropFirst(4)) else { return }
        try writeCheckup { all in
            var paperwork = all["paperwork"]?.object ?? JSONObject()
            var one = paperwork[String(year)]?.object ?? JSONObject()
            one["own"] = .array((one["own"]?.array ?? []).filter { $0["id"]?.int != id })
            one["ticked"] = .array((one["ticked"]?.array ?? []).filter { $0.string != key })
            paperwork[String(year)] = .object(one)
            all["paperwork"] = .object(paperwork)
        }
    }
}

/// Who of a year's 1099 list is held to need a form. Everyone paid at or above the year's line is on the list,
/// but only someone who did work for the business gets a 1099-NEC: a landlord, a utility, an insurer or a shop
/// does not. The app can't tell them apart by itself; the Info page's Vendors is where the person says so.
/// So: those under Vendors count (and their W-9 is asked for), the others are named for the person to look at.
struct Ten99Need {
    /// paid enough and under Vendors
    var vendors: [Payee]
    /// paid enough and not under Vendors
    var others: [Payee]
    /// under Vendors with no W-9 on file yet
    var chase: [Payee] { vendors.filter { $0.w9 == false } }
    private var line: String

    init(_ list: Ten99) {
        let need = list.payees.filter(\.overThreshold)
        vendors = need.filter { $0.w9 != nil }
        others = need.filter { $0.w9 == nil }
        // ("$2,000", with its commas and without cents: a whole number of dollars)
        var grouped = ""
        for (i, c) in String(list.thresholdCents / 100).reversed().enumerated() { if i > 0, i % 3 == 0 { grouped.append(",") }; grouped.append(c) }
        line = "$" + String(grouped.reversed())
    }

    private var names: String { others.prefix(3).map(\.counterparty).joined(separator: ", ") + (others.count > 3 ? "…" : "") }
    /// " 2 others paid as much are not under Vendors (…): …"; "" when there are none
    var othersWords: String {
        others.isEmpty ? "" : " \(others.count == 1 ? "1 other paid as much is" : "\(others.count) others paid as much are") not under Vendors (\(names)): enter any who did work for you there. A landlord, a utility or a shop gets no 1099-NEC."
    }
    /// the whole sentence for when nobody paid enough is under Vendors
    var noVendorsWords: String {
        "\(others.count == 1 ? "1 payee was" : "\(others.count) payees were") paid \(line) or more (\(names)) and \(others.count == 1 ? "is not" : "none is") under Vendors, so the app can't tell who did work for you. Enter the contractors under Vendors on the Info page, with whether their W-9 is on file. A landlord, a utility or a shop gets no 1099-NEC."
    }
}
