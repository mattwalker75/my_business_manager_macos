// The Tax Tools page: three worksheets an accountant asks about every year.
//   Depreciation   what each thing in the Info page's asset register writes off, year by year
//   Home office    the simplified method beside the regular one
//   Sales tax      what the invoices charged, what was sent on to the state, what is still owed
// They are worksheets to take to an accountant, not a return and not advice: each says what it leaves out.
import Foundation

// MARK: - depreciation

public enum DepreciationMethod: Equatable, Hashable, Identifiable {
    /// nothing chosen yet: it is listed, and writes nothing off until a way is chosen
    case notChosen
    /// never written off (land)
    case none
    /// all of it in the year it was first used (Section 179, or bonus depreciation)
    case firstYear
    /// the IRS's tables for 3, 5, 7, 10 or 15 years, half a year counted in the first
    case macrs(Int)
    /// the same amount every year for so many years, from the month it was first used
    case straightLine(Int)

    public var id: String { raw }
    public static let macrsYears = [3, 5, 7, 10, 15]

    public var raw: String {
        switch self {
        case .notChosen: return ""
        case .none: return "none"
        case .firstYear: return "first_year"
        case .macrs(let years): return "macrs_\(years)"
        case .straightLine(let years): return "straight_\(years)"
        }
    }
    public init(raw: String) {
        let raw = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if raw == "none" { self = .none }
        else if raw == "first_year" { self = .firstYear }
        else if raw.hasPrefix("macrs_"), let years = Int(raw.dropFirst(6)), DepreciationMethod.macrsYears.contains(years) { self = .macrs(years) }
        else if raw.hasPrefix("straight_"), let years = Int(raw.dropFirst(9)), (1...50).contains(years) { self = .straightLine(years) }
        else { self = .notChosen }
    }

    public var label: String {
        switch self {
        case .notChosen: return "Not chosen yet"
        case .none: return "Not written off (land)"
        case .firstYear: return "All in the first year (Section 179 or bonus)"
        case .macrs(3): return "3-year table (small tools)"
        case .macrs(5): return "5-year table (computers, vehicles, office machines)"
        case .macrs(7): return "7-year table (furniture, fixtures, most equipment)"
        case .macrs(10): return "10-year table"
        case .macrs(15): return "15-year table (land improvements)"
        case .macrs(let years): return "\(years)-year table"
        case .straightLine(let years): return "The same every year for \(years) years"
        }
    }
    public var short: String {
        switch self {
        case .notChosen: return "Not chosen"
        case .none: return "Not written off"
        case .firstYear: return "First year"
        case .macrs(let years): return "\(years)-year table"
        case .straightLine(let years): return "Even, \(years) years"
        }
    }

    /// The ways offered in the menu.
    public static let choices: [DepreciationMethod] = [.notChosen, .firstYear, .macrs(5), .macrs(7), .macrs(3), .macrs(10), .macrs(15),
                                                       .straightLine(3), .straightLine(5), .straightLine(7), .straightLine(10), .straightLine(15), .straightLine(27), .straightLine(39), .none]

    /// A guess from what was typed as the asset's "depreciation class" on the Info page ("5-year", "furniture",
    /// "179"); nil when it says nothing the app understands. It is offered, never applied by itself.
    public static func suggested(for typedClass: String) -> DepreciationMethod? {
        let t = typedClass.lowercased()
        if t.isEmpty { return nil }
        if t.contains("179") || t.contains("bonus") || t.contains("expens") { return .firstYear }
        if t.contains("land") && !t.contains("improve") { return DepreciationMethod.none }
        for years in [15, 10, 7, 5, 3] where t.contains("\(years)-y") || t.contains("\(years) y") || t.contains("\(years)y") || t == String(years) { return .macrs(years) }
        if t.contains("furnitur") || t.contains("fixture") || t.contains("equipment") { return .macrs(7) }
        if t.contains("computer") || t.contains("vehicle") || t.contains("car") || t.contains("truck") || t.contains("phone") { return .macrs(5) }
        return nil
    }

