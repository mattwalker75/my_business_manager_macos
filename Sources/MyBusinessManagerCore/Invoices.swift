// Invoices (what customers owe) and bills (what is owed to vendors). The lists are table files with the web
// version's names: Invoices/invoices.json, invoice_line_items.json and invoice_payments.json, Bills/bills.json.
// Files kept with one are in Invoices/<number>/attachments/, Invoices/<number>/payments/<number>/ and
// Bills/<number>/attachments/. Marking one paid, or recording a payment, writes a transaction in the ledger and
// remembers its number (ledger_txn_id), so that undoing it takes the same transaction out again.
import Foundation

public struct Invoice: Identifiable, Equatable {
    public var id: Int
    public var number: String
    public var customerID: Int?
    /// May be several lines: a name, then an address.
    public var customerName: String
    public var issueDate: String?
    public var dueDate: String?
    /// draft, sent, paid, overdue or void
    public var status: String
    public var subtotalCents: Int
    public var taxCents: Int
    public var totalCents: Int
    public var notes: String?
    public var pdfPath: String?
    /// The ledger transaction that Mark paid wrote; nil when it was paid by payments, or is not paid.
    public var ledgerTxnID: Int?
    public var paidAt: String?
    /// The Ledger category its Income lines get (not in the web version's files).
    public var category: String?
    /// For an invoice that began as an estimate: the number the estimate had.
    public var estimateNumber: String?
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["invoice_id"]?.int else { return nil }
        self.id = id
        number = row["invoice_number"]?.string ?? ""
        customerID = row["customer_id"]?.int
        customerName = row["customer_name"]?.string ?? ""
        issueDate = row["issue_date"]?.string
        dueDate = row["due_date"]?.string
        status = row["status"]?.string ?? "draft"
        subtotalCents = Cents.from(row["subtotal"]) ?? row["subtotal_cents"]?.int ?? 0
        taxCents = Cents.from(row["tax"]) ?? row["tax_cents"]?.int ?? 0
        totalCents = Cents.from(row["total"]) ?? row["total_cents"]?.int ?? (subtotalCents + taxCents)
        notes = row["notes"]?.string
        pdfPath = row["pdf_path"]?.string
        ledgerTxnID = row["ledger_txn_id"]?.int
        paidAt = row["paid_at"]?.string
        category = row["category"]?.string
        estimateNumber = row["estimate_number"]?.string
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    var row: JSONObject {
        var out = plainRow
        if let estimateNumber { out["estimate_number"] = .string(estimateNumber) }
        return out
    }
    private var plainRow: JSONObject {
        JSONObject([
            ("invoice_id", .int(id)), ("invoice_number", .string(number)), ("customer_id", customerID.map { .int($0) } ?? .null), ("customer_name", .string(customerName)),
            ("issue_date", .optional(issueDate)), ("due_date", .optional(dueDate)), ("status", .string(status)),
            ("subtotal", Cents.json(subtotalCents)), ("tax", Cents.json(taxCents)), ("total", Cents.json(totalCents)),
            ("notes", .optional(notes)), ("pdf_path", .optional(pdfPath)), ("ledger_txn_id", ledgerTxnID.map { .int($0) } ?? .null), ("paid_at", .optional(paidAt)),
            ("category", .optional(category)), ("created_at", .string(createdAt)), ("updated_at", .string(updatedAt)),
        ])
    }

    /// The first line of the customer box: the name to show in a list, and the name its Ledger lines get (so that
    /// reports gather a customer's income under one name, without the address).
    public var customerLine: String { Invoice.firstLine(customerName) }
    public var isPaid: Bool { status == "paid" }
    public var isVoid: Bool { status == "void" }
    /// A price offered, not yet a bill: nothing is owed on it and it is never late.
    public var isEstimate: Bool { status == "estimate" }
    /// Money can be owed on it: not paid, not void, not an estimate. (A draft counts: it is what will be sent.)
    public var isOwed: Bool { !isPaid && !isVoid && !isEstimate }
    /// Not paid, not void, and its due date has gone by.
    public func isLate(today: String = Clock.today()) -> Bool { isOwed && status != "draft" && (dueDate ?? "9999") < today }
    /// The due date as far as lateness goes: a draft has not been sent, so it is not late whatever its date says
    /// (the strip of how late things are, "Overdue" and "Owed today" all go by this, and so agree).
    public var dueForAging: String? { status == "draft" || isEstimate ? nil : dueDate }

    /// A number to offer for the next invoice: the last one's with its closing digits one higher ("1042" → "1043",
    /// "INV-007" → "INV-008"), moved on until no invoice has it. Nothing when the last number doesn't end in digits.
    public static func numberAfter(_ last: String?, taken: [String]) -> String {
        guard let last else { return "" }
        let digits = String(last.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard !digits.isEmpty, digits.count <= 12, var n = Int(digits) else { return "" }
        let stem = String(last.dropLast(digits.count))
        for _ in 0..<10_000 {
            n += 1
            let candidate = stem + String(repeating: "0", count: max(0, digits.count - String(n).count)) + String(n)
            if !taken.contains(candidate) { return candidate }
        }
        return ""
    }

    public static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }
    public static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// One line of an invoice: what, how many, and the price of one.
public struct LineItem: Identifiable, Equatable {
    public var id: Int
    public var invoiceID: Int
    public var sortOrder: Int
    public var description: String
    public var quantity: Double
    public var unitPriceCents: Int
    public var totalCents: Int

