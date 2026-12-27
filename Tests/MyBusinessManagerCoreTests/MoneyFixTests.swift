import XCTest
@testable import MyBusinessManagerCore

/// The money findings of the review of December 26, 2026 (B3 to B24), fixed in version 1.1.0: one test for each.
final class MoneyFixTests: XCTestCase {
    // MARK: reading a statement

    func testAColumnThatSaysDebitOrCreditGivesAnUnsignedAmountItsSign() throws {
        let reading = try Statement.read("""
        Date,Description,Transaction Type,Amount
        12/04/2026,FIGMA,Debit,45.00
        12/05/2026,PINECREST DENTAL,Credit,3200.00
        12/06/2026,OFFICE DEPOT,DR,12.50
        12/07/2026,REFUND,cr,5.00
        12/08/2026,PLAIN,,7.00
        """, existing: [])
        XCTAssertEqual(reading.rows.map(\.amountCents), [-4_500, 320_000, -1_250, 500, 700], "every line was read as money in")
        XCTAssertEqual(reading.rows.map(\.type), ["Expense", "Income", "Expense", "Income", "Income"])
        // a column of that name that says other things changes nothing, and signed amounts keep their signs
        let other = try Statement.read("Date,Description,Type,Amount\n12/04/2026,FIGMA,POS,-45.00\n12/05/2026,DEPOSIT,ACH,100.00\n", existing: [])
        XCTAssertEqual(other.rows.map(\.amountCents), [-4_500, 10_000])
        XCTAssertEqual(Statement.way(" Debit "), true)
        XCTAssertEqual(Statement.way("Deposit"), false)
        XCTAssertNil(Statement.way("POS"))
        // a card statement that lists what was spent as plus: turned round by the person in the review
        let card = try Statement.read("Date,Description,Amount\n12/04/2026,GROCER,45.00\n12/09/2026,PAYMENT THANK YOU,-500.00\n", existing: [])
        let turned = Statement.flipped(card, ledger: [])
        XCTAssertEqual(turned.rows.map(\.amountCents), [-4_500, 50_000])
        XCTAssertEqual(turned.rows.map(\.type), ["Expense", "Income"])
        XCTAssertEqual(Statement.flipped(turned, ledger: []).rows.map(\.amountCents), [4_500, -50_000])
    }