    /// The IRS's percentages for each year (half-year convention, Publication 946, table A-1).
    static let tables: [Int: [Double]] = [
        3: [33.33, 44.45, 14.81, 7.41],
        5: [20.00, 32.00, 19.20, 11.52, 11.52, 5.76],
        7: [14.29, 24.49, 17.49, 12.49, 8.93, 8.92, 8.93, 4.46],
        10: [10.00, 18.00, 14.40, 11.52, 9.22, 7.37, 6.55, 6.55, 6.56, 6.55, 3.28],
        15: [5.00, 9.50, 8.55, 7.70, 6.93, 6.23, 5.90, 5.90, 5.91, 5.90, 5.91, 5.90, 5.91, 5.90, 5.91, 2.95],
    ]
}

/// One thing of the asset register with what it writes off.
public struct AssetLine: Identifiable, Equatable {
    public var id: Int
    public var name: String
    /// the day it was bought (taken as the day it was first used)
    public var placed: String?
    public var costCents: Int
    /// how much of its use is for the business, 0 to 100
    public var businessUse: Double
    public var method: DepreciationMethod
    /// the day it was sold, scrapped or taken out of the business; nil while it is in use
    public var disposedOn: String?
    /// what the Info page's "depreciation class" box holds
    public var typedClass: String

    /// what can be written off in all: the cost times the business's share of its use
    public var basisCents: Int { (Double(costCents) * min(100, max(0, businessUse)) / 100).nearestWhole }
    public var placedYear: Int? { placed.flatMap { Clock.isRealDay($0) ? Int($0.prefix(4)) : nil } }

    /// Why nothing can be worked out for it, in words; nil when something can (or when it is not written off).
    public var problem: String? {
        if method == .notChosen { return "choose how it is written off" }
        if method == DepreciationMethod.none { return nil }
        if placedYear == nil { return "no purchase date" }
        if costCents <= 0 { return "no cost" }
        return nil
    }

    /// What it writes off each year, from the first to the last. The parts add up to the basis exactly (the
    /// last year takes what rounding left), unless it was disposed of first.
    public var schedule: [(year: Int, cents: Int)] {
        guard problem == nil, let first = placedYear, let placed else { return [] }
        let basis = basisCents
        var out: [(year: Int, cents: Int)] = []
        // whether the schedule's last year is already only a part of a year (the tables' closing half year;
        // a straight line that began after January)
        var lastIsPart = false
        switch method {
        case .notChosen, .none: return []
        case .firstYear: out = [(first, basis)]
        case .macrs(let years):
            guard let table = DepreciationMethod.tables[years] else { return [] }
            var given = 0
            for (i, percent) in table.enumerated() {
                let amount = i == table.count - 1 ? basis - given : (Double(basis) * percent / 100).nearestWhole
                given += amount
                out.append((first + i, amount))
            }
            lastIsPart = true
        case .straightLine(let years):
            // from the month it was first used (that month counts whole); what the first year did not take, the year after the last does
            let month = min(12, max(1, Int(placed.dropFirst(5).prefix(2)) ?? 1))
            let yearly = Double(basis) / Double(years), part = Double(13 - month) / 12
            var amounts = [yearly * part] + Array(repeating: yearly, count: years - 1)
            if part < 1 { amounts.append(yearly * (1 - part)); lastIsPart = true }
            var given = 0
            for (i, amount) in amounts.enumerated() {
                let cents = i == amounts.count - 1 ? basis - given : min(basis - given, amount.nearestWhole)
                given += cents
                out.append((first + i, cents))
            }
        }
        // Sold or scrapped: half of that year's amount, and nothing after (Publication 946, "Sale or Other
        // Disposition Before the Recovery Period Ends", half-year convention; a guide for the straight line).
        // Two cases are not that rule (second review, C15):
        // - bought and gone in the SAME year: nothing at all. Publication 946 lists "property placed in service
        //   and disposed of in the same year" among what can't be depreciated (read on irs.gov, December 26, 2026).
        //   It was given half of the first year's amount.
        // - gone in the schedule's LAST year, when that year is already only the closing part of a year: it
        //   keeps that amount. The publication has no sentence for this case; it follows from its "a half-year
        //   of depreciation for the first year and the last year" (halved again it was a quarter of a year).
        if let gone = disposedOn.flatMap({ Clock.isRealDay($0) ? Int($0.prefix(4)) : nil }) {
            if gone == first { return [(first, 0)] }
            let last = out.last?.year
            out = out.compactMap { entry in
                if entry.year < gone { return entry }
                if entry.year == gone, method != .firstYear, !(lastIsPart && entry.year == last) { return (entry.year, entry.cents / 2) }
                return entry.year == gone ? entry : nil
            }
        }
        return out.filter { $0.cents != 0 || $0.year == first }
    }

