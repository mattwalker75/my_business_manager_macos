import XCTest
@testable import MyBusinessManagerCore

final class LedgerTests: XCTestCase {
    private func text(_ b: Bench, _ path: String) -> String { (try? String(contentsOf: b.files.url(path), encoding: .utf8)) ?? "" }

    func testTheKindDecidesTheSignAndTheYearFileIsWritten() throws {
        let b = try Bench()
        let paid = try b.files.addTransaction(date: "2026-12-23", type: "Expense", counterparty: " Coastal Fiber ", amount: 8_900, category: "Utilities", notes: "Internet, December")
        let got = try b.files.addTransaction(date: "2026-12-02", type: "Income", counterparty: "Pinecrest Dental", amount: 320_000)
        let owner = try b.files.addTransaction(date: "2026-12-18", type: "Capital Contribution", counterparty: "Dana", amount: 200_000)
        XCTAssertEqual(paid.amountCents, -8_900)
        XCTAssertEqual(paid.counterparty, "Coastal Fiber")
        XCTAssertEqual(got.amountCents, 320_000)
        XCTAssertEqual(owner.amountCents, 200_000)
        XCTAssertEqual(try b.files.balance(), 511_100)
        XCTAssertEqual(try b.files.transactions().map(\.id), [paid.id, owner.id, got.id], "the latest first")
        let csv = text(b, "Financials/2026/transactions.csv").components(separatedBy: "\n")
        XCTAssertEqual(csv[0], "date,year,type,category,counterparty,amount,notes,receipts_dir")
        XCTAssertEqual(csv[1], "2026-12-23,2026,Expense,Utilities,Coastal Fiber,-89.00,\"Internet, December\",\(paid.receiptsDir!)")
        XCTAssertTrue(b.exists("Financials/2026/\(paid.receiptsDir!)"))
        XCTAssertTrue(paid.receiptsDir!.hasPrefix("receipts/12/23/Coastal_Fiber_"))
        // dollars in the file, as the web version wrote them
        XCTAssertTrue(text(b, "Financials/transactions.json").contains("\"amount\": -89"))
    }

    func testWhatIsNotATransactionIsRefused() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.addTransaction(date: "2026-02-31", type: "Expense", counterparty: "A", amount: 100))
        XCTAssertThrowsError(try b.files.addTransaction(date: "2026-02-01", type: "Gift", counterparty: "A", amount: 100))
        XCTAssertThrowsError(try b.files.addTransaction(date: "2026-02-01", type: "Expense", counterparty: "  ", amount: 100))
        XCTAssertThrowsError(try b.files.addTransaction(date: "2026-02-01", type: "Expense", counterparty: "A", amount: 0))
        XCTAssertThrowsError(try b.files.addTransaction(date: "2026-02-01", type: "Expense", counterparty: "A", amount: -5))
        XCTAssertEqual(try b.files.transactions().count, 0)
    }

    func testChangingTheYearMovesTheReceiptsAndBothYearFiles() throws {
        let b = try Bench()
        let t = try b.files.addTransaction(date: "2026-01-03", type: "Expense", counterparty: "Dockside", amount: 140_000)
        try b.files.addReceipt(to: t, from: b.file("rent receipt.pdf"))
        XCTAssertEqual(b.files.receipts(of: t).map(\.name), ["rent_receipt.pdf"])
        let moved = try b.files.updateTransaction(id: t.id, date: "2025-12-30", type: "Expense", counterparty: "Dockside", amount: 135_000, category: "Rent & lease", notes: nil)
        XCTAssertEqual(moved.year, 2025)
        XCTAssertEqual(moved.amountCents, -135_000)
        XCTAssertEqual(b.files.receipts(of: moved).map(\.name), ["rent_receipt.pdf"])
        XCTAssertFalse(b.exists("Financials/2026/\(t.receiptsDir!)"))
        XCTAssertEqual(text(b, "Financials/2026/transactions.csv").components(separatedBy: "\n").count, 2, "only the heading is left")
        XCTAssertTrue(text(b, "Financials/2025/transactions.csv").contains("2025-12-30,2025,Expense,Rent & lease,Dockside,-1350.00"))
    }

    func testDeletingSendsReceiptsToTheTrashAndTheNumberIsNotUsedAgain() throws {
        let b = try Bench()
        let t = try b.files.addTransaction(date: "2026-03-01", type: "Expense", counterparty: "Figma", amount: 4_500)
        try b.files.addReceipt(to: t, from: b.file("figma.pdf"))
        let folder = (t.receiptsDir! as NSString).lastPathComponent
        try b.files.deleteTransaction(id: t.id)
        XCTAssertTrue(b.inTrash(folder))
        XCTAssertEqual(try b.files.transactions().count, 0)
        let next = try b.files.addTransaction(date: "2026-03-02", type: "Expense", counterparty: "Figma", amount: 4_500)
        XCTAssertEqual(next.id, t.id + 1)
    }

    func testALikelyDoubleEntryIsCounted() throws {
        let b = try Bench()
        try b.files.addTransaction(date: "2026-03-01", type: "Expense", counterparty: "Figma", amount: 4_500)
        XCTAssertEqual(try b.files.possibleDuplicates(date: "2026-03-01", type: "Expense", counterparty: " figma", amount: 4_500), 1)
        XCTAssertEqual(try b.files.possibleDuplicates(date: "2026-03-01", type: "Income", counterparty: "Figma", amount: 4_500), 0)
        XCTAssertEqual(try b.files.possibleDuplicates(date: "2026-03-02", type: "Expense", counterparty: "Figma", amount: 4_500), 0)
    }

    func testAmountsAsPeopleAndBanksWriteThem() {
        XCTAssertEqual(Cents.parse("1,234.56"), 123_456)
        XCTAssertEqual(Cents.parse("$45"), 4_500)
        XCTAssertEqual(Cents.parse("(45.00)"), -4_500)
        XCTAssertEqual(Cents.parse("12.34-"), -1_234)
        XCTAssertEqual(Cents.parse("12.34 DR"), -1_234)
        XCTAssertEqual(Cents.parse("-0.5"), -50)
        XCTAssertNil(Cents.parse(""))
        XCTAssertNil(Cents.parse("twelve"))
        XCTAssertNil(Cents.parse("1.2.3"))
        XCTAssertEqual(Cents.plain(-8_905), "-89.05")
        XCTAssertEqual(Cents.plain(100_000), "1000.00")
    }

    func testAStatementWithOneAmountColumn() throws {
        let b = try Bench()
        let known = try b.files.addTransaction(date: "2026-12-04", type: "Expense", counterparty: "FIGMA INC", amount: 4_500)
        let reading = try Statement.read("""
        Date,Description,Amount,Balance
        12/02/2026,"PINECREST DENTAL, ACH",3200.00,9000.00
        12/04/2026,FIGMA INC,-45.00,8955.00
        not a date,Something,5.00,1
        12/05/2026,Nothing,0.00,1

        """, existing: [known])
        XCTAssertEqual(reading.rows.count, 2)
        XCTAssertEqual(reading.skipped, 2)
        XCTAssertEqual(reading.rows[0].date, "2026-12-02")
        XCTAssertEqual(reading.rows[0].description, "PINECREST DENTAL, ACH")
        XCTAssertEqual(reading.rows[0].amountCents, 320_000)
        XCTAssertEqual(reading.rows[0].type, "Income")
        XCTAssertFalse(reading.rows[0].duplicate)
        XCTAssertEqual(reading.rows[1].amountCents, -4_500)
        XCTAssertEqual(reading.rows[1].type, "Expense")
        XCTAssertTrue(reading.rows[1].duplicate)
        XCTAssertEqual(reading.amountColumn, "Amount")
    }

    func testAStatementWithMoneyOutAndMoneyInColumns() throws {
        let reading = try Statement.read("Posted Date,Payee,Debit,Credit\n2026-11-12,Dockside Offices,1400.00,\n2026-11-15,Saltwater Roasters,,6100.00\n", existing: [])
        XCTAssertEqual(reading.rows.map(\.amountCents), [-140_000, 610_000])
        XCTAssertEqual(reading.amountColumn, "Debit / Credit")
        XCTAssertThrowsError(try Statement.read("Name,Words\nA,B\n", existing: []))
    }

    func testChosenStatementRowsGoIntoTheLedger() throws {
        let b = try Bench()
        let reading = try Statement.read("Date,Description,Amount\n2026-11-12,Dockside,-1400.00\n2025-11-15,Saltwater,6100.00\n", existing: [])
        XCTAssertEqual(try b.files.importStatement(reading.rows), 2)
        XCTAssertEqual(try b.files.balance(), 470_000)
        XCTAssertTrue(b.exists("Financials/2026/transactions.csv"))
        XCTAssertTrue(b.exists("Financials/2025/transactions.csv"))
        XCTAssertNil(try b.files.transactions().first?.notes, "the notes are left for the person")
        XCTAssertEqual(try b.files.transactions().first?.bankDescription, "Dockside")
    }
}

