// The ledger: every bit of money in and out. Financials/transactions.json is the list (it gives each transaction
// the number that invoices, bills and payments point at). Financials/<year>/transactions.csv is written from it
// each time that year changes, exactly as the web version wrote it, for a spreadsheet or an accountant. Receipts
// are files in Financials/<year>/receipts/<month>/<day>/<Counterparty>_<number>/.
import Foundation

/// The kinds of transaction. Money in is kept as a plus amount, money out as a minus.
public struct LedgerType: Equatable, Identifiable {
    public let key: String
    /// +1: money in. -1: money out.
    public let sign: Int
    /// Only these count as income (an owner putting money in is not income).
    public let isIncomeForTax: Bool
    public var id: String { key }
    public var label: String { key }

    public static let income = LedgerType(key: "Income", sign: 1, isIncomeForTax: true)
    public static let expense = LedgerType(key: "Expense", sign: -1, isIncomeForTax: false)
    public static let capital = LedgerType(key: "Capital Contribution", sign: 1, isIncomeForTax: false)
    public static let all = [income, expense, capital]
    public static func named(_ key: String) -> LedgerType? { all.first { $0.key == key } }
}

public struct Txn: Identifiable, Equatable {
    public var id: Int
    /// YYYY-MM-DD
    public var date: String
    public var year: Int
    public var type: String
    public var category: String?
    public var counterparty: String
    /// in cents; plus is money in, minus is money out
    public var amountCents: Int
    public var notes: String?
    /// where its receipts are, inside Financials/<year>/
    public var receiptsDir: String?
    /// For one that came from a statement: the bank's own words for it, kept so that the next statement is
    /// recognised whatever the transaction is called here; and the bank's own number for it, when the file had one.
    public var bankDescription: String?
    public var bankRef: String?
    /// One payment divided over several categories (a store receipt that is part supplies and part something
    /// else; a loan payment that is part interest). Empty for an ordinary transaction. The parts add up to the
    /// amount, each with the transaction's own sign, and the transaction then has no category of its own.
    public var splits: [TxnSplit] = []
    public var createdAt: String
    public var updatedAt: String

    /// What the lists show as its category: the category, or how many parts it is split into.
    public var shownCategory: String? { splits.isEmpty ? category : "Split in \(splits.count)" }
    /// Every category it touches (one, or one for each part).
    public var categories: [String] { splits.isEmpty ? [category ?? ""] : splits.map { $0.category ?? "" } }

    /// What of it is filed under one category: all of it, or for a split only the parts under that category
    /// (nil = every category). A list narrowed to a category adds up with this, so that it comes to the figure
    /// a report shows for the category (a split of $100 with $60 under Travel counted as $100 of Travel;
    /// second review, B18).
    public func amount(under category: String?) -> Int {
        guard let category, !splits.isEmpty else { return amountCents }
        return splits.filter { ($0.category ?? "") == category }.reduce(0) { $0 + $1.amountCents }
    }

    /// The transaction as the sums by category see it: itself, or one piece for each part.
    public var pieces: [Txn] {
        if splits.isEmpty { return [self] }
        return splits.map { part in
            var piece = self
            piece.splits = []
            piece.category = part.category
            piece.amountCents = part.amountCents
            return piece
        }
    }

    init?(_ row: JSONObject) {
        guard let id = row["txn_id"]?.int, let date = row["txn_date"]?.string else { return nil }
        self.id = id
        self.date = String(date.prefix(10))
        year = row["txn_year"]?.int ?? Int(date.prefix(4)) ?? 0
        type = row["txn_type"]?.string ?? LedgerType.expense.key
        category = row["category"]?.string
        counterparty = row["counterparty"]?.string ?? ""
        amountCents = Cents.from(row["amount"]) ?? row["amount_cents"]?.int ?? 0
        notes = row["notes"]?.string
        // (an empty name is no folder: read as one, it is the whole year's folder, and deleting the transaction
        // would take every receipt of the year to the Trash)
        receiptsDir = row["receipts_dir"]?.string.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty || $0.contains("..") ? nil : $0 }
        bankDescription = row["bank_description"]?.string
        bankRef = row["bank_ref"]?.string
        let parts = (row["splits"]?.array ?? []).compactMap { TxnSplit($0) }
        // (parts that do not add up to the amount are not trusted: the transaction is then read as a whole)
        if parts.count >= 2, parts.reduce(0, { $0 + $1.amountCents }) == amountCents { splits = parts }
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    var row: JSONObject {
        var out = JSONObject([
            ("txn_id", .int(id)), ("txn_date", .string(date)), ("txn_year", .int(year)), ("txn_type", .string(type)), ("category", .optional(category)),
            ("counterparty", .string(counterparty)), ("amount", Cents.json(amountCents)), ("notes", .optional(notes)), ("receipts_dir", .optional(receiptsDir)),
            ("bank_description", .optional(bankDescription)), ("bank_ref", .optional(bankRef)),
        ])
        // (a key of its own only when there are parts; null when they were taken away, so that laid over the
        // row that was in the file the old parts do not stay)
        out["splits"] = splits.isEmpty ? .null : .array(splits.map(\.json))
        out["created_at"] = .string(createdAt)
        out["updated_at"] = .string(updatedAt)
        return out
    }

    /// One line that says which transaction this is, for the change history and for questions.
    public var summary: String {
        let amount = (amountCents < 0 ? "−$" : "$") + Cents.plain(abs(amountCents))
        return "\(counterparty), \(amount) on \(date)" + ((shownCategory ?? "").isEmpty ? "" : " (\(shownCategory!))")
    }
}

/// One part of a transaction that is split over categories.
public struct TxnSplit: Equatable {
    public var category: String?
    /// in cents, with the sign of the transaction it is part of
    public var amountCents: Int
    public var notes: String?

