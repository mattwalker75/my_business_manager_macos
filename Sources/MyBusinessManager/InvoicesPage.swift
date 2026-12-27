// Invoices (what customers owe) and Bills (what is owed to vendors): one page drawn for either. The list, a few
// figures over it, and sheets for a new one, a change, an invoice's payments, the files kept with one, and the
// templates that make one on a schedule. Marking one paid writes a transaction in the Ledger.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

@MainActor
final class PapersState: ObservableObject {
    enum Shown: Hashable { case all, open, paid, estimates }
    @Published var invoices: [Invoice] = []
    @Published var bills: [Bill] = []
    /// what has been paid on each invoice by its payments
    @Published var paid: [Int: Int] = [:]
    /// what came off each invoice by credit notes (in `paid` too: it settles the invoice, but it is not money)
    @Published var credited: [Int: Int] = [:]
    /// how many files each one has
    @Published var fileCounts: [Int: Int] = [:]
    @Published var shown: Shown = .all
    @Published var search = ""
    /// the Ledger's categories, for the forms
    @Published var categories: [String] = []
    @Published var preview: URL?

    func load(_ files: ResourceStore, _ kind: PaperKind) throws {
        categories = ((try? files.categories(.ledger)) ?? []).filter(\.enabled).map(\.name)
        if kind == .invoice {
            invoices = try files.invoices()
            paid = try files.paidByInvoice()
            credited = try files.creditedByInvoice()
            fileCounts = files.attachmentCounts(.invoice, ids: invoices.map(\.id))
        } else {
            bills = try files.bills()
            fileCounts = files.attachmentCounts(.bill, ids: bills.map(\.id))
        }
    }

    private func keep(paid isPaid: Bool, void isVoid: Bool, estimate: Bool = false) -> Bool {
        switch shown {
        case .all: return true
        case .open: return !isPaid && !isVoid && !estimate
        case .paid: return isPaid
        case .estimates: return estimate
        }
    }
    /// Every word typed has to be somewhere in the text.
    private func found(_ text: String) -> Bool {
        let words = search.lowercased().split(separator: " ")
        return words.isEmpty || words.allSatisfy { text.lowercased().contains($0) }
    }
    var shownInvoices: [Invoice] {
        invoices.filter { keep(paid: $0.isPaid, void: $0.isVoid, estimate: $0.isEstimate) && found([$0.number, $0.customerName, $0.notes ?? "", $0.status, Cents.plain($0.totalCents)].joined(separator: "\n")) }
    }
    var shownBills: [Bill] {
        bills.filter { keep(paid: $0.isPaid, void: $0.isVoid) && found([$0.vendorName, $0.number ?? "", $0.notes ?? "", $0.status, Cents.plain($0.amountCents)].joined(separator: "\n")) }
    }
    /// What is still owed, by how late it is.
    func aging(_ kind: PaperKind) -> [AgingBucket] {
        kind == .invoice ? Aging.buckets(invoices.filter(\.isOwed).map { (due: $0.dueForAging, cents: owed($0)) })
                         : Aging.buckets(bills.filter { !$0.isPaid && !$0.isVoid }.map { (due: $0.dueDate, cents: $0.amountCents) })
    }

    /// What is still owed on an invoice: its total less its payments; nothing once it is paid or void.
    func owed(_ invoice: Invoice) -> Int { invoice.isOwed ? max(0, invoice.totalCents - (paid[invoice.id] ?? 0)) : 0 }
}

extension Says {
    /// "Dec 30", or "Dec 30, 25" for another year; "—" for no day.
    static func shortDay(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "—" }
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return iso }
        let month = (DateFormatter().shortMonthSymbols ?? [])[parts[1] - 1]
        return parts[0] == Calendar.current.component(.year, from: Clock.now()) ? "\(month) \(parts[2])" : "\(month) \(parts[2]), \(String(parts[0]).suffix(2))"
    }
}

