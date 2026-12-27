// The forms of the Invoices and Bills pages: an invoice with its lines, a bill, an invoice's payments, and the
// templates that make an invoice or a bill on a schedule.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

/// What was typed into the invoice form.
struct InvoiceDraft {
    struct Line: Identifiable, Equatable {
        let id = UUID()
        var description = ""
        var quantity = "1"
        var unit = ""
        /// quantity × price, when both can be read
        var amount: Int? {
            guard let q = InvoiceDraft.number(quantity), let u = Cents.parse(unit) else { return nil }
            return LineItem.amount(quantity: q, unitPriceCents: u)
        }
    }
    var number = ""
    var customer = ""
    var issue = ""
    var due = ""
    var lines: [Line] = []
    /// used when there are no lines
    var amount = ""
    var tax = ""
    var notes = ""
    /// the Ledger category its income gets; nil for none
    var category: String?
    /// only when changing one: the state chosen
    var status: String?

    static func number(_ typed: String) -> Double? {
        let t = typed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard let n = Double(t), n.isFinite else { return nil }
        return n
    }

    /// The lines that say anything.
    var said: [Line] { lines.filter { !$0.description.trimmingCharacters(in: .whitespaces).isEmpty } }
    var subtotal: Int { said.isEmpty ? (Cents.parse(amount) ?? 0) : said.reduce(0) { $0 + ($1.amount ?? 0) } }
    var taxCents: Int { Cents.parse(tax) ?? 0 }

    /// The lines, the plain amount (when there are no lines) and the tax as numbers; says which box can't be read.
    func worked() throws -> (lines: [LineItemInput], amount: Int?, tax: Int) {
        var out: [LineItemInput] = []
        for (i, line) in lines.enumerated() {
            let words = line.description.trimmingCharacters(in: .whitespaces)
            if words.isEmpty {
                if !line.unit.trimmingCharacters(in: .whitespaces).isEmpty { throw FileProblem("Line \(i + 1) has a price but no description.") }
                continue
            }
            guard let q = InvoiceDraft.number(line.quantity) else { throw FileProblem("Line \(i + 1): type the quantity as a number, like 1 or 2.5.") }
            guard let u = Cents.parse(line.unit) else { throw FileProblem("Line \(i + 1): type the price of one as a number, like 45 or 1,234.56.") }
            out.append(LineItemInput(description: words, quantity: q, unitPriceCents: u))
        }
        var plain: Int?
        if out.isEmpty {
            guard let cents = Cents.parse(amount), cents > 0 else { throw FileProblem("Add a line, or type the invoice's amount as a number above zero.") }
            plain = cents
        }
        var taxCents = 0
        if !tax.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let t = Cents.parse(tax), t >= 0 else { throw FileProblem("Type the tax as a number, like 12.50, or leave it empty.") }
            taxCents = t
        }
        return (out, plain, taxCents)
    }
}

