import XCTest
@testable import MyBusinessManagerCore

/// The money features of version 1.1.0 (Matt's pick of December 26, 2026): rules for bank lines (UP1),
/// reconciling (UP2), split transactions (UP3), tax lines (UP5), the estimated-tax worksheet (UP6), mileage
/// (UP8), the budget by month (UP9), and locking the books with a history (UP19).
final class MoneyFeatureTests: XCTestCase {
    // MARK: UP3

    func testOnePaymentCanBeSplitOverCategoriesAndEverySumSeesItsParts() throws {
        let b = try Bench()
        let f = b.files
        let parts = [TxnSplit(category: "Office supplies", amountCents: 6_000), TxnSplit(category: "Meals", amountCents: 2_500, notes: "team lunch"), TxnSplit(category: nil, amountCents: 1_500)]
        let t = try f.addTransaction(date: "2026-03-10", type: "Expense", counterparty: "Warehouse Club", amount: 10_000, parts: parts)
        XCTAssertEqual(t.amountCents, -10_000)
        XCTAssertNil(t.category, "a split transaction has no category of its own")
        XCTAssertEqual(t.splits.map(\.amountCents), [-6_000, -2_500, -1_500], "each part has the transaction's sign")
        XCTAssertEqual(t.shownCategory, "Split in 3")
        let back = try XCTUnwrap(try f.transactions().first)
        XCTAssertEqual(back, t, "what is read back is what was saved")
        // every sum by category sees the parts, and the totals are unchanged
        let all = try f.transactions()
        XCTAssertEqual(Reports.expensesByCategory(all, year: 2026).map { "\($0.name) \($0.totalCents)" }, ["Office supplies 6000", "Meals 2500", "Uncategorized 1500"])
        XCTAssertEqual(Reports.profitAndLoss(all, year: 2026).expenseCents, -10_000)
        XCTAssertEqual(Reports.taxSummary(all, year: 2026).expenseByCategory.map(\.name), ["Office supplies", "Meals", "Uncategorized"])
        try f.setBudget(year: 2026, typeKey: "Expense", category: "Meals", planned: 10_000)
        XCTAssertEqual(Reports.budgetVsActual(all, budget: try f.budget(year: 2026), year: 2026).first?.actualCents, 2_500)
        // the Ledger's category filter finds it under each of its categories, and under "no category" for the part that has none
        var filter = LedgerFilter()
        filter.category = "Meals"
        XCTAssertTrue(filter.matches(t))
        filter.category = "Travel"
        XCTAssertFalse(filter.matches(t))
        filter.category = ""
        XCTAssertTrue(filter.matches(t))
        filter = LedgerFilter()
        filter.search = "team lunch"
        XCTAssertTrue(filter.matches(t), "a part's own note is found")
        XCTAssertTrue(String(decoding: f.ledgerCSV(all), as: UTF8.self).contains("Split: Office supplies 60.00; Meals 25.00; Uncategorized 15.00"))
        // parts that do not add up, one part alone, a part of nothing: refused, with the figure that is missing
        XCTAssertThrowsError(try f.addTransaction(date: "2026-03-11", type: "Expense", counterparty: "X", amount: 10_000, parts: [TxnSplit(category: "A", amountCents: 6_000), TxnSplit(category: "B", amountCents: 3_000)])) {
            XCTAssertTrue("\($0)".contains("$10.00 is not in any part yet"), "\($0)")
        }
        XCTAssertThrowsError(try f.addTransaction(date: "2026-03-11", type: "Expense", counterparty: "X", amount: 100, parts: [TxnSplit(category: "A", amountCents: 100)]))
        XCTAssertThrowsError(try f.addTransaction(date: "2026-03-11", type: "Expense", counterparty: "X", amount: 100, parts: [TxnSplit(category: "A", amountCents: 100), TxnSplit(category: "B", amountCents: 0)]))
        XCTAssertEqual(try f.transactions().count, 1, "a refused one takes no place in the Ledger")
        // changing it: the name alone leaves the parts; another amount needs the parts with it; [] makes it whole again
        let renamed = try f.updateTransaction(id: t.id, date: t.date, type: "Expense", counterparty: "Warehouse Club #12", amount: 10_000, category: nil, notes: nil)
        XCTAssertEqual(renamed.splits.count, 3)
        XCTAssertThrowsError(try f.updateTransaction(id: t.id, date: t.date, type: "Expense", counterparty: "W", amount: 12_000, category: nil, notes: nil))
        let income = try f.updateTransaction(id: t.id, date: t.date, type: "Income", counterparty: "Refund", amount: 10_000, category: nil, notes: nil)
        XCTAssertEqual(income.splits.map(\.amountCents), [6_000, 2_500, 1_500], "turned round with the transaction")
        let whole = try f.updateTransaction(id: t.id, date: t.date, type: "Expense", counterparty: "Warehouse Club", amount: 10_000, category: "Office supplies", notes: nil, parts: [])
        XCTAssertEqual(whole.splits, [])
        XCTAssertEqual(whole.category, "Office supplies")
        XCTAssertNil(try f.rows(ResourceStore.ledgerFile).first?["splits"], "the parts are gone from the file, not left under the row")
        // a file whose parts do not add up is read as a whole transaction, never as a wrong split
        var rows = try f.rows(ResourceStore.ledgerFile)
        rows[0]["splits"] = .array([.object([("category", .string("A")), ("amount", .int(-1))]), .object([("category", .string("B")), ("amount", .int(-2))])])
        try f.write(rows, to: ResourceStore.ledgerFile)
        XCTAssertEqual(try f.transactions().first?.splits, [])
    }

