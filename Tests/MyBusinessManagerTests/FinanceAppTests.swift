import XCTest
import SwiftUI
import PDFKit
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

@MainActor
final class FinanceAppTests: XCTestCase {
    private var folder: URL!
    private var trash: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-fin-\(UUID().uuidString)", isDirectory: true)
        trash = folder.appendingPathComponent("trash")
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = { _, _, _ in true }
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = nil
    }

    private func model() throws -> AppModel {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent("data"))
        let trash = self.trash!
        m.store?.moveToTrash = { url in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        }
        return m
    }

    /// Set MBM_PDF_OUT to a folder to keep the PDFs these tests make, to look at them.
    private func keep(_ data: Data, as name: String) {
        guard let out = ProcessInfo.processInfo.environment["MBM_PDF_OUT"], !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
    }

    func testAnInvoiceBecomesAPDFWithItsSenderLinesAndTotals() throws {
        let m = try model()
        let files = try XCTUnwrap(m.files(of: try m.addResource(name: "Harbor Lane Studio LLC", type: .business)))
        try AtomicFile.write(Data(#"{"legal_name":"Harbor Lane Studio, LLC","dba":"Harbor Lane","ein":"12-3456789","website_url":"harborlane.example"}"#.utf8), to: files.url("BusinessInfo/company.json"))
        try AtomicFile.write(Data(#"[{"address_id":1,"line1":"1 Old Pier","city":"Elsewhere","state":"ME","postal_code":"04000","is_primary":false},{"address_id":2,"line1":"48 Harbor Lane","line2":"Suite 3","city":"Portland","state":"ME","postal_code":"04101","is_primary":true}]"#.utf8),
                             to: files.url("BusinessInfo/addresses.json"))
        try AtomicFile.write(Data(#"[{"phone_id":1,"number":"(207) 555-0142","is_primary":true}]"#.utf8), to: files.url("BusinessInfo/phones.json"))
        let head = files.letterhead()
        XCTAssertEqual(head.name, "Harbor Lane Studio, LLC")
        XCTAssertEqual(head.lines, ["48 Harbor Lane", "Suite 3", "Portland, ME 04101", "(207) 555-0142", "harborlane.example", "EIN: 12-3456789"])
        let invoice = try files.createInvoice(number: "1042", customer: "Pinecrest Dental\nATTN: Dr. Lee\n12 Shore Road, Portland ME 04102", issueDate: "2026-12-01", dueDate: "2026-12-30", items: [
            LineItemInput(description: "Brand design: logo, colours, type and a one-page guide to using them across the practice's printed and online material", quantity: 1, unitPriceCents: 240_000),
            LineItemInput(description: "Photography, half day", quantity: 1.5, unitPriceCents: 60_000),
        ] + (1...45).map { LineItemInput(description: "Print run \($0)", quantity: Double($0), unitPriceCents: 1_250) }, tax: 18_150, notes: "Net 30. Thank you.")
        XCTAssertEqual(files.invoicePDFName(invoice), "Harbor_Lane_Studio_LLC_1042.pdf")
        let data = InvoicePDF.data(invoice, lines: try files.lineItems(of: invoice.id), from: head, today: "2026-12-25")
        keep(data, as: "invoice.pdf")
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(pdf.pageCount, 1, "a long invoice runs onto another page")
        let words = pdf.string ?? ""
        for expected in ["Harbor Lane Studio, LLC", "INVOICE", "d/b/a Harbor Lane", "Portland, ME 04101", "EIN: 12-3456789", "1042", "2026-12-30", "DRAFT", "Bill to", "Pinecrest Dental", "ATTN: Dr. Lee",
                         "Photography, half day", "1.5", "$600.00", "$900.00", "Print run 45", "Net 30. Thank you.", "Subtotal", "Tax", "$181.50", "Total", Money.text(invoice.totalCents, cents: true)] {
            XCTAssertTrue(words.contains(expected), "the PDF should say \(expected)")
        }

        // one with no lines says its notes and only a total
        let plain = try files.createInvoice(number: "1043", customer: "Marlow & Co", amount: 185_000)
        let simple = InvoicePDF.data(plain, lines: [], from: Letterhead(name: "Acme", dba: nil, lines: []))
        keep(simple, as: "invoice-plain.pdf")
        let simpleWords = PDFDocument(data: simple)?.string ?? ""
        XCTAssertTrue(simpleWords.contains("(no item detail provided)"))
        XCTAssertTrue(simpleWords.contains("$1,850.00"))
        XCTAssertFalse(simpleWords.contains("Subtotal"))
    }

    func testTheYearsReportsBecomeAPDF() throws {
        let m = try model()
        let acme = try m.addResource(name: "Harbor Lane Studio LLC", type: .business)
        let files = try XCTUnwrap(m.files(of: acme))
        for (date, type, category, party, amount) in [("2026-12-02", "Income", "Service revenue", "Pinecrest Dental", 320_000), ("2026-12-12", "Expense", "Rent & lease", "Dockside Offices", 280_000),
                                                       ("2026-12-18", "Capital Contribution", "", "Dana Whitfield", 200_000), ("2025-12-12", "Expense", "Rent & lease", "Dockside Offices", 135_000)] {
            try files.addTransaction(date: date, type: type, counterparty: party, amount: amount, category: category)
        }
        try files.setBudget(year: 2026, typeKey: "Expense", category: "Rent & lease", planned: 300_000)
        let data = ReportsData.read(files, year: 2026)
        XCTAssertEqual(data.pnl.netCents, 40_000)
        XCTAssertEqual(data.budgetLines.first?.differenceCents, 20_000)
        XCTAssertEqual(ReportsPDF.name(data), "Harbor_Lane_Studio_LLC_Reports_2026.pdf")
        let bytes = ReportsPDF.data(data)
        keep(bytes, as: "reports.pdf")
        let words = PDFDocument(data: bytes)?.string ?? ""
        for expected in ["Harbor Lane Studio LLC", "Financial Reports — 2026", "Profit & Loss", "Capital Contribution", "Net: $400.00", "Owner contributions (not income): $2,000.00", "Budget vs Actual",
                         "Expense — Rent & lease", "Tax Summary (estimated)", "Estimated tax at 25%: $100.00", "1099-NEC Prep", "Dockside Offices", "1099", "Multi-year P&L", "-$1,350.00", "By quarter", "Where the income came from", "Pinecrest Dental", "Page 1 of"] {
            XCTAssertTrue(words.contains(expected), "the PDF should say \(expected)")
        }
    }

    func testTheDashboardListsInvoicesAndBillsThatAreDue() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        let files = try XCTUnwrap(m.files(of: acme))
        let cal = Calendar.current
        let day: (Int) -> String = { Clock.today(cal.date(byAdding: .day, value: $0, to: Clock.now())!) }
        // (the tax paperwork's own dates are tried in ThirdSetTests; this test is about the others)
        try files.setPaperworkReminds(false)
        let late = try files.createInvoice(number: "1", customer: "Marlow & Co\n1 Main St", dueDate: day(-4), amount: 185_000)
        try files.createInvoice(number: "2", customer: "Far Off", dueDate: day(200), amount: 100)
        let paid = try files.createInvoice(number: "3", customer: "Paid Already", dueDate: day(2), amount: 100)
        try files.setInvoiceStatus(id: paid.id, to: "paid")
        try files.createBill(vendor: "Hartwell Insurance", number: "HI-7", dueDate: day(3), amount: 41_200)
        let void = try files.createBill(vendor: "Void Vendor", dueDate: day(1), amount: 100)
        try files.setBillStatus(id: void.id, to: "void")
        try files.createBill(vendor: "No Date", amount: 100)
        let dues = m.dashboard(for: acme).dues
        XCTAssertEqual(dues.map(\.id), ["invoice:\(late.id):\(day(-4))", "bill:1:\(day(3))"], "the late one first; paid, void, far off and undated ones are left out")
        XCTAssertEqual(dues[0].kind, "Overdue")
        XCTAssertEqual(dues[0].title, "Invoice 1 · Marlow & Co")
        XCTAssertEqual(dues[0].when, "Overdue by 4 days")
        XCTAssertEqual(dues[0].detail, "Invoices · $1,850.00")
        XCTAssertTrue(dues[0].overdue)
        XCTAssertEqual(dues[1].kind, "Bill")
        XCTAssertEqual(dues[1].title, "Hartwell Insurance · bill HI-7")
        XCTAssertTrue(dues[1].when.hasSuffix("· in 3 days"))
        // with the Invoices page turned off for the resource, its invoices are not listed
        XCTAssertTrue(m.setPage(.invoices, on: false, for: acme))
        XCTAssertEqual(m.dashboard(for: acme).dues.map(\.id), ["bill:1:\(day(3))"])
        // completing one takes it off the list; snoozing one hides it until the app is opened again
        let bill = try XCTUnwrap(m.dashboard(for: acme).dues.first?.reminder)
        m.snooze(bill, in: acme)
        XCTAssertEqual(m.dashboard(for: acme).dues.count, 0)
        XCTAssertTrue(m.setPage(.invoices, on: true, for: acme))
        let invoice = try XCTUnwrap(m.dashboard(for: acme).dues.first?.reminder)
        XCTAssertTrue(m.complete(invoice, in: acme))
        XCTAssertEqual(m.dashboard(for: acme).dues.count, 0)
        XCTAssertEqual(try files.rows("Notifications/completions.json").count, 1)
        XCTAssertTrue(m.setPage(.invoices, on: false, for: acme))
        XCTAssertEqual(DashboardData.when("2026-12-25", today: "2026-12-25", leadDays: 30)?.words, "Fri, Dec 25 · today")
        XCTAssertEqual(DashboardData.when("2026-12-26", today: "2026-12-25", leadDays: 30)?.words, "Sat, Dec 26 · tomorrow")
        XCTAssertEqual(DashboardData.when("2026-12-24", today: "2026-12-25", leadDays: 30)?.words, "Overdue by 1 day")
        XCTAssertNil(DashboardData.when("2027-01-25", today: "2026-12-25", leadDays: 30))
        XCTAssertNil(DashboardData.when("soon", today: "2026-12-25", leadDays: 30))
    }

    func testRecurringTemplatesRunWhenTheDataFolderIsOpened() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        let files = try XCTUnwrap(m.files(of: acme))
        let lastWeek = Clock.today(Calendar.current.date(byAdding: .day, value: -7, to: Clock.now())!)
        try files.createTemplate(.bill, name: "Dockside Offices", amount: 140_000, frequency: .yearly, nextRun: lastWeek)
        XCTAssertEqual(try files.bills().count, 0)
        let before = m.saves[acme.id] ?? 0
        m.runRecurring()
        XCTAssertEqual(try files.bills().map(\.vendorName), ["Dockside Offices"])
        XCTAssertEqual(m.saves[acme.id], before + 1, "windows on the resource read again")
        XCTAssertEqual(m.notice?.text, "Recurring templates made 1 bill")
        m.runRecurring()
        XCTAssertEqual(try files.bills().count, 1)
        // opening the same folder again in a fresh run of the app makes nothing more
        let again = AppModel()
        try again.useDataFolder(folder.appendingPathComponent("data"))
        XCTAssertEqual(try XCTUnwrap(again.files(of: acme)).bills().count, 1)
    }

    func testTheInvoiceFormSaysWhichBoxCannotBeRead() throws {
        var d = InvoiceDraft()
        d.lines = [InvoiceDraft.Line(description: "Design", quantity: "2", unit: "1,500"), InvoiceDraft.Line(description: " ", quantity: "1", unit: "")]
        d.tax = "12.50"
        let worked = try d.worked()
        XCTAssertEqual(worked.lines, [LineItemInput(description: "Design", quantity: 2, unitPriceCents: 150_000)])
        XCTAssertNil(worked.amount)
        XCTAssertEqual(worked.tax, 1_250)
        XCTAssertEqual(d.subtotal, 300_000)
        d.lines[0].quantity = "two"
        XCTAssertThrowsError(try d.worked()) { XCTAssertTrue("\($0)".contains("Line 1")) }
        d.lines = []
        XCTAssertThrowsError(try d.worked(), "no lines and no amount")
        d.amount = "1,850"
        XCTAssertEqual(try d.worked().amount, 185_000)
        d.tax = "lots"
        XCTAssertThrowsError(try d.worked())
        XCTAssertEqual(Invoice.numberAfter("1042", taken: ["1042", "1043"]), "1044")
        XCTAssertEqual(Invoice.numberAfter("INV-007", taken: []), "INV-008")
        XCTAssertEqual(Invoice.numberAfter("RET-20261201-A", taken: []), "")
        XCTAssertEqual(Invoice.numberAfter(nil, taken: []), "")
    }
}