    init?(_ row: JSONObject, order: Int) {
        guard let id = row["item_id"]?.int, let invoice = row["invoice_id"]?.int else { return nil }
        self.id = id
        invoiceID = invoice
        sortOrder = row["sort_order"]?.int ?? order
        description = row["description"]?.string ?? ""
        quantity = row["quantity"]?.double ?? 0
        unitPriceCents = Cents.from(row["unit_price"]) ?? row["unit_price_cents"]?.int ?? 0
        totalCents = Cents.from(row["total"]) ?? row["total_cents"]?.int ?? LineItem.amount(quantity: quantity, unitPriceCents: unitPriceCents)
    }

    var row: JSONObject {
        JSONObject([
            ("item_id", .int(id)), ("invoice_id", .int(invoiceID)), ("sort_order", .int(sortOrder)), ("description", .string(description)),
            ("quantity", quantity == quantity.rounded() && abs(quantity) < 1e12 ? .int(Int(quantity)) : .double(quantity)),
            ("unit_price", Cents.json(unitPriceCents)), ("total", Cents.json(totalCents)),
        ])
    }

    /// How many times the price of one, to the nearest cent.
    public static func amount(quantity: Double, unitPriceCents: Int) -> Int { (quantity * Double(unitPriceCents)).nearestWhole }

    /// "2", "1.5", "0.3333": the shortest way of writing the number that reads back as the same number. (Cut to
    /// three places, 0.3333 × $150.00 = $50.00 became $49.95 the next time the invoice was opened and saved.)
    public static func quantityText(_ q: Double) -> String {
        guard q.isFinite else { return "0" }
        if q == q.rounded(), abs(q) < 1e12 { return String(Int(q)) }
        var s = "\(q)"
        if s.contains("e") || s.contains("E") {
            s = String(format: "%.10f", q)
            while s.hasSuffix("0") { s.removeLast() }
        }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

/// A line as it is typed in the form.
public struct LineItemInput: Equatable {
    public var description: String
    public var quantity: Double
    public var unitPriceCents: Int
    public init(description: String, quantity: Double, unitPriceCents: Int) {
        self.description = description
        self.quantity = quantity
        self.unitPriceCents = unitPriceCents
    }
}

/// Money received against an invoice. Each one is also an Income transaction in the ledger.
public struct Payment: Identifiable, Equatable {
    public var id: Int
    public var invoiceID: Int
    public var date: String
    public var amountCents: Int
    public var method: String?
    public var notes: String?
    public var ledgerTxnID: Int?
    /// A credit note: it takes its amount off what is owed, and no money came in (nothing in the Ledger).
    public var isCredit = false
    public var createdAt: String
    /// the files kept with it (a remittance slip, a picture of the cheque)
    public var receipts: [Receipt] = []

    init?(_ row: JSONObject) {
        guard let id = row["payment_id"]?.int, let invoice = row["invoice_id"]?.int else { return nil }
        self.id = id
        invoiceID = invoice
        date = String((row["payment_date"]?.string ?? "").prefix(10))
        amountCents = Cents.from(row["amount"]) ?? row["amount_cents"]?.int ?? 0
        method = row["method"]?.string
        notes = row["notes"]?.string
        ledgerTxnID = row["ledger_txn_id"]?.int
        isCredit = row["is_credit"]?.bool ?? false
        createdAt = row["created_at"]?.string ?? ""
    }

    var row: JSONObject {
        var out = JSONObject([
            ("payment_id", .int(id)), ("invoice_id", .int(invoiceID)), ("payment_date", .string(date)), ("amount", Cents.json(amountCents)),
            ("method", .optional(method)), ("notes", .optional(notes)), ("ledger_txn_id", ledgerTxnID.map { .int($0) } ?? .null), ("created_at", .string(createdAt)),
        ])
        if isCredit { out["is_credit"] = .bool(true) }
        return out
    }
}

/// An invoice's payments and what is still owed.
public struct PaymentsSummary: Equatable {
    public var payments: [Payment]
    public var totalCents: Int
    /// everything that came off what is owed: money received and credit notes
    public var paidCents: Int
    /// the part of that which is credit notes
    public var creditCents: Int { payments.filter(\.isCredit).reduce(0) { $0 + $1.amountCents } }
    /// the money that really came in
    public var receivedCents: Int { paidCents - creditCents }
    public var balanceCents: Int
    public var status: String
    /// It was marked paid by hand, which already put its balance in the ledger.
    public var markedPaid: Bool
}

public struct Bill: Identifiable, Equatable {
    public var id: Int
    public var vendorID: Int?
    public var vendorName: String
    public var number: String?
    public var receivedDate: String?
    public var dueDate: String?
    /// unpaid, scheduled, paid or void
    public var status: String
    public var amountCents: Int
    public var notes: String?
    public var ledgerTxnID: Int?
    public var paidAt: String?
    /// The Ledger category its Expense line gets (not in the web version's files).
    public var category: String?
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["bill_id"]?.int else { return nil }
        self.id = id
        vendorID = row["vendor_id"]?.int
        vendorName = row["vendor_name"]?.string ?? ""
        number = row["bill_number"]?.string
        receivedDate = row["received_date"]?.string
        dueDate = row["due_date"]?.string
        status = row["status"]?.string ?? "unpaid"
        amountCents = Cents.from(row["amount"]) ?? row["amount_cents"]?.int ?? 0
        notes = row["notes"]?.string
        ledgerTxnID = row["ledger_txn_id"]?.int
        paidAt = row["paid_at"]?.string
        category = row["category"]?.string
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    var row: JSONObject {
        JSONObject([
            ("bill_id", .int(id)), ("vendor_id", vendorID.map { .int($0) } ?? .null), ("vendor_name", .string(vendorName)), ("bill_number", .optional(number)),
            ("received_date", .optional(receivedDate)), ("due_date", .optional(dueDate)), ("status", .string(status)), ("amount", Cents.json(amountCents)),
            ("notes", .optional(notes)), ("ledger_txn_id", ledgerTxnID.map { .int($0) } ?? .null), ("paid_at", .optional(paidAt)),
            ("category", .optional(category)), ("created_at", .string(createdAt)), ("updated_at", .string(updatedAt)),
        ])
    }

    public var isPaid: Bool { status == "paid" }
    public var isVoid: Bool { status == "void" }
    public func isLate(today: String = Clock.today()) -> Bool { !isPaid && !isVoid && (dueDate ?? "9999") < today }
}

/// Which of the two a file is kept with.
public enum PaperKind: String {
    case invoice, bill
    var folder: String { self == .invoice ? "Invoices" : "Bills" }
}

public enum Statuses {
    public static let invoice = ["draft", "sent", "paid", "overdue", "void", "estimate"]
    public static let bill = ["unpaid", "scheduled", "paid", "void"]
}

extension ResourceStore {
    public static let invoicesFile = "Invoices/invoices.json"
    public static let lineItemsFile = "Invoices/invoice_line_items.json"
    public static let paymentsFile = "Invoices/invoice_payments.json"
    public static let billsFile = "Bills/bills.json"

    // MARK: small helpers

    /// "" and spaces become nothing.
    func tidy(_ text: String?) -> String? {
        let t = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? nil : t
    }

    /// A date that may be left empty; when given it has to be a real day.
    func optionalDay(_ text: String?, called name: String) throws -> String? {
        guard let t = tidy(text) else { return nil }
        let day = String(t.prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("The \(name) \"\(t)\" isn't a real date.") }
        return day
    }

    /// The files in a folder (not its folders, not hidden ones), by name.
    func filesIn(_ folder: URL) -> [Receipt] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        return names.compactMap { name in
            let at = folder.appendingPathComponent(name)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: at.path, isDirectory: &isFolder), !isFolder.boolValue else { return nil }
            return Receipt(name: name, bytes: (try? FileManager.default.attributesOfItem(atPath: at.path)[.size] as? Int) ?? 0, url: at)
        }
    }