    // MARK: UP19

    func testLockedBooksRefuseEveryChangeUntilTheyAreUnlockedAndTheHistorySaysWhatWasDone() throws {
        let b = try Bench()
        let f = b.files
        let old = try f.addTransaction(date: "2025-11-12", type: "Expense", counterparty: "Dockside Offices", amount: 140_000, category: "Rent & lease")
        let new = try f.addTransaction(date: "2026-02-01", type: "Income", counterparty: "Pinecrest Dental", amount: 320_000)
        XCTAssertNil(f.lockedThrough())
        try f.lockBooks(through: "2025-12-31")
        XCTAssertEqual(f.lockedThrough(), "2025-12-31")
        // inside the locked stretch nothing is added, changed, deleted, or moved in or out of it
        for refused in [
            { _ = try f.addTransaction(date: "2025-12-31", type: "Expense", counterparty: "Late entry", amount: 100) },
            { _ = try f.updateTransaction(id: old.id, date: old.date, type: "Expense", counterparty: "Dockside", amount: 150_000, category: nil, notes: nil) },
            { _ = try f.updateTransaction(id: old.id, date: "2026-01-02", type: "Expense", counterparty: "Dockside Offices", amount: 140_000, category: nil, notes: nil) },
            { _ = try f.updateTransaction(id: new.id, date: "2025-12-30", type: "Income", counterparty: "Pinecrest Dental", amount: 320_000, category: nil, notes: nil) },
            { try f.deleteTransaction(id: old.id) },
            { _ = try f.importStatement([StatementRow(id: 1, date: "2025-12-15", description: "COFFEE", amountCents: -450, type: "Expense", duplicate: false)]) },
        ] as [() throws -> Void] {
            XCTAssertThrowsError(try refused()) { XCTAssertTrue("\($0)".contains("locked through 2025-12-31"), "\($0)") }
        }
        XCTAssertEqual(try f.transactions().map(\.summary), [new.summary, old.summary], "nothing was changed")
        // after the lock, everything works as before
        XCTAssertNoThrow(try f.updateTransaction(id: new.id, date: "2026-02-02", type: "Income", counterparty: "Pinecrest Dental", amount: 320_000, category: "Service revenue", notes: nil))
        XCTAssertNoThrow(try f.addTransaction(date: "2026-01-01", type: "Expense", counterparty: "First of the year", amount: 100))
        // unlocked: the correction is made; locked again
        try f.unlockBooks()
        XCTAssertNil(f.lockedThrough())
        XCTAssertEqual(try f.updateTransaction(id: old.id, date: old.date, type: "Expense", counterparty: "Dockside Offices", amount: 145_000, category: "Rent & lease", notes: nil).amountCents, -145_000)
        try f.lockBooks(through: "2025-12-31")
        XCTAssertThrowsError(try f.lockBooks(through: "2025-02-30"))
        // the history: what was done, the latest first
        let history = try f.ledgerChanges()
        XCTAssertEqual(history.map(\.what), ["locked", "changed", "unlocked", "added", "changed", "locked", "added", "added"])
        let change = try XCTUnwrap(history.first { $0.what == "changed" && $0.txnID == old.id })
        XCTAssertTrue(change.before?.contains("1400.00") ?? false, change.before ?? "")
        XCTAssertTrue(change.summary.contains("1450.00"), change.summary)
        XCTAssertTrue(history.allSatisfy { !$0.at.isEmpty })
        // deleting and a statement leave their lines too
        try f.deleteTransaction(id: new.id)
        try f.importStatement([StatementRow(id: 1, date: "2026-03-15", description: "COFFEE", amountCents: -450, type: "Expense", duplicate: false), StatementRow(id: 2, date: "2026-03-16", description: "TEA", amountCents: -300, type: "Expense", duplicate: false)])
        XCTAssertEqual(try f.ledgerChanges().prefix(2).map(\.what), ["imported", "deleted"])
        XCTAssertTrue(try f.ledgerChanges().first?.summary.contains("2 transactions from a statement") ?? false)
    }