final class InvoiceTests: XCTestCase {
    private func ledger(_ b: Bench) throws -> [Txn] { try b.files.transactions() }

    func testAnInvoiceAddsUpItsLinesAndKeepsTheWebFileShape() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: " 1042 ", customer: "Pinecrest Dental\n12 Shore Rd", issueDate: "2026-12-01", dueDate: "2026-12-30", items: [
            LineItemInput(description: "Brand design", quantity: 2, unitPriceCents: 150_000),
            LineItemInput(description: "  ", quantity: 9, unitPriceCents: 999),
            LineItemInput(description: "Hours", quantity: 1.5, unitPriceCents: 8_333),
        ], tax: 2_000, notes: " Net 30 ")
        XCTAssertEqual(invoice.number, "1042")
        XCTAssertEqual(invoice.status, "draft")
        XCTAssertEqual(invoice.subtotalCents, 312_500, "1.5 × 83.33 = 124.995, to the nearest cent 125.00")
        XCTAssertEqual(invoice.totalCents, 314_500)
        XCTAssertEqual(invoice.customerLine, "Pinecrest Dental")
        let lines = try b.files.lineItems(of: invoice.id)
        XCTAssertEqual(lines.map(\.description), ["Brand design", "Hours"])
        XCTAssertEqual(lines.map(\.totalCents), [300_000, 12_500])
        let row = try b.files.rows("Invoices/invoices.json")[0]
        XCTAssertEqual(Array(row.keys.prefix(14)), ["invoice_id", "invoice_number", "customer_id", "customer_name", "issue_date", "due_date", "status", "subtotal", "tax", "total", "notes", "pdf_path", "ledger_txn_id", "paid_at"])
        XCTAssertEqual(row["total"]?.double, 3145)
        XCTAssertEqual(row["notes"]?.string, "Net 30")
        XCTAssertEqual(try b.files.rows("Invoices/invoice_line_items.json")[1]["quantity"]?.double, 1.5)
    }

    func testAnInvoiceNeedsANumberACustomerAnAmountAndRealDates() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.createInvoice(number: "", customer: "A", amount: 100))
        XCTAssertThrowsError(try b.files.createInvoice(number: "1", customer: " ", amount: 100))
        XCTAssertThrowsError(try b.files.createInvoice(number: "1", customer: "A", amount: 0))
        XCTAssertThrowsError(try b.files.createInvoice(number: "1", customer: "A", dueDate: "2026-13-01", amount: 100))
        try b.files.createInvoice(number: "1", customer: "A", amount: 100)
        XCTAssertThrowsError(try b.files.createInvoice(number: "1", customer: "B", amount: 100), "a number is used once")
        XCTAssertEqual(try b.files.invoices().count, 1)
    }

    func testEditingReplacesTheLinesAndTheTotals() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "7", customer: "Marlow", items: [LineItemInput(description: "One", quantity: 1, unitPriceCents: 10_000)])
        let changed = try b.files.updateInvoice(id: invoice.id, customer: "Marlow & Co", issueDate: nil, dueDate: "2027-01-15", items: [
            LineItemInput(description: "Two", quantity: 2, unitPriceCents: 10_000), LineItemInput(description: "Three", quantity: 1, unitPriceCents: 5_000),
        ], tax: 500, notes: nil)
        XCTAssertEqual(changed.totalCents, 25_500)
        XCTAssertEqual(try b.files.lineItems(of: invoice.id).map(\.description), ["Two", "Three"])
        // with every line taken away, the typed amount is used
        let plain = try b.files.updateInvoice(id: invoice.id, customer: "Marlow & Co", issueDate: nil, dueDate: nil, items: [], amount: 9_900, tax: 0, notes: nil)
        XCTAssertEqual(plain.totalCents, 9_900)
        XCTAssertEqual(try b.files.lineItems(of: invoice.id).count, 0)
    }

    func testMarkPaidWritesIncomeAndMarkUnpaidTakesItOutAgain() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "1042", customer: "Pinecrest Dental\n12 Shore Rd", amount: 320_000)
        let paid = try b.files.setInvoiceStatus(id: invoice.id, to: "paid", today: "2026-12-25")
        XCTAssertEqual(paid.status, "paid")
        XCTAssertNotNil(paid.paidAt)
        let txn = try XCTUnwrap(try ledger(b).first)
        XCTAssertEqual(paid.ledgerTxnID, txn.id)
        XCTAssertEqual(txn.amountCents, 320_000)
        XCTAssertEqual(txn.type, "Income")
        XCTAssertEqual(txn.date, "2026-12-25")
        XCTAssertEqual(txn.counterparty, "Pinecrest Dental", "the name, without the address under it")
        XCTAssertEqual(txn.notes, "Invoice 1042 paid")
        XCTAssertThrowsError(try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-26", amount: 100), "its balance is already in the ledger")
        let open = try b.files.setInvoiceStatus(id: invoice.id, to: "sent")
        XCTAssertEqual(open.status, "sent")
        XCTAssertNil(open.ledgerTxnID)
        XCTAssertNil(open.paidAt)
        XCTAssertEqual(try ledger(b).count, 0)
        XCTAssertThrowsError(try b.files.setInvoiceStatus(id: invoice.id, to: "lost"))
    }

    func testPaymentsEachWriteIncomeAndTheLastOnePaysTheInvoice() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "9", customer: "Marlow", amount: 100_000)
        XCTAssertThrowsError(try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-01", amount: 0))
        XCTAssertThrowsError(try b.files.addPayment(invoiceID: invoice.id, date: "12/01/2026", amount: 100))
        XCTAssertThrowsError(try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-01", amount: 100_001), "more than is owed")
        var summary = try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-01", amount: 40_000, method: " ACH ", notes: "")
        XCTAssertEqual(summary.paidCents, 40_000)
        XCTAssertEqual(summary.balanceCents, 60_000)
        XCTAssertEqual(summary.status, "draft")
        XCTAssertEqual(summary.payments[0].method, "ACH")
        XCTAssertNil(summary.payments[0].notes)
        // marking it paid now puts only what is still owed in the ledger
        let marked = try b.files.setInvoiceStatus(id: invoice.id, to: "paid", today: "2026-12-20")
        XCTAssertEqual(try ledger(b).first { $0.id == marked.ledgerTxnID }?.amountCents, 60_000)
        XCTAssertThrowsError(try b.files.deletePayment(invoiceID: invoice.id, paymentID: summary.payments[0].id), "Mark unpaid comes first")
        try b.files.setInvoiceStatus(id: invoice.id, to: "sent")
        summary = try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-21", amount: 60_000)
        XCTAssertEqual(summary.status, "paid")
        XCTAssertEqual(summary.balanceCents, 0)
        XCTAssertFalse(summary.markedPaid)
        XCTAssertEqual(try ledger(b).map(\.amountCents).sorted(), [40_000, 60_000])
        XCTAssertEqual(try ledger(b).first?.notes, "Invoice 9 payment")
        XCTAssertThrowsError(try b.files.setInvoiceStatus(id: invoice.id, to: "sent"), "paid by its payments: a payment has to go")
        // a payment's own file, and taking the payment back
        let last = summary.payments[1]
        try b.files.addPaymentReceipt(invoiceID: invoice.id, paymentID: last.id, from: b.file("remittance slip.pdf"))
        XCTAssertEqual(try b.files.payments(of: invoice.id).payments[1].receipts.map(\.name), ["remittance_slip.pdf"])
        summary = try b.files.deletePayment(invoiceID: invoice.id, paymentID: last.id)
        XCTAssertEqual(summary.status, "sent")
        XCTAssertEqual(summary.balanceCents, 60_000)
        XCTAssertEqual(try ledger(b).map(\.amountCents), [40_000])
        XCTAssertTrue(b.inTrash(String(last.id)))
        XCTAssertEqual(try b.files.paidByInvoice(), [invoice.id: 40_000])
    }

    func testAVoidInvoiceTakesNoPayment() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "3", customer: "A", amount: 5_000)
        try b.files.setInvoiceStatus(id: invoice.id, to: "void")
        XCTAssertThrowsError(try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-01", amount: 100))
    }

    func testFilesKeptWithAnInvoiceAndDeletingIt() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "5", customer: "A", items: [LineItemInput(description: "Work", quantity: 1, unitPriceCents: 5_000)])
        try b.files.addAttachment(.invoice, id: invoice.id, from: b.file("signed quote.pdf"))
        try b.files.addAttachment(.invoice, id: invoice.id, from: b.file("signed quote.pdf"))
        XCTAssertEqual(b.files.attachments(.invoice, id: invoice.id).map(\.name), ["signed_quote.pdf", "signed_quote_1.pdf"])
        XCTAssertEqual(b.files.attachmentCounts(.invoice, ids: [invoice.id, 99]), [invoice.id: 2])
        try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-01", amount: 1_000)
        try b.files.deleteInvoice(id: invoice.id)
        XCTAssertEqual(try b.files.invoices().count, 0)
        XCTAssertEqual(try b.files.rows("Invoices/invoice_line_items.json").count, 0)
        XCTAssertEqual(try b.files.rows("Invoices/invoice_payments.json").count, 0)
        XCTAssertTrue(b.inTrash(String(invoice.id)))
        XCTAssertEqual(try ledger(b).count, 1, "money that was received stays in the ledger")
        XCTAssertEqual(try b.files.createInvoice(number: "6", customer: "A", amount: 100).id, invoice.id + 1)
    }

    func testTheInvoiceListAsCSV() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "5", customer: "Marlow, Inc", issueDate: "2026-12-01", amount: 5_000, tax: 250, notes: "Net 30")
        let text = String(decoding: b.files.invoicesCSV([invoice]), as: UTF8.self)
        XCTAssertTrue(text.contains("number,customer,issued,due,status,subtotal,tax,total,paid_at,notes\n5,\"Marlow, Inc\",2026-12-01,,draft,50.00,2.50,52.50,,Net 30\n"))
    }

    func testABillMarkedPaidWritesAnExpense() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.createBill(vendor: " ", amount: 100))
        XCTAssertThrowsError(try b.files.createBill(vendor: "A", amount: 0))
        let bill = try b.files.createBill(vendor: "Hartwell Insurance", number: "HI-77", receivedDate: "2026-12-01", dueDate: "2026-12-28", amount: 41_200, notes: "General liability")
        XCTAssertEqual(bill.status, "unpaid")
        XCTAssertTrue(bill.isLate(today: "2026-12-29"))
        XCTAssertFalse(bill.isLate(today: "2026-12-28"))
        let row = try b.files.rows("Bills/bills.json")[0]
        XCTAssertEqual(Array(row.keys.prefix(11)), ["bill_id", "vendor_id", "vendor_name", "bill_number", "received_date", "due_date", "status", "amount", "notes", "ledger_txn_id", "paid_at"])
        let paid = try b.files.setBillStatus(id: bill.id, to: "paid", today: "2026-12-25")
        let txn = try XCTUnwrap(try b.files.transactions().first)
        XCTAssertEqual(paid.ledgerTxnID, txn.id)
        XCTAssertEqual(txn.amountCents, -41_200)
        XCTAssertEqual(txn.type, "Expense")
        XCTAssertEqual(txn.notes, "Bill HI-77 paid")
        XCTAssertFalse(paid.isLate(today: "2027-01-01"))
        let scheduled = try b.files.setBillStatus(id: bill.id, to: "scheduled")
        XCTAssertNil(scheduled.ledgerTxnID)
        XCTAssertEqual(try b.files.transactions().count, 0)
        let changed = try b.files.updateBill(id: bill.id, vendor: "Hartwell", number: "", receivedDate: nil, dueDate: nil, amount: 40_000, notes: nil)
        XCTAssertNil(changed.number)
        XCTAssertEqual(changed.status, "scheduled")
        try b.files.addAttachment(.bill, id: bill.id, from: b.file("policy.pdf"))
        XCTAssertTrue(String(decoding: b.files.billsCSV([changed]), as: UTF8.self).contains("vendor,number,received,due,status,amount,paid_at,notes\nHartwell,,,,scheduled,400.00,,\n"))
        try b.files.deleteBill(id: bill.id)
        XCTAssertTrue(b.inTrash(String(bill.id)))
        XCTAssertEqual(try b.files.bills().count, 0)
    }
}