    public init(category: String?, amountCents: Int, notes: String? = nil) {
        self.category = category; self.amountCents = amountCents; self.notes = notes
    }
    init?(_ json: JSONValue) {
        guard let amount = Cents.from(json["amount"]) else { return nil }
        category = json["category"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        amountCents = amount
        notes = json["notes"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    }
    var json: JSONValue { .object([("category", .optional(category)), ("amount", Cents.json(amountCents)), ("notes", .optional(notes))]) }
}

/// Money. In memory it is whole cents; in the files it is dollars ("amount": 12.34), as the web version wrote it.
extension Double {
    /// The nearest whole number of a figure worked out with decimals (a quantity times a price, a rate times an
    /// amount). What no whole number can hold becomes the largest amount there is (`Cents.most`), and what is
    /// not a number becomes 0: a figure may be absurd, but working it out never stops the app.
    public var nearestWhole: Int {
        guard !isNaN else { return 0 }
        let r = rounded(), most = Double(Cents.most)
        return r >= most ? Cents.most : (r <= -most ? -Cents.most : Int(r))
    }
}

public enum Cents {
    public static func json(_ cents: Int) -> JSONValue { cents % 100 == 0 ? .int(cents / 100) : .double(Double(cents) / 100) }
    public static func from(_ value: JSONValue?) -> Int? { value?.double.flatMap(whole) }

    /// The most cents an amount can be: ten trillion dollars. Anything beyond is a slip of the keyboard or a
    /// broken file, and is refused rather than read: a number too large for the Mac to hold as a whole number
    /// would stop the app on the spot (it did: twenty digits typed into an amount box).
    public static let most = 1_000_000_000_000_000

    /// Dollars as whole cents; nil for what is not a number or is beyond `most`. A figure with three decimals
    /// is rounded on its thousandths first: the Mac holds 1.005 as 1.00499…, and one step of rounding made
    /// that $1.00 where a half goes up to $1.01.
    public static func whole(_ dollars: Double) -> Int? {
        guard dollars.isFinite else { return nil }
        // From the digits of the shortest way to write the number, as a typed amount is read (`parse`): the
        // third decimal alone decides. Rounding on the thousandths and then on the cents was two steps, and
        // 12.3449 went 12.345 → $12.35 where the nearest cent is $12.34 (second review, B11).
        // (Beyond 1e11 a decimal number has no thousandths left, and a very small one is written with an "e".)
        let digits = "\(abs(dollars))"
        if abs(dollars) < 1e11, !digits.contains("e"), let cents = parse(digits) { return dollars < 0 ? -cents : cents }
        let cents = (dollars * 100).rounded()
        guard cents.isFinite, abs(cents) < Double(most) else { return nil }
        return Int(cents)
    }

    /// "1,234.56", "$45", "(45.00)", "12.34-", "12.34 DR" → cents; nil when it is not an amount. Brackets, a minus
    /// in front or behind, and DR mean money out. The cents are worked out from the digits as they were typed,
    /// never from a decimal number: more than two decimals are rounded, a half going up ("1.005" is $1.01).
    public static func parse(_ raw: String) -> Int? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.isEmpty { return nil }
        var negative = false
        if s.hasSuffix("DR") { negative = true; s = String(s.dropLast(2)) } else if s.hasSuffix("CR") { s = String(s.dropLast(2)) }
        s = s.filter { !"$£€, \t".contains($0) }
        if s.hasPrefix("("), s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        if s.hasPrefix("-") { negative = true; s = String(s.dropFirst()) } else if s.hasSuffix("-") { negative = true; s = String(s.dropLast()) }
        if s.hasPrefix("+") { s = String(s.dropFirst()) }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, !s.isEmpty, s != ".", parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        // the dollars: at most what `most` allows (the leading zeros of "000012" are not digits of the amount)
        let dollars = String(parts[0].drop { $0 == "0" })
        guard dollars.count <= 14, let whole = dollars.isEmpty ? 0 : Int(dollars) else { return nil }
        let decimals = parts.count == 2 ? Array(parts[1]) : []
        func digit(_ i: Int) -> Int { decimals.indices.contains(i) ? decimals[i].wholeNumberValue ?? 0 : 0 }
        let cents = whole * 100 + digit(0) * 10 + digit(1) + (digit(2) >= 5 ? 1 : 0)
        guard cents < most else { return nil }
        return negative ? -cents : cents
    }

    /// "1234.56" for a file: two places, a point, no commas.
    public static func plain(_ cents: Int) -> String {
        let a = abs(cents)
        return (cents < 0 ? "-" : "") + "\(a / 100)." + String(format: "%02d", a % 100)
    }
}

extension CategoryKind {
    public static let ledger = CategoryKind(file: "Financials/categories.json", table: "ledger_categories", defaults: [
        "Advertising", "Bank & merchant fees", "Contract labor", "Equipment", "Insurance", "Legal & professional", "Meals", "Office supplies", "Rent & lease",
        "Software & subscriptions", "Taxes & licenses", "Travel", "Utilities", "Vehicle", "Sales revenue", "Service revenue",
    ])
}

public struct Receipt: Identifiable, Equatable {
    public var name: String
    public var bytes: Int
    public var url: URL
    public var id: String { name }
}

extension ResourceStore {
    public static let ledgerFile = "Financials/transactions.json"

    /// Every transaction, the latest first.
    public func transactions() throws -> [Txn] {
        try rows(ResourceStore.ledgerFile).compactMap { Txn($0) }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }
    }

    /// The sum of everything ever recorded.
    public func balance() throws -> Int { try transactions().reduce(0) { $0 + $1.amountCents } }

    /// What a transaction is checked against before it is kept.
    private func checked(date: String, type: String, counterparty: String, amount: Int) throws -> (date: String, year: Int, type: LedgerType, party: String) {
        let day = String(date.trimmingCharacters(in: .whitespaces).prefix(10))
        guard Clock.isRealDay(day), let year = Int(day.prefix(4)) else { throw FileProblem("\"\(date)\" isn't a real date.") }
        guard let kind = LedgerType.named(type) else { throw FileProblem("\"\(type)\" is not a kind of transaction.") }
        let party = counterparty.trimmingCharacters(in: .whitespacesAndNewlines)
        if party.isEmpty { throw FileProblem("Say who the money went to or came from.") }
        if amount <= 0 { throw FileProblem("The amount must be above zero.") }
        return (day, year, kind, party)
    }

    /// How many transactions already have this day, amount and counterparty (a likely double entry).
    public func possibleDuplicates(date: String, type: String, counterparty: String, amount: Int) throws -> Int {
        guard let kind = LedgerType.named(type) else { return 0 }
        let signed = abs(amount) * kind.sign, party = counterparty.trimmingCharacters(in: .whitespaces).lowercased()
        return try transactions().filter { $0.date == String(date.prefix(10)) && $0.amountCents == signed && $0.counterparty.lowercased() == party }.count
    }

    /// Records a transaction. `amount` is typed as a plain amount above zero; its kind says whether it is money in or out.
    @discardableResult
    /// `parts` divides it over categories (each a plain amount above zero; they must add up to `amount`).
    public func addTransaction(date: String, type: String, counterparty: String, amount: Int, category: String? = nil, notes: String? = nil, refreshCSV: Bool = true,
                               bankDescription: String? = nil, bankRef: String? = nil, parts: [TxnSplit] = []) throws -> Txn {
        var rows = try self.rows(ResourceStore.ledgerFile)
        // (the parts are looked at before `appended` takes a number and makes the receipts folder: parts that
        // did not add up left an empty folder and used up a number at every press of Add)
        if !parts.isEmpty { _ = try checkedParts(parts, amount: amount, sign: 1) }
        var txn = try appended(to: &rows, date: date, type: type, counterparty: counterparty, amount: amount, category: category, notes: notes, bankDescription: bankDescription, bankRef: bankRef)
        if !parts.isEmpty {
            txn.splits = try checkedParts(parts, amount: amount, sign: txn.amountCents < 0 ? -1 : 1)
            txn.category = nil
            rows[rows.count - 1] = txn.row
        }
        try write(rows, to: ResourceStore.ledgerFile)
        if refreshCSV { try writeYearCSV(txn.year) }
        noteChange("added", txn.summary, txn: txn.id)
        return txn
    }

    /// The parts of a split, checked: two or more, each above zero, adding up to the whole. They are given the
    /// transaction's sign.
    func checkedParts(_ parts: [TxnSplit], amount: Int, sign: Int) throws -> [TxnSplit] {
        if parts.isEmpty { return [] }
        if parts.count < 2 { throw FileProblem("A split has two parts or more. For one category, choose it as the transaction's own.") }
        if parts.contains(where: { $0.amountCents <= 0 }) { throw FileProblem("Each part of a split needs an amount above zero.") }
        let sum = parts.reduce(0) { $0 + $1.amountCents }
        if sum != amount {
            throw FileProblem("The parts add up to $\(Cents.plain(sum)) and the transaction is $\(Cents.plain(amount)): \(sum < amount ? "$\(Cents.plain(amount - sum)) is not in any part yet" : "that is $\(Cents.plain(sum - amount)) too much").")
        }
        return parts.map { TxnSplit(category: $0.category?.trimmingCharacters(in: .whitespaces).isEmpty == false ? $0.category!.trimmingCharacters(in: .whitespaces) : nil,
                                    amountCents: $0.amountCents * sign, notes: $0.notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? $0.notes!.trimmingCharacters(in: .whitespacesAndNewlines) : nil) }
    }