    public func deduction(in year: Int) -> Int { schedule.first { $0.year == year }?.cents ?? 0 }
    public func writtenOff(through year: Int) -> Int { schedule.filter { $0.year <= year }.reduce(0) { $0 + $1.cents } }
    /// what is still to be written off after `year` (nothing once it is gone)
    public func remaining(after year: Int) -> Int { schedule.filter { $0.year > year }.reduce(0) { $0 + $1.cents } }
}

extension ResourceStore {
    /// The asset register of the Info page, as lines of the depreciation schedule; none for a kind of resource
    /// that has no asset register.
    public func assetLines() throws -> [AssetLine] {
        guard let section = InfoRegistry.section("assets", for: resource.type) else { return [] }
        return try rows(section.file).compactMap { row -> AssetLine? in
            guard let id = row[section.pk]?.int else { return nil }
            let day = row["purchase_date"]?.string.map { String($0.prefix(10)) }
            return AssetLine(id: id, name: row["name"]?.string ?? "Asset \(id)", placed: day.flatMap { Clock.isRealDay($0) ? $0 : nil },
                             costCents: Cents.from(row["cost"]) ?? row["cost_cents"]?.int ?? 0,
                             businessUse: min(100, max(0, row["business_use_percent"]?.double.flatMap { $0.isFinite ? $0 : nil } ?? 100)),
                             method: DepreciationMethod(raw: row["depreciation_method"]?.string ?? ""),
                             disposedOn: row["disposed_on"]?.string.flatMap { Clock.isRealDay($0) ? $0 : nil },
                             typedClass: row["depreciation_class"]?.string ?? "")
        }.sorted { ($0.placed ?? "9999", $0.id) < ($1.placed ?? "9999", $1.id) }
    }

    /// Sets how one asset is written off. Its name, date and cost stay on the Info page; only these three are kept here.
    public func setDepreciation(assetID: Int, method: DepreciationMethod, businessUse: Double, disposedOn: String?) throws {
        guard let section = InfoRegistry.section("assets", for: resource.type) else { throw FileProblem("A \(resource.type.noun) has no asset register.") }
        guard businessUse.isFinite, (0...100).contains(businessUse) else { throw FileProblem("The business's share of its use is a number from 0 to 100.") }
        let gone = (disposedOn ?? "").trimmingCharacters(in: .whitespaces)
        if !gone.isEmpty, !Clock.isRealDay(gone) { throw FileProblem("\"\(gone)\" isn't a real date.") }
        var all = try rows(section.file)
        guard let i = all.firstIndex(where: { $0[section.pk]?.int == assetID }) else { throw FileProblem("That asset is no longer in the register.") }
        if !gone.isEmpty, let bought = all[i]["purchase_date"]?.string, gone < String(bought.prefix(10)) { throw FileProblem("It can't have gone before it was bought.") }
        all[i]["depreciation_method"] = .string(method.raw)
        all[i]["business_use_percent"] = businessUse == businessUse.rounded() ? .int(Int(businessUse)) : .double(businessUse)      // (0 to 100: checked above)
        all[i]["disposed_on"] = gone.isEmpty ? .null : .string(gone)
        all[i]["updated_at"] = .string(Clock.stamp())
        try write(all, to: section.file)
    }