    /// Copies a file into a folder under its own name (spaces become underscores; a second one of the name gets _1).
    @discardableResult
    func copyIn(_ source: URL, to folder: URL) throws -> Receipt {
        try mustBeThere()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = try Naming.freeName(in: folder, for: source.lastPathComponent)
        let to = folder.appendingPathComponent(name)
        do { try FileManager.default.copyItem(at: source, to: to) } catch { throw FileProblem("Could not copy \"\(source.lastPathComponent)\": \(error.localizedDescription)") }
        noteCreated(to)
        return Receipt(name: name, bytes: (try? FileManager.default.attributesOfItem(atPath: to.path)[.size] as? Int) ?? 0, url: to)
    }

    /// Removes a folder: to the Trash when it holds anything, else simply away.
    func discard(folder: URL) throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let holds = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])?.contains { item in
            guard let url = item as? URL else { return false }
            return !url.lastPathComponent.hasPrefix(".") && ((try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false)
        }) ?? false
        if holds { try trash(folder) } else { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: invoices

    /// Every invoice, the one made last first.
    public func invoices() throws -> [Invoice] {
        try rows(ResourceStore.invoicesFile).compactMap { Invoice($0) }.sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id > $1.id }
    }

    public func invoice(_ id: Int) throws -> Invoice {
        guard let found = try rows(ResourceStore.invoicesFile).compactMap({ Invoice($0) }).first(where: { $0.id == id }) else { throw FileProblem("That invoice is no longer there.") }
        return found
    }

    /// The lines of an invoice, in their order.
    public func lineItems(of invoiceID: Int) throws -> [LineItem] {
        try rows(ResourceStore.lineItemsFile).enumerated().compactMap { LineItem($1, order: $0) }.filter { $0.invoiceID == invoiceID }
            .sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.id < $1.id }
    }

    /// The typed lines that say anything, with each one's amount, and their sum.
    public static func worked(_ items: [LineItemInput]) -> (lines: [LineItemInput], subtotal: Int) {
        let lines = items.compactMap { item -> LineItemInput? in
            let words = item.description.trimmingCharacters(in: .whitespacesAndNewlines)
            return words.isEmpty ? nil : LineItemInput(description: words, quantity: item.quantity.isFinite ? item.quantity : 0, unitPriceCents: item.unitPriceCents)
        }
        return (lines, lines.reduce(0) { $0 + LineItem.amount(quantity: $1.quantity, unitPriceCents: $1.unitPriceCents) })
    }

    private func checkedInvoice(number: String, customer: String, issueDate: String?, dueDate: String?, ignoring id: Int?, among rows: [JSONObject]) throws
        -> (number: String, customer: String, issue: String?, due: String?) {
        let n = number.trimmingCharacters(in: .whitespacesAndNewlines), c = customer.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { throw FileProblem("Give the invoice a number.") }
        if c.isEmpty { throw FileProblem("Say who the invoice is for.") }
        if rows.contains(where: { $0["invoice_number"]?.string == n && $0["invoice_id"]?.int != id }) { throw FileProblem("There is already an invoice numbered \(n).") }
        return (n, c, try optionalDay(issueDate, called: "issue date"), try optionalDay(dueDate, called: "due date"))
    }

    private func write(lines: [LineItemInput], of invoiceID: Int) throws {
        var all = try rows(ResourceStore.lineItemsFile).filter { $0["invoice_id"]?.int != invoiceID }
        for (i, line) in lines.enumerated() {
            let id = try newID("invoice_line_items", among: all, key: "item_id")
            all.append(JSONObject([
                ("item_id", .int(id)), ("invoice_id", .int(invoiceID)), ("sort_order", .int(i)), ("description", .string(line.description)),
                ("quantity", line.quantity == line.quantity.rounded() && abs(line.quantity) < 1e12 ? .int(Int(line.quantity)) : .double(line.quantity)),
                ("unit_price", Cents.json(line.unitPriceCents)), ("total", Cents.json(LineItem.amount(quantity: line.quantity, unitPriceCents: line.unitPriceCents))),
            ]))
        }
        try write(all, to: ResourceStore.lineItemsFile)
    }

    /// A new invoice, as a draft. Its amount is the sum of its lines; with no lines, `amount` is used. Tax is added on top.
    @discardableResult
    /// `estimate`: it is a price offered, not yet a bill (see `convertEstimate`).
    public func createInvoice(number: String, customer: String, issueDate: String? = nil, dueDate: String? = nil, items: [LineItemInput] = [],
                              amount: Int = 0, tax: Int = 0, notes: String? = nil, category: String? = nil, estimate: Bool = false) throws -> Invoice {
        var rows = try self.rows(ResourceStore.invoicesFile)
        let ok = try checkedInvoice(number: number, customer: customer, issueDate: issueDate, dueDate: dueDate, ignoring: nil, among: rows)
        let worked = ResourceStore.worked(items)
        let subtotal = worked.lines.isEmpty ? amount : worked.subtotal
        if tax < 0 { throw FileProblem("The tax can't be below zero.") }
        if subtotal + tax <= 0 { throw FileProblem("An invoice needs an amount above zero: add a line, or type the amount.") }
        let stamp = Clock.stamp()
        var invoice = Invoice(JSONObject([("invoice_id", .int(try newID("invoices", among: rows, key: "invoice_id")))]))!
        invoice.number = ok.number
        invoice.customerName = ok.customer
        invoice.issueDate = ok.issue
        invoice.dueDate = ok.due
        invoice.status = estimate ? "estimate" : "draft"
        invoice.subtotalCents = subtotal
        invoice.taxCents = tax
        invoice.totalCents = subtotal + tax
        invoice.notes = tidy(notes)
        invoice.category = tidy(category)
        invoice.createdAt = stamp
        invoice.updatedAt = stamp
        // the lines first: an invoice in the list always has its lines
        if !worked.lines.isEmpty { try write(lines: worked.lines, of: invoice.id) }
        rows.append(invoice.row)
        try write(rows, to: ResourceStore.invoicesFile)
        return invoice
    }

    /// Changes an invoice and works its totals out again. `items` nil leaves its lines as they are.
    @discardableResult
    public func updateInvoice(id: Int, number: String? = nil, customer: String, issueDate: String?, dueDate: String?, items: [LineItemInput]?,
                              amount: Int? = nil, tax: Int, notes: String?, category: String?? = nil) throws -> Invoice {
        var rows = try self.rows(ResourceStore.invoicesFile)
        guard let i = rows.firstIndex(where: { $0["invoice_id"]?.int == id }), var invoice = Invoice(rows[i]) else { throw FileProblem("That invoice is no longer there.") }
        let ok = try checkedInvoice(number: number ?? invoice.number, customer: customer, issueDate: issueDate, dueDate: dueDate, ignoring: id, among: rows)
        let worked = ResourceStore.worked(items ?? [])
        let subtotal = (items != nil && !worked.lines.isEmpty) ? worked.subtotal : (amount ?? invoice.subtotalCents)
        if tax < 0 { throw FileProblem("The tax can't be below zero.") }
        if subtotal + tax <= 0 { throw FileProblem("An invoice needs an amount above zero: add a line, or type the amount.") }
        // The money of a paid invoice is in the Ledger already (one line when it was marked paid, or one for each
        // payment). Changing its total would leave the two saying different things, so that is refused; the
        // customer, the dates, the notes and the category can still be changed.
        if subtotal + tax != invoice.totalCents {
            if invoice.isPaid {
                throw FileProblem("Invoice \(invoice.number) is paid, and the Ledger holds what was paid. To change its amount, use Mark unpaid first (or, if it was paid by payments, delete a payment), then change it.")
            }
            let paid = try paidSum(id)
            if subtotal + tax < paid {
                throw FileProblem("$\(Cents.plain(paid)) has already been paid on invoice \(invoice.number): its amount can't be less than that.")
            }
        }
        invoice.number = ok.number
        invoice.customerName = ok.customer
        invoice.issueDate = ok.issue
        invoice.dueDate = ok.due
        invoice.notes = tidy(notes)
        if let category { invoice.category = tidy(category) }
        invoice.subtotalCents = subtotal
        invoice.taxCents = tax
        invoice.totalCents = subtotal + tax
        invoice.updatedAt = Clock.stamp()
        if items != nil { try write(lines: worked.lines, of: id) }
        rows[i] = invoice.row.over(rows[i])
        try write(rows, to: ResourceStore.invoicesFile)
        return invoice
    }

    private func paidSum(_ invoiceID: Int) throws -> Int {
        try rows(ResourceStore.paymentsFile).compactMap { Payment($0) }.filter { $0.invoiceID == invoiceID }.reduce(0) { $0 + $1.amountCents }
    }

    /// Sets an invoice's state. To "paid": what is still owed goes into the ledger as Income, dated today. Away
    /// from "paid": that transaction is taken out again. An invoice paid in full by its payments can't be reopened
    /// here; one of its payments has to be deleted.
    @discardableResult
    public func setInvoiceStatus(id: Int, to status: String, today: String = Clock.today()) throws -> Invoice {
        guard Statuses.invoice.contains(status) else { throw FileProblem("\"\(status)\" is not a state an invoice can have.") }
        var rows = try self.rows(ResourceStore.invoicesFile)
        guard let i = rows.firstIndex(where: { $0["invoice_id"]?.int == id }), var invoice = Invoice(rows[i]) else { throw FileProblem("That invoice is no longer there.") }
        let stamp = Clock.stamp()
        if invoice.isEstimate, status == "paid" { throw FileProblem("\(invoice.number) is an estimate: nothing is owed on it yet. Turn it into an invoice first.") }
        if status == "estimate", !invoice.isEstimate, try paidSum(id) > 0 { throw FileProblem("Money was already received on invoice \(invoice.number), so it can't go back to being an estimate.") }
        if status == "paid", !invoice.isPaid {
            if invoice.ledgerTxnID == nil {
                let balance = abs(invoice.totalCents) - (try paidSum(id))
                if balance > 0 {
                    invoice.ledgerTxnID = try addTransaction(date: today, type: LedgerType.income.key, counterparty: invoice.customerLine, amount: balance, category: invoice.category, notes: "Invoice \(invoice.number) paid").id
                }
            }
            invoice.paidAt = stamp
        } else if status != "paid", invoice.isPaid {
            if invoice.ledgerTxnID == nil, try paidSum(id) >= abs(invoice.totalCents) {
                throw FileProblem("This invoice was paid by the payments recorded on it. Delete a payment to reopen it.")
            }
            if let txn = invoice.ledgerTxnID { try deleteTransaction(id: txn) }
            invoice.paidAt = nil
            invoice.ledgerTxnID = nil
        }
        invoice.status = status
        invoice.updatedAt = stamp
        rows[i] = invoice.row.over(rows[i])
        try write(rows, to: ResourceStore.invoicesFile)
        return invoice
    }

    /// Removes an invoice with its lines and its list of payments. Its files go to the Trash. Money already
    /// recorded in the ledger for it stays in the ledger.
    public func deleteInvoice(id: Int) throws {
        var rows = try self.rows(ResourceStore.invoicesFile)
        guard let i = rows.firstIndex(where: { $0["invoice_id"]?.int == id }) else { return }
        try discard(folder: url("Invoices/\(id)"))
        rows.remove(at: i)
        try write(rows, to: ResourceStore.invoicesFile)
        let lines = try self.rows(ResourceStore.lineItemsFile)
        if lines.contains(where: { $0["invoice_id"]?.int == id }) { try write(lines.filter { $0["invoice_id"]?.int != id }, to: ResourceStore.lineItemsFile) }
        let payments = try self.rows(ResourceStore.paymentsFile)
        if payments.contains(where: { $0["invoice_id"]?.int == id }) { try write(payments.filter { $0["invoice_id"]?.int != id }, to: ResourceStore.paymentsFile) }
    }

    /// The list as a .csv: number, customer, issued, due, status, subtotal, tax, total, paid_at, notes.
    public func invoicesCSV(_ list: [Invoice]) -> Data {
        CSV.data(header: ["number", "customer", "issued", "due", "status", "subtotal", "tax", "total", "paid_at", "notes"], rows: list.map {
            [$0.number, $0.customerName, $0.issueDate ?? "", $0.dueDate ?? "", $0.status, Cents.plain($0.subtotalCents), Cents.plain($0.taxCents), Cents.plain($0.totalCents), $0.paidAt ?? "", $0.notes ?? ""]
        })
    }

    // MARK: payments

    private func paymentFolder(_ invoiceID: Int, _ paymentID: Int) -> URL { url("Invoices/\(invoiceID)/payments/\(paymentID)") }

    /// An invoice's payments, the earliest first, and what is still owed.
    public func payments(of invoiceID: Int) throws -> PaymentsSummary {
        let invoice = try self.invoice(invoiceID)
        var list = try rows(ResourceStore.paymentsFile).compactMap { Payment($0) }.filter { $0.invoiceID == invoiceID }
            .sorted { $0.date != $1.date ? $0.date < $1.date : $0.id < $1.id }
        for i in list.indices { list[i].receipts = filesIn(paymentFolder(invoiceID, list[i].id)) }
        let paid = list.reduce(0) { $0 + $1.amountCents }
        return PaymentsSummary(payments: list, totalCents: invoice.totalCents, paidCents: paid, balanceCents: max(0, invoice.totalCents - paid), status: invoice.status, markedPaid: invoice.ledgerTxnID != nil)
    }

    /// What was taken off each invoice by credit notes: counted as "paid" on the invoice, but no money came in.
    public func creditedByInvoice() throws -> [Int: Int] {
        var out: [Int: Int] = [:]
        for p in try rows(ResourceStore.paymentsFile).compactMap({ Payment($0) }) where p.isCredit { out[p.invoiceID, default: 0] += p.amountCents }
        return out
    }

    /// What has been paid on each invoice that has payments.
    public func paidByInvoice() throws -> [Int: Int] {
        var out: [Int: Int] = [:]
        for p in try rows(ResourceStore.paymentsFile).compactMap({ Payment($0) }) { out[p.invoiceID, default: 0] += p.amountCents }
        return out
    }

    /// Records money received against an invoice: an Income transaction in the ledger on that day. When the
    /// payments reach the total, the invoice becomes paid.
    @discardableResult
    public func addPayment(invoiceID: Int, date: String, amount: Int, method: String? = nil, notes: String? = nil) throws -> PaymentsSummary {
        var invoices = try rows(ResourceStore.invoicesFile)
        guard let i = invoices.firstIndex(where: { $0["invoice_id"]?.int == invoiceID }), var invoice = Invoice(invoices[i]) else { throw FileProblem("That invoice is no longer there.") }
        if invoice.isVoid { throw FileProblem("A payment can't be recorded on a void invoice.") }
        if amount <= 0 { throw FileProblem("The payment must be above zero.") }
        let day = String(date.trimmingCharacters(in: .whitespaces).prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("\"\(date)\" isn't a real date.") }
        if invoice.isEstimate { throw FileProblem("\(invoice.number) is an estimate. Turn it into an invoice first; a deposit is then a payment on it, and the invoice shows what is still owed.") }
        if invoice.ledgerTxnID != nil {
            throw FileProblem("Invoice \(invoice.number) was marked paid, which already put its balance in the ledger. To record the payment itself, use Mark unpaid first (that takes the ledger entry out), then record the payment.")
        }
        let owed = abs(invoice.totalCents) - (try paidSum(invoiceID))
        if amount > owed {
            throw FileProblem(owed <= 0 ? "Invoice \(invoice.number) is already paid in full." : "That is more than the $\(Cents.plain(owed)) still owed on invoice \(invoice.number).")
        }
        var payments = try rows(ResourceStore.paymentsFile)
        let txn = try addTransaction(date: day, type: LedgerType.income.key, counterparty: invoice.customerLine, amount: amount, category: invoice.category, notes: "Invoice \(invoice.number) payment")
        var payment = Payment(JSONObject([("payment_id", .int(try newID("invoice_payments", among: payments, key: "payment_id"))), ("invoice_id", .int(invoiceID))]))!
        payment.date = day
        payment.amountCents = amount
        payment.method = tidy(method)
        payment.notes = tidy(notes)
        payment.ledgerTxnID = txn.id
        payment.createdAt = Clock.stamp()
        payments.append(payment.row)
        try write(payments, to: ResourceStore.paymentsFile)
        if amount >= owed, !invoice.isPaid {
            invoice.status = "paid"
            invoice.paidAt = Clock.stamp()
            invoice.updatedAt = Clock.stamp()
            invoices[i] = invoice.row.over(invoices[i])
            try write(invoices, to: ResourceStore.invoicesFile)
        }
        return try self.payments(of: invoiceID)
    }

    /// Takes a payment back: its ledger transaction is removed and its files go to the Trash. An invoice that was
    /// paid by its payments goes back to "sent".
    @discardableResult
    public func deletePayment(invoiceID: Int, paymentID: Int) throws -> PaymentsSummary {
        var payments = try rows(ResourceStore.paymentsFile)
        guard let at = payments.firstIndex(where: { $0["payment_id"]?.int == paymentID && $0["invoice_id"]?.int == invoiceID }), let payment = Payment(payments[at]) else {
            throw FileProblem("That payment is no longer there.")
        }
        var invoices = try rows(ResourceStore.invoicesFile)
        let i = invoices.firstIndex { $0["invoice_id"]?.int == invoiceID }
        var invoice = i.flatMap { Invoice(invoices[$0]) }
        if let invoice, invoice.ledgerTxnID != nil {
            throw FileProblem("Invoice \(invoice.number) was marked paid. Use Mark unpaid first (that takes the mark-paid ledger entry out), then delete the payment.")
        }
        if let txn = payment.ledgerTxnID { try deleteTransaction(id: txn) }
        try discard(folder: paymentFolder(invoiceID, paymentID))
        payments.remove(at: at)
        try write(payments, to: ResourceStore.paymentsFile)
        if let i, var open = invoice, open.isPaid, try paidSum(invoiceID) < open.totalCents {
            open.status = "sent"
            open.paidAt = nil
            open.updatedAt = Clock.stamp()
            invoices[i] = open.row.over(invoices[i])
            invoice = open
            try write(invoices, to: ResourceStore.invoicesFile)
        }
        return try self.payments(of: invoiceID)
    }

    @discardableResult
    public func addPaymentReceipt(invoiceID: Int, paymentID: Int, from source: URL) throws -> Receipt {
        guard try rows(ResourceStore.paymentsFile).contains(where: { $0["payment_id"]?.int == paymentID && $0["invoice_id"]?.int == invoiceID }) else { throw FileProblem("That payment is no longer there.") }
        return try copyIn(source, to: paymentFolder(invoiceID, paymentID))
    }

    // MARK: files kept with an invoice or a bill

    private func attachmentsFolder(_ kind: PaperKind, _ id: Int) -> URL { url("\(kind.folder)/\(id)/attachments") }

    public func attachments(_ kind: PaperKind, id: Int) -> [Receipt] { filesIn(attachmentsFolder(kind, id)) }

    @discardableResult
    public func addAttachment(_ kind: PaperKind, id: Int, from source: URL) throws -> Receipt { try copyIn(source, to: attachmentsFolder(kind, id)) }

    /// How many files each one has.
    public func attachmentCounts(_ kind: PaperKind, ids: [Int]) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for id in ids { let n = attachments(kind, id: id).count; if n > 0 { out[id] = n } }
        return out
    }

    // MARK: bills

    /// Every bill, the one made last first.
    public func bills() throws -> [Bill] {
        try rows(ResourceStore.billsFile).compactMap { Bill($0) }.sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id > $1.id }
    }

    private func checkedBill(vendor: String, received: String?, due: String?, amount: Int) throws -> (vendor: String, received: String?, due: String?) {
        let v = vendor.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { throw FileProblem("Say who the bill is from.") }
        if amount <= 0 { throw FileProblem("The amount must be above zero.") }
        return (v, try optionalDay(received, called: "received date"), try optionalDay(due, called: "due date"))
    }

    /// A new bill, unpaid.
    @discardableResult
    public func createBill(vendor: String, number: String? = nil, receivedDate: String? = nil, dueDate: String? = nil, amount: Int, notes: String? = nil, category: String? = nil) throws -> Bill {
        let ok = try checkedBill(vendor: vendor, received: receivedDate, due: dueDate, amount: amount)
        var rows = try self.rows(ResourceStore.billsFile)
        let stamp = Clock.stamp()
        var bill = Bill(JSONObject([("bill_id", .int(try newID("bills", among: rows, key: "bill_id")))]))!
        bill.vendorName = ok.vendor
        bill.number = tidy(number)
        bill.receivedDate = ok.received
        bill.dueDate = ok.due
        bill.status = "unpaid"
        bill.amountCents = amount
        bill.notes = tidy(notes)
        bill.category = tidy(category)
        bill.createdAt = stamp
        bill.updatedAt = stamp
        rows.append(bill.row)
        try write(rows, to: ResourceStore.billsFile)
        return bill
    }

    @discardableResult
    public func updateBill(id: Int, vendor: String, number: String?, receivedDate: String?, dueDate: String?, amount: Int, notes: String?, category: String?? = nil) throws -> Bill {
        let ok = try checkedBill(vendor: vendor, received: receivedDate, due: dueDate, amount: amount)
        var rows = try self.rows(ResourceStore.billsFile)
        guard let i = rows.firstIndex(where: { $0["bill_id"]?.int == id }), var bill = Bill(rows[i]) else { throw FileProblem("That bill is no longer there.") }
        // (as for an invoice: a paid bill's amount is in the Ledger, and the two must go on saying the same)
        if bill.isPaid, amount != bill.amountCents {
            throw FileProblem("This bill is paid, and the Ledger holds what was paid. To change its amount, use Mark unpaid first, then change it.")
        }
        bill.vendorName = ok.vendor
        bill.number = tidy(number)
        bill.receivedDate = ok.received
        bill.dueDate = ok.due
        bill.amountCents = amount
        bill.notes = tidy(notes)
        if let category { bill.category = tidy(category) }
        bill.updatedAt = Clock.stamp()
        rows[i] = bill.row.over(rows[i])
        try write(rows, to: ResourceStore.billsFile)
        return bill
    }

    /// Sets a bill's state. To "paid": its amount goes into the ledger as an Expense, dated today. Away from
    /// "paid": that transaction is taken out again.
    @discardableResult
    public func setBillStatus(id: Int, to status: String, today: String = Clock.today()) throws -> Bill {
        guard Statuses.bill.contains(status) else { throw FileProblem("\"\(status)\" is not a state a bill can have.") }
        var rows = try self.rows(ResourceStore.billsFile)
        guard let i = rows.firstIndex(where: { $0["bill_id"]?.int == id }), var bill = Bill(rows[i]) else { throw FileProblem("That bill is no longer there.") }
        let stamp = Clock.stamp()
        if status == "paid", !bill.isPaid {
            if bill.ledgerTxnID == nil {
                bill.ledgerTxnID = try addTransaction(date: today, type: LedgerType.expense.key, counterparty: Invoice.oneLine(bill.vendorName), amount: abs(bill.amountCents), category: bill.category,
                                                      notes: bill.number.map { "Bill \($0) paid" } ?? "Bill paid").id
            }
            bill.paidAt = stamp
        } else if status != "paid", bill.isPaid {
            if let txn = bill.ledgerTxnID { try deleteTransaction(id: txn) }
            bill.paidAt = nil
            bill.ledgerTxnID = nil
        }
        bill.status = status
        bill.updatedAt = stamp
        rows[i] = bill.row.over(rows[i])
        try write(rows, to: ResourceStore.billsFile)
        return bill
    }

    /// Removes a bill. Its files go to the Trash. What the ledger holds for it stays in the ledger.
    public func deleteBill(id: Int) throws {
        var rows = try self.rows(ResourceStore.billsFile)
        guard let i = rows.firstIndex(where: { $0["bill_id"]?.int == id }) else { return }
        try discard(folder: url("Bills/\(id)"))
        rows.remove(at: i)
        try write(rows, to: ResourceStore.billsFile)
    }

    /// The list as a .csv: vendor, number, received, due, status, amount, paid_at, notes.
    public func billsCSV(_ list: [Bill]) -> Data {
        CSV.data(header: ["vendor", "number", "received", "due", "status", "amount", "paid_at", "notes"], rows: list.map {
            [$0.vendorName, $0.number ?? "", $0.receivedDate ?? "", $0.dueDate ?? "", $0.status, Cents.plain($0.amountCents), $0.paidAt ?? "", $0.notes ?? ""]
        })
    }
}