    func testDatesAndQuotesAStatementMayHold() throws {
        for (written, day) in [("2026/12/02", "2026-12-02"), ("12-02-26", "2026-12-02"), ("12-02-2026", "2026-12-02"), ("12/2/26", "2026-12-02"), ("12/02/2026", "2026-12-02"),
                               ("2026-12-02", "2026-12-02"), ("Dec 2, 2026", "2026-12-02"), ("2026/2/9", "2026-02-09"), ("12.02.2026", "2026-12-02")] {
            XCTAssertEqual(Statement.day(written), day, written)
        }
        for bad in ["", "soon", "13/40/2026", "2026/13/02", "12-02-0026", "02/30/2026"] { XCTAssertNil(Statement.day(bad), bad) }
        // a quote in the middle of a field is a letter, and does not swallow the lines after it
        let lines = Statement.lines("Date,Description,Amount\n12/04/2026,JOE'S 12\" PIZZA,-12.00\n12/05/2026,\"SMITH, JONES \"\"LLP\"\"\",-80.00\n12/06/2026,LAST,-1.00\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[1], ["12/04/2026", "JOE'S 12\" PIZZA", "-12.00"])
        XCTAssertEqual(lines[2], ["12/05/2026", "SMITH, JONES \"LLP\"", "-80.00"])
        XCTAssertEqual(try Statement.read("Date,Description,Amount\n12/04/2026,JOE'S 12\" PIZZA,-12.00\n12/05/2026,NEXT,-3.00\n12/06/2026,LAST,-1.00\n", existing: []).rows.count, 3)
    }

    func testAnOpenEndedStretchOfDaysWithNoLineInItHasNothingOnlyInTheLedger() throws {
        let b = try Bench()
        try b.files.addTransaction(date: "2026-12-10", type: "Expense", counterparty: "Cash", amount: 1_000)
        let whole = try Statement.read("Date,Description,Amount\n12/04/2026,FIGMA,-45.00\n12/20/2026,RENT,-900.00\n", existing: try b.files.transactions())
        XCTAssertEqual(whole.ledgerOnly.map(\.counterparty), ["Cash"])
        let later = Statement.limited(whole, from: "2099-01-01", to: nil, ledger: try b.files.transactions())
        XCTAssertTrue(later.rows.isEmpty)
        XCTAssertTrue(later.ledgerOnly.isEmpty, "it kept the whole file's list, and let it be ticked for deleting")
        XCTAssertEqual(Statement.limited(whole, from: "2026-12-05", to: nil, ledger: try b.files.transactions()).ledgerOnly.map(\.counterparty), ["Cash"])
    }

    // MARK: bringing a statement in

    func testAKindBringsItsSignAndTheReportSaysWhatTheLedgerHolds() throws {
        let b = try Bench()
        var reading = try Statement.read("Date,Description,Amount\n12/04/2026,TRANSFER FROM OWNER,-450.00\n12/05/2026,FIGMA,-45.00\n", existing: [])
        XCTAssertEqual(reading.rows[0].amountCents, -45_000)
        reading.rows[0].setKind("Capital Contribution")
        XCTAssertEqual(reading.rows[0].amountCents, 45_000, "the line shows what will be recorded")
        XCTAssertEqual(reading.rows[0].signedCents, 45_000)
        reading.rows[0].setKind("Expense")
        XCTAssertEqual(reading.rows[0].amountCents, -45_000)
        reading.rows[0].setKind("Income")
        let report = try b.files.applyStatement(reading, adding: reading.rows, deleting: [], fileName: "x.csv")
        XCTAssertEqual(report.addedInCents, 45_000)
        XCTAssertEqual(report.addedOutCents, 4_500)
        let totals = Ledger.totals(try b.files.transactions())
        XCTAssertEqual(totals.inCents, report.addedInCents)
        XCTAssertEqual(abs(totals.outCents), report.addedOutCents)
        XCTAssertEqual(report.balanceAfter - report.balanceBefore, report.addedInCents - report.addedOutCents)
        // even a line whose kind and sign were set apart (an older sheet, a test) is counted by its kind
        var odd = try Statement.read("Date,Description,Amount\n12/09/2026,ODD,-10.00\n", existing: []).rows[0]
        odd.type = "Income"
        XCTAssertEqual(odd.signedCents, 1_000)
    }

    func testAWholeStatementIsWrittenOnceAndNotAtAllWhenOneLineCannotBeAdded() throws {
        let b = try Bench()
        try b.files.addTransaction(date: "2026-01-01", type: "Income", counterparty: "Opening", amount: 100_000)
        var csv = "Date,Description,Amount\n"
        for i in 0..<600 { csv += String(format: "%02d/%02d/2026,PAYEE %d,-%d.%02d\n", i % 12 + 1, i % 28 + 1, i, i + 1, i % 100) }
        let reading = try Statement.read(csv, existing: try b.files.transactions())
        XCTAssertEqual(reading.newRows.count, 600)
        let started = Date()
        XCTAssertEqual(try b.files.importStatement(reading.newRows), 600)
        XCTAssertLessThan(Date().timeIntervalSince(started), 5, "600 lines used to read and write the whole ledger 600 times")
        let all = try b.files.transactions()
        XCTAssertEqual(all.count, 601)
        XCTAssertEqual(Set(all.map(\.id)).count, 601, "every transaction has a number of its own")
        XCTAssertEqual(Set(all.compactMap(\.receiptsDir).map { "\($0)" }).count, 601, "and a receipts folder of its own")
        XCTAssertTrue(b.exists("Financials/2026/transactions.csv"))
        XCTAssertEqual(try b.files.addTransaction(date: "2026-12-31", type: "Expense", counterparty: "After", amount: 100).id, (all.map(\.id).max() ?? 0) + 1)
        // one line that can't be added (a day that is not a day): nothing of the statement is kept
        let before = try Data(contentsOf: b.files.url(ResourceStore.ledgerFile))
        var rows = try Statement.read("Date,Description,Amount\n11/04/2026,GOOD ONE,-1.00\n11/05/2026,GOOD TWO,-2.00\n", existing: []).rows
        rows[1].date = "2026-02-30"
        XCTAssertThrowsError(try b.files.importStatement(rows))
        XCTAssertEqual(try Data(contentsOf: b.files.url(ResourceStore.ledgerFile)), before, "half a statement was left in the Ledger")
        XCTAssertFalse(try b.files.transactions().contains { $0.counterparty == "GOOD ONE" })
    }

    func testTwoTransactionsNeverShareAReceiptsFolder() throws {
        let b = try Bench()
        let draw = ResourceStore.receiptDigits
        defer { ResourceStore.receiptDigits = draw }
        var drawn = 0
        ResourceStore.receiptDigits = { drawn += 1; return drawn < 4 ? 4242 : 5000 + drawn }      // the same four digits, again and again
        let one = try b.files.addTransaction(date: "2026-03-02", type: "Expense", counterparty: "Amazon", amount: 1_000)
        let two = try b.files.addTransaction(date: "2026-03-02", type: "Expense", counterparty: "Amazon", amount: 2_000)
        XCTAssertNotEqual(one.receiptsDir, two.receiptsDir)
        let kept = try b.files.addReceipt(to: two, from: b.file("kept.pdf", "paid"))
        try b.files.deleteTransaction(id: one.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.url.path), "deleting one took the other's receipts to the Trash")
    }