    /// Checks a new transaction, gives it a number and a receipts folder, and puts it at the end of `rows`.
    /// Nothing is written to the ledger file here: the caller writes `rows` once (a statement of a thousand
    /// lines read and wrote the whole file a thousand times).
    private func appended(to rows: inout [JSONObject], date: String, type: String, counterparty: String, amount: Int, category: String?, notes: String?,
                          bankDescription: String?, bankRef: String?) throws -> Txn {
        let ok = try checked(date: date, type: type, counterparty: counterparty, amount: amount)
        try mustBeThere()
        try mustBeUnlocked(ok.date)
        let stamp = Clock.stamp()
        let tidyCategory = category?.trimmingCharacters(in: .whitespaces), tidyNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        // one folder per transaction for its receipts; the four digits keep two on the same day apart
        let parts = ok.date.split(separator: "-")
        var name = String(ok.party.map { "/\\".contains($0) ? "_" : $0 }.prefix(60)).trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name.allSatisfy({ $0 == "." }) { name = "transaction" }
        let base = "receipts/\(parts[1])/\(parts[2])/\((try? Naming.fileOrFolderName(name)) ?? "transaction")_"
        // (drawn again while a folder of that name is there: two transactions with one folder would lose
        // each other's receipts when one of them is deleted)
        var receipts = base + "\(ResourceStore.receiptDigits())"
        var tries = 0
        while FileManager.default.fileExists(atPath: url("Financials/\(ok.year)/\(receipts)").path) {
            tries += 1
            receipts = base + (tries < 50 ? "\(ResourceStore.receiptDigits())" : "\(ResourceStore.receiptDigits())_\(tries)")
        }
        try FileManager.default.createDirectory(at: url("Financials/\(ok.year)/\(receipts)"), withIntermediateDirectories: true)
        var txn = Txn(JSONObject([("txn_id", .int(try newID("ledger_transactions", among: rows, key: "txn_id"))), ("txn_date", .string(ok.date))]))!
        txn.year = ok.year
        txn.type = ok.type.key
        txn.category = tidyCategory?.isEmpty == false ? tidyCategory : nil
        txn.counterparty = ok.party
        txn.amountCents = amount * ok.type.sign
        txn.notes = tidyNotes?.isEmpty == false ? tidyNotes : nil
        txn.receiptsDir = receipts
        txn.bankDescription = bankDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
        txn.bankRef = bankRef
        txn.createdAt = stamp
        txn.updatedAt = stamp
        rows.append(txn.row)
        return txn
    }

    /// The four digits at the end of a receipts folder's name (tests fix them, to meet the same ones twice).
    nonisolated(unsafe) static var receiptDigits: () -> Int = { Int.random(in: 1000...9999) }

    /// Changes a transaction. When its year changes, its receipts move to the new year's folder.
    @discardableResult
    /// `parts`: nil leaves a split as it is (when the amount is the same), [] takes it away, two or more set it.
    public func updateTransaction(id: Int, date: String, type: String, counterparty: String, amount: Int, category: String?, notes: String?, parts: [TxnSplit]? = nil) throws -> Txn {
        var rows = try self.rows(ResourceStore.ledgerFile)
        guard let i = rows.firstIndex(where: { $0["txn_id"]?.int == id }), var txn = Txn(rows[i]) else { throw FileProblem("That transaction is no longer there.") }
        let was = txn
        try mustBeUnlocked(was.date)
        // A kind the app does not have (one brought over from elsewhere, "Owner Draw" say) may be KEPT: the
        // transaction can then be changed in every other way, and stays money in or money out as it was. It
        // could not be saved at all, because its own kind "is not a kind of transaction".
        let keepsItsKind = LedgerType.named(type) == nil && type == txn.type
        let ok = try checked(date: date, type: keepsItsKind ? (txn.amountCents < 0 ? LedgerType.expense.key : LedgerType.income.key) : type, counterparty: counterparty, amount: amount)
        try mustBeUnlocked(ok.date)
        let oldYear = txn.year
        let tidyCategory = category?.trimmingCharacters(in: .whitespaces), tidyNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        txn.date = ok.date
        txn.year = ok.year
        if !keepsItsKind { txn.type = ok.type.key }
        txn.counterparty = ok.party
        txn.amountCents = amount * ok.type.sign
        txn.category = tidyCategory?.isEmpty == false ? tidyCategory : nil
        txn.notes = tidyNotes?.isEmpty == false ? tidyNotes : nil
        if let parts {
            txn.splits = try checkedParts(parts, amount: amount, sign: ok.type.sign)
        } else if !txn.splits.isEmpty {
            // left as they are: only while they still add up, and with the sign the transaction has now
            if abs(was.amountCents) == amount { txn.splits = txn.splits.map { TxnSplit(category: $0.category, amountCents: abs($0.amountCents) * ok.type.sign, notes: $0.notes) } }
            else { throw FileProblem("This transaction is split over categories, and its parts add up to the old amount. Change the parts with the amount.") }
        }
        if !txn.splits.isEmpty { txn.category = nil }
        txn.updatedAt = Clock.stamp()
        if oldYear != ok.year, let dir = txn.receiptsDir {
            let from = url("Financials/\(oldYear)/\(dir)"), to = url("Financials/\(ok.year)/\(dir)")
            if FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) {
                try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                if (try? FileManager.default.moveItem(at: from, to: to)) != nil { data.journal.moved(from: from, to: to, resource: resource.id, path: nil) }
            }
        }
        rows[i] = txn.row.over(rows[i])
        if txn.splits.isEmpty { rows[i]["splits"] = nil }
        try write(rows, to: ResourceStore.ledgerFile)
        if oldYear != ok.year { try writeYearCSV(oldYear) }
        try writeYearCSV(ok.year)
        if was.summary != txn.summary || was.notes != txn.notes || was.type != txn.type || was.splits != txn.splits { noteChange("changed", txn.summary, txn: txn.id, before: was.summary) }
        return txn
    }

    /// Removes a transaction. Its receipts go to the Trash.
    public func deleteTransaction(id: Int) throws {
        var rows = try self.rows(ResourceStore.ledgerFile)
        guard let i = rows.firstIndex(where: { $0["txn_id"]?.int == id }), let txn = Txn(rows[i]) else { return }
        try mustBeUnlocked(txn.date)
        rows.remove(at: i)
        if let dir = txn.receiptsDir {
            let folder = url("Financials/\(txn.year)/\(dir)")
            let holds = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { !$0.hasPrefix(".") }
            if holds { try trash(folder) } else { try? FileManager.default.removeItem(at: folder) }
        }
        try write(rows, to: ResourceStore.ledgerFile)
        try writeYearCSV(txn.year)
        noteChange("deleted", txn.summary, txn: txn.id)
    }

    // MARK: the year's CSV

    /// Writes Financials/<year>/transactions.csv from the list: date, year, type, category, counterparty, amount,
    /// notes, receipts_dir — the latest first, as the web version wrote it.
    public func writeYearCSV(_ year: Int) throws {
        let rows = try transactions().filter { $0.year == year }
        let lines = rows.map { t in
            [t.date, String(t.year), CSV.field(t.type), CSV.field(ResourceStore.categoryCell(t)), CSV.field(t.counterparty), Cents.plain(t.amountCents), CSV.field(t.notes ?? ""), CSV.field(t.receiptsDir ?? "")].joined(separator: ",")
        }
        let text = (["date,year,type,category,counterparty,amount,notes,receipts_dir"] + lines).joined(separator: "\n") + "\n"
        try put(Data(text.utf8), to: url("Financials/\(year)/transactions.csv"))
    }

    /// The transactions given, as a .csv to hand to someone: date, type, category, counterparty, amount, notes.
    public func ledgerCSV(_ txns: [Txn]) -> Data {
        CSV.data(header: ["date", "type", "category", "counterparty", "amount", "notes"],
                 rows: txns.map { [$0.date, $0.type, ResourceStore.categoryCell($0), $0.counterparty, Cents.plain($0.amountCents), $0.notes ?? ""] })
    }

    /// The category column of a .csv: the category, or for a split every part with its amount.
    static func categoryCell(_ t: Txn) -> String {
        t.splits.isEmpty ? (t.category ?? "") : "Split: " + t.splits.map { "\($0.category ?? "Uncategorized") \(Cents.plain(abs($0.amountCents)))" }.joined(separator: "; ")
    }

    // MARK: receipts

    private func receiptsFolder(of txn: Txn) -> URL? { txn.receiptsDir.map { url("Financials/\(txn.year)/\($0)") } }

    public func receipts(of txn: Txn) -> [Receipt] {
        guard let folder = receiptsFolder(of: txn) else { return [] }
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        return names.compactMap { name in
            let at = folder.appendingPathComponent(name)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: at.path, isDirectory: &isFolder), !isFolder.boolValue else { return nil }
            return Receipt(name: name, bytes: (try? FileManager.default.attributesOfItem(atPath: at.path)[.size] as? Int) ?? 0, url: at)
        }
    }

    /// How many receipts each transaction has.
    public func receiptCounts(_ txns: [Txn]) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for t in txns { let n = receipts(of: t).count; if n > 0 { out[t.id] = n } }
        return out
    }

    /// Copies a file into a transaction's receipts folder under its own name.
    @discardableResult
    public func addReceipt(to txn: Txn, from source: URL) throws -> Receipt {
        guard let folder = receiptsFolder(of: txn) else { throw FileProblem("This transaction has no place for receipts.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = try Naming.freeName(in: folder, for: source.lastPathComponent)
        do { try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name)) } catch {
            throw FileProblem("Could not copy \"\(source.lastPathComponent)\": \(error.localizedDescription)")
        }
        noteCreated(folder.appendingPathComponent(name))
        return Receipt(name: name, bytes: (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int) ?? 0, url: folder.appendingPathComponent(name))
    }

    /// Moves a receipt to the Trash.
    public func deleteReceipt(_ receipt: Receipt) throws { try trash(receipt.url) }
}

