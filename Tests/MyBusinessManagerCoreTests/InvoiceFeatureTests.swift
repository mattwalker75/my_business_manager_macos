import XCTest
@testable import MyBusinessManagerCore

/// From a quote to the last payment (UP10, version 1.1.0): estimates, deposits, late fees, credit notes, and a
/// customer's statement.
final class InvoiceFeatureTests: XCTestCase {
    func testAnEstimateOwesNothingUntilItIsTurnedIntoAnInvoice() throws {
        let b = try Bench()
        let f = b.files
        let sent = try f.createInvoice(number: "1041", customer: "Saltwater Roasters", issueDate: "2026-11-01", dueDate: "2026-12-01", amount: 240_000)
        try f.setInvoiceStatus(id: sent.id, to: "sent")
        XCTAssertEqual(f.nextEstimateNumber(), "EST-001")
        let items = [LineItemInput(description: "Brand refresh", quantity: 10, unitPriceCents: 15_000), LineItemInput(description: "Style guide", quantity: 1, unitPriceCents: 45_000)]
        let estimate = try f.createInvoice(number: "EST-001", customer: "Pinecrest Dental\n12 Main St", issueDate: "2026-12-01", dueDate: "2026-12-15", items: items, estimate: true)
        XCTAssertTrue(estimate.isEstimate)
        XCTAssertFalse(estimate.isOwed)
        XCTAssertFalse(estimate.isLate(today: "2027-06-01"), "an estimate is never late")
        XCTAssertNil(estimate.dueForAging)
        XCTAssertEqual(f.nextEstimateNumber(), "EST-002")
        // it is in no reminder, and nothing can be paid on it or marked paid
        XCTAssertEqual(f.reminders(to: "2027-12-31", today: "2026-12-26").filter { $0.kind == "invoice" }.map(\.title), ["Invoice 1041 · Saltwater Roasters"])
        XCTAssertThrowsError(try f.addPayment(invoiceID: estimate.id, date: "2026-12-02", amount: 50_000)) { XCTAssertTrue("\($0)".contains("is an estimate"), "\($0)") }
        XCTAssertThrowsError(try f.setInvoiceStatus(id: estimate.id, to: "paid"))
        XCTAssertEqual(try f.customersWhoOwe().map(\.customer), ["Saltwater Roasters"])
        XCTAssertEqual(try f.transactions().count, 0)
        // turned into an invoice: a draft dated today, the next invoice number, the same lines, the same time to pay
        let invoice = try f.convertEstimate(id: estimate.id, today: "2026-12-20")
        XCTAssertEqual(invoice.status, "draft")
        XCTAssertEqual(invoice.number, "1042", "the next one after the latest invoice")
        XCTAssertEqual(invoice.estimateNumber, "EST-001")
        XCTAssertEqual(invoice.issueDate, "2026-12-20")
        XCTAssertEqual(invoice.dueDate, "2027-01-03", "fourteen days, as the estimate gave")
        XCTAssertEqual(invoice.totalCents, 195_000)
        XCTAssertEqual(try f.lineItems(of: invoice.id).map(\.description), ["Brand refresh", "Style guide"])
        XCTAssertEqual(try f.invoice(estimate.id).estimateNumber, "EST-001", "kept in the file")
        XCTAssertThrowsError(try f.convertEstimate(id: invoice.id), "an invoice is not converted twice")
        // a deposit is a payment on it; the invoice then shows what is still owed
        let after = try f.addPayment(invoiceID: invoice.id, date: "2026-12-21", amount: 60_000, method: "Deposit")
        XCTAssertEqual(after.balanceCents, 135_000)
        XCTAssertEqual(after.receivedCents, 60_000)
        XCTAssertEqual(try f.transactions().first?.amountCents, 60_000)
        XCTAssertThrowsError(try f.setInvoiceStatus(id: invoice.id, to: "estimate"), "money came in: it can't go back to being an estimate")
        // with a number of its own asked for, and one that is taken
        let second = try f.createInvoice(number: "EST-002", customer: "Marlow & Co", amount: 10_000, estimate: true)
        XCTAssertThrowsError(try f.convertEstimate(id: second.id, number: "1041"))
        XCTAssertEqual(try f.convertEstimate(id: second.id, number: "2001", today: "2026-12-20").number, "2001")
    }