    // MARK: invoices and bills

    func testTheAmountOfAPaidInvoiceOrBillCannotBeChangedBehindTheLedgersBack() throws {
        let b = try Bench()
        let f = b.files
        let bill = try f.createBill(vendor: "Hartwell Insurance", dueDate: "2026-12-28", amount: 10_000)
        try f.setBillStatus(id: bill.id, to: "paid")
        XCTAssertEqual(try f.balance(), -10_000)
        XCTAssertThrowsError(try f.updateBill(id: bill.id, vendor: "Hartwell Insurance", number: nil, receivedDate: nil, dueDate: "2026-12-28", amount: 12_000, notes: nil)) {
            XCTAssertTrue("\($0)".contains("Mark unpaid first"), "\($0)")
        }
        XCTAssertEqual(try f.bills().first?.amountCents, 10_000)
        XCTAssertEqual(try f.balance(), -10_000)
        // the rest of a paid bill can still be changed
        XCTAssertNoThrow(try f.updateBill(id: bill.id, vendor: "Hartwell Insurance Co", number: "HI-1", receivedDate: nil, dueDate: "2026-12-29", amount: 10_000, notes: "policy 7"))
        XCTAssertEqual(try f.bills().first?.vendorName, "Hartwell Insurance Co")
        // unpaid first, then the amount
        try f.setBillStatus(id: bill.id, to: "unpaid")
        XCTAssertNoThrow(try f.updateBill(id: bill.id, vendor: "Hartwell Insurance Co", number: "HI-1", receivedDate: nil, dueDate: "2026-12-29", amount: 12_000, notes: nil))

        let invoice = try f.createInvoice(number: "1001", customer: "Marlow & Co", issueDate: "2026-11-01", dueDate: "2026-12-01", items: [LineItemInput(description: "Design", quantity: 2, unitPriceCents: 50_000)])
        try f.setInvoiceStatus(id: invoice.id, to: "paid")
        let balance = try f.balance()
        XCTAssertThrowsError(try f.updateInvoice(id: invoice.id, customer: "Marlow & Co", issueDate: "2026-11-01", dueDate: "2026-12-01", items: [LineItemInput(description: "Design", quantity: 3, unitPriceCents: 50_000)], tax: 0, notes: nil)) {
            XCTAssertTrue("\($0)".contains("Mark unpaid first"), "\($0)")
        }
        XCTAssertEqual(try f.invoice(invoice.id).totalCents, 100_000)
        XCTAssertEqual(try f.balance(), balance)
        XCTAssertNoThrow(try f.updateInvoice(id: invoice.id, customer: "Marlow & Company", issueDate: "2026-11-01", dueDate: "2026-12-01", items: nil, tax: 0, notes: "thanks"))
        // an invoice being paid in parts can't be made smaller than what has come in
        let parts = try f.createInvoice(number: "1002", customer: "Saltwater", issueDate: "2026-11-01", dueDate: "2026-12-01", items: [LineItemInput(description: "Work", quantity: 1, unitPriceCents: 100_000)])
        try f.addPayment(invoiceID: parts.id, date: "2026-11-15", amount: 60_000)
        XCTAssertThrowsError(try f.updateInvoice(id: parts.id, customer: "Saltwater", issueDate: "2026-11-01", dueDate: "2026-12-01", items: [LineItemInput(description: "Work", quantity: 1, unitPriceCents: 50_000)], tax: 0, notes: nil)) {
            XCTAssertTrue("\($0)".contains("already been paid"), "\($0)")
        }
        XCTAssertNoThrow(try f.updateInvoice(id: parts.id, customer: "Saltwater", issueDate: "2026-11-01", dueDate: "2026-12-01", items: [LineItemInput(description: "Work", quantity: 1, unitPriceCents: 120_000)], tax: 0, notes: nil))
    }