// MARK: bringing in a bank statement

public struct StatementRow: Identifiable, Equatable {
    public var id: Int
    public var date: String
    public var description: String
    /// plus is money in, minus is money out
    public var amountCents: Int
    public var type: String
    /// one like it (same day, amount and name) is already in the ledger
    public var duplicate: Bool
    /// the category this name was given last time, when there is one
    public var category: String? = nil
    /// what the transaction will be called in the Ledger: your own name for these words of the bank when they
    /// were seen before, else the bank's words
    public var name: String = ""
    /// the bank's own number for the line, when the file has one
    public var reference: String? = nil
    /// the rule that gave it its name or category, if one did (`Statement.applying`)
    public var ruleID: Int? = nil
}

extension StatementRow {
    /// Gives the line another kind, and with it the kind's own sign: a line the bank showed as money out and
    /// the person calls Income is money in, on the sheet, in the report and in the Ledger alike (it was
    /// recorded as plus while the sheet and the report still said minus).
    public mutating func setKind(_ key: String) {
        type = key
        if let kind = LedgerType.named(key) { amountCents = abs(amountCents) * kind.sign }
    }
    /// The amount with the sign of the kind the line has now.
    public var signedCents: Int { abs(amountCents) * (LedgerType.named(type)?.sign ?? (amountCents < 0 ? -1 : 1)) }
}

public struct StatementReading: Equatable {
    public var rows: [StatementRow]
    /// the headings the date, the description and the money were found under
    public var dateColumn: String?
    public var descriptionColumn: String?
    public var amountColumn: String?
    /// lines left out because their date or amount could not be read, or the amount was nothing
    public var skipped: Int
    /// the first and last day the file covers
    public var from: String? = nil
    public var to: String? = nil
    /// what the Ledger has for those days that no line of the file accounts for (cash, another account, a mistake)
    public var ledgerOnly: [Txn] = []
    /// the Ledger transactions that lines of the file were recognised as
    public var matchedLedger: [Int] = []

    public init(rows: [StatementRow] = [], dateColumn: String? = nil, descriptionColumn: String? = nil, amountColumn: String? = nil, skipped: Int = 0) {
        self.rows = rows
        self.dateColumn = dateColumn
        self.descriptionColumn = descriptionColumn
        self.amountColumn = amountColumn
        self.skipped = skipped
    }

    /// the lines that are not in the Ledger yet
    public var newRows: [StatementRow] { rows.filter { !$0.duplicate } }
}

public enum Statement {
    /// A .csv as lines of fields ("…" may hold commas, line breaks and "" for a quote).
    public static func lines(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        let chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" { if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false } } else { field.append(c) }
            } else if c == "\"", field.isEmpty { quoted = true }       // (a quote opens a quoted field only at its start: 12" PIZZA is words)
            else if c == "," { row.append(field); field = "" }
            else if c == "\n" { row.append(field); rows.append(row); row = []; field = "" }
            else { field.append(c) }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    private static func column(_ header: [String], _ names: [String], not: [String] = []) -> Int? {
        let ok: (String) -> Bool = { h in !not.contains { h.contains($0) } }
        for n in names { if let i = header.firstIndex(where: { $0 == n && ok($0) }) { return i } }
        for n in names { if let i = header.firstIndex(where: { $0.contains(n) && ok($0) }) { return i } }
        return nil
    }

    static func moneyColumns(_ header: [String]) -> (debit: Int?, credit: Int?, amount: Int?) {
        let debits = ["debit", "withdrawal", "withdrawals", "money out"], credits = ["credit", "deposit", "deposits", "money in"], amounts = ["amount", "value"]
        let labels = ["indicator", "type", "/"]
        var debit = column(header, debits, not: labels), credit = column(header, credits, not: labels)
        if debit != nil, debit == credit { debit = nil; credit = nil }
        if let exact = header.firstIndex(where: { amounts.contains($0) }) {
            let exactDebit = debit.map { debits.contains(header[$0]) } ?? false, exactCredit = credit.map { credits.contains(header[$0]) } ?? false
            if !exactDebit, !exactCredit { return (nil, nil, exact) }
        }
        let amount = (debit != nil || credit != nil) ? nil : column(header, amounts, not: ["debit", "credit", "withdraw", "deposit", "balance"])
        return (debit, credit, amount)
    }