    // MARK: UP1

    func testARuleGivesABankLineItsNameAndCategory() throws {
        let b = try Bench()
        let f = b.files
        try f.saveBankRule(id: nil, contains: "DOCKSIDE OFFICES", name: "Studio rent", category: "Rent & lease")
        try f.saveBankRule(id: nil, contains: "figma", name: nil, category: "Software & subscriptions")
        let broad = try f.saveBankRule(id: nil, contains: "ACH", name: nil, category: "Bank & merchant fees")
        XCTAssertEqual(try f.bankRules().map(\.contains), ["DOCKSIDE OFFICES", "figma", "ACH"], "the most particular first")
        var reading = try Statement.read("Date,Description,Amount\n12/12/2026,ACH DOCKSIDE OFFICES LLC 0519,-1400.00\n12/04/2026,FIGMA INC SAN FRANCISCO CA,-45.00\n12/05/2026,ACH TRANSFER 7781,-12.00\n12/06/2026,CORNER CAFE,-8.00\n", existing: [])
        reading = Statement.applying(try f.bankRules(), to: reading)
        XCTAssertEqual(reading.rows.map(\.name), ["Studio rent", "FIGMA INC SAN FRANCISCO CA", "ACH TRANSFER 7781", "CORNER CAFE"])
        XCTAssertEqual(reading.rows.map { $0.category ?? "-" }, ["Rent & lease", "Software & subscriptions", "Bank & merchant fees", "-"])
        XCTAssertEqual(reading.rows.map { $0.ruleID != nil }, [true, true, true, false])
        XCTAssertEqual(reading.rows[0].ruleID, try f.bankRules().first?.id, "\"ACH DOCKSIDE…\" fits two rules: the more particular one wins")
        // a line already in the Ledger is left as it is
        try f.importStatement([reading.rows[0]])
        var again = try Statement.read("Date,Description,Amount\n12/12/2026,ACH DOCKSIDE OFFICES LLC 0519,-1400.00\n", existing: try f.transactions())
        again = Statement.applying([try XCTUnwrap(BankRule(JSONObject([("rule_id", .int(9)), ("contains", .string("dockside")), ("name", .string("SOMETHING ELSE"))])))], to: again)
        XCTAssertTrue(again.rows[0].duplicate)
        XCTAssertEqual(again.rows[0].name, "Studio rent")
        // what a rule made from a line looks for: the words without the numbers that change every month
        XCTAssertEqual(Statement.ruleWords(for: "ACH DOCKSIDE OFFICES LLC 0423"), "ACH DOCKSIDE OFFICES LLC")
        XCTAssertEqual(Statement.ruleWords(for: "POS 12/04 #8841 CORNER CAFE"), "POS CORNER CAFE")
        // changing, refusing, deleting
        XCTAssertEqual(try f.saveBankRule(id: broad.id, contains: "ACH TRANSFER", name: "Bank transfer", category: nil).name, "Bank transfer")
        XCTAssertThrowsError(try f.saveBankRule(id: nil, contains: "ab", name: "x", category: nil), "too short to mean anything")
        XCTAssertThrowsError(try f.saveBankRule(id: nil, contains: "something", name: " ", category: ""), "a rule has to do something")
        XCTAssertThrowsError(try f.saveBankRule(id: nil, contains: "Figma", name: "x", category: nil), "one rule for the same words")
        try f.deleteBankRule(id: broad.id)
        XCTAssertEqual(try f.bankRules().count, 2)
    }