final class RecurringTests: XCTestCase {
    func testSteppingADate() {
        XCTAssertEqual(Recurring.advance("2026-12-25", .weekly), "2027-01-01")
        XCTAssertEqual(Recurring.advance("2026-12-25", .weekly, every: 2), "2027-01-08")
        XCTAssertEqual(Recurring.advance("2026-01-31", .monthly), "2026-02-28")
        XCTAssertEqual(Recurring.advance("2028-01-31", .monthly), "2028-02-29")
        XCTAssertEqual(Recurring.advance("2026-11-30", .quarterly), "2027-02-28")
        XCTAssertEqual(Recurring.advance("2028-02-29", .yearly), "2029-02-28")
        XCTAssertEqual(Recurring.advance("2026-12-15", .monthly, every: 2), "2027-02-15")
        // the day of the month it started on is found again after a short month
        XCTAssertEqual(Recurring.advanceAnchored("2026-02-28", .monthly, anchorDay: 31), "2026-03-31")
        XCTAssertEqual(Recurring.advanceAnchored("2026-03-31", .monthly, anchorDay: 31), "2026-04-30")
        XCTAssertEqual(Recurring.advanceAnchored("2026-12-25", .weekly, anchorDay: 31), "2027-01-01")
        XCTAssertEqual(Frequency.monthly.words(every: 1), "Every month")
        XCTAssertEqual(Frequency.weekly.words(every: 2), "Every 2 weeks")
    }

