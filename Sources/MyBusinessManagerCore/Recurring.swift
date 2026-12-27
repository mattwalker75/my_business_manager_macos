// Invoices and bills that repeat. A template says who, how much, how often and the next day it is due to run;
// when that day has come the app makes the invoice or bill and moves the day on. Templates are table files with
// the web version's names: Invoices/recurring_invoices.json and Bills/recurring_bills.json.
import Foundation

public enum Frequency: String, CaseIterable, Identifiable {
    case weekly, monthly, quarterly, yearly
    public var id: String { rawValue }
    /// "week", "month", "quarter", "year"
    public var unit: String {
        switch self {
        case .weekly: return "week"
        case .monthly: return "month"
        case .quarterly: return "quarter"
        case .yearly: return "year"
        }
    }
    /// "Every month", "Every 2 weeks"
    public func words(every n: Int) -> String { n <= 1 ? "Every \(unit)" : "Every \(n) \(unit)s" }
}

extension Template {
    /// How many would be made if it ran today: one for each of its days that has come (up to `Recurring.mostAtOnce`).
    public func due(today: String = Clock.today()) -> Int {
        guard Clock.isRealDay(nextRunDate) else { return 0 }
        var day = nextRunDate, count = 0
        let anchor = anchorDay ?? (Int(nextRunDate.suffix(2)) ?? 1)
        while day <= today, count < Recurring.mostAtOnce {
            count += 1
            let next = Recurring.advanceAnchored(day, frequency, every: intervalCount, anchorDay: anchor)
            if next <= day { break }
            day = next
        }
        return count
    }
}

public enum Recurring {
    /// The most invoices or bills one template makes in one go (a template left alone for years doesn't flood the list).
    public static let mostAtOnce = 24

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private static func parts(_ iso: String) -> (y: Int, m: Int, d: Int)? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 && Clock.isRealDay(iso) ? (p[0], p[1], p[2]) : nil
    }

    private static func lastDay(_ year: Int, _ month: Int) -> Int {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)), let range = calendar.range(of: .day, in: .month, for: first) else { return 28 }
        return range.count
    }

    /// The day one step after `iso`. A month-end day is kept inside the shorter month (January 31 → February 28).
    public static func advance(_ iso: String, _ frequency: Frequency, every interval: Int = 1) -> String {
        guard let p = parts(iso) else { return iso }
        let n = max(1, interval)
        if frequency == .weekly {
            guard let from = calendar.date(from: DateComponents(year: p.y, month: p.m, day: p.d)), let to = calendar.date(byAdding: .day, value: 7 * n, to: from) else { return iso }
            let c = calendar.dateComponents([.year, .month, .day], from: to)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
        let months = frequency == .monthly ? n : (frequency == .quarterly ? 3 * n : 12 * n)
        let total = p.m - 1 + months
        let year = p.y + total / 12, month = total % 12 + 1
        return String(format: "%04d-%02d-%02d", year, month, min(p.d, lastDay(year, month)))
    }

    /// The same, but aiming at the day of the month the template started on: one that runs on the 31st goes to
    /// February 28 and then back to March 31, where plain stepping would stay on the 28th for good.
    public static func advanceAnchored(_ iso: String, _ frequency: Frequency, every interval: Int = 1, anchorDay: Int) -> String {
        let next = advance(iso, frequency, every: interval)
        guard frequency != .weekly, let p = parts(next) else { return next }
        return String(format: "%04d-%02d-%02d", p.y, p.m, min(max(1, anchorDay), lastDay(p.y, p.m)))
    }
}

/// A repeating invoice or bill. The two differ only in a few names, so one type holds both.
public struct Template: Identifiable, Equatable {
    public var kind: PaperKind
    public var id: Int
    /// the customer (invoice) or the vendor (bill)
    public var name: String
    /// What the made one's number starts with; the run date follows it (RET-20261201).
    public var numberPrefix: String?
    public var amountCents: Int
    /// invoices only
    public var taxCents: Int
    public var notes: String?
    public var frequency: Frequency
    public var intervalCount: Int
    public var nextRunDate: String
    public var anchorDay: Int?
    public var active: Bool
    public var lastGeneratedAt: String?
    /// the Ledger category of what it makes (not in the web version's files)
    public var category: String?
    public var createdAt: String
    public var updatedAt: String

    static func idKey(_ kind: PaperKind) -> String { kind == .invoice ? "recurring_invoice_id" : "recurring_bill_id" }
    static func file(_ kind: PaperKind) -> String { kind == .invoice ? "Invoices/recurring_invoices.json" : "Bills/recurring_bills.json" }
    static func table(_ kind: PaperKind) -> String { kind == .invoice ? "recurring_invoices" : "recurring_bills" }