// MARK: what an invoice's PDF says about the sender

/// The top of an invoice: who it is from. Taken from the Info page's files when they are there.
public struct Letterhead: Equatable {
    public var name: String
    public var dba: String?
    /// address lines, phone, email, website, EIN
    public var lines: [String]
}

extension ResourceStore {
    /// The legal name (else the resource's name), the first address, phone and email (the one marked primary when
    /// there is one), the website and the EIN.
    public func letterhead() -> Letterhead {
        let text: (JSONValue?) -> String? = { value in
            let t = value?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }
        var company: JSONObject?
        if let bytes = try? Data(contentsOf: url("BusinessInfo/company.json")), let json = try? JSON.parse(bytes) {
            company = json.object ?? json.array?.first?.object
        }
        let first: (String) -> JSONObject? = { file in
            let rows = (try? self.rows(file)) ?? []
            return rows.first { $0["is_primary"]?.bool == true || $0["is_primary"]?.int == 1 } ?? rows.first
        }
        var lines: [String] = []
        if let a = first("BusinessInfo/addresses.json") {
            if let l = text(a["line1"]) { lines.append(l) }
            if let l = text(a["line2"]) { lines.append(l) }
            let city = [text(a["city"]), text(a["state"])].compactMap { $0 }.joined(separator: ", ")
            let cityZip = [city.isEmpty ? nil : city, text(a["postal_code"])].compactMap { $0 }.joined(separator: " ")
            if !cityZip.isEmpty { lines.append(cityZip) }
        }
        if let n = text(first("BusinessInfo/phones.json")?["number"]) { lines.append(n) }
        if let e = text(first("BusinessInfo/emails.json")?["email"]) { lines.append(e) }
        if let w = text(company?["website_url"]) { lines.append(w) }
        if let e = text(company?["ein"]) { lines.append("EIN: \(e)") }
        return Letterhead(name: text(company?["legal_name"]) ?? resource.name, dba: text(company?["dba"]), lines: lines)
    }