    // MARK: UP2

    func testTheLedgerIsHeldAgainstAStatementsClosingBalance() throws {
        let b = try Bench()
        let f = b.files
        try f.setOpeningBalance(100_000)
        try f.addTransaction(date: "2026-11-05", type: "Income", counterparty: "Pinecrest Dental", amount: 320_000)
        try f.addTransaction(date: "2026-11-12", type: "Expense", counterparty: "Dockside Offices", amount: 140_000)
        let coffee = try f.addTransaction(date: "2026-11-20", type: "Expense", counterparty: "Corner Cafe", amount: 4_500)
        try f.addTransaction(date: "2026-12-02", type: "Expense", counterparty: "December", amount: 9_900)
        // it agrees: 1,000 + 3,200 − 1,400 − 45 = 2,755.00 at the end of November (December is not counted)
        var check = try f.reconcileCheck(through: "2026-11-30", closing: 275_500)
        XCTAssertTrue(check.agrees)
        XCTAssertEqual(check.ledgerCents, 275_500)
        XCTAssertEqual(check.lines.count, 3)
        XCTAssertEqual(check.hints, [])
        // the statement does not have the coffee: the difference is that line, and the app says so
        check = try f.reconcileCheck(through: "2026-11-30", closing: 280_000)
        XCTAssertEqual(check.differenceCents, -4_500)
        XCTAssertTrue(check.hints.first?.contains("Corner Cafe") ?? false, "\(check.hints)")
        XCTAssertThrowsError(try f.markReconciled(through: "2026-11-30", closing: 280_000)) { XCTAssertTrue("\($0)".contains("$45.00 apart"), "\($0)") }
        XCTAssertEqual(try f.reconciliations().count, 0)
        // a line entered the wrong way round: twice its amount apart
        try f.updateTransaction(id: coffee.id, date: coffee.date, type: "Income", counterparty: "Corner Cafe", amount: 4_500, category: nil, notes: nil)
        check = try f.reconcileCheck(through: "2026-11-30", closing: 275_500)
        XCTAssertEqual(check.differenceCents, 9_000)
        XCTAssertTrue(check.hints.contains { $0.contains("half the difference") && $0.contains("Corner Cafe") }, "\(check.hints)")
        try f.updateTransaction(id: coffee.id, date: coffee.date, type: "Expense", counterparty: "Corner Cafe", amount: 4_500, category: nil, notes: nil)
        // agreed and marked; December then starts after it
        let done = try f.markReconciled(through: "2026-11-30", closing: 275_500)
        XCTAssertEqual(try f.reconciliations().map(\.statementDate), ["2026-11-30"])
        XCTAssertEqual(done.closingCents, 275_500)
        let december = try f.reconcileCheck(through: "2026-12-31", closing: 265_600)
        XCTAssertTrue(december.agrees)
        XCTAssertEqual(december.since, "2026-11-30")
        XCTAssertEqual(december.lines.map(\.counterparty), ["December"], "only what came after the last time they agreed")
        XCTAssertEqual(try f.ledgerChanges().first?.what, "reconciled")
        // with no opening balance and nothing agreed before, the hint names it
        let fresh = try Bench("Fresh LLC")
        try fresh.files.addTransaction(date: "2026-11-05", type: "Expense", counterparty: "X", amount: 1_234)
        XCTAssertTrue(try fresh.files.reconcileCheck(through: "2026-11-30", closing: 500_000).hints.contains { $0.contains("opening balance") })
    }

    // MARK: UP5

