// The estimated-tax worksheet (version 1.1.0): what a year's profit is likely to cost in federal tax, worked
// out the way Form 1040-ES does it, in place of one flat percentage. It is an ESTIMATE to set money aside by,
// not a return and not advice: every figure it uses is named, with the year it is for.
import Foundation

public enum FilingStatus: String, CaseIterable, Identifiable {
    case single, joint, headOfHousehold = "head_of_household"
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .single: return "Single"
        case .joint: return "Married, filing jointly"
        case .headOfHousehold: return "Head of household"
        }
    }
}

/// The federal figures of one tax year that the worksheet needs.
public struct TaxYearFigures: Equatable {
    public var year: Int
    /// the standard deduction for each filing status
    public var standardDeduction: [FilingStatus: Int]
    /// the top of each bracket but the last, with its rate, for each filing status (cents)
    public var brackets: [FilingStatus: [(upTo: Int, rate: Double)]]
    /// the earnings the 12.4% Social Security part of self-employment tax stops at
    public var socialSecurityBase: Int
    /// the taxable income above which the business-income deduction is limited
    public var qbiLimit: [FilingStatus: Int]
    /// the least the business-income deduction is, once the business earned `profit` or more (from 2026 on;
    /// both amounts follow inflation from 2027)
    public var qbiFloor: (profit: Int, deduction: Int) = (100_000, 40_000)
    /// false where a figure of this year was not published when this version was made and an earlier year's stands in
    public var complete: Bool
    public var note: String
    /// the year whose brackets and standard deduction these really are (2026's for an earlier year, 2027's
    /// for a later one): what a row that names "the brackets" has to say
    public var bracketsYear: Int { year <= 2026 ? 2026 : 2027 }

    public static func == (a: TaxYearFigures, b: TaxYearFigures) -> Bool { a.year == b.year && a.complete == b.complete }

    static func dollars(_ d: Int) -> Int { d * 100 }

    /// 2026: Rev. Proc. 2025-32 as amended by the One Big Beautiful Bill Act (brackets and standard deduction
    /// read on several sources in December 2026; the Social Security base and the deduction limits on irs.gov).
    static let y2026 = TaxYearFigures(
        year: 2026,
        standardDeduction: [.single: dollars(16_100), .joint: dollars(32_200), .headOfHousehold: dollars(24_150)],
        brackets: [
            .single: [(dollars(12_400), 0.10), (dollars(50_400), 0.12), (dollars(105_700), 0.22), (dollars(201_775), 0.24), (dollars(256_225), 0.32), (dollars(640_600), 0.35)],
            .joint: [(dollars(24_800), 0.10), (dollars(100_800), 0.12), (dollars(211_400), 0.22), (dollars(403_550), 0.24), (dollars(512_450), 0.32), (dollars(768_700), 0.35)],
            .headOfHousehold: [(dollars(17_700), 0.10), (dollars(67_450), 0.12), (dollars(105_700), 0.22), (dollars(201_750), 0.24), (dollars(256_200), 0.32), (dollars(640_600), 0.35)],
        ],
        socialSecurityBase: dollars(184_500),
        qbiLimit: [.single: dollars(201_750), .joint: dollars(403_500), .headOfHousehold: dollars(201_750)],
        complete: true, note: "")