    /// "2026-12-02", "12/2/2026", "12/2/26" → 2026-12-02; nil when it is not a day.
    static func day(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 10, Clock.isRealDay(String(s.prefix(10))) { return String(s.prefix(10)) }
        // three numbers with / or - between them: the year first when it has four digits (2026/12/02), else
        // month, day, year, with a year of two digits in this century (12/2/26, 12-02-26)
        for mark in ["/", "-", "."] as [Character] {
            let parts = s.split(separator: mark, omittingEmptySubsequences: false)
            guard parts.count == 3, let a = Int(parts[0]), let b = Int(parts[1]), let c = Int(parts[2].prefix(while: { $0.isNumber })) else { continue }
            let year = parts[0].count == 4 ? a : (parts[2].prefix(while: { $0.isNumber }).count <= 2 ? c + 2000 : c)
            let month = parts[0].count == 4 ? b : a, dayOfMonth = parts[0].count == 4 ? c : b
            let iso = String(format: "%04d-%02d-%02d", year, month, dayOfMonth)
            return year >= 1900 && Clock.isRealDay(iso) ? iso : nil
        }
        for format in ["MMM d, yyyy", "MMMM d, yyyy", "d MMM yyyy"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            if let date = f.date(from: s) { return Clock.today(date) }
        }
        return nil
    }

    /// Reads a bank or card statement saved as .csv. It finds the date, description and money columns by their
    /// headings (one Amount column, or separate money-out and money-in columns) and marks rows that look like ones
    /// already in the ledger.
    public static func read(_ text: String, existing: [Txn]) throws -> StatementReading {
        if isOFX(text) { return compared(try readOFX(text), with: existing) }
        return compared(try readCSV(text, existing: existing), with: existing)
    }

    /// A file in the format banks offer "for Quicken" (.ofx, .qfx, .qbo)?
    public static func isOFX(_ text: String) -> Bool {
        let head = text.prefix(4000).uppercased()
        return head.contains("<OFX>") || head.contains("OFXHEADER") || head.contains("<STMTTRN>")
    }

    /// Reads a Quicken-format statement: each <STMTTRN> block is one line, with its date, amount and name.
    static func readOFX(_ text: String) throws -> StatementReading {
        var rows: [StatementRow] = [], skipped = 0
        // the words between a tag and the next tag or the end of the line (these files often leave tags unclosed)
        func value(_ tag: String, in block: Substring) -> String? {
            guard let open = block.range(of: "<\(tag)>", options: .caseInsensitive) else { return nil }
            let rest = block[open.upperBound...]
            let end = rest.firstIndex { $0 == "<" || $0.isNewline } ?? rest.endIndex
            let found = rest[..<end].trimmingCharacters(in: .whitespaces)
            return found.isEmpty ? nil : found.replacingOccurrences(of: "&amp;", with: "&")
        }
        var at = text.startIndex
        while let open = text.range(of: "<STMTTRN>", options: .caseInsensitive, range: at..<text.endIndex) {
            let close = text.range(of: "</STMTTRN>", options: .caseInsensitive, range: open.upperBound..<text.endIndex)?.lowerBound
                ?? text.range(of: "<STMTTRN>", options: .caseInsensitive, range: open.upperBound..<text.endIndex)?.lowerBound ?? text.endIndex
            let block = text[open.upperBound..<close]
            at = close
            let digits = String((value("DTPOSTED", in: block) ?? "").prefix(8))
            let date = digits.count == 8 ? "\(digits.prefix(4))-\(digits.dropFirst(4).prefix(2))-\(digits.suffix(2))" : ""
            guard Clock.isRealDay(date), let amount = value("TRNAMT", in: block).flatMap({ Cents.parse($0) }), amount != 0 else { skipped += 1; continue }
            let name = value("NAME", in: block) ?? value("MEMO", in: block) ?? "Imported transaction"
            rows.append(StatementRow(id: rows.count, date: date, description: name, amountCents: amount, type: amount >= 0 ? LedgerType.income.key : LedgerType.expense.key, duplicate: false,
                                     reference: value("FITID", in: block)))
        }
        if rows.isEmpty, skipped == 0 { throw FileProblem("That file has no transactions in it.") }
        return StatementReading(rows: rows, dateColumn: "DTPOSTED", descriptionColumn: "NAME", amountColumn: "TRNAMT", skipped: skipped)
    }

