// The PDFs of the Finances pages: an invoice to send to a customer, and the year's reports for an accountant.
// Both are laid out as running text (so a long one goes on to more pages) with columns held by tab stops.
import AppKit
import MyBusinessManagerCore

/// Words for a PDF page, added a paragraph at a time.
final class PDFText {
    static let width: CGFloat = 492
    let out = NSMutableAttributedString()
    static let ink = NSColor(white: 0.10, alpha: 1), grey = NSColor(white: 0.40, alpha: 1), soft = NSColor(white: 0.27, alpha: 1)

    static func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        if italic { return NSFontManager.shared.convert(NSFont.systemFont(ofSize: size), toHaveTrait: .italicFontMask) }
        return bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
    }

    static func style(space: CGFloat = 3, before: CGFloat = 0, align: NSTextAlignment = .left, tabs: [(at: CGFloat, right: Bool)] = [], indent: CGFloat = 0) -> NSMutableParagraphStyle {
        let s = NSMutableParagraphStyle()
        s.paragraphSpacing = space
        s.paragraphSpacingBefore = before
        s.alignment = align
        s.firstLineHeadIndent = indent
        s.headIndent = indent
        s.tabStops = tabs.map { NSTextTab(textAlignment: $0.right ? .right : .left, location: $0.at) }
        return s
    }

    func add(_ words: String, size: CGFloat = 10, bold: Bool = false, italic: Bool = false, color: NSColor = PDFText.ink, style: NSParagraphStyle = PDFText.style()) {
        out.append(NSAttributedString(string: words + "\n", attributes: [.font: PDFText.font(size, bold: bold, italic: italic), .foregroundColor: color, .paragraphStyle: style]))
    }

    /// One line made of pieces in their own type, apart by tabs that are in the pieces' words.
    func line(_ pieces: [(words: String, size: CGFloat, bold: Bool, color: NSColor)], style: NSParagraphStyle) {
        let line = NSMutableAttributedString()
        for piece in pieces { line.append(NSAttributedString(string: piece.words, attributes: [.font: PDFText.font(piece.size, bold: piece.bold), .foregroundColor: piece.color])) }
        line.append(NSAttributedString(string: "\n", attributes: [.font: PDFText.font(pieces.last?.size ?? 10)]))
        line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
        out.append(line)
    }

    /// A row of a table: the first cell from the left edge, each other cell ending at its stop.
    func row(_ cells: [String], ends: [CGFloat], size: CGFloat = 9.5, bold: Bool = false, color: NSColor = PDFText.ink, space: CGFloat = 4) {
        add(cells.joined(separator: "\t"), size: size, bold: bold, color: color, style: PDFText.style(space: space, tabs: ends.map { (at: $0, right: true) }))
    }

    /// A thin line across the page (drawn by `PDFPages` where this empty paragraph sits).
    func rule(_ color: NSColor = NSColor(white: 0.80, alpha: 1), before: CGFloat = 4, after: CGFloat = 8) {
        out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 2), .paragraphStyle: PDFText.style(space: after, before: before), PDFPages.rule: color]))
    }

    /// Words cut into lines no wider than `width`, so that the columns beside them stay where they are.
    static func wrap(_ words: String, size: CGFloat, width: CGFloat) -> [String] {
        let font = PDFText.font(size)
        let wide: (String) -> CGFloat = { ($0 as NSString).size(withAttributes: [.font: font]).width }
        var lines: [String] = []
        for paragraph in words.split(whereSeparator: \.isNewline) {
            var line = ""
            for piece in paragraph.split(separator: " ") {
                // (one word wider than the column, a long web address say, is cut by its letters)
                var word = String(piece)
                while wide(word) > width, word.count > 1 {
                    var head = word
                    while wide(head) > width, head.count > 1 { head.removeLast() }
                    if !line.isEmpty { lines.append(line); line = "" }
                    lines.append(head)
                    word = String(word.dropFirst(head.count))
                }
                let tried = line.isEmpty ? word : line + " " + word
                if wide(tried) <= width || line.isEmpty { line = tried } else { lines.append(line); line = word }
            }
            if !line.isEmpty { lines.append(line) }
        }
        return lines.isEmpty ? [""] : lines
    }
}