    /// The schedule for a year as a spreadsheet: one line for each asset.
    public func depreciationCSV(year: Int) throws -> Data {
        let lines = try assetLines()
        return CSV.data(header: ["asset", "bought", "cost", "business_use_percent", "written_off_as", "written_off_before_\(year)", "deduction_\(year)", "still_to_write_off", "gone_on"],
                        rows: lines.map { a in
                            [a.name, a.placed ?? "", Cents.plain(a.costCents), LineItem.quantityText(min(100, max(0, a.businessUse.isFinite ? a.businessUse : 100))), a.method.short,
                             Cents.plain(a.writtenOff(through: year - 1)), Cents.plain(a.deduction(in: year)), Cents.plain(a.remaining(after: year)), a.disposedOn ?? ""]
                        })
    }
}

// MARK: - home office

public struct HomeOfficeInputs: Equatable {
    /// square feet used only and regularly for the business
    public var officeSqFt = 0.0
    /// square feet of the whole home
    public var homeSqFt = 0.0
    /// months of the year it was used that way
    public var months = 12
    /// the year's cost of each, for the whole home (cents)
    public var rentCents = 0
    public var mortgageInterestCents = 0
    public var propertyTaxCents = 0
    public var insuranceCents = 0
    public var utilitiesCents = 0
    public var repairsCents = 0
    public var otherCents = 0

    public init() {}
    init(_ json: JSONValue?) {
        officeSqFt = max(0, json?["office_sq_ft"]?.double ?? 0)
        homeSqFt = max(0, json?["home_sq_ft"]?.double ?? 0)
        months = min(12, max(0, json?["months"]?.int ?? 12))
        func money(_ key: String) -> Int { max(0, Cents.from(json?[key]) ?? 0) }
        rentCents = money("rent"); mortgageInterestCents = money("mortgage_interest"); propertyTaxCents = money("property_tax")
        insuranceCents = money("insurance"); utilitiesCents = money("utilities"); repairsCents = money("repairs"); otherCents = money("other")
    }
    var json: JSONValue {
        // (never `Int(d)` on what was typed: a figure of twenty digits stopped the app on Save)
        func number(_ d: Double) -> JSONValue { d.isFinite && d == d.rounded() && abs(d) < 1e15 ? .int(Int(d)) : .double(d.isFinite ? d : 0) }
        return .object([("office_sq_ft", number(officeSqFt)), ("home_sq_ft", number(homeSqFt)), ("months", .int(months)),
                        ("rent", Cents.json(rentCents)), ("mortgage_interest", Cents.json(mortgageInterestCents)), ("property_tax", Cents.json(propertyTaxCents)),
                        ("insurance", Cents.json(insuranceCents)), ("utilities", Cents.json(utilitiesCents)), ("repairs", Cents.json(repairsCents)), ("other", Cents.json(otherCents))])
    }
    public var expensesCents: Int { rentCents + mortgageInterestCents + propertyTaxCents + insuranceCents + utilitiesCents + repairsCents + otherCents }
}

public struct HomeOffice: Equatable {
    public static let simplifiedRateCents = 500           // $5 a square foot
    public static let simplifiedMostSqFt = 300.0

    public var inputs: HomeOfficeInputs
    /// the office's share of the home, 0 to 1
    public var share: Double
    /// $5 a square foot, 300 square feet at most, for the months used
    public var simplifiedCents: Int
    /// the office's share of the home's costs, for the months used (without depreciation of the home itself)
    public var regularCents: Int
    public var isFilledIn: Bool { inputs.officeSqFt > 0 }
    /// which of the two is larger
    public var simplifiedIsLarger: Bool { simplifiedCents >= regularCents }