    init?(_ row: JSONObject, kind: PaperKind) {
        guard let id = row[Template.idKey(kind)]?.int else { return nil }
        self.kind = kind
        self.id = id
        name = row[kind == .invoice ? "customer_name" : "vendor_name"]?.string ?? ""
        numberPrefix = row[kind == .invoice ? "number_prefix" : "bill_number_prefix"]?.string
        amountCents = Cents.from(row["amount"]) ?? row["amount_cents"]?.int ?? 0
        taxCents = Cents.from(row["tax"]) ?? row["tax_cents"]?.int ?? 0
        notes = row["notes"]?.string
        frequency = Frequency(rawValue: row["frequency"]?.string ?? "") ?? .monthly
        intervalCount = max(1, row["interval_count"]?.int ?? 1)
        nextRunDate = String((row["next_run_date"]?.string ?? "").prefix(10))
        anchorDay = row["anchor_day"]?.int
        active = row["active"]?.bool ?? ((row["active"]?.int ?? 1) != 0)
        lastGeneratedAt = row["last_generated_at"]?.string
        category = row["category"]?.string
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    var row: JSONObject {
        var pairs: [(String, JSONValue)] = [
            (Template.idKey(kind), .int(id)), (kind == .invoice ? "customer_name" : "vendor_name", .string(name)),
            (kind == .invoice ? "number_prefix" : "bill_number_prefix", .optional(numberPrefix)), ("amount", Cents.json(amountCents)),
        ]
        if kind == .invoice { pairs.append(("tax", Cents.json(taxCents))) }
        pairs += [
            ("notes", .optional(notes)), ("frequency", .string(frequency.rawValue)), ("interval_count", .int(intervalCount)), ("next_run_date", .string(nextRunDate)),
            ("anchor_day", anchorDay.map { .int($0) } ?? .null), ("active", .bool(active)), ("last_generated_at", .optional(lastGeneratedAt)),
            ("category", .optional(category)), ("created_at", .string(createdAt)), ("updated_at", .string(updatedAt)),
        ]
        return JSONObject(pairs)
    }
}

extension ResourceStore {
    /// The templates of one kind, the one due soonest first.
    public func templates(_ kind: PaperKind) throws -> [Template] {
        try rows(Template.file(kind)).compactMap { Template($0, kind: kind) }.sorted { $0.nextRunDate != $1.nextRunDate ? $0.nextRunDate < $1.nextRunDate : $0.id < $1.id }
    }

    private func checkedTemplate(name: String, amount: Int, tax: Int, every: Int, nextRun: String, kind: PaperKind) throws -> (name: String, day: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { throw FileProblem(kind == .invoice ? "Say who the invoices are for." : "Say who the bills are from.") }
        if amount <= 0 { throw FileProblem("The amount must be above zero.") }
        if tax < 0 { throw FileProblem("The tax can't be below zero.") }
        if !(1...52).contains(every) { throw FileProblem("\"Every\" must be a whole number from 1 to 52.") }
        let day = String(nextRun.trimmingCharacters(in: .whitespaces).prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("Choose the date of the next run.") }
        return (n, day)
    }

    @discardableResult
    public func createTemplate(_ kind: PaperKind, name: String, amount: Int, tax: Int = 0, frequency: Frequency, every: Int = 1, nextRun: String,
                               numberPrefix: String? = nil, notes: String? = nil, category: String? = nil) throws -> Template {
        let ok = try checkedTemplate(name: name, amount: amount, tax: tax, every: every, nextRun: nextRun, kind: kind)
        var rows = try self.rows(Template.file(kind))
        let stamp = Clock.stamp()
        var t = Template(JSONObject([(Template.idKey(kind), .int(try newID(Template.table(kind), among: rows, key: Template.idKey(kind))))]), kind: kind)!
        t.name = ok.name
        t.numberPrefix = tidy(numberPrefix)
        t.amountCents = amount
        t.taxCents = kind == .invoice ? tax : 0
        t.notes = tidy(notes)
        t.category = tidy(category)
        t.frequency = frequency
        t.intervalCount = every
        t.nextRunDate = ok.day
        t.anchorDay = Int(ok.day.suffix(2)) ?? 1
        t.active = true
        t.createdAt = stamp
        t.updatedAt = stamp
        rows.append(t.row)
        try write(rows, to: Template.file(kind))
        return t
    }

    /// Writes a changed template back. A new next-run day also becomes the day of the month it aims at.
    @discardableResult
    public func updateTemplate(_ changed: Template) throws -> Template {
        let ok = try checkedTemplate(name: changed.name, amount: changed.amountCents, tax: changed.taxCents, every: changed.intervalCount, nextRun: changed.nextRunDate, kind: changed.kind)
        var rows = try self.rows(Template.file(changed.kind))
        guard let i = rows.firstIndex(where: { $0[Template.idKey(changed.kind)]?.int == changed.id }), let old = Template(rows[i], kind: changed.kind) else {
            throw FileProblem("That template is no longer there.")
        }
        var t = changed
        t.name = ok.name
        t.numberPrefix = tidy(changed.numberPrefix)
        t.notes = tidy(changed.notes)
        t.nextRunDate = ok.day
        if ok.day != old.nextRunDate || t.anchorDay == nil { t.anchorDay = Int(ok.day.suffix(2)) ?? 1 }
        t.createdAt = old.createdAt
        t.updatedAt = Clock.stamp()
        rows[i] = t.row.over(rows[i])
        try write(rows, to: Template.file(changed.kind))
        return t
    }