    /// 2027: Rev. Proc. 2026-35 (the IRS's release IR-2026-133 of November 5, 2026), read in the IRS's own
    /// text on December 26, 2026: section 3.01 for the three rate tables (head of household is its Table 2),
    /// 3.15 for the standard deductions, 3.28 for the business-income deduction's threshold ($416,600 jointly,
    /// $208,300 otherwise) and its least amount ($415 once the business earned $1,030). The Social Security
    /// base is the Social Security Administration's figure for 2027.
    static let y2027 = TaxYearFigures(
        year: 2027,
        standardDeduction: [.single: dollars(16_600), .joint: dollars(33_200), .headOfHousehold: dollars(24_925)],
        brackets: [
            .single: [(dollars(12_800), 0.10), (dollars(52_025), 0.12), (dollars(109_125), 0.22), (dollars(208_325), 0.24), (dollars(264_550), 0.32), (dollars(661_375), 0.35)],
            .joint: [(dollars(25_600), 0.10), (dollars(104_050), 0.12), (dollars(218_250), 0.22), (dollars(416_650), 0.24), (dollars(529_100), 0.32), (dollars(793_650), 0.35)],
            .headOfHousehold: [(dollars(18_250), 0.10), (dollars(69_650), 0.12), (dollars(109_100), 0.22), (dollars(208_300), 0.24), (dollars(264_550), 0.32), (dollars(661_350), 0.35)],
        ],
        socialSecurityBase: dollars(192_300),
        qbiLimit: [.single: dollars(208_300), .joint: dollars(416_600), .headOfHousehold: dollars(208_300)],
        complete: true, note: "")

    private static let with2027Floor: TaxYearFigures = {
        var f = y2027
        f.qbiFloor = (103_000, 41_500)
        return f
    }()

    /// The figures to use for a year, and how far they can be trusted for it.
    public static func of(_ year: Int) -> TaxYearFigures {
        if year == 2026 { return y2026 }
        if year == 2027 { return with2027Floor }
        var f = year < 2026 ? y2026 : with2027Floor
        f.complete = false
        f.note = year < 2026
            ? "This version of the app has the tax figures from 2026 on. For \(year) it uses 2026's, so take the result as a rough guide only."
            : "This version of the app has no tax figures for \(year) yet. It uses the latest it has (2027's), so the result will be a little high."
        f.year = year
        return f
    }

    /// Income tax on a taxable income, by the brackets.
    public func incomeTax(on taxable: Int, _ status: FilingStatus) -> Int {
        var tax = 0.0, floor = 0
        let steps = brackets[status] ?? []
        for step in steps {
            if taxable <= floor { break }
            tax += Double(min(taxable, step.upTo) - floor) * step.rate
            floor = step.upTo
        }
        if taxable > floor { tax += Double(taxable - floor) * 0.37 }
        return tax.nearestWhole
    }
}

/// What the person tells the worksheet (the rest comes from the Ledger).
public struct TaxWorksheetInputs: Equatable {
    public var status: FilingStatus = .single
    /// the household's other taxable income for the year (a spouse's wages, interest): it decides which
    /// bracket the business's profit falls into
    public var otherIncomeCents = 0
    /// last year's total tax, from last year's return: the "safe harbour" the IRS accepts
    public var lastYearTaxCents = 0
    /// whether self-employment tax applies (a sole owner or a partner: yes; an S corporation's profit: no)
    public var selfEmployment = true

    public init() {}
    init(_ json: JSONValue?) {
        status = FilingStatus(rawValue: json?["status"]?.string ?? "") ?? .single
        otherIncomeCents = Cents.from(json?["other_income"]) ?? 0
        lastYearTaxCents = Cents.from(json?["last_year_tax"]) ?? 0
        selfEmployment = json?["self_employment"]?.bool ?? true
    }
    var json: JSONValue {
        .object([("status", .string(status.rawValue)), ("other_income", Cents.json(otherIncomeCents)), ("last_year_tax", Cents.json(lastYearTaxCents)), ("self_employment", .bool(selfEmployment))])
    }
}

/// One estimated payment that was made.
public struct TaxPayment: Identifiable, Equatable {
    public var id: Int
    public var year: Int
    public var paidOn: String
    public var amountCents: Int
    public var notes: String?

    init?(_ row: JSONObject) {
        guard let id = row["payment_id"]?.int, let year = row["tax_year"]?.int, let day = row["paid_on"]?.string else { return nil }
        self.id = id; self.year = year
        paidOn = String(day.prefix(10))
        amountCents = Cents.from(row["amount"]) ?? 0
        notes = row["notes"]?.string
    }
}