    func testALateFeeIsOneMoreLineOnAnInvoiceThatIsOwed() throws {
        let b = try Bench()
        let f = b.files
        let plain = try f.createInvoice(number: "1041", customer: "Saltwater Roasters", issueDate: "2026-11-01", dueDate: "2026-12-01", amount: 240_000)
        try f.setInvoiceStatus(id: plain.id, to: "sent")
        XCTAssertEqual(try f.suggestedLateFee(invoiceID: plain.id), 3_600, "one and a half percent of what is owed")
        let withFee = try f.addLateFee(invoiceID: plain.id, amount: 3_600)
        XCTAssertEqual(withFee.totalCents, 243_600)
        XCTAssertEqual(try f.lineItems(of: plain.id).map { "\($0.description) \($0.totalCents)" }, ["Invoice 1041 240000", "Late fee 3600"], "an invoice typed as one amount gets that amount as its first line")
        XCTAssertEqual(try f.payments(of: plain.id).balanceCents, 243_600)
        // on an invoice with lines it is simply the next line; after a part payment the offer goes by what is still owed
        let lined = try f.createInvoice(number: "1042", customer: "Pinecrest", dueDate: "2026-12-01", items: [LineItemInput(description: "Work", quantity: 2, unitPriceCents: 50_000)], tax: 5_000)
        try f.addPayment(invoiceID: lined.id, date: "2026-12-05", amount: 65_000)
        XCTAssertEqual(try f.suggestedLateFee(invoiceID: lined.id), 600)
        let fee = try f.addLateFee(invoiceID: lined.id, amount: 600, description: "Late fee, December")
        XCTAssertEqual(fee.subtotalCents, 100_600)
        XCTAssertEqual(fee.totalCents, 105_600)
        XCTAssertEqual(try f.lineItems(of: lined.id).last?.description, "Late fee, December")
        // not on one that is paid, void or an estimate; not a fee of nothing
        try f.setInvoiceStatus(id: plain.id, to: "paid")
        XCTAssertThrowsError(try f.addLateFee(invoiceID: plain.id, amount: 100))
        XCTAssertThrowsError(try f.addLateFee(invoiceID: lined.id, amount: 0))
        let estimate = try f.createInvoice(number: "EST-001", customer: "X", amount: 100, estimate: true)
        XCTAssertThrowsError(try f.addLateFee(invoiceID: estimate.id, amount: 100))
        XCTAssertEqual(try f.suggestedLateFee(invoiceID: plain.id), 0)
    }