    func testEveryCategoryGoesOntoItsLineOfTheReturn() throws {
        let b = try Bench()
        let f = b.files
        try f.setTaxRate(31.5)
        XCTAssertEqual(f.taxForm(), .scheduleC)
        try f.setTaxForm(.form1065)
        XCTAssertEqual(f.taxForm(), .form1065)
        XCTAssertEqual(f.taxRate(), 31.5, "choosing the form dropped the tax rate kept in the same file")
        try f.setTaxForm(.scheduleC)
        // the app's own categories have a usual line, offered until one is chosen
        var lines = try f.taxLines()
        XCTAssertEqual(lines.set, [:])
        XCTAssertEqual(lines.suggested["Rent & lease"], "Line 20b: Rent or lease: other business property")
        XCTAssertEqual(lines.suggested["Meals"], "Line 24b: Deductible meals")
        XCTAssertEqual(lines.suggested["Service revenue"], "Line 1: Gross receipts or sales")
        try f.setTaxLine(category: "Rent & lease", line: "Line 20b: Rent or lease: other business property")
        try f.setTaxLine(category: "Meals", line: "Line 24b: Deductible meals")
        try f.setTaxLine(category: "Office supplies", line: "Line 18: Office expense")
        try f.addCategory(.ledger, name: "Personal")
        try f.setTaxLine(category: "Personal", line: TaxForm.notDeductible)
        lines = try f.taxLines()
        XCTAssertEqual(lines.set.count, 4)
        XCTAssertNil(lines.suggested["Meals"], "one that is set is no longer a suggestion")
        XCTAssertThrowsError(try f.setTaxLine(category: "No such category", line: "x"))
        // the year by line, with a split spread over its lines and what has no line gathered at the end
        try f.addTransaction(date: "2026-01-12", type: "Expense", counterparty: "Dockside", amount: 140_000, category: "Rent & lease")
        try f.addTransaction(date: "2026-02-12", type: "Expense", counterparty: "Dockside", amount: 140_000, category: "Rent & lease")
        try f.addTransaction(date: "2026-03-10", type: "Expense", counterparty: "Warehouse Club", amount: 10_000,
                             parts: [TxnSplit(category: "Office supplies", amountCents: 6_000), TxnSplit(category: "Meals", amountCents: 2_500), TxnSplit(category: "Personal", amountCents: 1_500)])
        try f.addTransaction(date: "2026-03-11", type: "Expense", counterparty: "Mystery", amount: 700)
        try f.addTransaction(date: "2026-03-12", type: "Capital Contribution", counterparty: "Owner", amount: 500_000)
        try f.addTransaction(date: "2025-03-12", type: "Expense", counterparty: "Last year", amount: 999, category: "Meals")
        let report = Reports.byTaxLine(try f.transactions(), year: 2026, lines: lines.set, form: .scheduleC)
        XCTAssertEqual(report.map { "\($0.line.prefix(8)) \($0.totalCents)" }, ["Line 18: 6000", "Line 20b 280000", "Line 24b 2500", "Not on t 1500", "No tax l 700"], "in the form's own order; an owner's money is not on the return")
        XCTAssertEqual(report.last?.categories.map(\.name), ["Uncategorized (expenses)"])
        XCTAssertEqual(report.reduce(0) { $0 + $1.totalCents }, 290_700, "nothing of the year's spending is left out")
        XCTAssertTrue(String(decoding: Reports.taxLinesCSV(report), as: UTF8.self).contains("Line 20b: Rent or lease: other business property,,2800.00\n,Rent & lease,2800.00\n"))
        // untying
        try f.setTaxLine(category: "Meals", line: "")
        XCTAssertNil(try f.taxLines().set["Meals"])
        // every form's lines are distinct, and each has a place for what is not on the return
        for form in TaxForm.allCases {
            XCTAssertEqual(Set(form.lines).count, form.lines.count, form.rawValue)
            XCTAssertEqual(form.lines.last, TaxForm.notDeductible)
            for category in CategoryKind.ledger.defaults { if let usual = form.usual(for: category) { XCTAssertTrue(form.lines.contains(usual), "\(form.rawValue): \(category) → \(usual)") } }
        }
    }

    // MARK: UP6