    public static func work(_ inputs: HomeOfficeInputs) -> HomeOffice {
        let part = Double(min(12, max(0, inputs.months))) / 12
        let share = inputs.homeSqFt > 0 ? min(1, inputs.officeSqFt / inputs.homeSqFt) : 0
        let simplified = (min(inputs.officeSqFt, simplifiedMostSqFt) * Double(simplifiedRateCents) * part).nearestWhole
        let regular = (Double(inputs.expensesCents) * share * part).nearestWhole
        return HomeOffice(inputs: inputs, share: share, simplifiedCents: simplified, regularCents: regular)
    }
}

extension ResourceStore {
    /// What was typed for a year (the year before's sizes carry over until that year has its own; its costs do not).
    public func homeOfficeInputs(year: Int) -> HomeOfficeInputs {
        let all = reportSettings()["home_office"]?.object
        if let own = all?[String(year)] { return HomeOfficeInputs(own) }
        let before = HomeOfficeInputs(all?[String(year - 1)])
        var carried = HomeOfficeInputs()
        carried.officeSqFt = before.officeSqFt; carried.homeSqFt = before.homeSqFt
        return carried
    }

    public func setHomeOfficeInputs(_ inputs: HomeOfficeInputs, year: Int) throws {
        guard (1900...2999).contains(year) else { throw FileProblem("\(year) is not a year.") }
        guard inputs.officeSqFt.isFinite, inputs.homeSqFt.isFinite, inputs.officeSqFt >= 0, inputs.homeSqFt >= 0, inputs.officeSqFt <= 10_000_000, inputs.homeSqFt <= 10_000_000 else {
            throw FileProblem("Type the sizes in square feet, as ordinary numbers.")
        }
        if inputs.homeSqFt > 0, inputs.officeSqFt > inputs.homeSqFt { throw FileProblem("The office can't be larger than the whole home.") }
        if !(0...12).contains(inputs.months) { throw FileProblem("Months used is a number from 0 to 12.") }
        var all = reportSettings()["home_office"]?.object ?? JSONObject()
        all[String(year)] = inputs.json
        try setReportSetting("home_office", .object(all))
    }
}

// MARK: - sales tax

public enum SalesTaxEvery: String, CaseIterable, Identifiable {
    case monthly, quarterly, yearly
    public var id: String { rawValue }
    public var label: String { self == .monthly ? "Every month" : (self == .quarterly ? "Every quarter" : "Once a year") }
}

/// One stretch a sales tax return covers.
public struct SalesTaxPeriod: Identifiable, Equatable {
    /// "2026-07", "2026-Q3" or "2026"
    public var key: String
    public var name: String
    public var from: String
    public var to: String
    /// the invoices' amounts before tax, for those that charged tax
    public var taxableSalesCents: Int
    public var taxCents: Int
    public var invoiceCount: Int
    /// the day its return was marked as filed; nil when it was not
    public var filedOn: String?
    public var id: String { key }
}

public struct SalesTax: Equatable {
    public var year: Int
    public var every: SalesTaxEvery
    /// the Ledger category payments to the state are kept under; nil until one is chosen
    public var category: String?
    public var periods: [SalesTaxPeriod]
    /// the year's payments to the state (Ledger transactions in that category)
    public var payments: [Txn]
    public var chargedCents: Int { periods.reduce(0) { $0 + $1.taxCents } }
    public var paidOverCents: Int { payments.reduce(0) { $0 - $1.amountCents } }
    /// everything ever charged less everything ever sent on: what the business is holding for the state
    public var heldCents: Int
}

extension ResourceStore {
    public func salesTaxSettings() -> (every: SalesTaxEvery, category: String?) {
        let kept = reportSettings()["sales_tax"]
        return (SalesTaxEvery(rawValue: kept?["every"]?.string ?? "") ?? .quarterly, kept?["category"]?.string.flatMap { $0.isEmpty ? nil : $0 })
    }

    public func setSalesTax(every: SalesTaxEvery, category: String?) throws {
        var kept = reportSettings()["sales_tax"]?.object ?? JSONObject()
        kept["every"] = .string(every.rawValue)
        kept["category"] = .optional(category.flatMap { $0.isEmpty ? nil : $0 })
        try setReportSetting("sales_tax", .object(kept))
    }