    func testACreditNoteTakesOffWhatIsOwedAndPutsNothingInTheLedger() throws {
        let b = try Bench()
        let f = b.files
        let invoice = try f.createInvoice(number: "1041", customer: "Saltwater Roasters", issueDate: "2026-11-01", dueDate: "2026-12-01", amount: 240_000)
        try f.setInvoiceStatus(id: invoice.id, to: "sent")
        try f.addPayment(invoiceID: invoice.id, date: "2026-11-20", amount: 100_000)
        var s = try f.addCredit(invoiceID: invoice.id, date: "2026-12-02", amount: 40_000, reason: "Two hours not worked on the 14th")
        XCTAssertEqual(s.balanceCents, 100_000)
        XCTAssertEqual(s.creditCents, 40_000)
        XCTAssertEqual(s.receivedCents, 100_000)
        XCTAssertEqual(try f.transactions().count, 1, "no money moved: only the payment is in the Ledger")
        let credit = try XCTUnwrap(s.payments.last)
        XCTAssertTrue(credit.isCredit)
        XCTAssertEqual(f.creditNoteNumber(credit), "CN-1041-1")
        XCTAssertThrowsError(try f.addCredit(invoiceID: invoice.id, date: "2026-12-02", amount: 100_001)) { XCTAssertTrue("\($0)".contains("$1000.00 still owed"), "\($0)") }
        // marking it paid now puts only what is still owed into the Ledger
        try f.setInvoiceStatus(id: invoice.id, to: "paid")
        XCTAssertEqual(try f.transactions().map(\.amountCents).sorted(), [100_000, 100_000])
        try f.setInvoiceStatus(id: invoice.id, to: "sent")
        // a credit for all that is left settles it; taking the credit back reopens it
        s = try f.addCredit(invoiceID: invoice.id, date: "2026-12-03", amount: 100_000)
        XCTAssertEqual(s.status, "paid")
        XCTAssertEqual(s.balanceCents, 0)
        XCTAssertEqual(f.creditNoteNumber(try XCTUnwrap(s.payments.last)), "CN-1041-2")
        s = try f.deletePayment(invoiceID: invoice.id, paymentID: try XCTUnwrap(s.payments.last?.id))
        XCTAssertEqual(s.status, "sent")
        XCTAssertEqual(s.balanceCents, 100_000)
        XCTAssertEqual(try f.transactions().count, 1)
        // not against one that is settled or void
        try f.setInvoiceStatus(id: invoice.id, to: "void")
        XCTAssertThrowsError(try f.addCredit(invoiceID: invoice.id, date: "2026-12-03", amount: 100))
    }

    func testAStatementListsEverythingOneCustomerStillOwes() throws {
        let b = try Bench()
        let f = b.files
        let a = try f.createInvoice(number: "1041", customer: "Saltwater Roasters\n4 Harbor Lane", issueDate: "2026-10-01", dueDate: "2026-10-31", amount: 240_000)
        let c = try f.createInvoice(number: "1043", customer: "saltwater roasters", issueDate: "2026-12-10", dueDate: "2027-01-09", amount: 50_000)
        let paid = try f.createInvoice(number: "1040", customer: "Saltwater Roasters", issueDate: "2026-09-01", dueDate: "2026-09-30", amount: 10_000)
        let draft = try f.createInvoice(number: "1044", customer: "Saltwater Roasters", amount: 99_900)
        let other = try f.createInvoice(number: "1042", customer: "Pinecrest Dental", issueDate: "2026-12-01", dueDate: "2026-12-31", amount: 320_000)
        _ = try f.createInvoice(number: "EST-001", customer: "Saltwater Roasters", amount: 77_700, estimate: true)
        for id in [a.id, c.id, paid.id, other.id] { try f.setInvoiceStatus(id: id, to: "sent") }
        try f.setInvoiceStatus(id: paid.id, to: "paid")
        try f.addPayment(invoiceID: a.id, date: "2026-11-05", amount: 40_000)
        _ = draft
        XCTAssertEqual(try f.customersWhoOwe().map { "\($0.customer) \($0.balanceCents) \($0.count)" }, ["Pinecrest Dental 320000 1", "Saltwater Roasters 250000 2"], "a draft and an estimate are not yet owed; the name's capitals don't matter")
        let s = try f.customerStatement(for: "Saltwater Roasters", today: "2026-12-26")
        XCTAssertEqual(s.lines.map(\.number), ["1041", "1043"], "the earliest first; what is paid, a draft and an estimate are not on it")
        XCTAssertEqual(s.lines.map(\.balanceCents), [200_000, 50_000])
        XCTAssertEqual(s.lines.map(\.paidCents), [40_000, 0])
        XCTAssertEqual(s.lines.map(\.daysLate), [56, 0])
        XCTAssertEqual(s.totalCents, 250_000)
        XCTAssertEqual(s.overdueCents, 200_000)
        XCTAssertEqual(s.customerBox, "Saltwater Roasters\n4 Harbor Lane", "the fullest name and address they were ever billed under")
        XCTAssertEqual(try f.customerStatement(for: "Nobody", today: "2026-12-26").lines, [])
    }
}