/// The worksheet, worked through.
public struct TaxWorksheet: Equatable {
    public var year: Int
    public var figures: TaxYearFigures
    public var inputs: TaxWorksheetInputs
    /// the business's profit for the year so far, from the Ledger (income less expenses less mileage)
    public var profitCents: Int
    public var selfEmploymentTaxCents: Int
    /// half of it comes off income before income tax
    public var halfSelfEmploymentCents: Int
    /// the business-income deduction (20% of the profit left after that half, as far as taxable income allows)
    public var businessDeductionCents: Int
    /// whether income is above the point where that deduction is limited (the worksheet does not work the limit out)
    public var deductionMayBeLimited: Bool
    /// the income tax the profit adds, on top of what the other income alone would cost
    public var incomeTaxCents: Int
    public var totalCents: Int { selfEmploymentTaxCents + incomeTaxCents }
    /// the four dates and what each asks for when the year's total is spread evenly
    public var quarters: [(due: String, amountCents: Int)]
    public var paidCents: Int
    public var stillToPayCents: Int { max(0, totalCents - paidCents) }
    /// last year's tax in four parts: paying this much is enough to owe no penalty, whatever this year brings
    public var safeHarbourQuarterCents: Int

    public static func == (a: TaxWorksheet, b: TaxWorksheet) -> Bool {
        a.year == b.year && a.inputs == b.inputs && a.profitCents == b.profitCents && a.totalCents == b.totalCents && a.paidCents == b.paidCents
    }

    /// The four due dates of a year's estimated payments, moved to the next working day off a weekend.
    public static func dueDates(_ year: Int) -> [String] {
        ["\(year)-04-15", "\(year)-06-15", "\(year)-09-15", "\(year + 1)-01-15"].map(offTheWeekend)
    }
    static func offTheWeekend(_ day: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard var date = f.date(from: day) else { return day }
        while [1, 7].contains(calendar.component(.weekday, from: date)) { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date; if f.string(from: date) == day { break } }
        return f.string(from: date)
    }

    public static func work(year: Int, profit: Int, inputs: TaxWorksheetInputs, paid: Int = 0) -> TaxWorksheet {
        let f = TaxYearFigures.of(year)
        let profit = max(0, profit)
        // self-employment tax: on 92.35% of the profit; 12.4% up to the Social Security base, 2.9% on all of it,
        // and 0.9% more above $200,000 ($250,000 jointly). Nothing is owed under $400 of net earnings.
        var se = 0, half = 0
        if inputs.selfEmployment {
            let net = (Double(profit) * 0.9235).nearestWhole
            if net >= 40_000 {
                let social = (Double(min(net, f.socialSecurityBase)) * 0.124).nearestWhole
                let medicare = (Double(net) * 0.029).nearestWhole
                let line = inputs.status == .joint ? 25_000_000 : 20_000_000
                let extra = (Double(max(0, net - line)) * 0.009).nearestWhole
                se = social + medicare + extra
                half = (social + medicare) / 2
            }
        }
        let standard = f.standardDeduction[inputs.status] ?? 0
        // income before the business-income deduction, with and without the business
        let before = max(0, inputs.otherIncomeCents + profit - half - standard)
        let without = max(0, inputs.otherIncomeCents - standard)
        // the business-income deduction: 20% of the profit left after half the self-employment tax, and never
        // more than 20% of taxable income. From 2026 there is a floor of $400 once the profit reaches $1,000 ($415 and $1,030 for 2027).
        var deduction = min((Double(max(0, profit - half)) * 0.20).nearestWhole, (Double(before) * 0.20).nearestWhole)
        if year >= 2026, profit >= f.qbiFloor.profit { deduction = min(before, max(deduction, f.qbiFloor.deduction)) }
        let limited = before > (f.qbiLimit[inputs.status] ?? Int.max)
        let taxable = max(0, before - deduction)
        let income = max(0, f.incomeTax(on: taxable, inputs.status) - f.incomeTax(on: without, inputs.status))
        let total = se + income
        let each = total / 4
        let dates = dueDates(year)
        let quarters = dates.enumerated().map { (i, day) in (due: day, amountCents: i == 3 ? total - each * 3 : each) }
        return TaxWorksheet(year: year, figures: f, inputs: inputs, profitCents: profit, selfEmploymentTaxCents: se, halfSelfEmploymentCents: half,
                            businessDeductionCents: deduction, deductionMayBeLimited: limited, incomeTaxCents: income, quarters: quarters, paidCents: paid,
                            safeHarbourQuarterCents: inputs.lastYearTaxCents / 4)
    }
}