    /// Marks each line that the Ledger already has, and finds what the Ledger has for the same days that the file
    /// doesn't. A line and a transaction are the same when the amount is the same and the days are no more than
    /// `days` apart (a bank posts a day or two after the fact, and words the name its own way); each transaction
    /// answers for one line only.
    ///
    /// The three ways of knowing a line are three passes over the whole file, the surest first, so that a sure
    /// match is never taken away by a loose one made for an earlier line. And two things the bank numbered
    /// differently are never the same thing, however alike the amounts and the days: a $4.50 on December 1 was
    /// filed under "Already in the Ledger" because November's statement had brought in a $4.50 on November 29,
    /// and so was never added (review of December 26, 2026).
    public static func compared(_ reading: StatementReading, with ledger: [Txn], days: Int = 4) -> StatementReading {
        var out = reading
        var used = Set<Int>()
        let words: (String) -> Set<String> = { Set($0.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 2 }) }
        var matches = [Int?](repeating: nil, count: out.rows.count)
        // 1: the bank's own number for the line
        for i in out.rows.indices {
            // (the same number AND the same amount: a bank that starts its numbers again with every download
            // gives this month's line the number of one of last month's)
            guard let ref = out.rows[i].reference, !ref.isEmpty,
                  let known = ledger.first(where: { $0.bankRef == ref && $0.amountCents == out.rows[i].amountCents && !used.contains($0.id) }) else { continue }
            matches[i] = known.id
            used.insert(known.id)
        }
        // 2: the bank's own words, for the same amount on the same day
        for i in out.rows.indices where matches[i] == nil {
            let row = out.rows[i], wording = Ledger.wording(row.description)
            guard let known = ledger.first(where: { $0.amountCents == row.amountCents && $0.date == row.date && !used.contains($0.id) && $0.bankDescription.map(Ledger.wording) == wording }) else { continue }
            matches[i] = known.id
            used.insert(known.id)
        }
        // 3: the same amount a few days apart (something typed in by hand before the bank posted it)
        for i in out.rows.indices where matches[i] == nil {
            let row = out.rows[i], rowWords = words(row.description)
            let numbered = !(row.reference ?? "").isEmpty
            var best: (id: Int, gap: Int, shared: Int)?
            for t in ledger where t.amountCents == row.amountCents && !used.contains(t.id) {
                // both carry a number from the bank and pass 1 did not pair them: two different things
                if numbered, !(t.bankRef ?? "").isEmpty { continue }
                guard let gap = Aging.days(from: t.date, to: row.date).map(abs), gap <= days else { continue }
                // a transaction that itself came from a statement stands on the day the bank posted it: the
                // same amount on another day is another line (a .csv has no numbers, so the rule above did
                // not keep a $4.50 of December 1 from being paired with November 29's)
                if gap != 0, !(t.bankDescription ?? "").isEmpty { continue }
                let shared = rowWords.intersection(words(t.counterparty)).union(rowWords.intersection(words(t.bankDescription ?? ""))).count
                if best == nil || gap < best!.gap || (gap == best!.gap && shared > best!.shared) { best = (t.id, gap, shared) }
            }
            if let best { matches[i] = best.id; used.insert(best.id) }
        }
        for i in out.rows.indices {
            let row = out.rows[i]
            let wording = Ledger.wording(row.description)
            let match = matches[i]
            out.rows[i].duplicate = match != nil
            if let match {
                // a line that is already there is shown under the name it has in the Ledger
                if out.rows[i].name.isEmpty, let known = ledger.first(where: { $0.id == match }) { out.rows[i].name = known.counterparty }
            }
            // what these words of the bank were called and filed under the last time
            let before = ledger.filter { $0.type == row.type && $0.bankDescription.map(Ledger.wording) == wording }.max { $0.date != $1.date ? $0.date < $1.date : $0.id < $1.id }
            if out.rows[i].name.isEmpty { out.rows[i].name = before?.counterparty ?? row.description }
            if let known = before?.category, !known.isEmpty { out.rows[i].category = known }
            else if out.rows[i].category == nil { out.rows[i].category = Ledger.usualCategory(for: row.description, type: row.type, in: ledger) }
        }
        out.matchedLedger = used.sorted()
        out.from = out.rows.map(\.date).min()
        out.to = out.rows.map(\.date).max()
        // (with no line there are no days to speak of: nothing is "only in the Ledger" for them)
        out.ledgerOnly = []
        if let from = out.from, let to = out.to {
            out.ledgerOnly = ledger.filter { $0.date >= from && $0.date <= to && !used.contains($0.id) }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }
        }
        return out
    }

    /// The same statement with every line the other way round: money in becomes money out. For a file that
    /// lists what was spent as plus amounts (many card statements do), chosen by the person in the review.
    public static func flipped(_ reading: StatementReading, ledger: [Txn]) -> StatementReading {
        var turned = reading
        turned.rows = reading.rows.map { row in
            var r = row
            r.amountCents = -row.amountCents
            r.type = r.amountCents >= 0 ? LedgerType.income.key : LedgerType.expense.key
            r.duplicate = false
            r.category = nil
            r.name = ""
            return r
        }
        return compared(turned, with: ledger)
    }

    /// The same statement narrowed to a stretch of days (either end may be left open) and compared again: lines
    /// outside it are dropped, and "only in the Ledger" is what the Ledger has for exactly those days.
    public static func limited(_ reading: StatementReading, from: String?, to: String?, ledger: [Txn]) -> StatementReading {
        let start = from.flatMap { $0.isEmpty ? nil : $0 }, end = to.flatMap { $0.isEmpty ? nil : $0 }
        var cut = reading
        cut.rows = reading.rows.filter { (start == nil || $0.date >= start!) && (end == nil || $0.date <= end!) }.map { row in
            var fresh = row
            fresh.duplicate = false
            return fresh
        }
        var out = compared(cut, with: ledger)
        if start != nil || end != nil, let first = start ?? out.from, let last = end ?? out.to {
            let known = Set(out.matchedLedger)
            out.from = first
            out.to = last
            out.ledgerOnly = ledger.filter { $0.date >= first && $0.date <= last && !known.contains($0.id) }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }
        }
        return out
    }

    /// What a cell of a "Debit / Credit" column says: true for money out, false for money in, nil for anything else.
    static func way(_ cell: String) -> Bool? {
        switch cell.trimmingCharacters(in: .whitespaces).lowercased() {
        case "debit", "dr", "db", "d", "withdrawal", "withdraw", "debits": return true
        case "credit", "cr", "c", "deposit", "credits": return false
        default: return nil
        }
    }

    static func readCSV(_ text: String, existing: [Txn]) throws -> StatementReading {
        var all = lines(text)
        guard all.count >= 2 || (all.count == 1 && all[0].contains { day($0) != nil }) else { throw FileProblem("That file is empty, or has no lines under its headings.") }
        // The headings are not always the first line: some banks put a block of sums above them
        // ("Beginning balance as of …"), and some send no headings at all. Such a file was refused whole
        // (second review, B7). The headings are the first of the opening lines that names a date and money.
        func headings(_ line: [String]) -> [String] { line.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } }
        func isHeadings(_ line: [String]) -> Bool {
            // (a line that holds a day is a transaction, whatever its words: "UPDATE DEPOSIT" names a date and money too)
            if line.contains(where: { day($0) != nil }) { return false }
            let h = headings(line), m = moneyColumns(h)
            return column(h, ["date", "posted", "transaction date"]) != nil && (m.amount != nil || m.debit != nil || m.credit != nil)
        }
        if let at = all.prefix(40).firstIndex(where: isHeadings) { all = Array(all[at...]) }
        else if let first = all.first(where: { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }),
                let dateAt = first.firstIndex(where: { day($0) != nil }),
                let amountAt = first.indices.first(where: { $0 != dateAt && first[$0].contains(where: \.isNumber) && Cents.parse(first[$0]) != nil }) {
            // no headings: the first line is a transaction already. Its columns are told by what they hold: a
            // day, the first amount, and the longest words for the description.
            let wordsAt = first.indices.filter { $0 != dateAt && $0 != amountAt && Cents.parse(first[$0]) == nil }.max { first[$0].filter(\.isLetter).count < first[$1].filter(\.isLetter).count }
            var made = [String](repeating: "", count: first.count)
            made[dateAt] = "Date"; made[amountAt] = "Amount"
            if let wordsAt, first[wordsAt].contains(where: \.isLetter) { made[wordsAt] = "Description" }
            all.insert(made, at: 0)
        }
        let header = headings(all[0])
        let dateAt = column(header, ["date", "posted", "transaction date"])
        let descAt = column(header, ["description", "memo", "payee", "name", "details", "transaction"])
        let money = moneyColumns(header)
        // A column that only SAYS which way the money went ("Transaction Type": Debit / Credit), beside one
        // amount column with no signs: without it every line was read as money in.
        let wayAt = money.amount == nil ? nil : header.indices.first { i in
            guard i != money.amount, ["type", "indicator", "dr/cr", "cr/dr", "debit/credit", "credit/debit", "dc"].contains(where: { header[i] == $0 || header[i].contains($0) }) else { return false }
            return all.dropFirst().contains { i < $0.count && Statement.way($0[i]) != nil }
        }
        guard let dateAt, money.amount != nil || money.debit != nil || money.credit != nil else {
            throw FileProblem("Could not find a date column and an amount (or money-out / money-in) column in the file's headings.")
        }
        let known = Set(existing.map { "\($0.date)|\($0.amountCents)|\($0.counterparty.trimmingCharacters(in: .whitespaces).lowercased())" })
        var rows: [StatementRow] = [], skipped = 0
        for cells in all.dropFirst() {
            if cells.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let cell: (Int?) -> String = { i in i.flatMap { $0 < cells.count ? cells[$0] : nil } ?? "" }
            guard let date = day(cell(dateAt)) else { skipped += 1; continue }
            var description = cell(descAt).trimmingCharacters(in: .whitespaces)
            if description.isEmpty { description = "Imported transaction" }
            var amount: Int?
            if money.amount != nil {
                amount = Cents.parse(cell(money.amount))
                if let cents = amount, let out = Statement.way(cell(wayAt)) { amount = out ? -abs(cents) : abs(cents) }
            } else {
                let debit = Cents.parse(cell(money.debit)), credit = Cents.parse(cell(money.credit))
                if debit != nil || credit != nil { amount = abs(credit ?? 0) - abs(debit ?? 0) }
            }
            guard let amount, amount != 0 else { skipped += 1; continue }
            let type = amount >= 0 ? LedgerType.income.key : LedgerType.expense.key
            rows.append(StatementRow(id: rows.count, date: date, description: description, amountCents: amount, type: type,
                                     duplicate: known.contains("\(date)|\(amount)|\(description.lowercased())"),
                                     category: Ledger.usualCategory(for: description, type: type, in: existing)))
        }
        let amountName = money.amount.map { all[0][$0] } ?? [money.debit, money.credit].compactMap { $0 }.map { all[0][$0] }.joined(separator: " / ")
        return StatementReading(rows: rows, dateColumn: all[0][dateAt], descriptionColumn: descAt.map { all[0][$0] }, amountColumn: amountName.isEmpty ? nil : amountName, skipped: skipped)
    }
}

