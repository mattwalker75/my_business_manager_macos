// The 1099-NEC file for the IRS's website, with the tax numbers and addresses it needs; and the mileage rates
// the person types in when the IRS names a year's.
import SwiftUI
import UniformTypeIdentifiers
import MyBusinessManagerCore

/// Making the year's 1099-NEC file: your own details, each payee's, and the file.
struct Ten99FileSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let year: Int

    /// whose details are being typed: nil = the list; "" = your own; a name = that payee's
    @State private var editing: String?
    @State private var form = TaxParty()
    @State private var payer: TaxParty
    @State private var recipients: [Ten99Recipient]
    @State private var ticked: Set<String>
    @State private var showAll = false
    @State private var problem: String?
    /// the columns of the IRS's own template for this year's forms, when the person chose one
    @State private var template: [String]?

    /// What the sheet shows is read before it is first drawn, so that it opens at its full size (a list filled
    /// in afterwards left the sheet the height of an empty one).
    init(files: ResourceStore, year: Int) {
        self.files = files
        self.year = year
        var wrong: String?
        var payer = TaxParty(), recipients: [Ten99Recipient] = []
        do { payer = try files.ten99Payer(); recipients = try files.ten99Recipients(year: year) } catch { wrong = "\(error)" }
        _payer = State(initialValue: payer)
        _recipients = State(initialValue: recipients)
        // to begin with: everyone at or above the line whose line can be written
        _ticked = State(initialValue: Set(recipients.filter { $0.payee.overThreshold && $0.isReady }.map(\.id)))
        _problem = State(initialValue: wrong)
        _template = State(initialValue: (try? files.ten99Template(year: year)) ?? nil)
    }

    var body: some View {
        SheetBox(title: editing == nil ? "1099-NEC file for the IRS, \(String(year))" : (editing == "" ? "Your own details" : "Details of \(editing ?? "")"), width: 680) {
            if editing == nil { list } else { partyForm }
        }
    }

    private func load() {
        do {
            payer = try files.ten99Payer()
            recipients = try files.ten99Recipients(year: year)
            ticked = ticked.filter { id in recipients.contains { $0.id == id && $0.isReady } }
            problem = nil
        } catch { problem = "\(error)" }
    }

    // MARK: the list

    private var payerProblems: [String] { Ten99File.problems(payer, payer: true) }
    private var shown: [Ten99Recipient] { showAll ? recipients : recipients.filter { $0.payee.overThreshold } }

    @ViewBuilder private var list: some View {
        Text("This makes the file the IRS's own website takes (IRIS, \"Upload CSV with Form Data\"), one line for each form. It needs your tax number and address and each payee's, from their W-9. Those are kept with this \(files.resource.type.noun)'s records in a private file: they are never searched, and the assistant can never read them.")
            .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        // your own details
        HStack(spacing: 10) {
            Image(systemName: payerProblems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(payerProblems.isEmpty ? p.positive : p.negative)
            VStack(alignment: .leading, spacing: 1) {
                Text("You, the payer: \(payer.isBusiness ? payer.businessName : [payer.first, payer.last].filter { !$0.isEmpty }.joined(separator: " "))").fontWeight(.semibold).lineLimit(1)
                Text(payerProblems.isEmpty ? "\(payer.tinType) \(payer.coveredTIN) · \(payer.city), \(payer.state.uppercased())" : "Still needed: \(payerProblems.joined(separator: ", "))")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Your Details…") { form = payer; editing = "" }.buttonStyle(.app)
        }
        .padding(10).background(p.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        // the payees
        if recipients.isEmpty {
            Text("Nobody was paid in \(String(year)) yet.").foregroundStyle(p.muted)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(shown) { r in row(r) }
                    if shown.isEmpty { Text("Nobody was paid enough in \(String(year)) to need a form.").foregroundStyle(p.muted).padding(.vertical, 10) }
                }
            }
            .frame(height: min(Z(300), CGFloat(max(1, shown.count)) * Z(56)))
            if recipients.contains(where: { !$0.payee.overThreshold }) {
                Button(showAll ? "Show only those at or above the line" : "Show everyone who was paid") { showAll.toggle() }.buttonStyle(.plain).foregroundStyle(p.accentText).font(.system(size: Z(12), weight: .semibold))
            }
        }
        Text("Box 1 of each form is everything the Ledger says was paid to that name in \(String(year)). Take a payee's tick off when they don't get a form (a corporation, or someone paid by card). Your accountant makes the final call.")
            .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        // which columns the file is written in
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: template == nil ? "tablecells" : "checkmark.seal.fill").foregroundStyle(template == nil ? p.muted : p.positive)
            Text(templateWords).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if template != nil { Button("Use the App's Own") { useTemplate(nil) }.buttonStyle(.appCompact) }
            Button("Use the IRS's Template…") { chooseTemplate() }.buttonStyle(.appCompact)
                .help("Choose the 1099-NEC template you downloaded from the IRS's website: the file is then written in exactly its columns")
        }
        .padding(10).background(p.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
        HStack {
            Text("\(ticked.count) form\(ticked.count == 1 ? "" : "s") ticked").foregroundStyle(p.muted)
            Spacer()
            Button("Close") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
            Button("Save the File…") { saveFile() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(ticked.isEmpty || !payerProblems.isEmpty)
        }
    }

    private func row(_ r: Ten99Recipient) -> some View {
        let on = ticked.contains(r.id)
        return HStack(spacing: 10) {
            Button { if on { ticked.remove(r.id) } else if r.isReady { ticked.insert(r.id) } } label: {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: Z(16))).foregroundStyle(on ? p.accent : p.muted)
            }
            .buttonStyle(.plain).disabled(!r.isReady).help(r.isReady ? "Make a form for \(r.payee.counterparty)" : "Their details are needed first")
            VStack(alignment: .leading, spacing: 1) {
                Text(r.payee.counterparty).fontWeight(.semibold).lineLimit(1)
                Text(r.isReady ? "\(r.details.tinType) \(r.details.coveredTIN) · \(r.details.city), \(r.details.state.uppercased())" : "Still needed: \(r.problems.joined(separator: ", "))")
                    .font(.system(size: Z(12))).foregroundStyle(r.isReady ? p.muted : p.negative).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(Money.text(r.payee.totalCents, cents: true)).monospacedDigit()
            Button("Details…") { form = r.details; editing = r.payee.counterparty }.buttonStyle(.appCompact)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    /// What is said about the columns: the app's own, or the template that was chosen and how it fits.
    private var templateWords: String {
        guard let template else {
            return "The file is written in the IRS's columns for \(String(Ten99File.guideYear)) forms, the newest it had published when this version was made. If the IRS's website gives you a template for \(String(year)) forms, choose it here and the file is written in exactly its columns."
        }
        let fit = Ten99File.fit(template)
        if fit.isTheSame { return "Using the IRS's template you chose: its \(template.count) columns are the ones the app writes." }
        var words = "Using the IRS's template you chose (\(template.count) columns): the file is written in its columns, in its order."
        if !fit.extra.isEmpty { words += " \(fit.extra.count == 1 ? "One column is" : "\(fit.extra.count) columns are") left empty because the app keeps nothing for \(fit.extra.count == 1 ? "it" : "them"): \(fit.extra.prefix(4).joined(separator: "; "))\(fit.extra.count > 4 ? "…" : ""). Fill \(fit.extra.count == 1 ? "it" : "them") in on the IRS's website if \(fit.extra.count == 1 ? "it applies" : "they apply") to you." }
        return words
    }

    private func chooseTemplate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.prompt = "Use This Template"
        panel.message = "Choose the 1099-NEC template from the IRS's website (IRIS), saved as a .csv file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard let bytes = try? Data(contentsOf: url) else { throw FileProblem("That file can't be read.") }
            useTemplate(try Ten99File.templateColumns(bytes))
        } catch { problem = "\(error)" }
    }

    private func useTemplate(_ columns: [String]?) {
        guard Confirm.ask(columns == nil ? "Go back to the app's own columns?" : "Use this template for \(String(year)) forms?",
                          message: columns == nil ? "The file is written in the IRS's columns for \(String(Ten99File.guideYear)) forms again." : "Its \(columns?.count ?? 0) column names are kept, and the file for \(String(year)) is written in them.", button: columns == nil ? "Use the App's Own" : "Use This Template") else { return }
        do { try files.setTen99Template(year: year, columns: columns); template = columns; problem = nil; model.saved(in: files.resource) } catch { problem = "\(error)" }
    }

    private func saveFile() {
        let chosen = recipients.filter { ticked.contains($0.id) }
        do {
            let data = try Ten99File.csv(year: year, payer: payer, recipients: chosen, template: template)
            if Files.save(data, as: files.ten99FileName(year: year)) {
                model.say("The file for the IRS was saved: \(chosen.count) form\(chosen.count == 1 ? "" : "s"). It holds tax numbers, so keep it somewhere safe and delete it once it is uploaded.")
                session.sheet = nil
            }
        } catch { problem = "\(error)" }
    }

    // MARK: one party's details

    private var forPayer: Bool { editing == "" }
    private var formProblems: [String] { Ten99File.problems(form, payer: forPayer) }

    @ViewBuilder private var partyForm: some View {
        Text(forPayer ? "As they are on your own tax papers. They start from the Info page (company, addresses, phone numbers) and are kept here once saved."
                      : "Copy these from the W-9 they gave you. A United States address only: someone abroad does not get this form.")
            .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        HStack(alignment: .top, spacing: 12) {
            Labeled("They are") {
                Switcher(choices: [(true, "A business"), (false, "A person")], choice: $form.isBusiness)
            }
            Labeled("Kind of tax number") {
                ChoiceMenu(choices: (forPayer ? ["EIN", "SSN"] : ["EIN", "SSN", "ITIN", "ATIN"]).map { (value: $0, label: Self.kindWords($0), depth: 0) }, selection: $form.tinType).frame(width: Z(230))
            }
            Labeled("Tax number") { TextField(form.tinType == "EIN" ? "12-3456789" : "123-45-6789", text: $form.tin).fieldBox().monospacedDigit() }
        }
        if form.isBusiness {
            Labeled("Name, as on the W-9") { TextField("Northside Design LLC", text: $form.businessName).fieldBox() }
            Labeled("Second name line (optional: a trade name)") { TextField("", text: $form.businessName2).fieldBox() }
        } else {
            HStack(alignment: .top, spacing: 12) {
                Labeled("First name") { TextField("", text: $form.first).fieldBox() }
                Labeled("Middle (optional)") { TextField("", text: $form.middle).fieldBox() }.frame(width: Z(140))
                Labeled("Last name") { TextField("", text: $form.last).fieldBox() }
            }
        }
        HStack(alignment: .top, spacing: 12) {
            Labeled("Street address") { TextField("120 Harbor Lane", text: $form.address1).fieldBox() }
            Labeled("Second line (optional)") { TextField("Suite 4", text: $form.address2).fieldBox() }.frame(width: Z(200))
        }
        HStack(alignment: .top, spacing: 12) {
            Labeled("City") { TextField("", text: $form.city).fieldBox() }
            Labeled("State") { TextField("TX", text: $form.state).fieldBox() }.frame(width: Z(80))
            Labeled("ZIP code") { TextField("", text: $form.zip).fieldBox().monospacedDigit() }.frame(width: Z(130))
            if forPayer { Labeled("Telephone (optional)") { TextField("", text: $form.phone).fieldBox().monospacedDigit() }.frame(width: Z(170)) }
        }
        if !form.isEmpty, !formProblems.isEmpty {
            Label("Still needed: \(formProblems.joined(separator: ", ")).", systemImage: "info.circle").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
        Text("The IRS's file takes plain letters and few marks: a full stop, a comma or an accent is left out when the file is written, and a letter like ø or ß is written the plain way (o, ss). What you type here is kept as you typed it.")
            .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
        HStack {
            Spacer()
            Button("Back") { editing = nil; problem = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
            Button("Save") { saveParty() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
        }
    }

    static func kindWords(_ kind: String) -> String {
        switch kind {
        case "EIN": return "EIN (a business's number)"
        case "SSN": return "SSN (Social Security)"
        case "ITIN": return "ITIN"
        default: return kind
        }
    }

    private func saveParty() {
        guard let who = editing else { return }
        guard Confirm.ask(forPayer ? "Save your details?" : "Save the details of \(who)?", message: "They are kept in this \(files.resource.type.noun)'s private file for 1099 forms.") else { return }
        do {
            if forPayer { try files.setTen99Payer(form) } else { try files.setTen99Details(form, for: who) }
            model.saved(in: files.resource)
            editing = nil
            load()
            // someone whose line can now be written, and who is at or above the line, is ticked
            if !forPayer, let r = recipients.first(where: { $0.id == who }), r.isReady, r.payee.overThreshold { ticked.insert(who) }
        } catch { problem = "\(error)" }
    }
}

/// The IRS's rate for a business mile: what the app has, and what the person added for a time it does not.
struct MileageRatesSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var own: [OwnMileageRate] = []
    @State private var from = ""
    @State private var to = ""
    @State private var cents = ""
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Mileage rates", width: 560) {
            Text("A trip in the mileage log with no rate typed gets the IRS's rate for its day. The IRS names each year's rate around the end of the year before, and sometimes changes it in the middle of a year. This version of the app has the rates through \(MonthGrid.words(MileageRates.knownThrough)). When a newer one is named, add it here: trips from then on use it, in every resource.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(MileageRates.builtIn.reversed()) { rate in line(rate, mine: false) }
                }
            }
            .frame(maxHeight: Z(130))
            Text("Added by you").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            if own.isEmpty { Text("None yet.").foregroundStyle(p.muted) }
            ForEach(own) { rate in line(rate, mine: true) }
            HStack(alignment: .bottom, spacing: 10) {
                Labeled("From") { DayField(day: $from) }
                Labeled("Through") { DayField(day: $to) }
                Labeled("Cents a mile") { TextField("72.5", text: $cents).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(110))
                Button("Add") { add() }.buttonStyle(.app).disabled(from.isEmpty || to.isEmpty || cents.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            Text("A rate you add goes before the app's own for the same days. Trips already in the log keep the rate they have.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            own = model.store?.ownMileageRates() ?? []
            // the next thing to add is most likely the year after the last one known
            if from.isEmpty, let next = Aging.day([MileageRates.knownThrough, own.last?.to ?? ""].max() ?? "", plus: 1) { from = next; to = "\(next.prefix(4))-12-31" }
        }
    }

    private func line(_ rate: OwnMileageRate, mine: Bool) -> some View {
        HStack(spacing: 10) {
            Text("\(MonthGrid.words(rate.from)) to \(MonthGrid.words(rate.to))").lineLimit(1)
            Spacer(minLength: 8)
            Text("\(LineItem.quantityText(rate.cents))¢ a mile").monospacedDigit().fontWeight(.semibold)
            if mine { IconButton(symbol: "trash", label: "Remove this rate") { remove(rate) } }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    private func add() {
        guard let store = model.store else { return }
        guard let value = Double(cents.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "¢", with: "")), value.isFinite else { problem = "Type the rate in cents a mile, like 72.5."; return }
        guard Confirm.ask("Add this rate?", message: "\(LineItem.quantityText(value))¢ a mile for trips from \(MonthGrid.words(from)) to \(MonthGrid.words(to)).", button: "Add") else { return }
        do {
            try store.addOwnMileageRate(from: from, to: to, cents: value)
            own = store.ownMileageRates()
            cents = ""; problem = nil
        } catch { problem = "\(error)" }
    }

    private func remove(_ rate: OwnMileageRate) {
        guard let store = model.store else { return }
        guard Confirm.ask("Remove this rate?", message: "Trips already in the log keep the rate they have.", button: "Remove", danger: true) else { return }
        do { try store.removeOwnMileageRate(from: rate.from, to: rate.to); own = store.ownMileageRates(); problem = nil } catch { problem = "\(error)" }
    }
}