    /// Pauses a template or sets it going again.
    @discardableResult
    public func setTemplate(_ kind: PaperKind, id: Int, active: Bool) throws -> Template {
        guard var t = try templates(kind).first(where: { $0.id == id }) else { throw FileProblem("That template is no longer there.") }
        t.active = active
        return try updateTemplate(t)
    }

    /// Removes a template. What it already made stays.
    public func deleteTemplate(_ kind: PaperKind, id: Int) throws {
        let rows = try self.rows(Template.file(kind))
        guard rows.contains(where: { $0[Template.idKey(kind)]?.int == id }) else { return }
        try write(rows.filter { $0[Template.idKey(kind)]?.int != id }, to: Template.file(kind))
    }

    /// A number no invoice has yet: the prefix (or INV-) and the run date, then -2, -3 … when taken.
    private func freeInvoiceNumber(prefix: String?, runDate: String) throws -> String {
        let taken = Set(try rows(ResourceStore.invoicesFile).compactMap { $0["invoice_number"]?.string })
        let base = "\(prefix ?? "INV-")\(runDate.replacingOccurrences(of: "-", with: ""))"
        if !taken.contains(base) { return base }
        for n in 2..<1000 where !taken.contains("\(base)-\(n)") { return "\(base)-\(n)" }
        return "\(base)-\(Int(Date().timeIntervalSince1970))"
    }

    /// Makes every invoice and bill whose template's day has come (one for each run that was missed, up to
    /// `Recurring.mostAtOnce` per template) and moves each template's day on. A template that can't be run is
    /// left as it is and the others still run. Gives back how many of each were made.
    /// `problems` says, in plain words, what could not be run: a templates file that can't be read (the other
    /// kind still runs), a template whose day is not a day, a template that failed. Nothing fails in silence.
    @discardableResult
    public func generateDue(today: String = Clock.today()) throws -> (invoices: Int, bills: Int, problems: [String]) {
        var made = (invoices: 0, bills: 0, problems: [String]())
        for kind in [PaperKind.invoice, .bill] {
            guard FileManager.default.fileExists(atPath: url(Template.file(kind)).path) else { continue }
            let all: [Template]
            do { all = try templates(kind) } catch {
                made.problems.append("The recurring \(kind.rawValue)s of \(resource.name) could not be read, so none was made: \(error)")
                continue
            }
            for template in all where template.active && !Clock.isRealDay(template.nextRunDate) {
                made.problems.append("The recurring \(kind.rawValue) for \(template.name) in \(resource.name) has a next day that is not a day (\"\(template.nextRunDate)\"), so it never runs. Set its day again.")
            }
            for template in all where template.active && template.nextRunDate <= today && Clock.isRealDay(template.nextRunDate) {
                var t = template
                let anchor = t.anchorDay ?? (Int(t.nextRunDate.suffix(2)) ?? 1)
                var runs = 0
                do {
                    while t.nextRunDate <= today, runs < Recurring.mostAtOnce {
                        if kind == .invoice {
                            try createInvoice(number: try freeInvoiceNumber(prefix: t.numberPrefix, runDate: t.nextRunDate), customer: t.name, issueDate: t.nextRunDate,
                                              amount: t.amountCents, tax: t.taxCents, notes: t.notes, category: t.category)
                            made.invoices += 1
                        } else {
                            try createBill(vendor: t.name, number: t.numberPrefix.map { "\($0)\(t.nextRunDate.replacingOccurrences(of: "-", with: ""))" },
                                           receivedDate: t.nextRunDate, dueDate: t.nextRunDate, amount: t.amountCents, notes: t.notes, category: t.category)
                            made.bills += 1
                        }
                        runs += 1
                        // written after every one, so a failure further on never makes the same one twice
                        t.nextRunDate = Recurring.advanceAnchored(t.nextRunDate, t.frequency, every: t.intervalCount, anchorDay: anchor)
                        t.anchorDay = anchor
                        t.lastGeneratedAt = Clock.stamp()
                        var rows = try self.rows(Template.file(kind))
                        guard let i = rows.firstIndex(where: { $0[Template.idKey(kind)]?.int == t.id }) else { break }
                        t.updatedAt = Clock.stamp()
                        rows[i] = t.row.over(rows[i])
                        try write(rows, to: Template.file(kind))
                    }
                } catch {
                    made.problems.append("The recurring \(kind.rawValue) for \(template.name) in \(resource.name) stopped after \(runs): \(error)")
                    continue
                }
            }
        }
        return made
    }
}