struct PapersPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    let kind: PaperKind
    @StateObject private var state = PapersState()

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }
    private var one: String { kind == .invoice ? "invoice" : "bill" }
    private var thisYear: String { String(Calendar.current.component(.year, from: Clock.now())) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: kind == .invoice ? "Invoices" : "Bills", subtitle: kind == .invoice ? "What customers owe you" : "What you owe") {
                Button { templates() } label: { Label("Recurring", systemImage: "arrow.triangle.2.circlepath") }.buttonStyle(.app)
                if kind == .invoice {
                    MenuButton(title: "More", symbol: "ellipsis.circle", items: [
                        .init("New Estimate…") { editInvoice(nil, estimate: true) },
                        .init("Statement for a Customer…") { statement() },
                        nil,
                        .init("Export the Invoices Shown as CSV…", disabled: state.invoices.isEmpty) { exportCSV() },
                    ])
                    .help("A new estimate, a statement of what one customer owes, export")
                } else {
                    Button { exportCSV() } label: { Label("Export CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(state.bills.isEmpty)
                }
                Button { kind == .invoice ? editInvoice(nil) : editBill(nil) } label: { Label("New \(one)", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            VStack(spacing: 14) {
                figures
                let aging = state.aging(kind)
                if aging.contains(where: { $0.cents > 0 }) { AgingStrip(buckets: aging, owedToYou: kind == .invoice) }
                table
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear {
            reload()
            if session.errand == "new" { session.errand = nil; kind == .invoice ? editInvoice(nil) : editBill(nil) }
        }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .quickLookPreview($state.preview)
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files, kind) } catch { model.say("\(error)", isError: true) }
    }

    private func changed() {
        reload()
        model.saved(in: resource)
    }

    // MARK: the figures over the list

    private var figures: some View {
        let today = Clock.today()
        let open: Int, late: Int, lateCount: Int, openCount: Int, paidYear: Int
        if kind == .invoice {
            let unpaid = state.invoices.filter(\.isOwed)
            open = unpaid.reduce(0) { $0 + state.owed($1) }
            openCount = unpaid.count
            let overdue = unpaid.filter { $0.isLate(today: today) }
            late = overdue.reduce(0) { $0 + state.owed($1) }
            lateCount = overdue.count
            // (what a credit note took off is not money that was paid: an invoice settled by a credit added
            // its whole amount to "Paid in 2026"; second review, B13)
            paidYear = state.invoices.filter { $0.isPaid && (Clock.localDay(ofStamp: $0.paidAt) ?? "").hasPrefix(thisYear) }.reduce(0) { $0 + max(0, $1.totalCents - (state.credited[$1.id] ?? 0)) }
        } else {
            let unpaid = state.bills.filter { !$0.isPaid && !$0.isVoid }
            open = unpaid.reduce(0) { $0 + $1.amountCents }
            openCount = unpaid.count
            let overdue = unpaid.filter { $0.isLate(today: today) }
            late = overdue.reduce(0) { $0 + $1.amountCents }
            lateCount = overdue.count
            paidYear = state.bills.filter { $0.isPaid && (Clock.localDay(ofStamp: $0.paidAt) ?? "").hasPrefix(thisYear) }.reduce(0) { $0 + $1.amountCents }
        }
        return HStack(alignment: .top, spacing: 16) {
            Figure(label: kind == .invoice ? "Owed to you" : "To pay", amount: open, detail: "\(openCount) open \(one)\(openCount == 1 ? "" : "s")")
            Figure(label: "Overdue", amount: late, detail: lateCount == 0 ? "Nothing is late" : "\(lateCount) past \(lateCount == 1 ? "its" : "their") due date", bad: late > 0)
            // (an invoice settled wholly by a credit was never paid, so it says nothing about how long paying takes)
            let pace = kind == .invoice ? Aging.averageDaysToPay(state.invoices.filter { (state.credited[$0.id] ?? 0) < max(1, $0.totalCents) }) : nil
            Figure(label: "Paid in \(thisYear)", amount: paidYear,
                   detail: pace.map { "Usually paid in \($0) day\($0 == 1 ? "" : "s")" } ?? (kind == .invoice ? "Invoices marked paid this year" : "Bills marked paid this year"))
            VStack(alignment: .leading, spacing: 8) {
                Switcher(choices: [(PapersState.Shown.all, "All"), (.open, "Open"), (.paid, "Paid")] + (kind == .invoice && state.invoices.contains(where: \.isEstimate) ? [(.estimates, "Estimates")] : []), choice: $state.shown)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: Z(11), weight: .medium)).foregroundStyle(p.muted)
                    TextField("Find", text: $state.search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 9).frame(width: Z(168), height: Z(29))
                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                let n = kind == .invoice ? state.shownInvoices.count : state.shownBills.count
                Text("\(n) shown").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .glass()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: the list

    private var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if kind == .invoice {
                    Text("NUMBER").frame(width: Z(92), alignment: .leading)
                    Text("CUSTOMER").frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("VENDOR").frame(maxWidth: .infinity, alignment: .leading)
                    Text("BILL NUMBER").frame(width: Z(100), alignment: .leading)
                }
                if !compact { Text("DUE").frame(width: Z(80), alignment: .leading) }
                Text("AMOUNT").frame(width: Z(100), alignment: .trailing)
                Text("STATE").frame(width: Z(80), alignment: .leading)
                Text("").frame(width: kind == .invoice ? Z(264) : Z(208))
            }
            .font(.system(size: Z(11), weight: .semibold)).tracking(0.5).foregroundStyle(p.muted)
            .frame(height: Z(16)).padding(.horizontal, 10).padding(.vertical, 8)
            let none = kind == .invoice ? state.invoices.isEmpty : state.bills.isEmpty
            let noneShown = kind == .invoice ? state.shownInvoices.isEmpty : state.shownBills.isEmpty
            if none {
                if kind == .invoice {
                    EmptyHint(symbol: Page.invoices.symbol, title: "No invoices yet", detail: "Use New invoice to start keeping track of what customers owe you.")
                } else {
                    EmptyHint(symbol: Page.bills.symbol, title: "No bills yet", detail: "Use New bill to start keeping track of what you owe.")
                }
            } else if noneShown {
                EmptyHint(symbol: "magnifyingglass", title: "Nothing to show",
                          detail: !state.search.isEmpty ? "No \(one) has \"\(state.search)\" in it." : (state.shown == .open ? "Every \(one) is paid or void." : "No \(one) is paid yet."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if kind == .invoice {
                            ForEach(state.shownInvoices) { invoice in
                                InvoiceRow(invoice: invoice, paid: state.paid[invoice.id] ?? 0, files: state.fileCounts[invoice.id] ?? 0, compact: compact, act: { act($0, on: invoice) })
                            }
                        } else {
                            ForEach(state.shownBills) { bill in
                                BillRow(bill: bill, files: state.fileCounts[bill.id] ?? 0, compact: compact, act: { act($0, on: bill) })
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glass()
    }

    // MARK: what the buttons do

    private func run(_ work: () throws -> Void) {
        do { try work(); changed() } catch { model.say("\(error)", isError: true) }
    }

    private func act(_ action: PaperAction, on invoice: Invoice) {
        guard let files else { return }
        switch action {
        case .markPaid:
            let owed = state.owed(invoice)
            guard Confirm.ask("Mark invoice paid?", message: owed > 0 ? "Invoice \(invoice.number) becomes paid, and \(Money.text(owed, cents: true)) is added to the Ledger as Income dated today."
                                                                           : "Invoice \(invoice.number) becomes paid.", button: "Mark Paid") else { return }
            run { try files.setInvoiceStatus(id: invoice.id, to: "paid") }
        case .markUnpaid:
            guard Confirm.ask("Mark invoice unpaid?", message: "Invoice \(invoice.number) goes back to Sent. The Income transaction that marking it paid added is taken out of the Ledger.", button: "Mark Unpaid") else { return }
            run { try files.setInvoiceStatus(id: invoice.id, to: "sent") }
        case .set(let status):
            run { try files.setInvoiceStatus(id: invoice.id, to: status) }
        case .edit: editInvoice(invoice)
        case .copy: editInvoice(nil, copying: invoice)
        case .payments:
            session.sheet = .panel(Panel(PaymentsSheet(files: files, invoiceID: invoice.id, number: invoice.number, changed: changed)))
        case .pdf: showPDF(invoice, save: false)
        case .savePDF: showPDF(invoice, save: true)
        case .files:
            session.sheet = .panel(Panel(ReceiptsSheet(heading: "Files", detail: "Invoice \(invoice.number) · \(invoice.customerLine)",
                                                       list: { files.attachments(.invoice, id: invoice.id) },
                                                       add: { urls in for u in urls { try files.addAttachment(.invoice, id: invoice.id, from: u) } },
                                                       remove: { try files.deleteReceipt($0) }, changed: changed)))
        case .convert:
            let next = Invoice.numberAfter(state.invoices.filter { !$0.isEstimate }.max { $0.id < $1.id }?.number, taken: state.invoices.map(\.number))
            guard Confirm.ask("Turn estimate \(invoice.number) into an invoice?", message: "It becomes a draft invoice dated today\(next.isEmpty ? "" : ", numbered \(next)") (the estimate's number is kept with it). Its lines stay as they are; send it when you are ready.", button: "Make the Invoice") else { return }
            run { try files.convertEstimate(id: invoice.id) }
            state.shown = .all
        case .lateFee:
            let offered = (try? files.suggestedLateFee(invoiceID: invoice.id)) ?? 0
            session.sheet = .ask(Ask(title: "Add a late fee to invoice \(invoice.number)", message: "One more line, \"Late fee\", is added to the invoice, and what is owed goes up by it. 1.5% of what is owed is offered; type the fee your terms give.",
                                     label: "Fee ($)", initial: offered > 0 ? Cents.plain(offered) : "", button: "Add the Fee") { typed in
                guard let cents = Cents.parse(typed), cents > 0 else { return "Type the fee as a number above zero." }
                do { try files.addLateFee(invoiceID: invoice.id, amount: cents); changed(); return nil } catch { return "\(error)" }
            })
        case .credit:
            session.sheet = .panel(Panel(CreditSheet(files: files, invoice: invoice, owed: state.owed(invoice), changed: changed) { state.preview = $0 }))
        case .delete:
            guard Confirm.ask("Delete invoice?", message: "Invoice \(invoice.number) goes, with its lines and its list of payments; its files are moved to the Trash. Money already recorded in the Ledger for it stays there.",
                              button: "Delete", danger: true) else { return }
            run { try files.deleteInvoice(id: invoice.id) }
        }
    }

    private func act(_ action: PaperAction, on bill: Bill) {
        guard let files else { return }
        switch action {
        case .markPaid:
            guard Confirm.ask("Mark bill paid?", message: "The bill from \(bill.vendorName) becomes paid, and \(Money.text(bill.amountCents, cents: true)) is added to the Ledger as an Expense dated today.", button: "Mark Paid") else { return }
            run { try files.setBillStatus(id: bill.id, to: "paid") }
        case .markUnpaid:
            guard Confirm.ask("Mark bill unpaid?", message: "The bill from \(bill.vendorName) goes back to Unpaid. The Expense transaction that marking it paid added is taken out of the Ledger.", button: "Mark Unpaid") else { return }
            run { try files.setBillStatus(id: bill.id, to: "unpaid") }
        case .set(let status):
            run { try files.setBillStatus(id: bill.id, to: status) }
        case .edit: editBill(bill)
        case .copy: editBill(nil, copying: bill)
        case .files:
            session.sheet = .panel(Panel(ReceiptsSheet(heading: "Files", detail: bill.vendorName + (bill.number.map { " · bill \($0)" } ?? ""),
                                                       list: { files.attachments(.bill, id: bill.id) },
                                                       add: { urls in for u in urls { try files.addAttachment(.bill, id: bill.id, from: u) } },
                                                       remove: { try files.deleteReceipt($0) }, changed: changed)))
        case .delete:
            guard Confirm.ask("Delete bill?", message: "The bill from \(bill.vendorName) goes; its files are moved to the Trash. What the Ledger holds for it stays there.", button: "Delete", danger: true) else { return }
            run { try files.deleteBill(id: bill.id) }
        case .payments, .pdf, .savePDF, .convert, .lateFee, .credit: break
        }
    }

    private func showPDF(_ invoice: Invoice, save: Bool) {
        guard let files else { return }
        do {
            let data = InvoicePDF.data(invoice, lines: try files.lineItems(of: invoice.id), from: files.letterhead(), paid: try? files.payments(of: invoice.id))
            let name = files.invoicePDFName(invoice)
            if save {
                if Files.save(data, as: name) { model.say("The invoice was saved as a PDF") }
                return
            }
            // looked at from a folder of the Mac's own for passing things; from there it can be opened, printed or saved
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager PDFs", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let at = folder.appendingPathComponent(name)
            try data.write(to: at)
            state.preview = at
        } catch { model.say("\(error)", isError: true) }
    }

    private func exportCSV() {
        guard let files else { return }
        let ok = kind == .invoice ? Files.save(files.invoicesCSV(state.shownInvoices), as: "invoices.csv") : Files.save(files.billsCSV(state.shownBills), as: "bills.csv")
        if ok { model.say("The \(one)s shown were saved") }
    }

    private func templates() {
        guard let files else { return }
        session.sheet = .panel(Panel(TemplatesSheet(files: files, kinds: resource.type == .personal ? [.bill] : [.invoice, .bill], start: kind, categories: state.categories, changed: changed)))
    }

    /// The customers who owe something: one is chosen, and their statement is shown as a PDF to send.
    private func statement() {
        guard let files else { return }
        let owing = (try? files.customersWhoOwe()) ?? []
        guard !owing.isEmpty else { model.say("Nobody owes anything on an invoice that was sent."); return }
        session.sheet = .panel(Panel(StatementChooser(customers: owing) { customer in
            do {
                let made = try files.customerStatement(for: customer)
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager PDFs", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let at = folder.appendingPathComponent(StatementPDF.name(made))
                try StatementPDF.data(made, from: files.letterhead()).write(to: at)
                state.preview = at
            } catch { model.say("\(error)", isError: true) }
        }))
    }

    private func editInvoice(_ invoice: Invoice?, copying: Invoice? = nil, estimate: Bool = false) {
        guard let files else { return }
        let lines = (invoice ?? copying).flatMap { try? files.lineItems(of: $0.id) } ?? []
        // (the next number after the latest invoice, estimates left aside: they have numbers of their own)
        let offer = invoice != nil ? "" : (estimate ? files.nextEstimateNumber() : Invoice.numberAfter(state.invoices.filter { !$0.isEstimate }.max { $0.id < $1.id }?.number, taken: state.invoices.map(\.number)))
        var categories = state.categories
        if let c = (invoice ?? copying)?.category, !categories.contains(c) { categories.append(c) }
        session.sheet = .panel(Panel(InvoiceSheet(invoice: invoice, copying: copying, lines: lines, offeredNumber: offer, categories: categories, estimate: estimate || invoice?.isEstimate == true) { draft in
            do {
                let worked = try draft.worked()
                if let invoice {
                    guard Confirm.ask("Save changes?", message: "Save the changes to invoice \(invoice.number)? Its totals are worked out again.") else { return "" }
                    try files.updateInvoice(id: invoice.id, number: draft.number, customer: draft.customer, issueDate: draft.issue, dueDate: draft.due, items: worked.lines,
                                            amount: worked.amount, tax: worked.tax, notes: draft.notes, category: .some(draft.category))
                    if let status = draft.status, status != invoice.status { try files.setInvoiceStatus(id: invoice.id, to: status) }
                } else {
                    try files.createInvoice(number: draft.number, customer: draft.customer, issueDate: draft.issue, dueDate: draft.due, items: worked.lines, amount: worked.amount ?? 0, tax: worked.tax, notes: draft.notes, category: draft.category, estimate: estimate)
                    state.shown = estimate ? .estimates : .all
                    state.search = ""
                }
                changed()
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func editBill(_ bill: Bill?, copying: Bill? = nil) {
        guard let files else { return }
        var categories = state.categories
        if let c = (bill ?? copying)?.category, !categories.contains(c) { categories.append(c) }
        session.sheet = .panel(Panel(BillSheet(bill: bill, copying: copying, categories: categories) { vendor, number, received, due, amount, notes, status, category in
            guard let cents = Cents.parse(amount), cents > 0 else { return "Type the amount as a number above zero, like 45 or 1,234.56." }
            do {
                if let bill {
                    guard Confirm.ask("Save changes?", message: "Save the changes to this bill from \(vendor.trimmingCharacters(in: .whitespaces))?") else { return "" }
                    try files.updateBill(id: bill.id, vendor: vendor, number: number, receivedDate: received, dueDate: due, amount: cents, notes: notes, category: .some(category))
                    if let status, status != bill.status { try files.setBillStatus(id: bill.id, to: status) }
                } else {
                    try files.createBill(vendor: vendor, number: number, receivedDate: received, dueDate: due, amount: cents, notes: notes, category: category)
                    state.shown = .all
                    state.search = ""
                }
                changed()
                return nil
            } catch { return "\(error)" }
        }))
    }
}

/// What a row's buttons and its right-click menu can ask for.
enum PaperAction { case markPaid, markUnpaid, set(String), edit, copy, payments, pdf, savePDF, files, delete, convert, lateFee, credit }

/// One figure over a list: a label, an amount and a line under it.
struct Figure: View {
    @Environment(\.palette) private var p
    let label: String
    let amount: Int
    var detail = ""
    var bad = false
    var good = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.muted).lineLimit(1)
            Text(Money.text(amount, cents: true)).font(.system(size: Z(24), weight: .bold)).monospacedDigit()
                .foregroundStyle(bad ? p.negative : (good ? p.positive : p.text)).lineLimit(1).minimumScaleFactor(0.55)
            if !detail.isEmpty { Text(detail).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
    }
}

/// The coloured word for the state of an invoice or a bill. One that is past its due date says so.
struct StateChip: View {
    @Environment(\.palette) private var p
    let status: String
    var late = false
    var body: some View {
        let word = late ? "overdue" : status
        let colors: (Color, Color) = {
            switch word {
            case "paid", "active": return p.dark ? (Color(90, 210, 150, 0.18), Color(165, 235, 198)) : (Color(220, 242, 231), Color(15, 92, 59))
            case "sent", "scheduled": return p.dark ? (Color(110, 170, 255, 0.20), Color(185, 214, 255)) : (Color(222, 234, 255), Color(11, 74, 174))
            case "overdue": return p.dark ? (Color(255, 120, 120, 0.20), Color(255, 184, 184)) : (Color(253, 228, 228), Color(151, 27, 27))
            case "unpaid": return p.dark ? (Color(255, 190, 100, 0.18), Color(255, 212, 154)) : (Color(255, 239, 214), Color(133, 71, 0))
            default: return p.dark ? (Color.white.opacity(0.10), p.muted) : (Color(20, 33, 58, 0.09), p.muted)
            }
        }()
        Chip(text: word.prefix(1).uppercased() + word.dropFirst(), fill: colors.0, ink: colors.1)
    }
}

/// The small "Mark paid" button of a row.
private struct RowButton: View {
    let title: String
    var primary = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).lineLimit(1).fixedSize() }.buttonStyle(.appCompact).disabled(disabled).frame(width: Z(108), alignment: .trailing)
    }
}

/// The paperclip of a row, with how many files it has.
private struct ClipButton: View {
    @Environment(\.palette) private var p
    let count: Int
    let name: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Image(systemName: "paperclip").font(.system(size: Z(13), weight: .medium))
                if count > 0 { Text("\(count)").font(.system(size: Z(12))) }
            }
            .foregroundStyle(p.muted).opacity(count > 0 ? 1 : 0.55).frame(minWidth: Z(30), minHeight: Z(28)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(count > 0 ? "Files (\(count))" : "Add a file")
        .accessibilityLabel(count > 0 ? "Files of \(name): \(count)" : "Add a file to \(name)")
    }
}

private struct InvoiceRow: View {
    @Environment(\.palette) private var p
    let invoice: Invoice
    let paid: Int
    let files: Int
    let compact: Bool
    let act: (PaperAction) -> Void
    @State private var hovering = false

    private var under: String {
        var parts: [String] = []
        if invoice.isEstimate { if let until = invoice.dueDate, !until.isEmpty { parts.append("Good until \(Says.shortDay(until))") } }
        // (`dueForAging`: a draft was never sent, so it is not late. Its row said "12 days late" while the
        // figures above said "Nothing is late"; second review, B12)
        else if !invoice.isPaid, !invoice.isVoid, let words = Aging.words(due: invoice.dueForAging) { parts.append(compact ? "\(words) (\(Says.shortDay(invoice.dueDate)))" : words) }
        else if compact || invoice.status == "draft", let due = invoice.dueDate, !due.isEmpty { parts.append("Due \(Says.shortDay(due))") }
        if let notes = invoice.notes, !notes.isEmpty { parts.append(Invoice.oneLine(notes)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let late = invoice.isLate()
        HStack(spacing: 10) {
            Text(invoice.number).fontWeight(.semibold).frame(width: Z(92), alignment: .leading).lineLimit(1).truncationMode(.middle)
            VStack(alignment: .leading, spacing: 1) {
                Text(invoice.customerLine).fontWeight(.semibold).lineLimit(1)
                if !under.isEmpty { Text(under).font(.system(size: Z(12))).foregroundStyle(late ? p.negative : p.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !compact { Text(Says.shortDay(invoice.dueDate)).foregroundStyle(late ? p.negative : p.text).frame(width: Z(80), alignment: .leading).lineLimit(1) }
            VStack(alignment: .trailing, spacing: 1) {
                Text(Money.text(invoice.totalCents, cents: true)).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                if paid > 0, !invoice.isPaid {
                    Text("\(Money.text(paid, cents: true)) paid").font(.system(size: Z(11))).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.7)
                    // how much of it has come in
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.rule)
                        Capsule().fill(p.positive).frame(width: Z(84) * CGFloat(min(1, Double(paid) / Double(max(1, invoice.totalCents)))))
                    }
                    .frame(width: Z(84), height: Z(4))
                }
            }
            .frame(width: Z(100), alignment: .trailing)
            StateChip(status: invoice.status, late: late).frame(width: Z(80), alignment: .leading)
            HStack(spacing: 2) {
                if invoice.isPaid, invoice.ledgerTxnID != nil {
                    RowButton(title: "Mark unpaid") { act(.markUnpaid) }
                } else if invoice.isPaid {
                    Text("Paid in full").font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(108), alignment: .trailing)
                        .help("Paid by the payments recorded on it. Delete a payment to reopen it.")
                } else if invoice.isEstimate {
                    RowButton(title: "Make invoice") { act(.convert) }
                } else {
                    RowButton(title: "Mark paid", disabled: invoice.isVoid) { act(.markPaid) }
                }
                IconButton(symbol: "dollarsign.circle", label: "Payments on invoice \(invoice.number)") { act(.payments) }.disabled(invoice.isEstimate)
                IconButton(symbol: "doc.richtext", label: "Invoice \(invoice.number) as a PDF") { act(.pdf) }
                ClipButton(count: files, name: "invoice \(invoice.number)") { act(.files) }
                IconButton(symbol: "pencil", label: "Edit invoice \(invoice.number)") { act(.edit) }
                IconButton(symbol: "trash", label: "Delete invoice \(invoice.number)", danger: true) { act(.delete) }
            }
            .frame(width: Z(264), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { act(.edit) }
        .contextMenu {
            Button("Edit…") { act(.edit) }
            Button("Make a Copy…") { act(.copy) }
            if invoice.isEstimate {
                Button("Turn Into an Invoice…") { act(.convert) }
            } else {
                Button("Payments…") { act(.payments) }
            }
            Button("Files…") { act(.files) }
            Divider()
            Button("Look at the PDF") { act(.pdf) }
            Button("Save the PDF…") { act(.savePDF) }
            Divider()
            if invoice.isOwed {
                Button("Add a Late Fee…") { act(.lateFee) }.disabled(!invoice.isLate())
                Button("Give a Credit Note…") { act(.credit) }
                Divider()
            }
            if !invoice.isPaid, !invoice.isEstimate {
                if invoice.status != "sent" { Button("Mark as Sent") { act(.set("sent")) } }
                if invoice.status != "draft" { Button("Mark as Draft") { act(.set("draft")) } }
                if !invoice.isVoid { Button("Mark as Void") { act(.set("void")) } }
                Divider()
            }
            Button("Delete…", role: .destructive) { act(.delete) }
        }
    }
}

private struct BillRow: View {
    @Environment(\.palette) private var p
    let bill: Bill
    let files: Int
    let compact: Bool
    let act: (PaperAction) -> Void
    @State private var hovering = false

    private var under: String {
        var parts: [String] = []
        if !bill.isPaid, !bill.isVoid, let words = Aging.words(due: bill.dueDate) { parts.append(compact ? "\(words) (\(Says.shortDay(bill.dueDate)))" : words) }
        else if compact, let due = bill.dueDate, !due.isEmpty { parts.append("Due \(Says.shortDay(due))") }
        if let category = bill.category, !category.isEmpty { parts.append(category) }
        if let notes = bill.notes, !notes.isEmpty { parts.append(Invoice.oneLine(notes)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let late = bill.isLate()
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(bill.vendorName).fontWeight(.semibold).lineLimit(1)
                if !under.isEmpty { Text(under).font(.system(size: Z(12))).foregroundStyle(late ? p.negative : p.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(bill.number ?? "—").frame(width: Z(100), alignment: .leading).lineLimit(1).truncationMode(.middle)
            if !compact { Text(Says.shortDay(bill.dueDate)).foregroundStyle(late ? p.negative : p.text).frame(width: Z(80), alignment: .leading).lineLimit(1) }
            Text(Money.text(bill.amountCents, cents: true)).fontWeight(.semibold).monospacedDigit().frame(width: Z(100), alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            StateChip(status: bill.status, late: late).frame(width: Z(80), alignment: .leading)
            HStack(spacing: 2) {
                if bill.isPaid { RowButton(title: "Mark unpaid") { act(.markUnpaid) } } else { RowButton(title: "Mark paid", disabled: bill.isVoid) { act(.markPaid) } }
                ClipButton(count: files, name: "the bill from \(bill.vendorName)") { act(.files) }
                IconButton(symbol: "pencil", label: "Edit the bill from \(bill.vendorName)") { act(.edit) }
                IconButton(symbol: "trash", label: "Delete the bill from \(bill.vendorName)", danger: true) { act(.delete) }
            }
            .frame(width: Z(208), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { act(.edit) }
        .contextMenu {
            Button("Edit…") { act(.edit) }
            Button("Make a Copy…") { act(.copy) }
            Button("Files…") { act(.files) }
            Divider()
            if !bill.isPaid {
                if bill.status != "scheduled" { Button("Mark as Scheduled") { act(.set("scheduled")) } }
                if bill.status != "unpaid" { Button("Mark as Unpaid") { act(.set("unpaid")) } }
                if !bill.isVoid { Button("Mark as Void") { act(.set("void")) } }
                Divider()
            }
            Button("Delete…", role: .destructive) { act(.delete) }
        }
    }
}

/// What is still owed, by how late it is: one bar cut in proportion, and each step's amount under it.
struct AgingStrip: View {
    @Environment(\.palette) private var p
    let buckets: [AgingBucket]
    let owedToYou: Bool

    static func color(_ i: Int, _ p: Palette) -> Color {
        switch i {
        case 0: return p.chartMain
        case 1: return Color(232, 166, 52)
        case 2: return Color(226, 126, 44)
        case 3: return Color(208, 86, 54)
        default: return p.negative
        }
    }

    var body: some View {
        let total = max(1, buckets.reduce(0) { $0 + $1.cents })
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(buckets.enumerated()), id: \.offset) { i, b in
                        if b.cents > 0 { AgingStrip.color(i, p).frame(width: max(Z(6), (geo.size.width - Z(8)) * CGFloat(b.cents) / CGFloat(total))) }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: Z(8))
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(buckets.enumerated()), id: \.offset) { i, b in
                    HStack(alignment: .top, spacing: 6) {
                        Circle().fill(AgingStrip.color(i, p)).frame(width: Z(8), height: Z(8)).padding(.top, 4).opacity(b.cents > 0 ? 1 : 0.35)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(b.label).font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.8)
                            Text(Money.text(b.cents, cents: true)).font(.system(size: Z(13), weight: .semibold)).monospacedDigit().foregroundStyle(b.cents > 0 ? p.text : p.muted).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
        .accessibilityLabel(owedToYou ? "What is owed to you, by how late it is" : "What you owe, by how late it is")
    }
}