    func testTheEstimatedTaxWorksheetWorksThroughTheYearsOwnFigures() throws {
        // $100,000 of profit, single, nothing else, 2026
        var inputs = TaxWorksheetInputs()
        var w = TaxWorksheet.work(year: 2026, profit: 10_000_000, inputs: inputs)
        XCTAssertTrue(w.figures.complete)
        XCTAssertEqual(w.selfEmploymentTaxCents, 1_412_955, "92.35% of the profit; 12.4% + 2.9% of that")
        XCTAssertEqual(w.halfSelfEmploymentCents, 706_477)
        XCTAssertEqual(w.businessDeductionCents, 1_536_705, "20% of taxable income, the smaller of the two limits")
        XCTAssertEqual(w.incomeTaxCents, 823_500, "10% to $12,400, 12% to $50,400, 22% above, on $61,468.18")
        XCTAssertEqual(w.totalCents, 2_236_455)
        XCTAssertEqual(w.quarters.map(\.due), ["2026-04-15", "2026-06-15", "2026-09-15", "2027-01-15"])
        XCTAssertEqual(w.quarters.reduce(0) { $0 + $1.amountCents }, w.totalCents, "the four parts add up to the whole, to the cent")
        XCTAssertFalse(w.deductionMayBeLimited)
        // a spouse's wages push the profit into higher brackets: the business's share is what it ADDS
        inputs.status = .joint
        inputs.otherIncomeCents = 12_000_000
        let joint = TaxWorksheet.work(year: 2026, profit: 10_000_000, inputs: inputs)
        XCTAssertEqual(joint.selfEmploymentTaxCents, w.selfEmploymentTaxCents)
        XCTAssertGreaterThan(joint.incomeTaxCents, w.incomeTaxCents)
        // the Social Security part stops at the year's base; above $200,000 there is 0.9% more
        inputs = TaxWorksheetInputs()
        w = TaxWorksheet.work(year: 2026, profit: 40_000_000, inputs: inputs)
        let net = 36_940_000
        XCTAssertEqual(w.selfEmploymentTaxCents, 2_287_800 + 1_071_260 + (Double(net - 20_000_000) * 0.009).nearestWhole)
        XCTAssertTrue(w.deductionMayBeLimited, "above the line where the business-income deduction is limited, the worksheet says so")
        // an S corporation's profit: no self-employment tax
        inputs.selfEmployment = false
        XCTAssertEqual(TaxWorksheet.work(year: 2026, profit: 10_000_000, inputs: inputs).selfEmploymentTaxCents, 0)
        // nothing owed on nothing, or on a loss; under $400 of net earnings there is no self-employment tax
        XCTAssertEqual(TaxWorksheet.work(year: 2026, profit: 0, inputs: TaxWorksheetInputs()).totalCents, 0)
        XCTAssertEqual(TaxWorksheet.work(year: 2026, profit: -500_000, inputs: TaxWorksheetInputs()).totalCents, 0)
        XCTAssertEqual(TaxWorksheet.work(year: 2026, profit: 40_000, inputs: TaxWorksheetInputs()).selfEmploymentTaxCents, 0)
        // a year the app has no figures for says so, and still gives an answer
        XCTAssertTrue(TaxYearFigures.of(2027).complete, "2027's own figures are in (TaxFiguresTests)")
        XCTAssertFalse(TaxYearFigures.of(2028).complete)
        XCTAssertTrue(TaxYearFigures.of(2028).note.contains("2027's"))
        XCTAssertFalse(TaxYearFigures.of(2031).complete)
        XCTAssertFalse(TaxYearFigures.of(2024).complete)
        XCTAssertGreaterThan(TaxWorksheet.work(year: 2031, profit: 10_000_000, inputs: TaxWorksheetInputs()).totalCents, 0)
        // the brackets, at their edges
        let f = TaxYearFigures.of(2026)
        XCTAssertEqual(f.incomeTax(on: 0, .single), 0)
        XCTAssertEqual(f.incomeTax(on: 1_240_000, .single), 124_000)
        XCTAssertEqual(f.incomeTax(on: 2_480_000, .joint), 248_000)
        XCTAssertEqual(f.incomeTax(on: 64_060_000 + 100_000, .single) - f.incomeTax(on: 64_060_000, .single), 37_000, "37% above the last bracket")
        // a due date on a weekend moves to the Monday
        XCTAssertEqual(TaxWorksheet.dueDates(2027), ["2027-04-15", "2027-06-15", "2027-09-15", "2028-01-17"])
        XCTAssertEqual(TaxWorksheet.dueDates(2028).first, "2028-04-17")
        // kept between visits, with the payments that were made
        let b = try Bench()
        let files = b.files
        try files.setTaxRate(28)
        try files.addTransaction(date: "2026-05-01", type: "Income", counterparty: "Client", amount: 10_000_000)
        var typed = TaxWorksheetInputs()
        typed.status = .joint
        typed.lastYearTaxCents = 1_800_000
        try files.setWorksheetInputs(typed, year: 2026)
        XCTAssertEqual(files.worksheetInputs(year: 2026), typed)
        XCTAssertEqual(files.worksheetInputs(year: 2027).status, .joint, "next year starts from this year's choices")
        XCTAssertEqual(files.worksheetInputs(year: 2027).lastYearTaxCents, 0, "but not from this year's figure for last year's tax")
        XCTAssertEqual(files.taxRate(), 28)
        try files.addTaxPayment(year: 2026, paidOn: "2026-04-14", amount: 500_000)
        try files.addTaxPayment(year: 2026, paidOn: "2026-06-12", amount: 500_000, notes: "Direct Pay")
        try files.addTaxPayment(year: 2025, paidOn: "2026-01-15", amount: 123_400)
        let sheet = try files.taxWorksheet(year: 2026)
        XCTAssertEqual(sheet.profitCents, 10_000_000)
        XCTAssertEqual(sheet.paidCents, 1_000_000)
        XCTAssertEqual(sheet.stillToPayCents, sheet.totalCents - 1_000_000)
        XCTAssertEqual(sheet.safeHarbourQuarterCents, 450_000)
        XCTAssertThrowsError(try files.addTaxPayment(year: 2026, paidOn: "2026-02-30", amount: 100))
        XCTAssertThrowsError(try files.addTaxPayment(year: 2026, paidOn: "2026-02-03", amount: 0))
        try files.deleteTaxPayment(id: try XCTUnwrap(try files.taxPayments(year: 2026).first?.id))
        XCTAssertEqual(try files.taxPayments(year: 2026).map(\.notes), ["Direct Pay"])
    }