extension ResourceStore {
    /// Adds the chosen rows of a statement to the ledger. Each keeps the kind it was given.
    @discardableResult
    public func importStatement(_ rows: [StatementRow]) throws -> Int {
        guard !rows.isEmpty else { return 0 }
        // the ledger is read once, every line is checked and put in, and it is written once: a line that can't
        // be added stops the whole statement before anything is written, so the ledger never holds half of one
        var ledger = try self.rows(ResourceStore.ledgerFile)
        var years = Set<Int>(), made: [URL] = []
        do {
            for r in rows {
                let name = r.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let t = try appended(to: &ledger, date: r.date, type: r.type, counterparty: name.isEmpty ? r.description : name, amount: abs(r.amountCents), category: r.category, notes: nil,
                                     bankDescription: r.description, bankRef: r.reference)
                years.insert(t.year)
                if let dir = t.receiptsDir { made.append(url("Financials/\(t.year)/\(dir)")) }
            }
            try write(ledger, to: ResourceStore.ledgerFile)
        } catch {
            for folder in made { try? FileManager.default.removeItem(at: folder) }      // (the empty folders made for lines that were not kept)
            throw error
        }
        for y in years { try? writeYearCSV(y) }
        let days = rows.map(\.date).sorted()
        noteChange("imported", "\(rows.count) transaction\(rows.count == 1 ? "" : "s") from a statement, \(days.first ?? "") to \(days.last ?? "")")
        return rows.count
    }
}

// MARK: narrowing the list, and what the list knows

/// A stretch of days to narrow the ledger to.
public enum LedgerPeriod: Hashable {
    case all, thisMonth, lastMonth, thisQuarter, thisYear, lastYear
    case year(Int)

    /// The first and the last day of it, as 2026-12-01 … 2026-12-31; nil for everything.
    public func days(today: String = Clock.today()) -> (from: String, to: String)? {
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let y = parts[0], m = parts[1]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        func month(_ year: Int, _ month: Int) -> (String, String) {
            let first = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
            let last = cal.range(of: .day, in: .month, for: first)?.count ?? 28
            return (String(format: "%04d-%02d-01", year, month), String(format: "%04d-%02d-%02d", year, month, last))
        }
        switch self {
        case .all: return nil
        case .thisMonth: return month(y, m)
        case .lastMonth: return m == 1 ? month(y - 1, 12) : month(y, m - 1)
        case .thisQuarter:
            let start = (m - 1) / 3 * 3 + 1
            return (month(y, start).0, month(y, start + 2).1)
        case .thisYear: return ("\(y)-01-01", "\(y)-12-31")
        case .lastYear: return ("\(y - 1)-01-01", "\(y - 1)-12-31")
        case .year(let year): return (String(format: "%04d-01-01", year), String(format: "%04d-12-31", year))
        }
    }

    public var label: String {
        switch self {
        case .all: return "All time"
        case .thisMonth: return "This month"
        case .lastMonth: return "Last month"
        case .thisQuarter: return "This quarter"
        case .thisYear: return "This year"
        case .lastYear: return "Last year"
        case .year(let y): return String(y)
        }
    }
}

/// What the ledger is narrowed to: a stretch of days, a kind, a category, words to find.
public struct LedgerFilter: Equatable {
    public var period: LedgerPeriod = .all
    /// nil = every kind
    public var type: String?
    /// nil = every category; "" = only those with no category
    public var category: String?
    public var search = ""
    public init() {}

    public var isOpen: Bool { period == .all && type == nil && category == nil && search.trimmingCharacters(in: .whitespaces).isEmpty }

    public func matches(_ t: Txn, today: String = Clock.today()) -> Bool {
        if let days = period.days(today: today), t.date < days.from || t.date > days.to { return false }
        if let type, t.type != type { return false }
        if let category, !t.categories.contains(category) { return false }
        // every word typed has to be somewhere: in the name, the notes, the category, the day or the amount
        let words = search.lowercased().split(separator: " ")
        if words.isEmpty { return true }
        let amount = Cents.plain(abs(t.amountCents))
        let hay = [t.counterparty, t.notes ?? "", t.bankDescription ?? "", t.categories.joined(separator: " "), t.splits.compactMap(\.notes).joined(separator: " "), t.type, t.date, amount, amount.hasSuffix(".00") ? String(amount.dropLast(3)) : amount].joined(separator: "\n").lowercased()
        return words.allSatisfy { hay.contains($0.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")) || hay.contains($0) }
    }
}

/// One month of the list, with what came in and went out in it.
public struct LedgerMonth: Identifiable, Equatable {
    /// "2026-12"
    public var id: String
    public var year: Int
    public var month: Int
    public var inCents: Int
    /// as a plus amount
    public var outCents: Int
    public var txns: [Txn]
}

public enum Ledger {
    /// The list cut into months, in the order given (the latest first).
    /// (`category`: the one the list is narrowed to, when it is: a split then counts only its parts under it.)
    public static func months(_ txns: [Txn], category: String? = nil) -> [LedgerMonth] {
        var out: [LedgerMonth] = []
        for t in txns {
            let key = String(t.date.prefix(7))
            if out.last?.id != key {
                out.append(LedgerMonth(id: key, year: Int(key.prefix(4)) ?? t.year, month: Int(key.suffix(2)) ?? 1, inCents: 0, outCents: 0, txns: []))
            }
            out[out.count - 1].txns.append(t)
            let cents = t.amount(under: category)
            if t.amountCents >= 0 { out[out.count - 1].inCents += cents } else { out[out.count - 1].outCents += -cents }
        }
        return out
    }

    /// Money in and money out (as plus amounts) of a list; narrowed to `category`, a split counts only its
    /// parts under it.
    public static func totals(_ txns: [Txn], category: String? = nil) -> (inCents: Int, outCents: Int) {
        txns.reduce(into: (0, 0)) { sum, t in
            let cents = t.amount(under: category)
            if t.amountCents >= 0 { sum.0 += cents } else { sum.1 += -cents }
        }
    }

    /// A bank's words for a transaction with what changes from one month to the next taken out (numbers, spacing,
    /// capitals), so that "ACH DOCKSIDE OFFICES LLC 0423" and "ACH Dockside Offices LLC 0519" are the same words.
    public static func wording(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).joined(separator: " ")
    }

    /// The category this counterparty was given the last time, for a transaction of the same kind.
    public static func usualCategory(for counterparty: String, type: String, in txns: [Txn]) -> String? {
        let name = counterparty.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return nil }
        let latest: ([Txn]) -> String? = { $0.max { $0.date != $1.date ? $0.date < $1.date : $0.id < $1.id }?.category }
        let candidates = txns.filter { $0.type == type && !($0.category ?? "").isEmpty }
        if let exact = latest(candidates.filter { $0.counterparty.lowercased() == name }) { return exact }
        // a bank words a name its own way ("ACH DOCKSIDE OFFICES LLC 0423"): a name already in the Ledger whose
        // every word is in there counts as the same
        let split: (String) -> Set<String> = { Set($0.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 2 }) }
        let words = split(name)
        return latest(candidates.filter { let theirs = split($0.counterparty); return !theirs.isEmpty && theirs.isSubset(of: words) })
    }

    /// Every name the ledger has, the one used last first; `like` keeps those that hold what was typed.
    public static func counterparties(in txns: [Txn], like typed: String = "", limit: Int = 6) -> [String] {
        let wanted = typed.trimmingCharacters(in: .whitespaces).lowercased()
        var seen = Set<String>(), out: [String] = []
        for t in txns.sorted(by: { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }) {
            let key = t.counterparty.lowercased()
            if seen.contains(key) || key == wanted { continue }
            if !wanted.isEmpty, !key.contains(wanted) { continue }
            seen.insert(key)
            out.append(t.counterparty)
            if out.count >= limit { break }
        }
        return out
    }

    /// The balance at the end of each of the last `count` months up to this one, the earliest first.
    public static func balanceByMonth(_ txns: [Txn], count: Int = 12, today: String = Clock.today()) -> [Int] {
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, count > 0 else { return [] }
        var keys: [String] = []
        var y = parts[0], m = parts[1]
        for _ in 0..<count {
            keys.append(String(format: "%04d-%02d", y, m))
            m -= 1
            if m == 0 { m = 12; y -= 1 }
        }
        keys.reverse()
        return keys.map { key in txns.filter { String($0.date.prefix(7)) <= key }.reduce(0) { $0 + $1.amountCents } }
    }
}

