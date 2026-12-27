// Reports and Budget additions of version 1.1.0: the year by tax line, the estimated-tax worksheet, and the
// budget month by month.
import SwiftUI
import MyBusinessManagerCore

private func money(_ cents: Int) -> String { Money.text(cents, cents: true) }

// MARK: tax lines

/// The year by line of the return.
struct TaxLinesCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    let set: () -> Void
    let save: () -> Void
    var body: some View {
        let unset = data.taxLines.first { $0.line == TaxForm.unset }
        ReportCard(title: "By tax line (\(data.taxForm.short))",
                   note: "Each category on the line of the return it belongs to, ready to hand to whoever prepares it. Check the lines against the year's own form.",
                   trailing: {
                       HStack(spacing: 6) {
                           Button { set() } label: { Label("Tax Lines…", systemImage: "slider.horizontal.3") }.buttonStyle(.appCompact).help("Choose the return, and the line each category goes on")
                           Button { save() } label: { Label("CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.appCompact).disabled(data.taxLines.isEmpty)
                       }
                   }) {
            if data.taxLines.isEmpty {
                Text("Nothing was recorded in \(String(data.year)) yet.").foregroundStyle(p.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(data.taxLines) { line in
                        HStack(spacing: 10) {
                            Text(line.line).fontWeight(.semibold).lineLimit(1).foregroundStyle(line.line == TaxForm.unset ? p.negative : p.text)
                            Spacer(minLength: 8)
                            Text(money(line.totalCents)).monospacedDigit().fontWeight(.semibold)
                        }
                        .padding(.top, 7).padding(.bottom, 2)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        ForEach(line.categories) { c in
                            HStack(spacing: 10) {
                                Text(c.name).foregroundStyle(p.muted).lineLimit(1).padding(.leading, 18)
                                Spacer(minLength: 8)
                                Text(money(c.totalCents)).monospacedDigit().foregroundStyle(p.muted)
                            }
                            .font(.system(size: Z(12))).padding(.bottom, 3)
                        }
                    }
                }
                if let unset {
                    Label("\(money(unset.totalCents)) is in categories with no tax line yet (\(unset.categories.map(\.name).joined(separator: ", "))). Use Tax Lines… to give each one its line.",
                          systemImage: "exclamationmark.triangle").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                }
            }
        }
    }
}

/// Choosing the return, and the line of it each Ledger category goes on.
struct TaxLinesSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let changed: () -> Void
    @State private var form: TaxForm = .scheduleC
    @State private var categories: [String] = []
    /// the lines as they are chosen in the sheet: nothing is written until Save the Tax Lines
    @State private var chosen: [String: String] = [:]
    /// the lines as they are kept
    @State private var kept: [String: String] = [:]
    @State private var suggested: [String: String] = [:]
    /// categories that are on transactions but not in the category list any more
    @State private var unlisted: Set<String> = []
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Tax lines", width: 760) {
            Text("Say which return the figures go onto, then which line of it each category belongs on. A line the app suggests is used until you choose another. This only sorts the report: nothing in the Ledger changes.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Labeled("The return") {
                ChoiceMenu(choices: TaxForm.allCases.map { (value: $0, label: $0.label, depth: 0) }, selection: Binding(get: { form }, set: { choose($0) })).frame(width: Z(420))
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(categories, id: \.self) { name in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(name).lineLimit(1)
                                if unlisted.contains(name) { Text("not in the category list any more").font(.system(size: Z(10))).foregroundStyle(p.muted).lineLimit(1) }
                            }
                            .frame(width: Z(220), alignment: .leading)
                            ChoiceMenu(choices: options(for: name), selection: Binding(get: { chosen[name] ?? "" }, set: { setLine(name, $0) }))
                            if chosen[name] == nil, suggested[name] != nil { Text("suggested").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.accentText).frame(width: Z(70), alignment: .leading) }
                            else { Color.clear.frame(width: Z(70), height: 1) }
                        }
                        .padding(.vertical, 5)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                }
            }
            .frame(height: Z(340))
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("Schedule C's lines carry their numbers; the other two returns are named by line, because their numbers move from year to year.").font(.system(size: Z(11))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if changedNames.isEmpty {
                    Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                    Button("Save the Tax Lines") { saveLines() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
                }
            }
        }
        .onAppear(perform: load)
    }

    /// The categories whose line in the sheet is not the one that is kept.
    private var changedNames: [String] { categories.filter { (chosen[$0] ?? "") != (kept[$0] ?? "") } }

    private func options(for name: String) -> [(value: String, label: String, depth: Int)] {
        let first = suggested[name].map { "Suggested: \($0)" } ?? "No tax line yet"
        var all = [(value: "", label: first, depth: 0)] + form.lines.map { (value: $0, label: $0, depth: 0) }
        // (a line kept from another return stays choosable, so that it is seen and can be changed)
        if let now = chosen[name], !form.lines.contains(now) { all.append((value: now, label: "\(now) (from another return)", depth: 0)) }
        return all
    }
    private func load() {
        form = files.taxForm()
        // (with the ones that are on transactions but were deleted from the list: they are in the report too)
        unlisted = Set((try? files.unlistedLedgerCategories()) ?? [])
        categories = ((try? files.categories(.ledger)) ?? []).map(\.name) + unlisted.sorted()
        let lines = try? files.taxLines()
        kept = lines?.set ?? [:]
        chosen = kept
        suggested = lines?.suggested ?? [:]
    }
    private func choose(_ new: TaxForm) {
        guard new != form else { return }
        if !changedNames.isEmpty { problem = "Save the lines you changed first (or Cancel), then choose another return."; return }
        guard Confirm.ask("Use \(new.short)?", message: "The lines to choose from become those of \(new.short). A line you chose for another return stays on its category until you change it.", button: "Use \(new.short)") else { return }
        do { try files.setTaxForm(new); load(); changed() } catch { problem = "\(error)" }
    }
    /// A line chosen from a menu is only chosen: each one was written the moment it was picked, without the
    /// question every save has (second review, B24). They are saved together, once, after a yes.
    private func setLine(_ category: String, _ line: String) {
        problem = nil
        chosen[category] = line.isEmpty ? nil : line
    }
    private func saveLines() {
        let names = changedNames
        guard !names.isEmpty else { return }
        guard Confirm.ask("Save the tax lines?", message: "\(names.count == 1 ? "\"\(names[0])\" gets" : "\(names.count) categories get") another line of the return. This only sorts the report: nothing in the Ledger changes.", button: "Save the Tax Lines") else { return }
        do {
            for name in names { try files.setTaxLine(category: name, line: chosen[name]) }
            problem = nil
        } catch { problem = "\(error)" }
        load()
        changed()
    }
}

