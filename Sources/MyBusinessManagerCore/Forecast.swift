// The cash-flow forecast: where the Ledger's balance is likely to stand over the next 30, 60 and 90 days, from
// what is already known to be coming (open invoices, unpaid bills, recurring invoices and bills, the recurring
// expenses and renewals of the Info page, the estimated-tax dates) and, if the person says so, a figure for the
// everyday money that has no entry anywhere. It reads; it never writes anything but that one figure.
import Foundation

public struct ForecastItem: Identifiable, Equatable {
    public enum Kind: String, CaseIterable {
        case ledger, invoice, bill, recurringInvoice, recurringBill, expense, renewal, tax
        /// the heading a group of them has
        public var label: String {
            switch self {
            case .ledger: return "Already in the Ledger with a later date"
            case .invoice: return "Invoices customers owe"
            case .bill: return "Bills to pay"
            case .recurringInvoice: return "Recurring invoices still to be made"
            case .recurringBill: return "Recurring bills still to be made"
            case .expense: return "Recurring expenses"
            case .renewal: return "Renewals"
            case .tax: return "Estimated tax"
            }
        }
    }
    public var id: String
    public var kind: Kind
    /// the day the money is expected to move
    public var day: String
    /// plus is money in, minus is money out
    public var cents: Int
    public var title: String
    public var detail: String
    /// where it is kept, to go and look
    public var page: Page?
    public var errand: String?
}

public struct ForecastWindow: Equatable {
    public var days: Int
    public var inCents: Int
    public var outCents: Int
    public var endCents: Int
    /// the lowest the balance gets inside the window, and the day
    public var lowCents: Int
    public var lowDay: String
}

public struct Forecast: Equatable {
    public var today: String
    /// the Ledger's balance today (its opening balance and everything dated up to today)
    public var startCents: Int
    public var items: [ForecastItem]
    /// typed by the person: money in and out each month that has no entry anywhere
    public var otherInCents: Int
    public var otherOutCents: Int
    public static let horizon = 90

    /// "Jan 1" for a day of the files.
    static func words(_ day: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return day }
        return "\(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][p[1] - 1]) \(p[2])"
    }

    /// The balance at the end of each day, from today (day 0) to the horizon, leaving out the items whose id is in `without`.
    public func balances(without: Set<String> = []) -> [(day: String, cents: Int)] {
        var byDay: [String: Int] = [:]
        for item in items where !without.contains(item.id) { byDay[item.day, default: 0] += item.cents }
        // the everyday figure is spread evenly: a month's worth over thirty days
        let daily = Double(otherInCents - otherOutCents) / 30
        var out: [(day: String, cents: Int)] = [], balance = Double(startCents)
        for n in 0...Forecast.horizon {
            guard let day = Aging.day(today, plus: n) else { break }
            if n > 0 { balance += daily }
            balance += Double(byDay[day] ?? 0)
            out.append((day, balance.nearestWhole))
        }
        return out
    }

    /// The figures of the first `days` days.
    public func window(_ days: Int, without: Set<String> = []) -> ForecastWindow {
        let line = balances(without: without)
        let last = min(days, line.count - 1)
        guard last >= 0, let end = Aging.day(today, plus: days) else { return ForecastWindow(days: days, inCents: 0, outCents: 0, endCents: startCents, lowCents: startCents, lowDay: today) }
        let inside = items.filter { !without.contains($0.id) && $0.day <= end }
        let other = Double(days) / 30
        let low = line.prefix(last + 1).min { $0.cents < $1.cents } ?? (today, startCents)
        return ForecastWindow(days: days,
                              inCents: inside.filter { $0.cents > 0 }.reduce(0) { $0 + $1.cents } + (Double(otherInCents) * other).nearestWhole,
                              outCents: inside.filter { $0.cents < 0 }.reduce(0) { $0 - $1.cents } + (Double(otherOutCents) * other).nearestWhole,
                              endCents: line[last].cents, lowCents: low.cents, lowDay: low.day)
    }

    /// The first day the balance is below zero; nil when it never is inside the horizon.
    public func firstDayBelowZero(without: Set<String> = []) -> String? { balances(without: without).first { $0.cents < 0 }?.day }
}

extension ResourceStore {
    /// The everyday money typed into the forecast: (in, out) for a month, in cents.
    public func forecastOther() -> (inCents: Int, outCents: Int) {
        let kept = reportSettings()["forecast"]
        return (max(0, Cents.from(kept?["other_in"]) ?? 0), max(0, Cents.from(kept?["other_out"]) ?? 0))
    }

    public func setForecastOther(inCents: Int, outCents: Int) throws {
        if inCents < 0 || outCents < 0 { throw FileProblem("Type the amounts without a minus sign.") }
        try setReportSetting("forecast", .object([("other_in", Cents.json(inCents)), ("other_out", Cents.json(outCents))]))
    }