extension ResourceStore {
    /// The transactions that an invoice, a payment or a bill wrote, with what wrote them ("Invoice 1042").
    public func linkedTransactions() -> [Int: String] {
        var out: [Int: String] = [:]
        let invoices = (try? rows(ResourceStore.invoicesFile)) ?? []
        var numbers: [Int: String] = [:]
        for row in invoices {
            guard let id = row["invoice_id"]?.int else { continue }
            numbers[id] = row["invoice_number"]?.string ?? ""
            if let txn = row["ledger_txn_id"]?.int { out[txn] = "Invoice \(numbers[id] ?? "")" }
        }
        for row in (try? rows(ResourceStore.paymentsFile)) ?? [] {
            if let txn = row["ledger_txn_id"]?.int, let invoice = row["invoice_id"]?.int { out[txn] = "Payment on invoice \(numbers[invoice] ?? "")" }
        }
        for row in (try? rows(ResourceStore.billsFile)) ?? [] {
            if let txn = row["ledger_txn_id"]?.int { out[txn] = "Bill from \(row["vendor_name"]?.string ?? "")" }
        }
        return out
    }
}

// MARK: what bringing a statement in did

/// The outcome of bringing a statement into the Ledger, for a report to read and keep.
public struct ImportReport: Equatable {
    public var fileName: String
    public var from: String?
    public var to: String?
    /// lines of the file inside the days chosen
    public var inFile: Int
    public var added: Int
    public var addedInCents: Int
    /// as a plus amount
    public var addedOutCents: Int
    /// lines the Ledger already had, left out
    public var alreadyThere: Int
    /// new lines the person chose not to add
    public var leftOut: Int
    /// lines of the file whose date or amount could not be read
    public var unreadable: Int
    /// what the Ledger has for those days that the bank's file doesn't
    public var ledgerOnly: Int
    /// how many of those were deleted
    public var deleted: Int
    /// added without a category
    public var uncategorized: Int
    public var balanceBefore: Int
    public var balanceAfter: Int
    /// what was chosen to be deleted and could not be, each in a sentence (the rest of the statement still went in)
    public var notDeleted: [String] = []

    private static func money(_ cents: Int) -> String {
        let a = abs(cents), whole = String(a / 100)
        var grouped = ""
        for (i, c) in whole.reversed().enumerated() { if i > 0, i % 3 == 0 { grouped.append(",") }; grouped.append(c) }
        return (cents < 0 ? "-$" : "$") + String(grouped.reversed()) + "." + String(format: "%02d", a % 100)
    }

    /// The report as plain lines, to save or print.
    public func text(resource: String, on day: String = Clock.today()) -> String {
        var lines = ["Statement brought into the Ledger", "\(resource), \(day)", "File: \(fileName)"]
        if let from, let to { lines.append("Days covered: \(from) to \(to)") }
        lines += ["",
                  "Lines in the file for those days: \(inFile)",
                  "Added to the Ledger: \(added)  (money in \(ImportReport.money(addedInCents)), money out \(ImportReport.money(addedOutCents)))",
                  "Already in the Ledger, left out: \(alreadyThere)",
                  "New, but left out by you: \(leftOut)",
                  "Lines that could not be read: \(unreadable)",
                  "In the Ledger for those days but not in the bank's file: \(ledgerOnly)  (deleted \(deleted), kept \(ledgerOnly - deleted))",
                  "Added without a category: \(uncategorized)",
                  "",
                  "Balance before: \(ImportReport.money(balanceBefore))",
                  "Balance after: \(ImportReport.money(balanceAfter))"]
        if !notDeleted.isEmpty { lines += ["", "Chosen to be deleted, and still in the Ledger:"] + notDeleted.map { "  " + $0 } }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension ResourceStore {
    /// Brings a reviewed statement in: adds the lines chosen, deletes the Ledger transactions chosen from those the
    /// bank's file doesn't have, and says what was done. The Ledger is its own book: a transaction an invoice or a
    /// bill once wrote can be deleted here like any other (the invoice or bill is not changed by that).
    public func applyStatement(_ reading: StatementReading, adding: [StatementRow], deleting: [Int], fileName: String) throws -> ImportReport {
        let before = try balance()
        let allowed = Set(reading.ledgerOnly.map(\.id))
        let toDelete = deleting.filter { allowed.contains($0) }
        // Everything that can refuse is asked BEFORE anything is written: the lines were added first and a
        // refused delete (the books' lock) then stopped with "Nothing was changed" while the lines were
        // already in the file, so pressing the button again added the whole statement a second time.
        let standing = try transactions()
        for id in toDelete { if let txn = standing.first(where: { $0.id == id }) { try mustBeUnlocked(txn.date) } }
        try importStatement(adding)
        // From here on the statement is in. A delete that still can't be done (its receipts would not go to
        // the Trash) no longer stops anything: it is said in the report, and the transaction stays.
        var deleted = 0, notDeleted: [String] = []
        for id in toDelete {
            do { try deleteTransaction(id: id); deleted += 1 }
            catch { notDeleted.append("\(standing.first { $0.id == id }?.summary ?? "Transaction \(id)"): \(error)") }
        }
        let new = reading.newRows.count, addedIDs = Set(adding.map(\.id))
        return ImportReport(fileName: fileName, from: reading.from, to: reading.to, inFile: reading.rows.count, added: adding.count,
                            addedInCents: adding.filter { $0.signedCents > 0 }.reduce(0) { $0 + $1.signedCents },
                            addedOutCents: adding.filter { $0.signedCents < 0 }.reduce(0) { $0 - $1.signedCents },
                            alreadyThere: reading.rows.filter { $0.duplicate && !addedIDs.contains($0.id) }.count,
                            leftOut: max(0, new - reading.newRows.filter { addedIDs.contains($0.id) }.count), unreadable: reading.skipped,
                            ledgerOnly: reading.ledgerOnly.count, deleted: deleted,
                            uncategorized: adding.filter { ($0.category ?? "").isEmpty }.count, balanceBefore: before, balanceAfter: try balance(), notDeleted: notDeleted)
    }
}