    /// Marks a period's return as filed on a day, or (nil) as not filed.
    public func markSalesTaxFiled(period: String, on day: String?) throws {
        if let day, !Clock.isRealDay(day) { throw FileProblem("\"\(day)\" isn't a real date.") }
        var kept = reportSettings()["sales_tax"]?.object ?? JSONObject()
        var filed = kept["filed"]?.object ?? JSONObject()
        filed[period] = day.map { .string($0) } ?? .null
        kept["filed"] = .object(filed)
        try setReportSetting("sales_tax", .object(kept))
    }

    static func salesTaxSpans(year: Int, every: SalesTaxEvery) -> [(key: String, name: String, from: String, to: String)] {
        func lastDay(_ month: Int) -> String {
            var day = 31
            while day > 28, !Clock.isRealDay(String(format: "%04d-%02d-%02d", year, month, day)) { day -= 1 }
            return String(format: "%04d-%02d-%02d", year, month, day)
        }
        switch every {
        case .yearly: return [("\(year)", "\(year)", "\(year)-01-01", "\(year)-12-31")]
        case .quarterly:
            return (1...4).map { q in ("\(year)-Q\(q)", "Quarter \(q): \(["January to March", "April to June", "July to September", "October to December"][q - 1])", String(format: "%04d-%02d-01", year, q * 3 - 2), lastDay(q * 3)) }
        case .monthly:
            return (1...12).map { m in (String(format: "%04d-%02d", year, m), Checkup.name(of: String(format: "%04d-%02d", year, m)), String(format: "%04d-%02d-01", year, m), lastDay(m)) }
        }
    }

    /// The sales tax of a year: what the invoices dated in each period charged (a void one, an estimate and a
    /// draft charge nothing), what the Ledger says was sent to the state, and what is held in all.
    public func salesTax(year: Int) throws -> SalesTax {
        let settings = salesTaxSettings()
        let filed = reportSettings()["sales_tax"]?["filed"]?.object
        let charged = (resource.type == .personal ? [] : try invoices()).filter { !$0.isVoid && !$0.isEstimate && $0.status != "draft" && $0.taxCents != 0 }
        let periods = ResourceStore.salesTaxSpans(year: year, every: settings.every).map { span -> SalesTaxPeriod in
            let inside = charged.filter { ($0.issueDate ?? "") >= span.from && ($0.issueDate ?? "") <= span.to }
            return SalesTaxPeriod(key: span.key, name: span.name, from: span.from, to: span.to, taxableSalesCents: inside.reduce(0) { $0 + $1.subtotalCents },
                                  taxCents: inside.reduce(0) { $0 + $1.taxCents }, invoiceCount: inside.count, filedOn: filed?[span.key]?.string)
        }
        var payments: [Txn] = [], everPaid = 0
        if let category = settings.category {
            let all = try transactions()
            // a split transaction counts only the part that is in the category
            let parts = all.flatMap(\.pieces).filter { $0.category == category && $0.amountCents < 0 }
            everPaid = parts.reduce(0) { $0 - $1.amountCents }
            payments = parts.filter { $0.year == year }.sorted { $0.date < $1.date }
        }
        return SalesTax(year: year, every: settings.every, category: settings.category, periods: periods, payments: payments,
                        heldCents: charged.reduce(0) { $0 + $1.taxCents } - everPaid)
    }

    public func salesTaxCSV(year: Int) throws -> Data {
        let tax = try salesTax(year: year)
        return CSV.data(header: ["period", "from", "to", "invoices", "taxable_sales", "tax_charged", "return_filed_on"],
                        rows: tax.periods.map { [$0.name, $0.from, $0.to, String($0.invoiceCount), Cents.plain($0.taxableSalesCents), Cents.plain($0.taxCents), $0.filedOn ?? ""] })
    }
}