// MARK: the estimated-tax worksheet

struct WorksheetSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let year: Int
    let changed: () -> Void
    @State private var sheet: TaxWorksheet?
    @State private var payments: [TaxPayment] = []
    @State private var status: FilingStatus = .single
    @State private var other = ""
    @State private var lastYear = ""
    @State private var selfEmployment = true
    @State private var paidOn = Clock.today()
    @State private var paid = ""
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Estimated tax for \(String(year))", width: 780) {
            Text("An estimate to set money aside by, worked out the way Form 1040-ES does it from this year's profit so far. It is not a return and not advice: state tax, credits and anything unusual are not in it. Confirm it with your CPA.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                Labeled("Filing as") { ChoiceMenu(choices: FilingStatus.allCases.map { (value: $0, label: $0.label, depth: 0) }, selection: $status).frame(width: Z(210)) }
                Labeled("Other taxable income this year ($)") { TextField("0", text: $other).fieldBox().multilineTextAlignment(.trailing) }
                    .help("The household's other income for the year (a spouse's wages, interest): it decides which bracket the profit falls into")
                Labeled("Last year's total tax ($)") { TextField("0", text: $lastYear).fieldBox().multilineTextAlignment(.trailing) }
                    .help("From last year's return. Paying this much over the year, in four parts, is enough to owe no penalty whatever this year brings")
            }
            HStack(spacing: 8) {
                Toggle("", isOn: $selfEmployment).toggleStyle(.switch).labelsHidden().controlSize(.small)
                Text("Self-employment tax applies (a sole owner or a partner: yes. An S corporation's profit: no).").font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer()
                Button("Work It Out") { save() }.buttonStyle(.appPrimary)
            }
            if let s = sheet {
                if !s.figures.note.isEmpty { Label(s.figures.note, systemImage: "exclamationmark.triangle").font(.system(size: Z(12))).foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
                VStack(spacing: 0) {
                    row("Profit so far (income less expenses and mileage, from the Ledger)", money(s.profitCents))
                    row("Self-employment tax (15.3% of 92.35% of the profit; Social Security part up to \(Money.text(s.figures.socialSecurityBase)))", money(s.selfEmploymentTaxCents))
                    row("Less half of it, before income tax", "−" + money(s.halfSelfEmploymentCents))
                    row("Less the business-income deduction (20%)\(s.deductionMayBeLimited ? ": income is above the point where this is limited, so the true figure may be lower" : "")", "−" + money(s.businessDeductionCents))
                    row("Income tax the profit adds (\(String(s.figures.bracketsYear)) brackets, standard deduction \(Money.text(s.figures.standardDeduction[s.inputs.status] ?? 0)))", money(s.incomeTaxCents))
                    row("Estimated for the year", money(s.totalCents), strong: true)
                    row("Paid so far", money(s.paidCents))
                    row("Still to pay", money(s.stillToPayCents), strong: true)
                }
                Flow(spacing: 10) {
                    ForEach(Array(s.quarters.enumerated()), id: \.offset) { i, q in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Payment \(i + 1)").fontWeight(.bold)
                            Text("due \(Says.shortDay(q.due))").font(.system(size: Z(12))).foregroundStyle(p.muted)
                            Text(money(q.amountCents)).monospacedDigit()
                            if s.safeHarbourQuarterCents > 0 { Text("or \(money(s.safeHarbourQuarterCents)) by last year's tax").font(.system(size: Z(11))).foregroundStyle(p.muted) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8).frame(width: Z(172), alignment: .leading)
                        .background(p.dark ? Color.white.opacity(0.06) : Color(20, 33, 58, 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                Text("A due date that falls on a holiday moves to the next working day. Those with last year's income above $150,000 need 110% of last year's tax for the second figure.")
                    .font(.system(size: Z(11))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Payments made for \(String(year))").font(.system(size: Z(13), weight: .bold))
                ForEach(payments) { payment in
                    HStack(spacing: 10) {
                        Text(Says.shortDay(payment.paidOn)).frame(width: Z(110), alignment: .leading)
                        Text(payment.notes ?? "").foregroundStyle(p.muted).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(money(payment.amountCents)).monospacedDigit()
                        IconButton(symbol: "trash", label: "Delete the payment of \(Says.shortDay(payment.paidOn))", danger: true) { delete(payment) }
                    }
                }
                HStack(alignment: .bottom, spacing: 10) {
                    Labeled("Paid on") { DayField(day: $paidOn) }
                    Labeled("Amount ($)") { TextField("0.00", text: $paid).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(140))
                    Button { addPayment() } label: { Label("Record the Payment", systemImage: "plus") }.buttonStyle(.app).disabled(paid.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                }
                Text("This only keeps count here. It writes nothing into the Ledger: a tax payment made from the business account is added there like any other transaction.")
                    .font(.system(size: Z(11))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(p.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.cancelAction)
            }
        }
        .onAppear {
            let typed = files.worksheetInputs(year: year)
            status = typed.status
            other = typed.otherIncomeCents == 0 ? "" : Cents.plain(typed.otherIncomeCents)
            lastYear = typed.lastYearTaxCents == 0 ? "" : Cents.plain(typed.lastYearTaxCents)
            selfEmployment = typed.selfEmployment        // (with nothing typed yet it follows the return chosen: `worksheetInputs`)
            reload()
        }
    }

    private func row(_ label: String, _ value: String, strong: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).fontWeight(strong ? .bold : .regular).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().fontWeight(strong ? .bold : .regular).foregroundStyle(strong ? p.accentText : p.text)
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    private func reload() {
        sheet = try? files.taxWorksheet(year: year)
        payments = (try? files.taxPayments(year: year)) ?? []
    }
    /// The amounts as typed; nil (with the reason shown) when one can't be read.
    private func inputs() -> TaxWorksheetInputs? {
        var typed = TaxWorksheetInputs()
        typed.status = status
        typed.selfEmployment = selfEmployment
        for (text, set) in [(other, { (c: Int) in typed.otherIncomeCents = c }), (lastYear, { (c: Int) in typed.lastYearTaxCents = c })] {
            let t = text.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { set(0); continue }
            guard let cents = Cents.parse(t), cents >= 0 else { problem = "Type the amounts as plain numbers, like 85,000."; return nil }
            set(cents)
        }
        return typed
    }
    private func save() {
        problem = nil
        guard let typed = inputs() else { return }
        // Work It Out keeps the figures typed (Reports, the Forecast and the Check-up go by them), so it asks
        // first when that would change what is kept; with the same figures as before there is nothing to
        // save and nothing to ask (second review, B24).
        if typed != files.worksheetInputs(year: year) || !files.reportHasWorksheet(year: year) {
            guard Confirm.ask("Work it out with these figures?", message: "They are kept for the worksheet of \(String(year)). Reports, the Forecast and the Check-up go by them from now on.", button: "Work It Out") else { return }
            do { try files.setWorksheetInputs(typed, year: year) } catch { problem = "\(error)"; return }
        }
        reload()
        changed()
    }
    private func addPayment() {
        problem = nil
        guard let cents = Cents.parse(paid), cents > 0 else { problem = "Type the amount paid as a number above zero."; return }
        guard Confirm.ask("Record this payment?", message: "\(money(cents)) paid on \(Says.shortDay(paidOn)) towards \(String(year))'s estimated tax.", button: "Record") else { return }
        do { try files.addTaxPayment(year: year, paidOn: paidOn, amount: cents); paid = ""; reload(); changed() } catch { problem = "\(error)" }
    }
    private func delete(_ payment: TaxPayment) {
        guard Confirm.ask("Delete this payment?", message: "\(money(payment.amountCents)) on \(Says.shortDay(payment.paidOn)) is taken out of the count.", button: "Delete", danger: true) else { return }
        do { try files.deleteTaxPayment(id: payment.id); reload(); changed() } catch { problem = "\(error)" }
    }
}

// MARK: the budget month by month

struct BudgetMonthsCard: View {
    @Environment(\.palette) private var p
    let data: ReportsData
    static let labels = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    var body: some View {
        ReportCard(title: "Month by month", note: "What each budget line took in each month of \(String(data.year)), against a twelfth of its plan. A month above its twelfth is marked.") {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text("LINE").frame(width: Z(190), alignment: .leading)
                        Text("A MONTH").frame(width: Z(84), alignment: .trailing)
                        ForEach(0..<12, id: \.self) { m in Text(BudgetMonthsCard.labels[m]).frame(width: Z(64), alignment: .trailing) }
                        Text("YEAR").frame(width: Z(96), alignment: .trailing)
                    }
                    .font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).padding(.vertical, 4)
                    ForEach(data.budgetMonths) { line in
                        HStack(spacing: 0) {
                            Text(line.category ?? (line.moneyOut ? "All expenses" : "All income")).lineLimit(1).frame(width: Z(190), alignment: .leading)
                            Text(Money.text(line.monthlyCents)).foregroundStyle(p.muted).frame(width: Z(84), alignment: .trailing)
                            ForEach(0..<12, id: \.self) { m in
                                let spent = line.actual[m], over = line.moneyOut && line.monthlyCents > 0 && spent > line.monthlyCents
                                Text(spent == 0 ? "–" : Money.text(spent)).fontWeight(over ? .semibold : .regular)
                                    .foregroundStyle(spent == 0 ? p.muted.opacity(0.6) : (over ? p.negative : p.text)).frame(width: Z(64), alignment: .trailing)
                            }
                            Text(Money.text(line.totalCents)).fontWeight(.semibold).frame(width: Z(96), alignment: .trailing)
                        }
                        .font(.system(size: Z(12))).monospacedDigit().padding(.vertical, 6)
                        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    }
                }
            }
        }
    }
}