    // MARK: UP8

    func testATripGetsTheRateOfItsDayAndADestinationAndCanBeSavedToUseAgain() throws {
        XCTAssertEqual(MileageRates.rate(on: "2026-06-30")?.cents, 72.5)
        XCTAssertEqual(MileageRates.rate(on: "2026-07-01")?.cents, 76, "2026 has two rates: it rose in the middle of the year")
        XCTAssertEqual(MileageRates.rate(on: "2025-03-01")?.cents, 70)
        XCTAssertEqual(MileageRates.rate(on: "2026-07-01")?.known, true)
        let later = try XCTUnwrap(MileageRates.rate(on: "2027-02-01"))
        XCTAssertEqual(later.cents, 76)
        XCTAssertFalse(later.known, "a rate the IRS has not named yet is the last one, marked as not known")
        XCTAssertNil(MileageRates.rate(on: "2019-01-01"))
        XCTAssertNil(MileageRates.rate(on: "not a day"))
        let b = try Bench()
        let f = b.files
        let mileage = try XCTUnwrap(InfoRegistry.section("mileage", for: .business))
        XCTAssertTrue(mileage.fields.contains { $0.column == "destination" }, "the IRS asks for where the trip went")
        // no rate typed: the day's own; a rate that is typed is kept
        try f.saveInfoRow(mileage, id: nil, ["trip_date": "2026-03-02", "destination": "Post office", "purpose": "Mail the 1099s", "miles": "12"])
        try f.saveInfoRow(mileage, id: nil, ["trip_date": "2026-08-02", "destination": "Client site", "purpose": "Kickoff", "miles": "40"])
        try f.saveInfoRow(mileage, id: nil, ["trip_date": "2026-08-03", "destination": "Client site", "purpose": "Follow-up", "miles": "40", "deductible_rate_cents": "50"])
        XCTAssertEqual(f.trips().sorted { $0.date < $1.date }.map(\.rateCents), [72.5, 76, 50])
        XCTAssertEqual(try f.rows(mileage.file).first?["destination"]?.string, "Post office")
        XCTAssertEqual(Reports.taxSummary([], year: 2026, trips: f.trips()).mileageDeductionCents, 870 + 3_040 + 2_000)
        // saved trips
        try f.saveTrip(name: "Post office and back", destination: "Post office", purpose: "Mail", miles: 12)
        try f.saveTrip(name: "Client site", destination: "Harbor Lane 4", purpose: "Client visit", miles: 40.5)
        try f.saveTrip(name: "post office and back", destination: "Post office, Main St", purpose: "Mail", miles: 12.4)
        XCTAssertEqual(try f.savedTrips().map(\.name), ["Client site", "post office and back"], "one with the same name is replaced")
        XCTAssertEqual(try f.savedTrips().last?.miles, 12.4)
        XCTAssertThrowsError(try f.saveTrip(name: " ", destination: "", purpose: "", miles: 1))
        XCTAssertThrowsError(try f.saveTrip(name: "X", destination: "", purpose: "", miles: 0))
        try f.deleteSavedTrip(id: try XCTUnwrap(try f.savedTrips().first?.id))
        XCTAssertEqual(try f.savedTrips().count, 1)
    }