    func testDueTemplatesMakeWhatWasMissedAndMoveOn() throws {
        let b = try Bench()
        let retainer = try b.files.createTemplate(.invoice, name: "Marlow & Co", amount: 150_000, tax: 1_000, frequency: .monthly, nextRun: "2026-10-31", numberPrefix: "RET-")
        try b.files.createTemplate(.bill, name: "Dockside Offices", amount: 140_000, frequency: .monthly, nextRun: "2026-12-12")
        try b.files.createTemplate(.bill, name: "Later", amount: 100, frequency: .yearly, nextRun: "2027-06-01")
        XCTAssertEqual(retainer.anchorDay, 31)
        let made = try b.files.generateDue(today: "2026-12-25")
        XCTAssertEqual(made.invoices, 2)
        XCTAssertEqual(made.bills, 1)
        let invoices = try b.files.invoices()
        XCTAssertEqual(Set(invoices.map(\.number)), ["RET-20261031", "RET-20261130"])
        XCTAssertEqual(invoices.first?.totalCents, 151_000)
        XCTAssertEqual(invoices.first?.status, "draft")
        let bill = try XCTUnwrap(try b.files.bills().first)
        XCTAssertEqual(bill.dueDate, "2026-12-12")
        XCTAssertNil(bill.number)
        let after = try b.files.templates(.invoice)[0]
        XCTAssertEqual(after.nextRunDate, "2026-12-31", "back on the 31st after November's 30")
        XCTAssertNotNil(after.lastGeneratedAt)
        XCTAssertEqual(try b.files.generateDue(today: "2026-12-25").invoices, 0, "nothing is made twice")
        // the web version's file shape
        let row = try b.files.rows("Invoices/recurring_invoices.json")[0]
        XCTAssertEqual(Array(row.keys.prefix(12)), ["recurring_invoice_id", "customer_name", "number_prefix", "amount", "tax", "notes", "frequency", "interval_count", "next_run_date", "anchor_day", "active", "last_generated_at"])
        XCTAssertEqual(row["active"]?.bool, true)
        XCTAssertEqual(try b.files.rows("Bills/recurring_bills.json")[0].keys.first, "recurring_bill_id")
    }

    func testAPausedTemplateWaitsAndANumberIsNeverUsedTwice() throws {
        let b = try Bench()
        let t = try b.files.createTemplate(.invoice, name: "Marlow", amount: 5_000, frequency: .weekly, nextRun: "2026-12-18")
        try b.files.setTemplate(.invoice, id: t.id, active: false)
        XCTAssertEqual(try b.files.generateDue(today: "2026-12-25").invoices, 0)
        try b.files.createInvoice(number: "INV-20261218", customer: "Someone", amount: 100)
        try b.files.setTemplate(.invoice, id: t.id, active: true)
        XCTAssertEqual(try b.files.generateDue(today: "2026-12-25").invoices, 2)
        XCTAssertEqual(Set(try b.files.invoices().map(\.number)), ["INV-20261218", "INV-20261218-2", "INV-20261225"])
        try b.files.deleteTemplate(.invoice, id: t.id)
        XCTAssertEqual(try b.files.templates(.invoice).count, 0)
        XCTAssertEqual(try b.files.invoices().count, 3, "what it made stays")
    }

    func testATemplateLeftForYearsMakesAtMostTwentyFourAtOnce() throws {
        let b = try Bench()
        try b.files.createTemplate(.bill, name: "Rent", amount: 100, frequency: .weekly, nextRun: "2020-01-01")
        XCTAssertEqual(try b.files.generateDue(today: "2026-12-25").bills, Recurring.mostAtOnce)
        XCTAssertThrowsError(try b.files.createTemplate(.bill, name: "Rent", amount: 100, frequency: .weekly, every: 60, nextRun: "2026-01-01"))
        XCTAssertThrowsError(try b.files.createTemplate(.bill, name: "Rent", amount: 100, frequency: .weekly, nextRun: "soon"))
        XCTAssertThrowsError(try b.files.createTemplate(.bill, name: "", amount: 100, frequency: .weekly, nextRun: "2026-01-01"))
    }
}

final class ReportsTests: XCTestCase {
    private func filled() throws -> Bench {
        let b = try Bench()
        let rows: [(String, String, String?, String, Int)] = [
            ("2026-12-02", "Income", "Service revenue", "Pinecrest Dental", 320_000),
            ("2026-11-05", "Income", "Service revenue", "Saltwater Roasters", 610_000),
            ("2026-12-12", "Expense", "Rent & lease", "Dockside Offices", 140_000),
            ("2026-11-12", "Expense", "Rent & lease", "Dockside Offices", 140_000),
            ("2026-12-15", "Expense", "Contract labor", "R. Alvarez", 65_000),
            ("2026-12-21", "Expense", nil, "Blue Door Cafe", 5_800),
            ("2026-12-18", "Capital Contribution", nil, "Dana", 200_000),
            ("2025-12-12", "Expense", "Rent & lease", "Dockside Offices", 135_000),
        ]
        for (date, type, category, party, amount) in rows { try b.files.addTransaction(date: date, type: type, counterparty: party, amount: amount, category: category) }
        return b
    }

    func testProfitAndLossKeepsAnOwnersMoneyApart() throws {
        let b = try filled()
        let txns = try b.files.transactions()
        let p = Reports.profitAndLoss(txns, year: 2026)
        XCTAssertEqual(p.byType.map(\.typeKey), ["Income", "Expense", "Capital Contribution"])
        XCTAssertEqual(p.byType.map(\.count), [2, 4, 1])
        XCTAssertEqual(p.incomeCents, 930_000)
        XCTAssertEqual(p.expenseCents, -350_800)
        XCTAssertEqual(p.netCents, 579_200)
        XCTAssertEqual(p.equityCents, 200_000)
        XCTAssertEqual(Reports.everyYear(txns).map(\.year), [2025, 2026])
        XCTAssertEqual(Reports.years(txns, thisYear: 2027), [2027, 2026, 2025])
    }

    func testMonthsAndCategories() throws {
        let b = try filled()
        let txns = try b.files.transactions()
        let months = Reports.months(txns, year: 2026)
        XCTAssertEqual(months.count, 12)
        XCTAssertEqual(months[10].incomeCents, 610_000)
        XCTAssertEqual(months[11].incomeCents, 320_000, "the owner's 2,000 is not income")
        XCTAssertEqual(months[11].expenseCents, 210_800)
        XCTAssertEqual(Reports.expensesByCategory(txns, year: 2026), [
            CategoryTotal(name: "Rent & lease", totalCents: 280_000), CategoryTotal(name: "Contract labor", totalCents: 65_000), CategoryTotal(name: "Uncategorized", totalCents: 5_800),
        ])
    }