    func testThePaidDayIsTheDayOnThisMacAndADraftIsNotLate() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        XCTAssertEqual(Clock.localDay(ofStamp: "2027-01-01 02:00:00", calendar: newYork), "2026-12-31", "marked paid at 9 in the evening on New Year's Eve, it counted in the next year")
        XCTAssertEqual(Clock.localDay(ofStamp: "2026-12-31 17:00:00", calendar: newYork), "2026-12-31")
        XCTAssertEqual(Clock.localDay(ofStamp: "2026-12-31"), "2026-12-31")
        XCTAssertNil(Clock.localDay(ofStamp: nil))
        XCTAssertNil(Clock.localDay(ofStamp: "soon"))
        let b = try Bench()
        let draft = try b.files.createInvoice(number: "1", customer: "A", issueDate: "2026-01-01", dueDate: "2026-02-01", items: [LineItemInput(description: "x", quantity: 1, unitPriceCents: 50_000)])
        XCTAssertEqual(draft.status, "draft")
        XCTAssertFalse(draft.isLate(today: "2026-12-26"))
        XCTAssertNil(draft.dueForAging)
        let buckets = Aging.buckets([(due: draft.dueForAging, cents: 50_000)], today: "2026-12-26")
        XCTAssertEqual(buckets[0].cents, 50_000, "a draft was 'late' in the strip while Overdue said nothing is late")
        XCTAssertEqual(buckets.dropFirst().map(\.cents).reduce(0, +), 0)
        let sent = try b.files.setInvoiceStatus(id: draft.id, to: "sent")
        XCTAssertEqual(sent.dueForAging, "2026-02-01")
        XCTAssertTrue(sent.isLate(today: "2026-12-26"))
    }

    func testAQuantityIsShownAsTheNumberItIs() {
        for (q, text) in [(2.0, "2"), (1.5, "1.5"), (0.3333, "0.3333"), (1.0004, "1.0004"), (0.333, "0.333"), (12.125, "12.125"), (1e-7, "0.0000001"), (100000.0, "100000")] {
            XCTAssertEqual(LineItem.quantityText(q), text)
            XCTAssertEqual(Double(LineItem.quantityText(q)), q, "it reads back as the same number: \(text)")
        }
        XCTAssertEqual(LineItem.amount(quantity: Double(LineItem.quantityText(0.3333))!, unitPriceCents: 15_000), LineItem.amount(quantity: 0.3333, unitPriceCents: 15_000), "$50.00 became $49.95 on the next edit")
        XCTAssertFalse(LineItem.quantityText(1.0004).hasSuffix("."))
        XCTAssertEqual(LineItem.quantityText(.nan), "0")
    }

    // MARK: recurring, and the budget's chart

    func testARecurringTemplateThatCannotRunIsSaidAndTheOthersStillRun() throws {
        let b = try Bench()
        let f = b.files
        try f.createTemplate(.bill, name: "Dockside Offices", amount: 140_000, frequency: .monthly, nextRun: "2026-12-01")
        try f.createTemplate(.invoice, name: "Pinecrest Dental", amount: 50_000, frequency: .monthly, nextRun: "2026-12-01")
        // the invoice templates' file is damaged: the bills still run, and it is said
        try Data("{ not a list".utf8).write(to: f.url(Template.file(.invoice)))
        let made = try f.generateDue(today: "2026-12-25")
        XCTAssertEqual(made.bills, 1)
        XCTAssertEqual(made.invoices, 0)
        XCTAssertEqual(made.problems.count, 1)
        XCTAssertTrue(made.problems[0].contains("could not be read"), made.problems[0])
        // a template whose day is not a day never ran, and nothing said so
        try FileManager.default.removeItem(at: f.url(Template.file(.invoice)))
        let odd = try f.createTemplate(.invoice, name: "Saltwater", amount: 10_000, frequency: .monthly, nextRun: "2026-12-01")
        var rows = try f.rows(Template.file(.invoice))
        rows[0]["next_run_date"] = .string("soon")
        try f.write(rows, to: Template.file(.invoice))
        let again = try f.generateDue(today: "2026-12-25")
        XCTAssertEqual(again.invoices, 0)
        XCTAssertTrue(again.problems.contains { $0.contains("Saltwater") && $0.contains("not a day") }, "\(again.problems)")
        // how many a paused template would make when it is resumed
        XCTAssertEqual(odd.due(today: "2026-12-25"), 1)
        var paused = odd
        paused.nextRunDate = "2026-09-01"
        XCTAssertEqual(paused.due(today: "2026-12-25"), 4)
        paused.nextRunDate = "2027-01-01"
        XCTAssertEqual(paused.due(today: "2026-12-25"), 0)
        paused.nextRunDate = "2020-01-01"
        XCTAssertEqual(paused.due(today: "2026-12-25"), Recurring.mostAtOnce)
    }

    func testSpendingByMonthHoldsLikeAgainstLike() throws {
        let b = try Bench()
        let f = b.files
        for month in 1...3 {
            try f.addTransaction(date: String(format: "2026-%02d-05", month), type: "Expense", counterparty: "Dockside", amount: 100_000, category: "Rent & lease")
            try f.addTransaction(date: String(format: "2026-%02d-09", month), type: "Expense", counterparty: "Staples", amount: 30_000, category: "Supplies")
        }
        try f.addTransaction(date: "2026-02-09", type: "Income", counterparty: "Customer", amount: 500_000, category: "Rent & lease")
        try f.setBudget(year: 2026, typeKey: "Expense", category: "Rent & lease", planned: 1_200_000)
        let some = Reports.spendingByMonth(try f.transactions(), budget: try f.budget(year: 2026), year: 2026)
        XCTAssertTrue(some.onlyBudgeted)
        XCTAssertEqual(some.plan, 100_000)
        XCTAssertEqual(Array(some.months.prefix(4)), [100_000, 100_000, 100_000, 0], "rent against the plan for rent: all spending against it made every month red")
        // with a line for all expenses, the bars are all expenses
        try f.setBudget(year: 2026, typeKey: "Expense", category: nil, planned: 2_400_000)
        let whole = Reports.spendingByMonth(try f.transactions(), budget: try f.budget(year: 2026), year: 2026)
        XCTAssertFalse(whole.onlyBudgeted)
        XCTAssertEqual(whole.plan, 200_000)
        XCTAssertEqual(Array(whole.months.prefix(3)), [130_000, 130_000, 130_000])
        XCTAssertEqual(Reports.spendingByMonth(try f.transactions(), budget: [], year: 2026).plan, 0)
    }
}
