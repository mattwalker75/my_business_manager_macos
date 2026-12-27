// Sheets for what an invoice can do since version 1.1.0: a credit note, and choosing whose statement to make.
import SwiftUI
import MyBusinessManagerCore

/// Giving a customer credit against an invoice.
struct CreditSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let invoice: Invoice
    let owed: Int
    let changed: () -> Void
    /// shows the credit note's PDF once it is made
    let look: (URL) -> Void
    @State private var date = Clock.today()
    @State private var amount = ""
    @State private var reason = ""
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Credit note for invoice \(invoice.number)", width: 520) {
            Text("A credit takes its amount off what \(invoice.customerLine) owes on this invoice (\(Money.text(owed, cents: true)) now). No money moved, so nothing goes into the Ledger. If you are handing back money that was already paid, that is a refund: add it in the Ledger.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                Labeled("Date") { DayField(day: $date) }
                Labeled("Credit ($)") { TextField("0.00", text: $amount).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(140))
            }
            Labeled("What it is for (printed on the credit note)") { TextField("Two hours not worked on the 14th", text: $reason).fieldBox() }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Give the Credit") { give() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(amount.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func give() {
        guard let cents = Cents.parse(amount), cents > 0 else { problem = "Type the credit as a number above zero."; return }
        guard Confirm.ask("Give this credit?", message: "\(Money.text(cents, cents: true)) comes off what is owed on invoice \(invoice.number)\(cents >= owed ? ", which settles it" : "").", button: "Give the Credit") else { return }
        do {
            let after = try files.addCredit(invoiceID: invoice.id, date: date, amount: cents, reason: reason)
            changed()
            session.sheet = nil
            // the credit note itself, to send
            // (the one just given has the highest number; the last by DATE was another credit's note when
            // this one was dated earlier; second review, B19)
            if let credit = after.payments.filter(\.isCredit).max(by: { $0.id < $1.id }), let now = try? files.invoice(invoice.id) {
                let number = files.creditNoteNumber(credit)
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager PDFs", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let at = folder.appendingPathComponent("Credit_Note_\(number).pdf")
                try CreditNotePDF.data(credit, number: number, invoice: now, from: files.letterhead(), balanceAfter: after.balanceCents).write(to: at)
                look(at)
            }
        } catch { problem = "\(error)" }
    }
}

/// Whose statement to make: everyone who owes something.
struct StatementChooser: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let customers: [(customer: String, balanceCents: Int, count: Int)]
    let choose: (String) -> Void

    var body: some View {
        SheetBox(title: "Statement for a customer", width: 520) {
            Text("One page that lists every invoice a customer still owes on, with what was paid and how late each is. Choose the customer; the statement opens as a PDF to save or send.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(customers, id: \.customer) { c in
                        Button { session.sheet = nil; choose(c.customer) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.customer).fontWeight(.semibold).lineLimit(1)
                                    Text("\(c.count) open invoice\(c.count == 1 ? "" : "s")").font(.system(size: Z(12))).foregroundStyle(p.muted)
                                }
                                Spacer(minLength: 8)
                                Text(Money.text(c.balanceCents, cents: true)).monospacedDigit().fontWeight(.semibold)
                                Image(systemName: "chevron.right").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted)
                            }
                            .padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                }
            }
            .frame(maxHeight: Z(320))
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
            }
        }
    }
}