struct InvoiceSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let invoice: Invoice?
    /// a new one that starts as a copy of this one
    var copying: Invoice?
    let lines: [LineItem]
    let offeredNumber: String
    var categories: [String] = []
    /// it is an estimate: a price offered, not yet a bill
    var estimate = false
    /// what went wrong ("" = stay without a message), nil when saved
    let save: (InvoiceDraft) -> String?
    @State private var draft = InvoiceDraft()
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var states: [(value: String?, label: String, depth: Int)] {
        var all = ["draft", "sent", "void"]
        if let now = invoice?.status, !all.contains(now) { all.append(now) }
        return all.map { (value: String?.some($0), label: $0.prefix(1).uppercased() + $0.dropFirst(), depth: 0) }
    }

    var body: some View {
        let one = estimate ? "estimate" : "invoice"
        SheetBox(title: invoice == nil ? (copying == nil ? "New \(one)" : "New \(one), copied from \(copying?.number ?? "")") : "Edit \(one) \(invoice?.number ?? "")", width: 660) {
            if estimate {
                Text("An estimate is a price offered: nothing is owed on it, and it is in no total. When the customer says yes, Make invoice turns it into an invoice with the same lines.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled(estimate ? "Estimate number" : "Invoice number") { TextField(estimate ? "EST-001" : "1042", text: $draft.number).fieldBox().focused($focused) }.frame(width: Z(150))
                Labeled(estimate ? "Date" : "Issued") { DayField(day: $draft.issue, optional: true) }
                Labeled(estimate ? "Good until" : "Due") { DayField(day: $draft.due, optional: true) }
                if invoice != nil, invoice?.isPaid == false, !estimate {
                    Spacer(minLength: 0)
                    Labeled("State") { ChoiceMenu(choices: states, selection: $draft.status) }.frame(width: Z(120))
                }
            }
            HStack(spacing: 6) {
                Text("Due").font(.system(size: Z(12))).foregroundStyle(p.muted)
                ForEach([("On receipt", 0), ("in 15 days", 15), ("in 30 days", 30), ("in 60 days", 60)], id: \.1) { label, days in
                    Button(label) { draft.due = Aging.day(draft.issue.isEmpty ? Clock.today() : draft.issue, plus: days) ?? draft.due }.buttonStyle(.appCompact)
                }
                Text("after it is issued").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            Labeled("Customer (the name first; an address under it is printed on the PDF)") { NotesBox(text: $draft.customer, height: 66) }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Lines").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    Spacer()
                    Button { draft.lines.append(InvoiceDraft.Line()) } label: { Label("Add a line", systemImage: "plus") }.buttonStyle(.appCompact)
                }
                if draft.lines.isEmpty {
                    HStack(spacing: 10) {
                        Text("No lines. Type the amount here, or add lines and it is their sum.").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text("Amount ($)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                        TextField("0.00", text: $draft.amount).fieldBox().multilineTextAlignment(.trailing).frame(width: Z(110))
                    }
                } else {
                    HStack(spacing: 8) {
                        Text("DESCRIPTION").frame(maxWidth: .infinity, alignment: .leading)
                        Text("QTY").frame(width: Z(60), alignment: .trailing)
                        Text("PRICE OF ONE").frame(width: Z(96), alignment: .trailing)
                        Text("AMOUNT").frame(width: Z(92), alignment: .trailing)
                        Text("").frame(width: Z(28))
                    }
                    .font(.system(size: Z(10), weight: .semibold)).tracking(0.4).foregroundStyle(p.muted)
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(draft.lines) { line in
                                // (found by its id each time: see `Binding.row`)
                                let bound = $draft.lines.row(id: line.id, or: line)
                                HStack(spacing: 8) {
                                    TextField("What it is for", text: bound.description).fieldBox()
                                    TextField("1", text: bound.quantity).fieldBox().multilineTextAlignment(.trailing).frame(width: Z(60))
                                    TextField("0.00", text: bound.unit).fieldBox().multilineTextAlignment(.trailing).frame(width: Z(96))
                                    Text(line.amount.map { Money.text($0, cents: true) } ?? "—").monospacedDigit().frame(width: Z(92), alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
                                    IconButton(symbol: "xmark", label: "Remove this line") { draft.lines.removeAll { $0.id == line.id } }.frame(width: Z(28))
                                }
                            }
                        }
                    }
                    .frame(maxHeight: Z(170))
                    .fixedSize(horizontal: false, vertical: draft.lines.count <= 4)
                }
            }
            HStack(alignment: .bottom, spacing: 12) {
                Labeled("Tax ($)") { TextField("0.00", text: $draft.tax).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(110))
                Labeled("Ledger category when it is paid") {
                    ChoiceMenu(choices: [(value: String?.none, label: "No category", depth: 0)] + categories.map { (value: String?.some($0), label: $0, depth: 0) }, selection: $draft.category)
                }
                .frame(width: Z(220))
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Subtotal  \(Money.text(draft.subtotal, cents: true))").font(.system(size: Z(12))).foregroundStyle(p.muted).monospacedDigit()
                    Text("Total  \(Money.text(draft.subtotal + draft.taxCents, cents: true))").font(.system(size: Z(16), weight: .bold)).monospacedDigit()
                }
            }
            Labeled("Notes (optional: payment terms, a thank-you)") { NotesBox(text: $draft.notes, height: 44) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(invoice == nil ? "Add" : "Save") {
                    problem = save(draft)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary)
                .disabled(draft.number.trimmingCharacters(in: .whitespaces).isEmpty || draft.customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            if let invoice {
                draft.number = invoice.number
                draft.customer = invoice.customerName
                draft.issue = invoice.issueDate ?? ""
                draft.due = invoice.dueDate ?? ""
                draft.lines = lines.map { InvoiceDraft.Line(description: $0.description, quantity: LineItem.quantityText($0.quantity), unit: Cents.plain($0.unitPriceCents)) }
                draft.amount = lines.isEmpty ? Cents.plain(invoice.subtotalCents) : ""
                draft.tax = invoice.taxCents == 0 ? "" : Cents.plain(invoice.taxCents)
                draft.notes = invoice.notes ?? ""
                draft.category = invoice.category
                draft.status = invoice.status
            } else if let copying {
                // the same customer, lines, tax and notes; a new number and today's date
                draft.number = offeredNumber
                draft.customer = copying.customerName
                draft.issue = Clock.today()
                if let issued = copying.issueDate, let due = copying.dueDate, let gap = Aging.days(from: issued, to: due), gap >= 0 { draft.due = Aging.day(draft.issue, plus: gap) ?? "" }
                draft.lines = lines.map { InvoiceDraft.Line(description: $0.description, quantity: LineItem.quantityText($0.quantity), unit: Cents.plain($0.unitPriceCents)) }
                draft.amount = lines.isEmpty ? Cents.plain(copying.subtotalCents) : ""
                draft.tax = copying.taxCents == 0 ? "" : Cents.plain(copying.taxCents)
                draft.notes = copying.notes ?? ""
                draft.category = copying.category
            } else {
                draft.number = offeredNumber
                draft.issue = Clock.today()
                draft.lines = [InvoiceDraft.Line()]
            }
            focused = true
        }
    }
}