enum InvoicePDF {
    /// `paid`: what has come off it so far (payments and credits), printed with what is still owed.
    static func data(_ invoice: Invoice, lines: [LineItem], from sender: Letterhead, today: String = Clock.today(), paid: PaymentsSummary? = nil) -> Data {
        PDFPages.data(text(invoice, lines: lines, from: sender, paid: paid), footer: "\(invoice.isEstimate ? "Estimate" : "Invoice") \(invoice.number) · generated \(today) by My Business Manager")
    }

    static func text(_ invoice: Invoice, lines: [LineItem], from sender: Letterhead, paid: PaymentsSummary? = nil) -> NSAttributedString {
        let t = PDFText(), w = PDFText.width
        let money: (Int) -> String = { Money.text($0, cents: true) }
        let edge = PDFText.style(space: 2, tabs: [(at: w, right: true)])
        t.line([(sender.name, 20, true, PDFText.ink), (invoice.isEstimate ? "\tESTIMATE" : "\tINVOICE", 26, true, PDFText.ink)], style: edge)
        // who it is from on the left, the invoice's own facts on the right
        var left = sender.lines
        if let dba = sender.dba { left.insert("d/b/a \(dba)", at: 0) }
        let right = invoice.isEstimate
            ? [("Estimate #", invoice.number), ("Date", invoice.issueDate ?? "—"), ("Good until", invoice.dueDate ?? "—")]
            : [("Invoice #", invoice.number), ("Issued", invoice.issueDate ?? "—"), ("Due", invoice.dueDate ?? "—"), ("Status", invoice.status.uppercased())]
        for i in 0..<max(left.count, right.count) {
            var pieces: [(words: String, size: CGFloat, bold: Bool, color: NSColor)] = [(i < left.count ? left[i] : "", 9, false, PDFText.soft)]
            if i < right.count {
                pieces.append(("\t\(right[i].0):  ", 10, false, PDFText.grey))
                pieces.append((right[i].1, 10, true, PDFText.ink))
            }
            t.line(pieces, style: edge)
        }
        t.rule(before: 8, after: 12)
        t.add(invoice.isEstimate ? "Prepared for" : "Bill to", size: 11, bold: true, color: PDFText.soft, style: PDFText.style(space: 2))
        // the lines of the customer box stay together as one paragraph
        t.add(invoice.customerName.split(whereSeparator: \.isNewline).joined(separator: "\u{2028}"), size: 12, style: PDFText.style(space: 16))
        let notes = invoice.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !lines.isEmpty {
            let ends: [CGFloat] = [w - 200, w - 110, w]
            t.row(["DESCRIPTION", "QTY", "UNIT", "AMOUNT"], ends: ends, size: 9, bold: true, color: PDFText.grey, space: 0)
            t.rule(NSColor(white: 0.88, alpha: 1), before: 2, after: 5)
            for item in lines {
                let words = PDFText.wrap(item.description, size: 10, width: w - 200 - 52)
                t.row([words[0], LineItem.quantityText(item.quantity), money(item.unitPriceCents), money(item.totalCents)], ends: ends, size: 10, space: words.count > 1 ? 1 : 5)
                for (i, more) in words.dropFirst().enumerated() { t.add(more, size: 10, style: PDFText.style(space: i == words.count - 2 ? 5 : 1)) }
            }
            if !notes.isEmpty { t.add(notes, size: 9, italic: true, color: PDFText.grey, style: PDFText.style(space: 4, before: 8)) }
        } else {
            t.add("Items / details", size: 11, bold: true, color: PDFText.soft, style: PDFText.style(space: 4))
            if notes.isEmpty { t.add("(no item detail provided)", size: 10, italic: true, color: NSColor(white: 0.53, alpha: 1)) } else { t.add(notes, size: 11, style: PDFText.style(space: 4)) }
        }
        t.rule(before: 16, after: 8)
        let sums: [CGFloat] = [w - 100, w]
        if !lines.isEmpty || invoice.taxCents > 0 {
            t.row(["", "Subtotal", money(invoice.subtotalCents)], ends: sums, size: 10, color: PDFText.soft)
            t.row(["", "Tax", money(invoice.taxCents)], ends: sums, size: 10, color: PDFText.soft)
            t.row(["", "Total", money(invoice.totalCents)], ends: sums, size: 13, bold: true)
        } else {
            t.row(["", "Total", money(invoice.totalCents)], ends: sums, size: 14, bold: true)
        }
        // what has come off it (a deposit, payments, a credit), and what is still to pay
        if let paid, paid.paidCents > 0, !invoice.isEstimate {
            if paid.receivedCents > 0 { t.row(["", "Received", "−" + money(paid.receivedCents)], ends: sums, size: 10, color: PDFText.soft) }
            if paid.creditCents > 0 { t.row(["", "Credit", "−" + money(paid.creditCents)], ends: sums, size: 10, color: PDFText.soft) }
            t.row(["", "Balance due", money(paid.balanceCents)], ends: sums, size: 13, bold: true)
        }
        if invoice.isEstimate {
            t.add("This is an estimate, not a bill: nothing is owed on it until it is accepted and invoiced.", size: 9, italic: true, color: PDFText.grey, style: PDFText.style(space: 4, before: 14))
        }
        return t.out
    }
}