    func testThe1099LineMovedIn2026() throws {
        let b = try filled()
        let txns = try b.files.transactions()
        let now = Reports.ten99(txns, year: 2026)
        XCTAssertEqual(now.thresholdCents, 200_000)
        XCTAssertEqual(now.payees.map(\.counterparty), ["Dockside Offices", "R. Alvarez", "Blue Door Cafe"])
        XCTAssertEqual(now.payees.map(\.overThreshold), [true, false, false])
        XCTAssertEqual(now.payees[0].count, 2)
        let before = Reports.ten99(txns, year: 2025)
        XCTAssertEqual(before.thresholdCents, 60_000)
        XCTAssertEqual(before.payees.map(\.overThreshold), [true])
        XCTAssertTrue(String(decoding: Reports.ten99CSV(now), as: UTF8.self).contains("payee,payments,total_paid,over_threshold\nDockside Offices,2,2800.00,yes\n"))
    }

    func testTheTaxFiguresAndTheMileageLog() throws {
        let b = try filled()
        try AtomicFile.write(Data(#"[{"mileage_id":1,"trip_date":"2026-03-02","purpose":"Client","miles":100,"deductible_rate":0.725,"notes":null},{"mileage_id":2,"trip_date":"2025-03-02","miles":50,"deductible_rate":0.7}]"#.utf8),
                             to: b.files.url("BusinessInfo/mileage.json"))
        XCTAssertEqual(b.files.trips().count, 2)
        let tax = Reports.taxSummary(try b.files.transactions(), year: 2026, trips: b.files.trips())
        XCTAssertEqual(tax.taxableIncomeCents, 930_000)
        XCTAssertEqual(tax.deductibleExpenseCents, 350_800)
        XCTAssertEqual(tax.mileageMiles, 100)
        XCTAssertEqual(tax.mileageDeductionCents, 7_250)
        XCTAssertEqual(tax.netCents, 930_000 - 350_800 - 7_250)
        XCTAssertEqual(tax.expenseByCategory.first, CategoryTotal(name: "Rent & lease", totalCents: 280_000))
        XCTAssertEqual(tax.quarterlyDueDates, ["2026-04-15", "2026-06-15", "2026-09-15", "2027-01-15"])
        XCTAssertEqual(tax.estimatedTax(ratePercent: 25), 142_988)
        XCTAssertEqual(b.files.taxRate(), 25)
        try b.files.setTaxRate(22.5)
        XCTAssertEqual(b.files.taxRate(), 22.5)
        XCTAssertThrowsError(try b.files.setTaxRate(140))
    }

    func testTheBudgetBesideWhatHappened() throws {
        let b = try filled()
        let rent = try b.files.setBudget(year: 2026, typeKey: "Expense", category: " Rent & lease ", planned: 300_000)
        try b.files.setBudget(year: 2026, typeKey: "Expense", category: nil, planned: 300_000)
        try b.files.setBudget(year: 2026, typeKey: "Income", category: "", planned: 1_000_000)
        try b.files.setBudget(year: 2025, typeKey: "Income", category: nil, planned: 5)
        // the same year, kind and category again replaces the line
        XCTAssertEqual(try b.files.setBudget(year: 2026, typeKey: "Expense", category: "Rent & lease", planned: 250_000).id, rent.id)
        XCTAssertThrowsError(try b.files.setBudget(year: 2026, typeKey: "Gift", category: nil, planned: 1))
        XCTAssertThrowsError(try b.files.setBudget(year: 2026, typeKey: "Income", category: nil, planned: -1))
        let entries = try b.files.budget(year: 2026)
        XCTAssertEqual(entries.map { "\($0.typeKey)/\($0.category ?? "-")" }, ["Expense/-", "Expense/Rent & lease", "Income/-"])
        let lines = Reports.budgetVsActual(try b.files.transactions(), budget: entries, year: 2026)
        XCTAssertEqual(lines.map(\.plannedCents), [300_000, 250_000, 1_000_000])
        XCTAssertEqual(lines.map(\.actualCents), [350_800, 280_000, 930_000])
        XCTAssertEqual(lines.map(\.differenceCents), [-50_800, -30_000, -70_000], "over on both expenses, short on income")
        let row = try b.files.rows("Financials/budget.json")[0]
        XCTAssertEqual(row.keys, ["budget_entry_id", "year", "type_key", "category", "planned", "notes"])
        XCTAssertEqual(row["planned"]?.int, 2500)
        try b.files.deleteBudget(id: rent.id)
        XCTAssertEqual(try b.files.budget(year: 2026).count, 2)
    }
}

final class FinanceInsightTests: XCTestCase {
    private func filled() throws -> Bench {
        let b = try Bench()
        let rows: [(String, String, String?, String, Int, String?)] = [
            ("2026-12-02", "Income", "Service revenue", "Pinecrest Dental", 320_000, "Invoice 1040"),
            ("2026-11-05", "Income", "Service revenue", "Saltwater Roasters", 610_000, nil),
            ("2026-12-12", "Expense", "Rent & lease", "Dockside Offices", 140_000, "Studio rent"),
            ("2026-11-12", "Expense", "Rent & lease", "Dockside Offices", 140_000, nil),
            ("2026-12-21", "Expense", nil, "Blue Door Cafe", 5_800, "Lunch"),
            ("2026-03-18", "Capital Contribution", nil, "Dana", 200_000, nil),
            ("2025-12-12", "Expense", "Utilities", "Dockside Offices", 135_000, nil),
        ]
        for (date, type, category, party, amount, notes) in rows { try b.files.addTransaction(date: date, type: type, counterparty: party, amount: amount, category: category, notes: notes) }
        return b
    }

    func testPeriodsAreWholeMonthsQuartersAndYears() {
        XCTAssertNil(LedgerPeriod.all.days(today: "2026-12-25"))
        XCTAssertEqual(LedgerPeriod.thisMonth.days(today: "2026-02-10")?.to, "2026-02-28")
        XCTAssertEqual(LedgerPeriod.lastMonth.days(today: "2026-01-10")?.from, "2025-12-01")
        XCTAssertEqual(LedgerPeriod.lastMonth.days(today: "2026-01-10")?.to, "2025-12-31")
        XCTAssertEqual(LedgerPeriod.thisQuarter.days(today: "2026-05-10")?.from, "2026-04-01")
        XCTAssertEqual(LedgerPeriod.thisQuarter.days(today: "2026-05-10")?.to, "2026-06-30")
        XCTAssertEqual(LedgerPeriod.lastYear.days(today: "2026-05-10")?.from, "2025-01-01")
        XCTAssertEqual(LedgerPeriod.year(2024).days()?.to, "2024-12-31")
    }

