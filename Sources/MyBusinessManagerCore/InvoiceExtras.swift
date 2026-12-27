// From a quote to the last payment (version 1.1.0): estimates that become invoices, a late fee on an invoice
// that is overdue, credit notes, and a statement of everything one customer owes. A deposit needs nothing new:
// it is a payment recorded on the invoice before the work is done, and the invoice shows what is still owed.
import Foundation

extension ResourceStore {
    // MARK: estimates

    /// Turns an estimate into an invoice: a draft dated today, under a number of the invoices' own (the
    /// estimate's number is kept beside it). Its lines, customer and notes are as they were. `number` nil takes
    /// the next one after the latest invoice.
    @discardableResult
    public func convertEstimate(id: Int, number: String? = nil, today: String = Clock.today()) throws -> Invoice {
        var rows = try self.rows(ResourceStore.invoicesFile)
        guard let i = rows.firstIndex(where: { $0["invoice_id"]?.int == id }), var invoice = Invoice(rows[i]) else { throw FileProblem("That estimate is no longer there.") }
        guard invoice.isEstimate else { throw FileProblem("\(invoice.number) is already an invoice.") }
        let all = rows.compactMap { Invoice($0) }
        let taken = all.map(\.number)
        var wanted = (number ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if wanted.isEmpty {
            // the next number after the latest real invoice; with none yet, the estimate's own number stays
            let last = all.filter { !$0.isEstimate }.max { $0.id < $1.id }?.number
            wanted = Invoice.numberAfter(last, taken: taken)
            if wanted.isEmpty { wanted = invoice.number }
        }
        if wanted != invoice.number, taken.contains(wanted) { throw FileProblem("There is already an invoice numbered \(wanted).") }
        // how long the customer was given to pay stays the same, counted from today
        if let issued = invoice.issueDate, let due = invoice.dueDate, let span = Aging.days(from: issued, to: due), span >= 0 { invoice.dueDate = Aging.day(today, plus: span) }
        else if invoice.dueDate.map({ $0 < today }) ?? true { invoice.dueDate = Aging.day(today, plus: 30) }
        if wanted != invoice.number { invoice.estimateNumber = invoice.number }
        invoice.number = wanted
        invoice.issueDate = today
        invoice.status = "draft"
        invoice.updatedAt = Clock.stamp()
        rows[i] = invoice.row.over(rows[i])
        try write(rows, to: ResourceStore.invoicesFile)
        return invoice
    }

    /// A number to offer for the next estimate ("EST-001", then one after the latest estimate's).
    public func nextEstimateNumber() -> String {
        let all = (try? invoices()) ?? []
        let last = all.filter(\.isEstimate).max { $0.id < $1.id }?.number
        let next = Invoice.numberAfter(last, taken: all.map(\.number))
        if !next.isEmpty { return next }
        return Invoice.numberAfter("EST-000", taken: all.map(\.number))
    }

    // MARK: a late fee

    /// What a late fee would usually be: one and a half percent of what is still owed, at least a dollar.
    public func suggestedLateFee(invoiceID: Int) throws -> Int {
        guard try invoice(invoiceID).isOwed else { return 0 }
        let owed = try payments(of: invoiceID).balanceCents
        return owed <= 0 ? 0 : max(100, (Double(owed) * 0.015).nearestWhole)
    }

    /// Adds a late fee to an invoice that is owed: one more line on it, so the total and what is owed go up by
    /// that much. (Whether a fee may be charged is between the business and its customer: the invoice's own
    /// terms have to allow it.)
    @discardableResult
    public func addLateFee(invoiceID: Int, amount: Int, description: String = "Late fee") throws -> Invoice {
        var rows = try self.rows(ResourceStore.invoicesFile)
        guard let i = rows.firstIndex(where: { $0["invoice_id"]?.int == invoiceID }), var invoice = Invoice(rows[i]) else { throw FileProblem("That invoice is no longer there.") }
        guard invoice.isOwed else { throw FileProblem("A late fee goes on an invoice that is still owed. Invoice \(invoice.number) is \(invoice.status).") }
        if amount <= 0 { throw FileProblem("The fee must be above zero.") }
        let words = description.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = try self.rows(ResourceStore.lineItemsFile)
        var own = lines.filter { $0["invoice_id"]?.int == invoiceID }
        // an invoice typed as one amount, with no lines: that amount becomes its first line, so that the fee can be a second
        if own.isEmpty {
            let first = JSONObject([("item_id", .int(try newID("invoice_line_items", among: lines, key: "item_id"))), ("invoice_id", .int(invoiceID)), ("sort_order", .int(0)),
                                    ("description", .string("Invoice \(invoice.number)")), ("quantity", .int(1)), ("unit_price", Cents.json(invoice.subtotalCents)), ("total", Cents.json(invoice.subtotalCents))])
            lines.append(first)
            own = [first]
        }
        let order = (own.compactMap { $0["sort_order"]?.int }.max() ?? -1) + 1
        lines.append(JSONObject([("item_id", .int(try newID("invoice_line_items", among: lines, key: "item_id"))), ("invoice_id", .int(invoiceID)), ("sort_order", .int(order)),
                                 ("description", .string(words.isEmpty ? "Late fee" : words)), ("quantity", .int(1)), ("unit_price", Cents.json(amount)), ("total", Cents.json(amount))]))
        try write(lines, to: ResourceStore.lineItemsFile)
        invoice.subtotalCents += amount
        invoice.totalCents += amount
        invoice.updatedAt = Clock.stamp()
        rows[i] = invoice.row.over(rows[i])
        try write(rows, to: ResourceStore.invoicesFile)
        return invoice
    }

    // MARK: credit notes

    /// Gives a customer credit against an invoice: its amount comes off what is owed, and nothing goes into the
    /// Ledger, because no money moved. (Money that was already received and is handed back is a refund: an
    /// Expense, or a smaller Income, added in the Ledger.) A credit for all that is still owed settles the invoice.
    @discardableResult
    public func addCredit(invoiceID: Int, date: String, amount: Int, reason: String? = nil) throws -> PaymentsSummary {
        var invoices = try rows(ResourceStore.invoicesFile)
        guard let i = invoices.firstIndex(where: { $0["invoice_id"]?.int == invoiceID }), var invoice = Invoice(invoices[i]) else { throw FileProblem("That invoice is no longer there.") }
        guard invoice.isOwed else { throw FileProblem("A credit note goes against an invoice that is still owed. Invoice \(invoice.number) is \(invoice.status).") }
        if amount <= 0 { throw FileProblem("The credit must be above zero.") }
        let day = String(date.trimmingCharacters(in: .whitespaces).prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("\"\(date)\" isn't a real date.") }
        let owed = abs(invoice.totalCents) - (try paidByInvoice()[invoiceID] ?? 0)
        if amount > owed { throw FileProblem("That is more than the $\(Cents.plain(max(0, owed))) still owed on invoice \(invoice.number).") }
        var payments = try rows(ResourceStore.paymentsFile)
        var credit = Payment(JSONObject([("payment_id", .int(try newID("invoice_payments", among: payments, key: "payment_id"))), ("invoice_id", .int(invoiceID))]))!
        credit.date = day
        credit.amountCents = amount
        credit.method = "Credit note"
        credit.notes = tidy(reason)
        credit.isCredit = true
        credit.createdAt = Clock.stamp()
        payments.append(credit.row)
        try write(payments, to: ResourceStore.paymentsFile)
        if amount >= owed {
            invoice.status = "paid"
            invoice.paidAt = Clock.stamp()
            invoice.updatedAt = Clock.stamp()
            invoices[i] = invoice.row.over(invoices[i])
            try write(invoices, to: ResourceStore.invoicesFile)
        }
        return try self.payments(of: invoiceID)
    }

    /// The number a credit note is known by: the invoice's, and which of its credits it is ("CN-1042-1").
    public func creditNoteNumber(_ credit: Payment) -> String {
        let invoice = try? self.invoice(credit.invoiceID)
        let own = ((try? payments(of: credit.invoiceID).payments) ?? []).filter(\.isCredit)
        let place = (own.firstIndex { $0.id == credit.id } ?? 0) + 1
        return "CN-\(invoice?.number ?? String(credit.invoiceID))-\(place)"
    }

    // MARK: a customer's statement

    /// Everyone who owes something, by the first line of their name, the largest balance first.
    public func customersWhoOwe() throws -> [(customer: String, balanceCents: Int, count: Int)] {
        let paid = try paidByInvoice()
        // (one customer whatever capitals their name was typed in; shown as on their earliest invoice)
        var sums: [String: (Int, Int)] = [:], shown: [String: String] = [:]
        for invoice in try invoices().sorted(by: { $0.id < $1.id }) where invoice.isOwed && invoice.status != "draft" {
            let owed = max(0, invoice.totalCents - (paid[invoice.id] ?? 0))
            if owed == 0 { continue }
            let key = invoice.customerLine.lowercased()
            if shown[key] == nil { shown[key] = invoice.customerLine }
            sums[key, default: (0, 0)].0 += owed
            sums[key, default: (0, 0)].1 += 1
        }
        return sums.map { (customer: shown[$0.key] ?? $0.key, balanceCents: $0.value.0, count: $0.value.1) }.sorted { $0.balanceCents != $1.balanceCents ? $0.balanceCents > $1.balanceCents : $0.customer < $1.customer }
    }

    /// Everything one customer owes: each invoice that was sent and is not settled, the earliest first.
    public func customerStatement(for customer: String, today: String = Clock.today()) throws -> CustomerStatement {
        let wanted = customer.trimmingCharacters(in: .whitespaces).lowercased()
        let paid = try paidByInvoice()
        var lines: [CustomerStatement.Line] = [], address = ""
        for invoice in try invoices() where invoice.isOwed && invoice.status != "draft" && invoice.customerLine.lowercased() == wanted {
            let got = paid[invoice.id] ?? 0, owed = max(0, invoice.totalCents - got)
            if owed == 0 { continue }
            let late = invoice.dueDate.flatMap { Aging.days(from: $0, to: today) }.map { max(0, $0) } ?? 0
            lines.append(CustomerStatement.Line(number: invoice.number, issued: invoice.issueDate, due: invoice.dueDate, totalCents: invoice.totalCents, paidCents: got, balanceCents: owed, daysLate: late))
            if invoice.customerName.count > address.count { address = invoice.customerName }
        }
        lines.sort { ($0.issued ?? "") != ($1.issued ?? "") ? ($0.issued ?? "") < ($1.issued ?? "") : $0.number < $1.number }
        let name = (try invoices().first { $0.customerLine.lowercased() == wanted }?.customerLine) ?? customer
        return CustomerStatement(customer: name, customerBox: address.isEmpty ? name : address, asOf: today, lines: lines)
    }
}

/// Everything one customer owes on a day.
public struct CustomerStatement: Equatable {
    public struct Line: Equatable, Identifiable {
        public var number: String
        public var issued: String?
        public var due: String?
        public var totalCents: Int
        /// money received and credits given
        public var paidCents: Int
        public var balanceCents: Int
        /// 0 when it is not due yet
        public var daysLate: Int
        public var id: String { number }
    }
    public var customer: String
    /// the name and address as on their invoices
    public var customerBox: String
    public var asOf: String
    public var lines: [Line]
    public var totalCents: Int { lines.reduce(0) { $0 + $1.balanceCents } }
    public var overdueCents: Int { lines.filter { $0.daysLate > 0 }.reduce(0) { $0 + $1.balanceCents } }
}