/// A credit note against an invoice, to send to the customer.
enum CreditNotePDF {
    static func data(_ credit: Payment, number: String, invoice: Invoice, from sender: Letterhead, balanceAfter: Int, today: String = Clock.today()) -> Data {
        let t = PDFText(), w = PDFText.width
        let money: (Int) -> String = { Money.text($0, cents: true) }
        let edge = PDFText.style(space: 2, tabs: [(at: w, right: true)])
        t.line([(sender.name, 20, true, PDFText.ink), ("\tCREDIT NOTE", 26, true, PDFText.ink)], style: edge)
        var left = sender.lines
        if let dba = sender.dba { left.insert("d/b/a \(dba)", at: 0) }
        let right = [("Credit note #", number), ("Date", credit.date), ("Against invoice", invoice.number)]
        for i in 0..<max(left.count, right.count) {
            var pieces: [(words: String, size: CGFloat, bold: Bool, color: NSColor)] = [(i < left.count ? left[i] : "", 9, false, PDFText.soft)]
            if i < right.count { pieces.append(("\t\(right[i].0):  ", 10, false, PDFText.grey)); pieces.append((right[i].1, 10, true, PDFText.ink)) }
            t.line(pieces, style: edge)
        }
        t.rule(before: 8, after: 12)
        t.add("Credit to", size: 11, bold: true, color: PDFText.soft, style: PDFText.style(space: 2))
        t.add(invoice.customerName.split(whereSeparator: \.isNewline).joined(separator: "\u{2028}"), size: 12, style: PDFText.style(space: 16))
        let reason = (credit.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        t.add(reason.isEmpty ? "Credit against invoice \(invoice.number)" : reason, size: 11, style: PDFText.style(space: 4))
        t.rule(before: 16, after: 8)
        let sums: [CGFloat] = [w - 110, w]
        t.row(["", "Invoice \(invoice.number)", money(invoice.totalCents)], ends: sums, size: 10, color: PDFText.soft)
        t.row(["", "This credit", "−" + money(credit.amountCents)], ends: sums, size: 13, bold: true)
        t.row(["", "Still owed on the invoice", money(balanceAfter)], ends: sums, size: 10, color: PDFText.soft)
        return PDFPages.data(t.out, footer: "Credit note \(number) · generated \(today) by My Business Manager")
    }
}

/// Everything one customer owes, to send to them.
enum StatementPDF {
    static func name(_ statement: CustomerStatement) -> String {
        "Statement_\(statement.customer)_\(statement.asOf).pdf".split(whereSeparator: { $0.isWhitespace || $0 == "/" || $0 == ":" }).joined(separator: "_")
    }
    static func data(_ statement: CustomerStatement, from sender: Letterhead) -> Data {
        let t = PDFText(), w = PDFText.width
        let money: (Int) -> String = { Money.text($0, cents: true) }
        let edge = PDFText.style(space: 2, tabs: [(at: w, right: true)])
        t.line([(sender.name, 20, true, PDFText.ink), ("\tSTATEMENT", 26, true, PDFText.ink)], style: edge)
        var left = sender.lines
        if let dba = sender.dba { left.insert("d/b/a \(dba)", at: 0) }
        let right = [("As of", statement.asOf), ("Open invoices", String(statement.lines.count))]
        for i in 0..<max(left.count, right.count) {
            var pieces: [(words: String, size: CGFloat, bold: Bool, color: NSColor)] = [(i < left.count ? left[i] : "", 9, false, PDFText.soft)]
            if i < right.count { pieces.append(("\t\(right[i].0):  ", 10, false, PDFText.grey)); pieces.append((right[i].1, 10, true, PDFText.ink)) }
            t.line(pieces, style: edge)
        }
        t.rule(before: 8, after: 12)
        t.add("Statement for", size: 11, bold: true, color: PDFText.soft, style: PDFText.style(space: 2))
        t.add(statement.customerBox.split(whereSeparator: \.isNewline).joined(separator: "\u{2028}"), size: 12, style: PDFText.style(space: 16))
        if statement.lines.isEmpty {
            t.add("Nothing is owed as of \(statement.asOf). Thank you.", size: 11)
        } else {
            let ends: [CGFloat] = [w - 330, w - 250, w - 170, w - 90, w]
            t.row(["INVOICE", "ISSUED", "DUE", "TOTAL", "PAID", "OWED"], ends: ends, size: 9, bold: true, color: PDFText.grey, space: 0)
            t.rule(NSColor(white: 0.88, alpha: 1), before: 2, after: 5)
            for line in statement.lines {
                t.row([line.number + (line.daysLate > 0 ? "   (\(line.daysLate) day\(line.daysLate == 1 ? "" : "s") late)" : ""), line.issued ?? "—", line.due ?? "—", money(line.totalCents), money(line.paidCents), money(line.balanceCents)], ends: ends, size: 10)
            }
            t.rule(before: 12, after: 8)
            let sums: [CGFloat] = [w - 110, w]
            if statement.overdueCents > 0 { t.row(["", "Of which overdue", money(statement.overdueCents)], ends: sums, size: 10, color: PDFText.soft) }
            t.row(["", "Total owed", money(statement.totalCents)], ends: sums, size: 13, bold: true)
        }
        return PDFPages.data(t.out, footer: "Statement for \(statement.customer) · \(statement.asOf) · My Business Manager")
    }
}

/// Everything the Reports page shows for a year.
struct ReportsData {
    var resourceName: String
    var year: Int
    var pnl: ProfitAndLoss
    var everyYear: [ProfitAndLoss]
    var months: [MonthFigures]
    var categories: [CategoryTotal]
    var ten99: Ten99
    var tax: TaxSummary
    var taxRate: Double
    var budget: [BudgetEntry]
    var budgetLines: [BudgetLine]
    /// the year before, when the ledger has anything in it
    var before: ProfitAndLoss?
    var monthsBefore: [MonthFigures] = []
    var categoriesBefore: [String: Int] = [:]
    var quarters: [QuarterFigures] = []
    /// who the income came from, the most first
    var sources: [CategoryTotal] = []
    /// how much of the year has gone by (1 for a past year)
    var elapsed: Double = 1
    /// expense categories with spending and no budget line
    var unbudgeted: [CategoryTotal] = []
    /// what customers owe and what is owed to vendors today, by how late; empty when that page is off
    var receivable: [AgingBucket] = []
    var payable: [AgingBucket] = []
    /// last year has budget lines this year lacks
    var canCopyBudget = false
    /// "Spending by month": the bars, the planned amount for a month, and whether the bars are only the budgeted categories
    var spending: (months: [Int], plan: Int, onlyBudgeted: Bool) = ([], 0, false)
    /// the year by line of the return, and the return it is
    var taxLines: [TaxLineTotal] = []
    var taxForm: TaxForm = .scheduleC
    /// each budget line across the twelve months
    var budgetMonths: [BudgetMonths] = []
    /// the estimated-tax worksheet for the year
    var worksheet: TaxWorksheet?
}

enum ReportsPDF {
    static func name(_ data: ReportsData) -> String { "\(data.resourceName)_Reports_\(data.year).pdf".split(whereSeparator: \.isWhitespace).joined(separator: "_") }