extension ResourceStore {
    public static let taxPaymentsFile = "Financials/estimated_tax_payments.json"

    /// What was typed into the worksheet for a year (the choices of the year before, until that year has its own).
    public func worksheetInputs(year: Int) -> TaxWorksheetInputs {
        let all = reportSettings()["worksheet"]?.object
        if let own = all?[String(year)] { return TaxWorksheetInputs(own) }
        var carried = TaxWorksheetInputs(all?[String(year - 1)])
        carried.lastYearTaxCents = 0                           // (last year's tax is another figure every year)
        // with nothing typed for either year, whether self-employment tax applies follows the return that
        // was chosen: an S corporation's profit carries none. (The sheet's switch started from the return
        // while its figures did not, and showed two answers; second review, B4.)
        if all?[String(year - 1)] == nil { carried.selfEmployment = taxForm() != .form1120S }
        return carried
    }

    public func setWorksheetInputs(_ inputs: TaxWorksheetInputs, year: Int) throws {
        if inputs.otherIncomeCents < 0 || inputs.lastYearTaxCents < 0 { throw FileProblem("Type the amounts without a minus sign.") }
        var all = reportSettings()["worksheet"]?.object ?? JSONObject()
        all[String(year)] = inputs.json
        try setReportSetting("worksheet", .object(all))
    }

    /// The estimated payments made for a tax year, the earliest first.
    public func taxPayments(year: Int) throws -> [TaxPayment] {
        try rows(ResourceStore.taxPaymentsFile).compactMap { TaxPayment($0) }.filter { $0.year == year }.sorted { $0.paidOn != $1.paidOn ? $0.paidOn < $1.paidOn : $0.id < $1.id }
    }

    @discardableResult
    public func addTaxPayment(year: Int, paidOn: String, amount: Int, notes: String? = nil) throws -> TaxPayment {
        let day = String(paidOn.trimmingCharacters(in: .whitespaces).prefix(10))
        guard Clock.isRealDay(day) else { throw FileProblem("\"\(paidOn)\" isn't a real date.") }
        guard (1900...2999).contains(year) else { throw FileProblem("\(year) is not a year.") }
        if amount <= 0 { throw FileProblem("The amount must be above zero.") }
        var all = try rows(ResourceStore.taxPaymentsFile)
        let row = JSONObject([("payment_id", .int(try newID("estimated_tax_payments", among: all, key: "payment_id"))), ("tax_year", .int(year)), ("paid_on", .string(day)),
                              ("amount", Cents.json(amount)), ("notes", .optional(tidy(notes))), ("created_at", .string(Clock.stamp()))])
        all.append(row)
        try write(all, to: ResourceStore.taxPaymentsFile)
        return TaxPayment(row)!
    }

    public func deleteTaxPayment(id: Int) throws {
        var all = try rows(ResourceStore.taxPaymentsFile)
        all.removeAll { $0["payment_id"]?.int == id }
        try write(all, to: ResourceStore.taxPaymentsFile)
    }

    /// The worksheet for a year, from the Ledger as it stands.
    public func taxWorksheet(year: Int) throws -> TaxWorksheet {
        let summary = Reports.taxSummary(try transactions(), year: year, trips: trips())
        let paid = try taxPayments(year: year).reduce(0) { $0 + $1.amountCents }
        return TaxWorksheet.work(year: year, profit: summary.netCents, inputs: worksheetInputs(year: year), paid: paid)
    }
}

extension ResourceStore {
    /// Whether anything was ever typed into a year's worksheet (until then the switch for self-employment tax
    /// starts from the return that was chosen).
    public func reportHasWorksheet(year: Int) -> Bool { reportSettings()["worksheet"]?.object?[String(year)] != nil }
}