    func testNarrowingTheLedger() throws {
        let b = try filled()
        let all = try b.files.transactions()
        var f = LedgerFilter()
        XCTAssertTrue(f.isOpen)
        f.period = .thisMonth
        XCTAssertEqual(all.filter { f.matches($0, today: "2026-12-25") }.count, 3)
        f.type = "Expense"
        XCTAssertEqual(all.filter { f.matches($0, today: "2026-12-25") }.map(\.counterparty), ["Blue Door Cafe", "Dockside Offices"])
        f.category = ""
        XCTAssertEqual(all.filter { f.matches($0, today: "2026-12-25") }.map(\.counterparty), ["Blue Door Cafe"], "only those with no category")
        f = LedgerFilter()
        f.search = "dockside rent"
        XCTAssertEqual(all.filter { f.matches($0) }.count, 2, "every word has to be there: in the name, the notes or the category")
        f.search = "1,400"
        XCTAssertEqual(all.filter { f.matches($0) }.count, 2, "an amount can be typed with its comma")
        f.search = "2025-12"
        XCTAssertEqual(all.filter { f.matches($0) }.count, 1)
        f.search = "nothing like it"
        XCTAssertEqual(all.filter { f.matches($0) }.count, 0)
        XCTAssertFalse(f.isOpen)
    }

    func testMonthsOfTheListAndTheBalanceBehindThem() throws {
        let b = try filled()
        let all = try b.files.transactions()
        let months = Ledger.months(all)
        XCTAssertEqual(months.map(\.id), ["2026-12", "2026-11", "2026-03", "2025-12"])
        XCTAssertEqual(months[0].inCents, 320_000)
        XCTAssertEqual(months[0].outCents, 145_800)
        XCTAssertEqual(months[0].txns.count, 3)
        XCTAssertEqual(Ledger.totals(all).inCents, 1_130_000)
        XCTAssertEqual(Ledger.totals(all).outCents, 420_800)
        let line = Ledger.balanceByMonth(all, count: 3, today: "2026-12-25")
        XCTAssertEqual(line, [65_000, 535_000, 709_200], "October, November, December")
    }

    func testTheUsualCategoryAndNamesToOffer() throws {
        let b = try filled()
        let all = try b.files.transactions()
        XCTAssertEqual(Ledger.usualCategory(for: " dockside offices ", type: "Expense", in: all), "Rent & lease", "the latest one counts, not the 2025 one")
        XCTAssertNil(Ledger.usualCategory(for: "Dockside Offices", type: "Income", in: all))
        XCTAssertNil(Ledger.usualCategory(for: "Blue Door Cafe", type: "Expense", in: all))
        XCTAssertEqual(Ledger.counterparties(in: all, like: "do"), ["Blue Door Cafe", "Dockside Offices"])
        XCTAssertEqual(Ledger.counterparties(in: all, like: "Dana"), [], "what is already typed in full is not offered")
        XCTAssertEqual(Ledger.counterparties(in: all, limit: 2).count, 2)
        // a statement line for a name seen before comes with its category
        let reading = try Statement.read("Date,Description,Amount\n2026-12-28,Dockside Offices,-1400.00\n2026-12-29,New Place,-10.00\n", existing: all)
        XCTAssertEqual(reading.rows.map(\.category), ["Rent & lease", nil])
        try b.files.importStatement(reading.rows)
        XCTAssertEqual(try b.files.transactions().first { $0.date == "2026-12-28" }?.category, "Rent & lease")
    }

    func testTheCategoryOfAnInvoiceOrBillGoesIntoTheLedger() throws {
        let b = try Bench()
        let invoice = try b.files.createInvoice(number: "1", customer: "Marlow", amount: 100_000, category: " Service revenue ")
        XCTAssertEqual(invoice.category, "Service revenue")
        try b.files.addPayment(invoiceID: invoice.id, date: "2026-12-01", amount: 40_000)
        try b.files.setInvoiceStatus(id: invoice.id, to: "paid", today: "2026-12-20")
        XCTAssertEqual(try b.files.transactions().map(\.category), ["Service revenue", "Service revenue"])
        XCTAssertEqual(try b.files.linkedTransactions().values.sorted(), ["Invoice 1", "Payment on invoice 1"])
        // leaving the category out of a change keeps it; giving nothing clears it
        XCTAssertEqual(try b.files.updateInvoice(id: invoice.id, customer: "Marlow", issueDate: nil, dueDate: nil, items: nil, tax: 0, notes: nil).category, "Service revenue")
        XCTAssertNil(try b.files.updateInvoice(id: invoice.id, customer: "Marlow", issueDate: nil, dueDate: nil, items: nil, tax: 0, notes: nil, category: .some(nil)).category)
        let bill = try b.files.createBill(vendor: "Hartwell", amount: 41_200, category: "Insurance")
        let paid = try b.files.setBillStatus(id: bill.id, to: "paid", today: "2026-12-25")
        XCTAssertEqual(try b.files.transactions().first { $0.id == paid.ledgerTxnID }?.category, "Insurance")
        XCTAssertEqual(try b.files.linkedTransactions()[paid.ledgerTxnID!], "Bill from Hartwell")
        // the web version's keys come first, the new one after them
        XCTAssertEqual(try b.files.rows("Bills/bills.json")[0].keys[11], "category")
        // a template hands its category to what it makes
        try b.files.createTemplate(.bill, name: "Dockside", amount: 100, frequency: .monthly, nextRun: "2026-12-01", category: "Rent & lease")
        try b.files.generateDue(today: "2026-12-25")
        XCTAssertEqual(try b.files.bills().first { $0.vendorName == "Dockside" }?.category, "Rent & lease")
    }

    func testAgingSortsWhatIsOwedByHowLateItIs() {
        let buckets = Aging.buckets([(due: "2027-01-10", cents: 100), (due: nil, cents: 50), (due: "2026-12-25", cents: 7), (due: "2026-12-20", cents: 200), (due: "2026-11-01", cents: 300),
                                     (due: "2026-10-01", cents: 400), (due: "2026-01-01", cents: 500), (due: "2026-01-01", cents: 0)], today: "2026-12-25")
        XCTAssertEqual(buckets.map(\.cents), [157, 200, 300, 400, 500])
        XCTAssertEqual(buckets.map(\.count), [3, 1, 1, 1, 1])
        XCTAssertEqual(Aging.words(due: "2026-12-30", today: "2026-12-25"), "Due in 5 days")
        XCTAssertEqual(Aging.words(due: "2026-12-25", today: "2026-12-25"), "Due today")
        XCTAssertEqual(Aging.words(due: "2026-12-26", today: "2026-12-25"), "Due tomorrow")
        XCTAssertEqual(Aging.words(due: "2026-12-13", today: "2026-12-25"), "12 days late")
        XCTAssertNil(Aging.words(due: nil))
        XCTAssertEqual(Aging.day("2026-12-01", plus: 30), "2026-12-31")
        XCTAssertEqual(Aging.day("2026-12-15", plus: 30), "2027-01-14")
        XCTAssertNil(Aging.day("soon", plus: 30))
    }