    /// "Acme_LLC_1042.pdf": the resource's name and the invoice's number, with only letters, digits, dots, dashes and underscores.
    public func invoicePDFName(_ invoice: Invoice) -> String {
        let safe: (String) -> String = { raw in
            let mapped = raw.trimmingCharacters(in: .whitespacesAndNewlines).map { c -> Character in
                (c.isASCII && (c.isLetter || c.isNumber)) || c == "." || c == "-" || c == "_" ? c : "_"
            }
            var out = ""
            for c in mapped where !(c == "_" && out.hasSuffix("_")) { out.append(c) }
            let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            return trimmed.isEmpty ? "untitled" : trimmed
        }
        return "\(safe(resource.name))_\(safe(invoice.number)).pdf"
    }
}

// MARK: how late what is owed is

/// One step of an aging table: what is owed that is this late.
public struct AgingBucket: Identifiable, Equatable {
    public var label: String
    public var cents: Int
    public var count: Int
    public var id: String { label }
}

public enum Aging {
    public static let labels = ["Not due yet", "1–30 days late", "31–60 days late", "61–90 days late", "Over 90 days late"]

    /// Whole days from one day to another (minus when `to` is earlier); nil when either is not a day.
    public static func days(from: String, to: String) -> Int? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date: (String) -> Date? = { iso in
            let day = String(iso.prefix(10)), parts = day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, Clock.isRealDay(day) else { return nil }
            return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
        guard let a = date(from), let b = date(to) else { return nil }
        return cal.dateComponents([.day], from: a, to: b).day
    }