struct BillSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let bill: Bill?
    /// a new one that starts as a copy of this one
    var copying: Bill?
    var categories: [String] = []
    /// vendor, bill number, received, due, amount as typed, notes, the state chosen (when changing one), the Ledger category
    let save: (String, String, String, String, String, String, String?, String?) -> String?
    @State private var vendor = ""
    @State private var number = ""
    @State private var received = ""
    @State private var due = ""
    @State private var amount = ""
    @State private var notes = ""
    @State private var status: String?
    @State private var category: String?
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var states: [(value: String?, label: String, depth: Int)] {
        var all = ["unpaid", "scheduled", "void"]
        if let now = bill?.status, !all.contains(now) { all.append(now) }
        return all.map { (value: String?.some($0), label: $0.prefix(1).uppercased() + $0.dropFirst(), depth: 0) }
    }

    var body: some View {
        SheetBox(title: bill == nil ? (copying == nil ? "New bill" : "New bill, copied") : "Edit bill", width: 500) {
            HStack(alignment: .top, spacing: 12) {
                Labeled("Vendor (who it is from)") { TextField("Name", text: $vendor).fieldBox().focused($focused) }
                Labeled("Bill number (optional)") { TextField("", text: $number).fieldBox() }.frame(width: Z(150))
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Received") { DayField(day: $received, optional: true) }
                Labeled("Due") { DayField(day: $due, optional: true) }
                Spacer(minLength: 0)
                Labeled("Amount ($)") { TextField("0.00", text: $amount).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(120))
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Ledger category when it is paid") {
                    ChoiceMenu(choices: [(value: String?.none, label: "No category", depth: 0)] + categories.map { (value: String?.some($0), label: $0, depth: 0) }, selection: $category)
                }
                if bill != nil, bill?.isPaid == false { Labeled("State") { ChoiceMenu(choices: states, selection: $status) }.frame(width: Z(150)) }
            }
            Labeled("What it is for (optional)") { NotesBox(text: $notes, height: 64) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(bill == nil ? "Add" : "Save") {
                    problem = save(vendor, number, received, due, amount, notes, status, category)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
                .disabled(vendor.trimmingCharacters(in: .whitespaces).isEmpty || amount.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if let bill {
                vendor = bill.vendorName; number = bill.number ?? ""; received = bill.receivedDate ?? ""; due = bill.dueDate ?? ""
                amount = Cents.plain(bill.amountCents); notes = bill.notes ?? ""; status = bill.status; category = bill.category
            } else if let copying {
                vendor = copying.vendorName; amount = Cents.plain(copying.amountCents); notes = copying.notes ?? ""; category = copying.category
                received = Clock.today()
                if let got = copying.receivedDate, let was = copying.dueDate, let gap = Aging.days(from: got, to: was), gap >= 0 { due = Aging.day(received, plus: gap) ?? "" }
            } else {
                received = Clock.today()
            }
            focused = true
        }
    }
}

/// The money received against one invoice. Each payment is also an Income line in the Ledger.
struct PaymentsSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let invoiceID: Int
    let number: String
    let changed: () -> Void
    @State private var summary: PaymentsSummary?
    @State private var date = Clock.today()
    @State private var amount = ""
    @State private var method = ""
    @State private var notes = ""
    @State private var problem: String?
    @State private var preview: URL?

    var body: some View {
        SheetBox(title: "Payments on invoice \(number)", width: 600) {
            if let s = summary {
                HStack(spacing: 18) {
                    tally("Total", s.totalCents)
                    tally("Received", s.receivedCents)
                    if s.creditCents > 0 { tally("Credited", s.creditCents) }
                    tally("Still owed", s.balanceCents, bad: s.balanceCents > 0)
                    Spacer()
                    StateChip(status: s.status)
                }
                if s.payments.isEmpty { Text("No payments recorded yet.").foregroundStyle(p.muted).padding(.vertical, 4) }
                VStack(spacing: 0) { ForEach(s.payments) { payment in row(payment) } }
                if s.markedPaid {
                    note("This invoice was marked paid, which already put what was owed in the Ledger. To record payments one by one instead, close this, use Mark unpaid, then come back.")
                } else if s.balanceCents <= 0 {
                    note("Paid in full. Nothing more is owed on this invoice.")
                } else if s.status == "void" {
                    note("A void invoice takes no payments.")
                } else {
                    form(owed: s.balanceCents)
                }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.cancelAction)
            }
        }
        .onAppear { read() }
        .quickLookPreview($preview)
    }

    private func tally(_ label: String, _ cents: Int, bad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted)
            Text(Money.text(cents, cents: true)).font(.system(size: Z(17), weight: .bold)).monospacedDigit().foregroundStyle(bad ? p.negative : p.text)
        }
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ payment: Payment) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Text(payment.date).monospacedDigit().frame(width: Z(86), alignment: .leading)
                Text(Money.text(payment.amountCents, cents: true)).fontWeight(.semibold).monospacedDigit().frame(width: Z(100), alignment: .trailing)
                Text([payment.method ?? "", payment.notes ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(payment.isCredit ? p.accentText : p.muted).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    .help(payment.isCredit ? "A credit note: it came off what is owed, and nothing went into the Ledger" : "")
                IconButton(symbol: "paperclip", label: "Add a file to the payment of \(payment.date)") {
                    let picked = Files.choose()
                    if !picked.isEmpty { run { for u in picked { try files.addPaymentReceipt(invoiceID: invoiceID, paymentID: payment.id, from: u) } } }
                }
                IconButton(symbol: "trash", label: "Delete the payment of \(payment.date)", danger: true) {
                    guard Confirm.ask(payment.isCredit ? "Take this credit back?" : "Delete payment?", message: payment.isCredit ? "The \(Money.text(payment.amountCents, cents: true)) credit of \(payment.date) is taken back: that much is owed again." : "The \(Money.text(payment.amountCents, cents: true)) payment of \(payment.date) is removed, and so is its Income line in the Ledger. Its files are moved to the Trash.",
                                      button: "Delete", danger: true) else { return }
                    run { try files.deletePayment(invoiceID: invoiceID, paymentID: payment.id) }
                }
            }
            if !payment.receipts.isEmpty {
                Flow(spacing: 6) {
                    ForEach(payment.receipts) { file in
                        HStack(spacing: 4) {
                            Button { preview = file.url } label: {
                                Label(file.name, systemImage: Files.symbol(for: file.name)).font(.system(size: Z(12))).lineLimit(1).foregroundStyle(p.accentText)
                            }
                            .buttonStyle(.plain).help("Look at \(file.name)")
                            Button {
                                guard Confirm.ask("Delete this file?", message: "\"\(file.name)\" is moved to the Trash.", button: "Delete", danger: true) else { return }
                                run { try files.deleteReceipt(file) }
                            } label: { Image(systemName: "xmark").font(.system(size: Z(9), weight: .bold)).foregroundStyle(p.muted).frame(width: Z(16), height: Z(16)).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Delete \(file.name)")
                        }
                        .padding(.leading, 8).padding(.trailing, 4).padding(.vertical, 2)
                        .background(p.dark ? Color.white.opacity(0.08) : Color(20, 33, 58, 0.06), in: Capsule())
                    }
                }
                .padding(.leading, 96)
            }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    private func form(owed: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Record a payment").font(.system(size: Z(13), weight: .semibold))
            HStack(alignment: .top, spacing: 10) {
                Labeled("Date") { DayField(day: $date) }
                Labeled("Amount ($)") { TextField(Cents.plain(owed), text: $amount).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(110))
                Labeled("How (optional)") { TextField("check, ACH, card…", text: $method).fieldBox() }.frame(width: Z(140))
                Labeled("Notes (optional)") { TextField("", text: $notes).fieldBox() }
            }
            HStack {
                note("Each payment is added to the Ledger as Income on its date. When the payments reach the total, the invoice becomes paid.")
                Spacer(minLength: 8)
                Button("Record Payment") {
                    guard let cents = Cents.parse(amount), cents > 0 else { problem = "Type the amount as a number above zero, like 45 or 1,234.56."; return }
                    guard Confirm.ask("Record payment?", message: "\(Money.text(cents, cents: true)) received on \(date) for invoice \(number). It is added to the Ledger as Income.", button: "Record") else { return }
                    run {
                        try files.addPayment(invoiceID: invoiceID, date: date, amount: cents, method: method, notes: notes)
                        amount = ""; method = ""; notes = ""
                    }
                }
                .buttonStyle(.appPrimary).disabled(amount.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.top, 4)
    }

    private func read() {
        do { summary = try files.payments(of: invoiceID) } catch { problem = "\(error)" }
    }

    private func run(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "\(error)" }
        read()
        changed()
    }
}

/// The templates that make an invoice or a bill on a schedule.
struct TemplatesSheet: View {
    @EnvironmentObject private var session: WindowSession
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let files: ResourceStore
    /// which lists this resource has (a personal workspace has no invoices)
    let kinds: [PaperKind]
    let start: PaperKind
    var categories: [String] = []
    let changed: () -> Void
    @State private var category: String?
    @State private var kind: PaperKind = .invoice
    @State private var list: [Template] = []
    @State private var name = ""
    @State private var amount = ""
    @State private var frequency: Frequency = .monthly
    @State private var nextRun = Clock.today()
    @State private var prefix = ""
    @State private var problem: String?
    @State private var said: String?

    var body: some View {
        SheetBox(title: "Recurring templates", width: 640) {
            HStack(alignment: .center, spacing: 12) {
                if kinds.count > 1 { Switcher(choices: kinds.map { ($0, $0 == .invoice ? "Invoices" : "Bills") }, choice: $kind) }
                Text("A template that is due makes its \(kind.rawValue) when the app starts, and each new day while it is open.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button { runNow() } label: { Label("Run Due Now", systemImage: "play.fill") }.buttonStyle(.app)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Labeled(kind == .invoice ? "Customer" : "Vendor") { TextField("Name", text: $name).fieldBox() }
                    Labeled("Amount ($)") { TextField("0.00", text: $amount).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(100))
                    Labeled("How often") { ChoiceMenu(choices: Frequency.allCases.map { (value: $0, label: $0.words(every: 1), depth: 0) }, selection: $frequency) }.frame(width: Z(140))
                }
                HStack(alignment: .bottom, spacing: 10) {
                    Labeled("Next run") { DayField(day: $nextRun) }
                    Labeled("Number starts with") { TextField(kind == .invoice ? "RET-" : "optional", text: $prefix).fieldBox() }.frame(width: Z(130))
                    Labeled("Ledger category") {
                        ChoiceMenu(choices: [(value: String?.none, label: "No category", depth: 0)] + categories.map { (value: String?.some($0), label: $0, depth: 0) }, selection: $category)
                    }
                    .frame(width: Z(170))
                    Spacer()
                    Button("Add Template") { add() }.buttonStyle(.appPrimary)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || amount.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(12)
            .background(p.dark ? Color.white.opacity(0.05) : Color(20, 33, 58, 0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if list.isEmpty { Text("No recurring \(kind.rawValue)s yet.").foregroundStyle(p.muted).padding(.vertical, 4) }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(list) { t in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.name).fontWeight(.semibold).lineLimit(1)
                                Text("\(Money.text(t.amountCents + t.taxCents, cents: true)) · \(t.frequency.words(every: t.intervalCount).lowercased()) · next \(Says.shortDay(t.nextRunDate))"
                                     + (t.numberPrefix.map { " · \($0)…" } ?? "") + (t.category.map { " · \($0)" } ?? "")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            if !t.active { Chip(text: "Paused") }
                            Button(t.active ? "Pause" : "Resume") { toggle(t) }.buttonStyle(.appCompact)
                            IconButton(symbol: "trash", label: "Delete the template for \(t.name)", danger: true) { delete(t) }
                        }
                        .padding(.vertical, 6)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                }
            }
            .frame(maxHeight: Z(220))
            .fixedSize(horizontal: false, vertical: list.count <= 4)
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if let said { Text(said).font(.system(size: Z(12))).foregroundStyle(p.muted) }
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.cancelAction)
            }
        }
        .onAppear {
            kind = kinds.contains(start) ? start : (kinds.first ?? .bill)
            read()
        }
        .onChange(of: kind) { _, _ in problem = nil; read() }
    }

    private func read() {
        do { list = try files.templates(kind) } catch { problem = "\(error)" }
    }

    private func run(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "\(error)" }
        read()
        changed()
    }

    private func add() {
        guard let cents = Cents.parse(amount), cents > 0 else { problem = "Type the amount as a number above zero, like 45 or 1,234.56."; return }
        guard Confirm.ask("Add this template?", message: "\(frequency.words(every: 1)) from \(nextRun), \(kind == .invoice ? "an invoice for" : "a bill from") \(name.trimmingCharacters(in: .whitespaces)) of \(Money.text(cents, cents: true)) is made.", button: "Add") else { return }
        run {
            try files.createTemplate(kind, name: name, amount: cents, frequency: frequency, nextRun: nextRun, numberPrefix: prefix, category: category)
            name = ""; amount = ""; prefix = ""; category = nil
        }
    }

    private func toggle(_ t: Template) {
        let question = t.active ? "Pause this template?" : "Resume this template?"
        // (resuming makes every one that was missed while it was paused: said, so that it is no surprise)
        let missed = t.due()
        let catchUp = missed == 0 ? "" : " \(missed) that \(missed == 1 ? "was" : "were") missed while it was paused \(missed == 1 ? "is" : "are") made the next time the templates run."
        let words = t.active ? "No new \(kind.rawValue)s are made for \(t.name) until you resume it." : "\(kind == .invoice ? "Invoices" : "Bills") for \(t.name) are made on schedule again.\(catchUp)"
        guard Confirm.ask(question, message: words, button: t.active ? "Pause" : "Resume") else { return }
        run { try files.setTemplate(kind, id: t.id, active: !t.active) }
    }

    private func delete(_ t: Template) {
        guard Confirm.ask("Delete this template?", message: "No more \(kind.rawValue)s are made for \(t.name). The ones already made stay.", button: "Delete", danger: true) else { return }
        run { try files.deleteTemplate(kind, id: t.id) }
    }

    private func runNow() {
        do {
            let made = try files.generateDue()
            // (what could not be run is said: with a template whose next day can't be read the button said
            // "Nothing was due." and nothing more; second review, B9)
            let failed = made.problems
            said = made.invoices + made.bills == 0 ? (failed.isEmpty ? "Nothing was due." : "Nothing was made.") : "Made \(Says.count(made.invoices, "invoice")) and \(Says.count(made.bills, "bill"))."
            problem = failed.isEmpty ? nil : (failed.count == 1 ? failed[0] : "\(failed.count) templates could not be run. The first: \(failed[0])")
        } catch { problem = "\(error)" }
        read()
        changed()
    }
}

extension Says {
    /// "1 invoice", "3 bills"
    static func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}