    func testQuartersSourcesChangeAndBudgetPace() throws {
        let b = try filled()
        let all = try b.files.transactions()
        let q = Reports.quarters(all, year: 2026)
        XCTAssertEqual(q.map(\.incomeCents), [0, 0, 0, 930_000], "the owner's money in March is not income")
        XCTAssertEqual(q[3].expenseCents, 285_800)
        XCTAssertEqual(q[3].netCents, 644_200)
        XCTAssertEqual(Reports.incomeSources(all, year: 2026).map(\.name), ["Saltwater Roasters", "Pinecrest Dental"])
        XCTAssertEqual(Reports.change(now: 150, before: 100), 50)
        XCTAssertEqual(Reports.change(now: 50, before: 100), -50)
        XCTAssertNil(Reports.change(now: 50, before: 0))
        XCTAssertEqual(Reports.yearElapsed(2026, today: "2027-03-01"), 1)
        XCTAssertEqual(Reports.yearElapsed(2026, today: "2025-03-01"), 0)
        XCTAssertEqual(Reports.yearElapsed(2026, today: "2026-07-02"), 0.5, accuracy: 0.01)
        try b.files.setBudget(year: 2026, typeKey: "Expense", category: nil, planned: 500_000)
        XCTAssertEqual(Reports.unbudgeted(all, budget: try b.files.budget(year: 2026), year: 2026).map(\.name), ["Rent & lease"], "a line for all expenses is not a line for rent")
        try b.files.setBudget(year: 2026, typeKey: "Expense", category: "Rent & lease", planned: 300_000)
        XCTAssertEqual(Reports.unbudgeted(all, budget: try b.files.budget(year: 2026), year: 2026), [])
        // next year starts from this year's lines; a line already there is left alone
        try b.files.setBudget(year: 2027, typeKey: "Expense", category: "Rent & lease", planned: 1)
        XCTAssertEqual(try b.files.copyBudget(from: 2026, to: 2027), 1)
        XCTAssertEqual(try b.files.budget(year: 2027).map(\.plannedCents), [500_000, 1])
        XCTAssertEqual(try b.files.copyBudget(from: 2026, to: 2027), 0)
    }