    /// What is owed, sorted by how far past its due date it is. Something with no due date is not late.
    public static func buckets(_ items: [(due: String?, cents: Int)], today: String = Clock.today()) -> [AgingBucket] {
        var out = labels.map { AgingBucket(label: $0, cents: 0, count: 0) }
        for item in items where item.cents > 0 {
            let late = item.due.flatMap { days(from: $0, to: today) } ?? 0
            let at = late <= 0 ? 0 : (late <= 30 ? 1 : (late <= 60 ? 2 : (late <= 90 ? 3 : 4)))
            out[at].cents += item.cents
            out[at].count += 1
        }
        return out
    }

    /// "Due in 5 days", "Due today", "12 days late"; nothing for no day.
    public static func words(due: String?, today: String = Clock.today()) -> String? {
        guard let due, let days = days(from: today, to: due) else { return nil }
        if days == 0 { return "Due today" }
        if days == 1 { return "Due tomorrow" }
        if days > 1 { return "Due in \(days) days" }
        return days == -1 ? "1 day late" : "\(-days) days late"
    }

    /// How many days, on average, paid invoices took from the day they were issued to the day they were paid.
    public static func averageDaysToPay(_ invoices: [Invoice]) -> Int? {
        let taken = invoices.compactMap { i -> Int? in
            guard i.isPaid, let issued = i.issueDate, let paid = Clock.localDay(ofStamp: i.paidAt), let d = days(from: issued, to: paid), d >= 0 else { return nil }
            return d
        }
        return taken.isEmpty ? nil : Int((Double(taken.reduce(0, +)) / Double(taken.count)).rounded())
    }

    /// A day so many days after another: "2026-12-01" + 30 → "2026-12-31".
    public static func day(_ iso: String, plus days: Int) -> String? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, Clock.isRealDay(String(iso.prefix(10))), let from = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let to = cal.date(byAdding: .day, value: days, to: from) else { return nil }
        let c = cal.dateComponents([.year, .month, .day], from: to)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