    static func data(_ data: ReportsData, generated: Date = Clock.now()) -> Data {
        PDFPages.data(text(data, generated: generated), footer: "\(data.resourceName) — Financial Reports \(data.year)")
    }

    static func text(_ data: ReportsData, generated: Date = Clock.now()) -> NSAttributedString {
        let t = PDFText(), w = PDFText.width
        let teal = NSColor(red: 0.06, green: 0.42, blue: 0.38, alpha: 1)
        // in a file for an accountant a minus is the plain keyboard one
        let money: (Int) -> String = { Money.text($0, cents: true).replacingOccurrences(of: "−", with: "-") }
        let centre = PDFText.style(space: 2, align: .center)
        func heading(_ words: String) {
            t.add(words, size: 13, bold: true, color: teal, style: PDFText.style(space: 0, before: 16))
            t.rule(teal, before: 1, after: 6)
        }
        func table(_ header: [String], _ rows: [[String]], widths: [CGFloat]) {
            var ends: [CGFloat] = [], x = widths[0]
            for width in widths.dropFirst() { x += width; ends.append(x) }
            t.row(header, ends: ends, bold: true, space: 0)
            t.rule(before: 1, after: 3)
            // the first cell (a name) is cut into lines no wider than its column, so that a long one can't push
            // the figures beside it into the wrong columns
            for r in rows {
                let name = PDFText.wrap(r.first ?? "", size: 9.5, width: widths[0] - 8)
                for (n, line) in name.enumerated() {
                    if n == name.count - 1 { t.row([line] + Array(r.dropFirst()), ends: ends) } else { t.row([line], ends: ends, space: 0) }
                }
            }
        }
        let stamp = DateFormatter()
        stamp.dateStyle = .medium
        stamp.timeStyle = .short
        t.add(data.resourceName.isEmpty ? "Business" : data.resourceName, size: 20, bold: true, style: centre)
        t.add("Financial Reports — \(data.year)", size: 14, bold: true, color: PDFText.soft, style: centre)
        t.add("Generated \(stamp.string(from: generated))", size: 9, color: NSColor(white: 0.53, alpha: 1), style: centre)
        t.rule(teal, before: 6, after: 4)

        heading("Profit & Loss")
        table(["Type", "#", "Total"], data.pnl.byType.map { [$0.typeKey, String($0.count), money($0.totalCents)] }, widths: [w - 180, 60, 120])
        t.add("Income: \(money(data.pnl.incomeCents))    Expense: \(money(data.pnl.expenseCents))    Net: \(money(data.pnl.netCents))", size: 10, bold: true, style: PDFText.style(space: 2, before: 6))
        if data.pnl.equityCents != 0 { t.add("Owner contributions (not income): \(money(data.pnl.equityCents))", size: 10, color: PDFText.soft, style: PDFText.style(space: 2)) }

        if data.quarters.contains(where: { $0.incomeCents != 0 || $0.expenseCents != 0 }) {
            heading("By quarter")
            table(["Quarter", "Income", "Expenses", "Net"], data.quarters.map { ["Q\($0.quarter)", money($0.incomeCents), money($0.expenseCents), money($0.netCents)] }, widths: [w - 330, 110, 110, 110])
        }
        if !data.sources.isEmpty {
            heading("Where the income came from")
            table(["From", "Total"], data.sources.prefix(12).map { [$0.name, money($0.totalCents)] }, widths: [w - 140, 140])
        }

        if !data.budgetLines.isEmpty {
            heading("Budget vs Actual")
            table(["Type / category", "Planned", "Actual", "Difference"],
                  data.budgetLines.map { b in [b.category.map { "\(b.typeKey) — \($0)" } ?? b.typeKey, money(b.plannedCents), money(b.actualCents), money(b.differenceCents)] },
                  widths: [w - 300, 100, 100, 100])
        }

        heading("Tax Summary (estimated)")
        var lines = ["Taxable income: \(money(data.tax.taxableIncomeCents))", "Deductible expenses: \(money(data.tax.deductibleExpenseCents))"]
        if data.tax.mileageMiles > 0 { lines.append("Mileage: \(LineItem.quantityText(data.tax.mileageMiles)) mi — deduction \(money(data.tax.mileageDeductionCents))") }
        lines.append("Estimated net: \(money(data.tax.netCents))")
        let yearly = data.tax.estimatedTax(ratePercent: data.taxRate)
        lines.append("Estimated tax at \(LineItem.quantityText(data.taxRate))%: \(money(yearly)), about \(money(Int((Double(yearly) / 4).rounded()))) a quarter")
        for l in lines { t.add(l, size: 10, style: PDFText.style(space: 2)) }
        if !data.tax.expenseByCategory.isEmpty {
            t.add("", size: 4)
            table(["Expense category", "Total"], data.tax.expenseByCategory.map { [$0.name, money($0.totalCents)] }, widths: [w - 140, 140])
        }

        if !data.ten99.payees.isEmpty {
            heading("1099-NEC Prep")
            t.add("Payees at or above the \(Money.text(data.ten99.thresholdCents)) reporting threshold are marked \"1099\". Corporations and card or payment-app payments are generally exempt — the CPA makes the final call.\(data.ten99.caution.isEmpty ? "" : " " + data.ten99.caution)",
                  size: 8.5, color: PDFText.grey, style: PDFText.style(space: 5))
            table(["Payee", "#", "Paid", "Flag"], data.ten99.payees.map { [$0.counterparty, String($0.count), money($0.totalCents), $0.overThreshold ? ($0.missing.isEmpty ? "1099" : "1099, \($0.missing)") : ""] }, widths: [w - 330, 50, 110, 170])
        }

        if !data.taxLines.isEmpty {
            heading("By Tax Line (\(data.taxForm.short))")
            t.add("Each category on the line of the return it is tied to in the app. Check the lines against the year's own form; an owner's money in is not on the return.",
                  size: 8.5, color: PDFText.grey, style: PDFText.style(space: 5))
            var rows: [[String]] = []
            for line in data.taxLines {
                rows.append([line.line, money(line.totalCents)])
                for c in line.categories where line.categories.count > 1 || c.name != line.line { rows.append(["      \(c.name)", money(c.totalCents)]) }
            }
            table(["Line", "Total"], rows, widths: [w - 140, 140])
        }

        if let sheet = data.worksheet, sheet.totalCents > 0 {
            heading("Estimated Tax Worksheet")
            t.add("An estimate to set money aside by, not a return. \(sheet.figures.note)", size: 8.5, color: PDFText.grey, style: PDFText.style(space: 5))
            table(["", "Amount"], [
                ["Profit so far (\(sheet.inputs.status.label))", money(sheet.profitCents)],
                ["Self-employment tax", money(sheet.selfEmploymentTaxCents)],
                ["Income tax the profit adds", money(sheet.incomeTaxCents)],
                ["Estimated for the year", money(sheet.totalCents)],
                ["Paid so far", money(sheet.paidCents)],
                ["Still to pay", money(sheet.stillToPayCents)],
            ], widths: [w - 140, 140])
        }

        if data.everyYear.count > 1 {
            heading("Multi-year P&L")
            table(["Year", "Income", "Expense", "Net"], data.everyYear.map { [String($0.year), money($0.incomeCents), money($0.expenseCents), money($0.netCents)] }, widths: [w - 330, 110, 110, 110])
        }
        return t.out
    }
}

extension ReportsData {
    /// Works every report out from a resource's files. A file that can't be read counts as holding nothing here;
    /// the page says so when it reads the same files itself. `off` holds the pages turned off for the resource.
    @MainActor
    static func read(_ files: ResourceStore, year: Int, off: Set<String> = []) -> ReportsData {
        let txns = (try? files.transactions()) ?? []
        let budget = (try? files.budget(year: year)) ?? []
        var data = ReportsData(resourceName: files.resource.name, year: year, pnl: Reports.profitAndLoss(txns, year: year), everyYear: Reports.everyYear(txns), months: Reports.months(txns, year: year),
                               categories: Reports.expensesByCategory(txns, year: year), ten99: Reports.ten99(txns, year: year), tax: Reports.taxSummary(txns, year: year, trips: files.trips()),
                               taxRate: files.taxRate(), budget: budget, budgetLines: Reports.budgetVsActual(txns, budget: budget, year: year))
        if txns.contains(where: { $0.year == year - 1 }) {
            data.before = Reports.profitAndLoss(txns, year: year - 1)
            data.monthsBefore = Reports.months(txns, year: year - 1)
            for c in Reports.expensesByCategory(txns, year: year - 1) { data.categoriesBefore[c.name] = c.totalCents }
        }
        data.spending = Reports.spendingByMonth(txns, budget: budget, year: year)
        data.quarters = Reports.quarters(txns, year: year)
        data.sources = Reports.incomeSources(txns, year: year)
        data.elapsed = Reports.yearElapsed(year)
        data.unbudgeted = Reports.unbudgeted(txns, budget: budget, year: year)
        if files.resource.type != .personal, !off.contains(Page.invoices.rawValue), let invoices = try? files.invoices() {
            let paid = (try? files.paidByInvoice()) ?? [:]
            data.receivable = Aging.buckets(invoices.filter(\.isOwed).map { (due: $0.dueForAging, cents: max(0, $0.totalCents - (paid[$0.id] ?? 0))) })
        }
        if !off.contains(Page.bills.rawValue), let bills = try? files.bills() {
            data.payable = Aging.buckets(bills.filter { !$0.isPaid && !$0.isVoid }.map { (due: $0.dueDate, cents: $0.amountCents) })
        }
        // the 1099 list with whether a W-9 is on file, the year by tax line, the budget by month, the worksheet
        if let checked = try? files.ten99(year: year) { data.ten99 = checked }
        data.taxForm = files.taxForm()
        if let lines = try? files.taxLines() {
            // (a suggested line counts until the person chooses another: the report is useful from the first day)
            data.taxLines = Reports.byTaxLine(txns, year: year, lines: lines.suggested.merging(lines.set) { _, own in own }, form: data.taxForm)
        }
        data.budgetMonths = Reports.budgetByMonth(txns, budget: budget, year: year)
        // (only a worksheet somebody filled in: the card and the PDF said "By the worksheet: about …" for
        // one nobody had opened, worked out from Single and nothing else; second review, B4)
        data.worksheet = files.reportHasWorksheet(year: year) ? try? files.taxWorksheet(year: year) : nil
        let last = (try? files.budget(year: year - 1)) ?? []
        data.canCopyBudget = last.contains { line in !budget.contains { $0.typeKey == line.typeKey && $0.category == line.category } }
        return data
    }
}