    func testPaidInvoicesSayHowLongCustomersTake() throws {
        let b = try Bench()
        let a = try b.files.createInvoice(number: "1", customer: "A", issueDate: "2020-01-01", amount: 100)
        try b.files.createInvoice(number: "2", customer: "B", issueDate: "2020-01-01", amount: 100)
        XCTAssertNil(Aging.averageDaysToPay(try b.files.invoices()))
        try b.files.setInvoiceStatus(id: a.id, to: "paid")
        let days = try XCTUnwrap(Aging.averageDaysToPay(try b.files.invoices()))
        XCTAssertGreaterThan(days, 2000, "paid today, issued in 2020")
    }
}

final class BankTests: XCTestCase {
    func testABankIsANameAndAWebAddressAndNothingElse() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.saveBank(id: nil, name: " ", url: "mybank.com"))
        XCTAssertThrowsError(try b.files.saveBank(id: nil, name: "First National", url: "not an address"))
        XCTAssertThrowsError(try b.files.saveBank(id: nil, name: "First National", url: "file:///tmp/bank.html"), "a file is only for development runs")
        let bank = try b.files.saveBank(id: nil, name: " First National ", url: "bank.example/login")
        XCTAssertEqual(bank.url, "https://bank.example/login")
        XCTAssertThrowsError(try b.files.saveBank(id: nil, name: "first national", url: "other.example"), "one of a name")
        XCTAssertEqual(try b.files.rows("Financials/banks.json")[0].keys, ["bank_id", "name", "website_url", "last_import_at", "created_at"], "no user name, no password")
        XCTAssertNil(try b.files.banks().first?.lastImportAt)
        try b.files.bankImported(id: bank.id)
        XCTAssertNotNil(try b.files.banks().first?.lastImportAt)
        XCTAssertEqual(try b.files.saveBank(id: bank.id, name: "FNB", url: "https://fnb.example").name, "FNB")
        try b.files.deleteBank(id: bank.id)
        XCTAssertEqual(try b.files.banks().count, 0)
        // a Ledger stands for one account: setting the bank again changes the one that is there
        XCTAssertNil(try b.files.bank())
        let one = try b.files.setBank(name: "First National", url: "bank.example")
        XCTAssertEqual(try b.files.setBank(name: "Harbor Credit Union", url: "hcu.example").id, one.id)
        XCTAssertEqual(try b.files.banks().map(\.name), ["Harbor Credit Union"])
        XCTAssertEqual(try b.files.bank()?.url, "https://hcu.example")
        try b.files.removeBank()
        XCTAssertNil(try b.files.bank())
    }

    func testAStatementIsComparedWithTheLedgerForgivingly() throws {
        let b = try Bench()
        // typed by hand, with the names a person uses and the days things really happened
        try b.files.addTransaction(date: "2026-12-03", type: "Expense", counterparty: "Figma", amount: 4_500, category: "Software & subscriptions")
        try b.files.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Dockside Offices", amount: 140_000, category: "Rent & lease")
        try b.files.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Cash for parking", amount: 1_200)
        try b.files.addTransaction(date: "2026-11-02", type: "Expense", counterparty: "Figma", amount: 4_500, category: "Software & subscriptions")
        let reading = try Statement.read("""
        Date,Description,Amount
        12/04/2026,FIGMA INC SAN FRANCISCO CA,-45.00
        12/14/2026,ACH DOCKSIDE OFFICES LLC 0423,-1400.00
        12/15/2026,PINECREST DENTAL DEPOSIT,3200.00
        12/20/2026,FIGMA INC SAN FRANCISCO CA,-45.00
        """, existing: try b.files.transactions())
        XCTAssertEqual(reading.rows.map(\.duplicate), [true, true, false, false], "the bank's wording and a day or two's difference don't hide a match; the second Figma is new")
        XCTAssertEqual(reading.newRows.map(\.description), ["PINECREST DENTAL DEPOSIT", "FIGMA INC SAN FRANCISCO CA"])
        XCTAssertEqual(reading.from, "2026-12-04")
        XCTAssertEqual(reading.to, "2026-12-20")
        XCTAssertEqual(reading.ledgerOnly.map(\.counterparty), ["Cash for parking"], "in the Ledger for those days, not in the bank's file; November is outside them")
        // bringing in only what is new, then reading the same file again: nothing is new
        try b.files.importStatement(reading.newRows)
        let again = try Statement.read("Date,Description,Amount\n12/04/2026,FIGMA INC SAN FRANCISCO CA,-45.00\n12/15/2026,PINECREST DENTAL DEPOSIT,3200.00\n12/20/2026,FIGMA INC SAN FRANCISCO CA,-45.00\n", existing: try b.files.transactions())
        XCTAssertEqual(again.newRows.count, 0)
    }

    func testYourOwnNameForATransactionIsRememberedAndNeverMakesItLookNew() throws {
        let b = try Bench()
        var first = try Statement.read("Date,Description,Amount\n11/12/2026,ACH DOCKSIDE OFFICES LLC 0423,-1400.00\n", existing: [])
        XCTAssertEqual(first.rows[0].name, "ACH DOCKSIDE OFFICES LLC 0423", "never seen before: the bank's own words")
        // the person gives it a name and a category of their own before adding it
        first.rows[0].name = "Dockside Offices (rent)"
        first.rows[0].category = "Rent & lease"
        try b.files.importStatement(first.rows)
        let kept = try XCTUnwrap(try b.files.transactions().first)
        XCTAssertEqual(kept.counterparty, "Dockside Offices (rent)")
        XCTAssertEqual(kept.bankDescription, "ACH DOCKSIDE OFFICES LLC 0423")
        XCTAssertEqual(try b.files.rows("Financials/transactions.json")[0]["bank_description"]?.string, "ACH DOCKSIDE OFFICES LLC 0423")
        // and later renames it again, and writes a comment
        try b.files.updateTransaction(id: kept.id, date: kept.date, type: kept.type, counterparty: "Studio rent", amount: 140_000, category: "Rent & lease", notes: "November")
        XCTAssertEqual(try b.files.transactions().first?.bankDescription, "ACH DOCKSIDE OFFICES LLC 0423", "a change keeps the bank's words")
        // the same statement again, and next month's: the old line is known, the new one comes named and filed
        let again = try Statement.read("Date,Description,Amount\n11/12/2026,ACH DOCKSIDE OFFICES LLC 0423,-1400.00\n12/12/2026,ACH Dockside Offices LLC 0519,-1400.00\n", existing: try b.files.transactions())
        XCTAssertEqual(again.rows.map(\.duplicate), [true, false])
        XCTAssertEqual(again.rows[1].name, "Studio rent", "the bank's number at the end changes every month; the words are the same")
        XCTAssertEqual(again.rows[1].category, "Rent & lease")
        XCTAssertEqual(Ledger.wording("ACH  DOCKSIDE Offices LLC #0423"), "ach dockside offices llc")
        var f = LedgerFilter()
        f.search = "llc 0423"
        XCTAssertEqual(try b.files.transactions().filter { f.matches($0) }.count, 1, "found by the bank's words too")
    }

    func testADateRangeNarrowsTheStatementAndTheReportSaysWhatWasDone() throws {
        let b = try Bench()
        let figma = try b.files.addTransaction(date: "2026-12-03", type: "Expense", counterparty: "Figma", amount: 4_500, category: "Software & subscriptions")
        let cash = try b.files.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Cash for parking", amount: 1_200)
        let invoice = try b.files.createInvoice(number: "9", customer: "Marlow", amount: 50_000)
        let paid = try b.files.setInvoiceStatus(id: invoice.id, to: "paid", today: "2026-12-14")
        try b.files.addTransaction(date: "2026-11-20", type: "Expense", counterparty: "November thing", amount: 900)
        let text = "Date,Description,Amount\n11/28/2026,OLD LINE,-10.00\n12/04/2026,FIGMA INC,-45.00\n12/15/2026,PINECREST DEPOSIT,3200.00\n12/20/2026,STAPLES,-86.40\nbad,BROKEN,1.00\n"
        let whole = try Statement.read(text, existing: try b.files.transactions())
        XCTAssertEqual(whole.rows.count, 4)
        // only December: the November line is out, and so is what the Ledger has for November
        let december = Statement.limited(whole, from: "2026-12-01", to: "2026-12-31", ledger: try b.files.transactions())
        XCTAssertEqual(december.rows.map(\.description), ["FIGMA INC", "PINECREST DEPOSIT", "STAPLES"])
        XCTAssertEqual(december.rows.map(\.duplicate), [true, false, false])
        XCTAssertEqual(december.from, "2026-12-01")
        XCTAssertEqual(december.to, "2026-12-31")
        XCTAssertEqual(Set(december.ledgerOnly.map(\.id)), [cash.id, paid.ledgerTxnID!], "the cash and the invoice's income are in the Ledger, not in the bank's file")
        XCTAssertFalse(december.ledgerOnly.contains { $0.id == figma.id })
        // an open end: from the 10th on
        XCTAssertEqual(Statement.limited(whole, from: "2026-12-10", to: nil, ledger: try b.files.transactions()).rows.count, 2)
        XCTAssertEqual(Statement.limited(whole, from: "", to: "", ledger: try b.files.transactions()).rows.count, 4)
        // add one of the two new lines; delete the cash and the invoice's income (the Ledger is its own book); Figma is
        // in the bank's file, so it is not one that can be deleted from here
        var staples = december.newRows[1]
        staples.category = nil
        let report = try b.files.applyStatement(december, adding: [staples], deleting: [cash.id, paid.ledgerTxnID!, figma.id], fileName: "statement.csv")
        XCTAssertEqual(report.inFile, 3)
        XCTAssertEqual(report.added, 1)
        XCTAssertEqual(report.addedOutCents, 8_640)
        XCTAssertEqual(report.addedInCents, 0)
        XCTAssertEqual(report.alreadyThere, 1)
        XCTAssertEqual(report.leftOut, 1)
        XCTAssertEqual(report.unreadable, 1)
        XCTAssertEqual(report.ledgerOnly, 2)
        XCTAssertEqual(report.deleted, 2, "only what the bank's file doesn't have")
        XCTAssertEqual(report.uncategorized, 1)
        XCTAssertEqual(report.balanceAfter, report.balanceBefore - 8_640 + 1_200 - 50_000)
        let left = try b.files.transactions()
        XCTAssertFalse(left.contains { $0.id == cash.id })
        XCTAssertTrue(left.contains { $0.id == figma.id })
        XCTAssertFalse(left.contains { $0.id == paid.ledgerTxnID })
        XCTAssertEqual(try b.files.invoice(invoice.id).status, "paid", "the invoice is its own thing and is not changed")
        let words = report.text(resource: "Acme LLC", on: "2026-12-25")
        XCTAssertTrue(words.contains("Added to the Ledger: 1  (money in $0.00, money out $86.40)"))
        XCTAssertTrue(words.contains("not in the bank's file: 2  (deleted 2, kept 0)"))
        XCTAssertTrue(words.contains("Days covered: 2026-12-01 to 2026-12-31"))
    }

    func testAQuickenFormatStatement() throws {
        let b = try Bench()
        try b.files.addTransaction(date: "2026-12-04", type: "Expense", counterparty: "Figma", amount: 4_500, category: "Software & subscriptions")
        let ofx = """
        OFXHEADER:100
        DATA:OFXSGML
        <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>
        <STMTTRN>
        <TRNTYPE>DEBIT
        <DTPOSTED>20261205120000[-5:EST]
        <TRNAMT>-45.00
        <FITID>2026120500001
        <NAME>FIGMA INC
        <MEMO>Card 1234
        </STMTTRN>
        <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261215<TRNAMT>3200.00<FITID>2<NAME>Pinecrest Dental &amp; Co</STMTTRN>
        <STMTTRN><DTPOSTED>bad<TRNAMT>5.00<NAME>Broken</STMTTRN>
        </BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
        """
        XCTAssertTrue(Statement.isOFX(ofx))
        XCTAssertFalse(Statement.isOFX("Date,Description,Amount\n"))
        let reading = try Statement.read(ofx, existing: try b.files.transactions())
        XCTAssertEqual(reading.rows.map(\.date), ["2026-12-05", "2026-12-15"])
        XCTAssertEqual(reading.rows.map(\.amountCents), [-4_500, 320_000])
        XCTAssertEqual(reading.rows.map(\.description), ["FIGMA INC", "Pinecrest Dental & Co"])
        XCTAssertEqual(reading.rows.map(\.duplicate), [true, false])
        XCTAssertEqual(reading.rows[0].category, "Software & subscriptions", "the category this name had before")
        XCTAssertEqual(reading.skipped, 1)
        XCTAssertEqual(reading.rows.map(\.reference), ["2026120500001", "2"])
        try b.files.importStatement(reading.newRows)
        let moved = ofx.replacingOccurrences(of: "<DTPOSTED>20261215", with: "<DTPOSTED>20261130")
        XCTAssertEqual(try Statement.read(moved, existing: try b.files.transactions()).rows.map(\.duplicate), [true, true], "known by the bank's own number, though its date moved")
        XCTAssertThrowsError(try Statement.read("<OFX></OFX>", existing: []))
    }
}