    // MARK: UP9

    func testTheBudgetIsShownMonthByMonthAndALineThatIsNearlyUsedUpSaysSo() throws {
        let b = try Bench()
        let f = b.files
        try f.setBudget(year: 2026, typeKey: "Expense", category: "Meals", planned: 120_000)
        try f.setBudget(year: 2026, typeKey: "Expense", category: nil, planned: 2_400_000)
        try f.setBudget(year: 2026, typeKey: "Income", category: nil, planned: 6_000_000)
        try f.addTransaction(date: "2026-01-10", type: "Expense", counterparty: "Cafe", amount: 9_000, category: "Meals")
        try f.addTransaction(date: "2026-01-20", type: "Expense", counterparty: "Cafe", amount: 2_000, category: "Meals")
        try f.addTransaction(date: "2026-03-05", type: "Expense", counterparty: "Club", amount: 30_000, parts: [TxnSplit(category: "Meals", amountCents: 12_000), TxnSplit(category: "Office supplies", amountCents: 18_000)])
        try f.addTransaction(date: "2026-03-06", type: "Income", counterparty: "Client", amount: 500_000)
        try f.addTransaction(date: "2025-03-06", type: "Expense", counterparty: "Last year", amount: 77_700, category: "Meals")
        let all = try f.transactions(), budget = try f.budget(year: 2026)
        let months = Reports.budgetByMonth(all, budget: budget, year: 2026)
        let meals = try XCTUnwrap(months.first { $0.category == "Meals" })
        XCTAssertEqual(meals.monthlyCents, 10_000)
        XCTAssertEqual(meals.actual, [11_000, 0, 12_000, 0, 0, 0, 0, 0, 0, 0, 0, 0], "a split counts with the part that is Meals")
        XCTAssertEqual(meals.totalCents, 23_000)
        XCTAssertEqual(try XCTUnwrap(months.first { $0.category == nil && $0.moneyOut }).actual[2], 30_000)
        XCTAssertEqual(try XCTUnwrap(months.first { !$0.moneyOut }).actual[2], 500_000)
        // nearly used up: nine tenths and more of a spending plan, while the year still runs
        try f.addTransaction(date: "2026-04-01", type: "Expense", counterparty: "Banquet", amount: 86_000, category: "Meals")
        let lines = Reports.budgetVsActual(try f.transactions(), budget: budget, year: 2026)
        let line = try XCTUnwrap(lines.first { $0.category == "Meals" })
        XCTAssertEqual(line.actualCents, 109_000)
        XCTAssertTrue(line.nearlyUsed(elapsed: 0.3))
        XCTAssertFalse(line.nearlyUsed(elapsed: 1), "at the end of the year, nearly all used is as it should be")
        XCTAssertFalse(line.isOver)
        XCTAssertFalse(try XCTUnwrap(lines.first { $0.typeKey == "Income" }).nearlyUsed(elapsed: 0.3), "income is not \"used up\"")
        try f.addTransaction(date: "2026-04-02", type: "Expense", counterparty: "One more", amount: 20_000, category: "Meals")
        let over = try XCTUnwrap(Reports.budgetVsActual(try f.transactions(), budget: budget, year: 2026).first { $0.category == "Meals" })
        XCTAssertTrue(over.isOver)
        XCTAssertFalse(over.nearlyUsed(elapsed: 0.3))
    }
}