    /// What the last three whole months averaged in money out that no bill accounts for: a starting point for
    /// the "everyday money out" figure. Nil when the Ledger has nothing in those months.
    public func usualEverydayOut(today: String = Clock.today()) -> Int? {
        guard let txns = try? transactions(), let bills = try? bills() else { return nil }
        let first = String(today.prefix(7)) + "-01"
        guard let from = Recurring.back(first, months: 3) else { return nil }
        let fromBills = Set(bills.compactMap(\.ledgerTxnID))
        let spent = txns.filter { $0.date >= from && $0.date < first && $0.amountCents < 0 && !fromBills.contains($0.id) }
        return spent.isEmpty ? nil : spent.reduce(0) { $0 - $1.amountCents } / 3
    }

    /// The forecast as things stand. A page that is turned off (`off`) gives nothing.
    public func forecast(today: String = Clock.today(), off: Set<String> = []) throws -> Forecast {
        let txns = try transactions()
        if let problem = booksProblem() { throw FileProblem(problem) }
        guard let end = Aging.day(today, plus: Forecast.horizon) else { throw FileProblem("\"\(today)\" isn't a real date.") }
        var items: [ForecastItem] = []
        let start = openingBalance() + txns.filter { $0.date <= today }.reduce(0) { $0 + $1.amountCents }

        // what is in the Ledger already with a date still to come
        for t in txns where t.date > today && t.date <= end {
            items.append(ForecastItem(id: "ledger-\(t.id)", kind: .ledger, day: t.date, cents: t.amountCents, title: t.counterparty.isEmpty ? t.type : t.counterparty,
                                      detail: t.shownCategory ?? "", page: .ledger, errand: "find|\(t.counterparty)"))
        }

        // invoices that are owed (an estimate and a draft are not): on their due day, or now when that has passed
        let invoicesOn = resource.type != .personal && !off.contains(Page.invoices.rawValue)
        var usualDays = 30
        if invoicesOn {
            let all = try invoices(), paid = try paidByInvoice()
            if let average = Aging.averageDaysToPay(all), average > 0 { usualDays = min(120, average) }
            for invoice in all where invoice.isOwed && invoice.status != "draft" {
                let owed = invoice.totalCents - (paid[invoice.id] ?? 0)
                guard owed > 0 else { continue }
                let due = invoice.dueDate.flatMap { Clock.isRealDay($0) ? $0 : nil }
                let late = (due ?? today) < today
                let day = late ? today : (due ?? today)
                guard day <= end else { continue }
                items.append(ForecastItem(id: "invoice-\(invoice.id)", kind: .invoice, day: day, cents: owed, title: Invoice.firstLine(invoice.customerName),
                                          detail: "Invoice \(invoice.number)" + (late ? ", overdue: counted as coming in now" : (due == nil ? ", no due date: counted as coming in now" : "")),
                                          page: .invoices, errand: nil))
            }
            // the ones the recurring templates will make: paid, as a guess, as slowly as invoices usually are
            for template in try templates(.invoice) where template.active && Clock.isRealDay(template.nextRunDate) {
                for run in ResourceStore.runs(of: template, from: today, to: end) {
                    guard let day = Aging.day(run, plus: usualDays), day <= end else { continue }
                    items.append(ForecastItem(id: "rinvoice-\(template.id)-\(run)", kind: .recurringInvoice, day: day, cents: template.amountCents + template.taxCents, title: Invoice.firstLine(template.name),
                                              detail: "Made on \(Forecast.words(run)), counted \(usualDays) days later: how long invoices usually take to be paid", page: .invoices, errand: nil))
                }
            }
        }

        if !off.contains(Page.bills.rawValue) {
            for bill in try bills() where !bill.isPaid && !bill.isVoid && bill.amountCents > 0 {
                let due = bill.dueDate.flatMap { Clock.isRealDay($0) ? $0 : nil }
                let late = (due ?? today) < today
                let day = late ? today : (due ?? today)
                guard day <= end else { continue }
                items.append(ForecastItem(id: "bill-\(bill.id)", kind: .bill, day: day, cents: -bill.amountCents, title: Invoice.firstLine(bill.vendorName),
                                          detail: (bill.number.map { "Bill \($0)" } ?? "Bill") + (late ? ", past due: counted as going out now" : (due == nil ? ", no due date: counted as going out now" : "")),
                                          page: .bills, errand: nil))
            }
            for template in try templates(.bill) where template.active && Clock.isRealDay(template.nextRunDate) {
                for run in ResourceStore.runs(of: template, from: today, to: end) {
                    items.append(ForecastItem(id: "rbill-\(template.id)-\(run)", kind: .recurringBill, day: run, cents: -template.amountCents, title: Invoice.firstLine(template.name),
                                              detail: "Made on \(Forecast.words(run))", page: .bills, errand: nil))
                }
            }
        }

        // the Info page: recurring expenses (every time they fall inside the horizon), and renewals that carry a price
        if !off.contains(Page.businessInfo.rawValue) {
            // (a section whose GROUP is switched off gives nothing, as with the reminders: a rent that the Info
            // page no longer showed was still counted, with an arrow to a section that was not there;
            // second review, C9)
            func list(_ name: String) -> [JSONObject] {
                guard let section = InfoRegistry.section(name, for: resource.type), !off.contains("bigroup:\(section.groupKey)") else { return [] }
                return (try? rows(section.file)) ?? []
            }
            func money(_ row: JSONObject, _ key: String) -> Int { Cents.from(row[key]) ?? row[key + "_cents"]?.int ?? 0 }
            func text(_ row: JSONObject, _ key: String) -> String { row[key]?.string?.trimmingCharacters(in: .whitespaces) ?? "" }
            for row in list("recurring-expenses") {
                let amount = money(row, "amount")
                var day = String(text(row, "next_due_date").prefix(10))
                guard amount > 0, Clock.isRealDay(day), let id = row["expense_id"]?.int else { continue }
                let frequency: Frequency? = ["weekly": .weekly, "monthly": .monthly, "quarterly": .quarterly, "annual": .yearly, "yearly": .yearly][text(row, "frequency").lowercased()]
                var guardCount = 0
                while day <= end, guardCount < 200 {
                    guardCount += 1
                    if day >= today {
                        items.append(ForecastItem(id: "expense-\(id)-\(day)", kind: .expense, day: day, cents: -amount, title: text(row, "label"), detail: text(row, "frequency").capitalized,
                                                  page: .businessInfo, errand: "section|recurring-expenses"))
                    }
                    guard let frequency else { break }
                    let next = Recurring.advance(day, frequency)
                    if next <= day { break }
                    day = next
                }
            }
            let renewals: [(section: String, pk: String, name: String, price: String, day: String)] = [
                ("insurance", "policy_id", "carrier", "premium", "renewal_date"), ("software", "sw_id", "product", "cost", "renewal_date"),
                ("licenses", "license_id", "license_type", "renewal_cost", "expires_date"), ("memberships", "membership_id", "name", "cost", "renewal_date"),
            ]
            for r in renewals {
                for row in list(r.section) {
                    let amount = money(row, r.price), day = String(text(row, r.day).prefix(10))
                    guard amount > 0, Clock.isRealDay(day), day >= today, day <= end else { continue }
                    let id = row[r.pk]?.int ?? row.pairs.first(where: { $0.0.hasSuffix("_id") })?.1.int ?? 0
                    let name = [text(row, r.name), text(row, "name"), text(row, "title"), text(row, "label")].first { !$0.isEmpty } ?? r.section.capitalized
                    items.append(ForecastItem(id: "renewal-\(r.section)-\(id)", kind: .renewal, day: day, cents: -amount, title: name,
                                              detail: InfoRegistry.section(r.section, for: resource.type)?.label ?? "", page: .businessInfo, errand: "section|\(r.section)"))
                }
            }
        }

        // estimated tax: the worksheet's dates, once the worksheet has been used for that year
        if resource.type != .personal, !off.contains(Page.reports.rawValue) {
            let thisYear = Int(today.prefix(4)) ?? 0
            for year in [thisYear - 1, thisYear] where reportHasWorksheet(year: year) {
                guard let sheet = try? taxWorksheet(year: year), sheet.totalCents > 0 else { continue }
                var left = sheet.stillToPayCents
                // what was paid is taken off the earliest dates first
                var covered = sheet.paidCents
                for quarter in sheet.quarters {
                    let asked = max(0, quarter.amountCents - covered)
                    covered = max(0, covered - quarter.amountCents)
                    guard asked > 0, left > 0 else { continue }
                    let amount = min(asked, left)
                    left -= amount
                    guard quarter.due >= today, quarter.due <= end else { continue }
                    items.append(ForecastItem(id: "tax-\(year)-\(quarter.due)", kind: .tax, day: quarter.due, cents: -amount, title: "Estimated tax for \(year)",
                                              detail: "From the worksheet on the Reports page", page: .reports, errand: nil))
                }
            }
        }

        let other = forecastOther()
        return Forecast(today: today, startCents: start, items: items.sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }, otherInCents: other.inCents, otherOutCents: other.outCents)
    }

    /// The days a template will run on from `from` to `to` (both counted), stepping as it steps.
    static func runs(of template: Template, from: String, to: String) -> [String] {
        var out: [String] = [], day = template.nextRunDate
        let anchor = template.anchorDay ?? (Int(day.suffix(2)) ?? 1)
        var count = 0
        while day <= to, count < 400 {
            count += 1
            if day >= from { out.append(day) }
            let next = Recurring.advanceAnchored(day, template.frequency, every: template.intervalCount, anchorDay: anchor)
            if next <= day { break }
            day = next
        }
        return out
    }
}

extension Recurring {
    /// The same day of the month `months` earlier (kept inside a shorter month); nil when `iso` is not a day.
    static func back(_ iso: String, months: Int) -> String? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, Clock.isRealDay(iso) else { return nil }
        let total = p[0] * 12 + (p[1] - 1) - months
        let year = total / 12, month = total % 12 + 1
        var day = p[2]
        while day > 28, !Clock.isRealDay(String(format: "%04d-%02d-%02d", year, month, day)) { day -= 1 }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
