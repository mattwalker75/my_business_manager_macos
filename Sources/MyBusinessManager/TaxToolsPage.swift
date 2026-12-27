// Tax Tools: the depreciation schedule, the home-office worksheet and the sales tax charged on invoices. The
// figures and their rules are in the core (TaxTools.swift). Worksheets to take to an accountant, and the page
// says so on each.
import SwiftUI
import MyBusinessManagerCore

struct TaxToolsPage: View {
    enum Tab: Hashable { case depreciation, homeOffice, salesTax }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var tab = Tab.depreciation
    @State private var year = Int(Clock.today().prefix(4)) ?? 2026
    @State private var years: [Int] = []
    @State private var assets: [AssetLine] = []
    @State private var salesTax: SalesTax?
    @State private var categories: [String] = []
    // the home-office form
    @State private var home = HomeOfficeInputs()
    @State private var typed: [String: String] = [:]
    @State private var savedHome = HomeOfficeInputs()
    @State private var goingBack = false

    private var files: ResourceStore? { model.files(of: resource) }
    private var off: Set<String> { model.offPages(for: resource) }
    private var hasAssets: Bool { InfoRegistry.section("assets", for: resource.type) != nil }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Tax Tools", subtitle: "Worksheets to take to your accountant") {
                switch tab {
                case .depreciation:
                    Button { saveDepreciationCSV() } label: { Label("CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(assets.isEmpty)
                    if hasAssets, !off.contains(Page.businessInfo.rawValue), !off.contains("bigroup:\(InfoRegistry.section("assets", for: resource.type)?.groupKey ?? "")") {
                        Button { session.go(.businessInfo, errand: "section|assets") } label: { Label("Asset Register", systemImage: "shippingbox") }.buttonStyle(.app)
                            .help("Add or change the things themselves on the Info page")
                    }
                case .homeOffice:
                    Button("Save") { saveHome() }.buttonStyle(.appPrimary).disabled(current == savedHome)
                case .salesTax:
                    Button { saveSalesTaxCSV() } label: { Label("CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(salesTax == nil)
                }
            }
            HStack(spacing: 12) {
                Switcher(choices: [(Tab.depreciation, "Depreciation"), (Tab.homeOffice, "Home office"), (Tab.salesTax, "Sales tax")], choice: $tab)
                ChoiceMenu(choices: years.map { (value: $0, label: String($0), depth: 0) }, selection: $year).frame(width: Z(110))
                Spacer(minLength: 0)
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 14) {
                    switch tab {
                    case .depreciation: depreciation
                    case .homeOffice: homeOffice
                    case .salesTax: if let salesTax { sales(salesTax) }
                    }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear {
            let txns = (try? files?.transactions()) ?? []
            let now = Int(Clock.today().prefix(4)) ?? year
            var offered = Set(Reports.years(txns))
            offered.insert(now); offered.insert(now - 1)
            years = offered.sorted(by: >)
            // "home", "sales", "depreciation", each perhaps with the year it is about ("home|2026": the tax
            // paperwork's Show opened this page on Depreciation for today's year whatever the line was)
            let asked = (session.errand ?? "").split(separator: "|").map(String.init)
            if let first = asked.first, let wanted: Tab = ["home": .homeOffice, "sales": .salesTax, "depreciation": .depreciation][first] {
                tab = wanted
                if asked.count > 1, let of = Int(asked[1]), (1990...2999).contains(of) {
                    if !years.contains(of) { years = (years + [of]).sorted(by: >) }
                    year = of
                }
                session.errand = nil
            }
            reload()
            // figures typed into the home-office form and not saved are asked about before the window shows something else
            session.unsaved = { current != savedHome }
            session.mayLeave = {
                current == savedHome || Confirm.ask("Leave without saving the home-office figures?", message: "What you typed for \(String(year)) has not been saved.", button: "Leave", danger: true)
            }
        }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: year) { old, _ in
            // figures typed for the year being left are asked about, not dropped
            if goingBack { goingBack = false; return }
            if current != savedHome, !Confirm.ask("Leave the home-office figures for \(String(old)) unsaved?", message: "What you typed has not been saved.", button: "Leave", danger: true) { goingBack = true; year = old; return }
            reload(home: true)
        }
        .onChange(of: tab) { _, _ in reload() }
        // (no clearing of the guard when this page goes: the window clears it on every way out, and clearing it here
        // could take away the guard the NEXT page had just set, if that page appeared first)
    }

    private func reload(home loadHome: Bool = false) {
        guard let files else { return }
        do {
            assets = try files.assetLines()
            salesTax = try files.salesTax(year: year)
            categories = ((try? files.categories(.ledger, writing: false)) ?? []).filter(\.enabled).map(\.name)
            // the form is only filled in afresh when nothing typed would be lost
            if loadHome || typed.isEmpty || current == savedHome {
                savedHome = files.homeOfficeInputs(year: year)
                home = savedHome
                typed = TaxToolsPage.text(of: savedHome)
            }
        } catch { model.say("\(error)", isError: true) }
    }

    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files); model.saved(in: resource) } catch { model.say("\(error)", isError: true) }
        reload()
    }

    private func money(_ cents: Int) -> String { Money.text(cents, cents: true) }

    // MARK: depreciation

    @ViewBuilder private var depreciation: some View {
        let total = assets.reduce(0) { $0 + $1.deduction(in: year) }
        let unset = assets.filter { $0.method == .notChosen }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Depreciation for \(String(year))").font(.system(size: Z(15), weight: .bold))
                    Text("What the things in the asset register write off this year.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(money(total)).font(.system(size: Z(22), weight: .bold)).monospacedDigit()
                    Text("to write off in \(String(year))").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
            }
            if !hasAssets {
                Text("A \(resource.type.noun) has no asset register.").foregroundStyle(p.muted)
            } else if assets.isEmpty {
                EmptyHint(symbol: "shippingbox", title: "The asset register is empty", detail: "Add what the business bought to keep under Asset Register, with its date and cost.").frame(height: Z(150))
            } else {
                if !unset.isEmpty {
                    Label("\(unset.count == 1 ? "\"\(unset[0].name)\" has" : "\(unset.count) things have") no way of writing off chosen yet, so \(unset.count == 1 ? "it writes" : "they write") nothing off. Use Set… on each.", systemImage: "exclamationmark.triangle")
                        .font(.system(size: Z(12))).foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text("WHAT").frame(maxWidth: .infinity, alignment: .leading)
                        Text("COST").frame(width: Z(96), alignment: .trailing)
                        Text("BEFORE").frame(width: Z(96), alignment: .trailing)
                        Text(String(year)).frame(width: Z(96), alignment: .trailing)
                        Text("LEFT").frame(width: Z(96), alignment: .trailing)
                        Color.clear.frame(width: Z(56), height: 1)
                    }
                    .font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).padding(.bottom, 5)
                    ForEach(assets) { asset in assetRow(asset) }
                }
            }
            Text("The tables count half a year in the first year, whatever month it was bought in. A thing sold or scrapped gets half of that year's amount, and nothing at all if it went in the year it was bought. A lot bought in the last three months of a year, the yearly limits on a car, and whether Section 179 may be used at all are for your accountant: take this schedule along.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 18)
    }

    private func assetRow(_ a: AssetLine) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(a.name).fontWeight(.semibold).lineLimit(1)
                Text(assetWords(a)).font(.system(size: Z(12))).foregroundStyle(a.problem != nil ? p.negative : p.muted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(money(a.costCents)).frame(width: Z(96), alignment: .trailing)
            Text(money(a.writtenOff(through: year - 1))).frame(width: Z(96), alignment: .trailing).foregroundStyle(p.muted)
            Text(money(a.deduction(in: year))).frame(width: Z(96), alignment: .trailing).fontWeight(.semibold)
            Text(money(a.remaining(after: year))).frame(width: Z(96), alignment: .trailing).foregroundStyle(p.muted)
            Button("Set…") { setAsset(a) }.buttonStyle(.appCompact).frame(width: Z(56))
        }
        .monospacedDigit()
        .padding(.vertical, 7)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    private func assetWords(_ a: AssetLine) -> String {
        var parts = [a.placed.map { "Bought \(Says.plainDay($0))" } ?? "No purchase date", a.method.short]
        if a.businessUse < 100 { parts.append("\(LineItem.quantityText(a.businessUse))% business use") }
        if let gone = a.disposedOn { parts.append("gone \(Says.plainDay(gone))") }
        if let problem = a.problem, a.method != .notChosen { parts.append(problem) }
        return parts.joined(separator: " · ")
    }

    private func setAsset(_ asset: AssetLine) {
        guard let files else { return }
        session.sheet = .panel(Panel(AssetSheet(files: files, asset: asset) { model.saved(in: resource); reload() }))
    }

    private func saveDepreciationCSV() {
        guard let files else { return }
        do { if Files.save(try files.depreciationCSV(year: year), as: "depreciation-\(year).csv") { model.say("The depreciation schedule was saved") } } catch { model.say("\(error)", isError: true) }
    }

    // MARK: home office

    private static let costs: [(key: String, label: String)] = [("rent", "Rent"), ("mortgage_interest", "Mortgage interest"), ("property_tax", "Property tax"),
                                                                 ("insurance", "Home insurance"), ("utilities", "Utilities"), ("repairs", "Repairs and upkeep"), ("other", "Other costs of the home")]

    static func text(of inputs: HomeOfficeInputs) -> [String: String] {
        func number(_ d: Double) -> String { d == 0 ? "" : LineItem.quantityText(d) }
        func money(_ c: Int) -> String { c == 0 ? "" : Cents.plain(c) }
        return ["office": number(inputs.officeSqFt), "home": number(inputs.homeSqFt), "months": String(inputs.months), "rent": money(inputs.rentCents),
                "mortgage_interest": money(inputs.mortgageInterestCents), "property_tax": money(inputs.propertyTaxCents), "insurance": money(inputs.insuranceCents),
                "utilities": money(inputs.utilitiesCents), "repairs": money(inputs.repairsCents), "other": money(inputs.otherCents)]
    }

    /// What the boxes hold now, as figures (a box that can't be read counts as nothing).
    private var current: HomeOfficeInputs {
        var out = HomeOfficeInputs()
        // (a figure that is not a number, or beyond anything a building is, counts as nothing: twenty digits here stopped the app on Save)
        func number(_ key: String) -> Double {
            guard let d = Double((typed[key] ?? "").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)), d.isFinite, d >= 0 else { return 0 }
            return min(d, 10_000_000)
        }
        func cents(_ key: String) -> Int { max(0, Cents.parse(typed[key] ?? "") ?? 0) }
        out.officeSqFt = number("office"); out.homeSqFt = number("home")
        out.months = min(12, max(0, Int((typed["months"] ?? "12").trimmingCharacters(in: .whitespaces)) ?? 12))
        out.rentCents = cents("rent"); out.mortgageInterestCents = cents("mortgage_interest"); out.propertyTaxCents = cents("property_tax")
        out.insuranceCents = cents("insurance"); out.utilitiesCents = cents("utilities"); out.repairsCents = cents("repairs"); out.otherCents = cents("other")
        return out
    }

    /// The first box that holds something which can't be read, in words; nil when every filled box is a
    /// figure. `current` counts such a box as nothing so that the page can go on showing its sums, but Save
    /// must not: "14,400/yr" was saved as 0 and "6 mo" as 12 months without a word (second review, C11).
    private var homeProblem: String? {
        func filled(_ key: String) -> String? { let t = (typed[key] ?? "").trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : t }
        for (key, label) in [("office", "The office"), ("home", "The whole home")] {
            guard let t = filled(key) else { continue }
            guard let d = Double(t.replacingOccurrences(of: ",", with: "")), d.isFinite, d >= 0, d <= 10_000_000 else { return "\(label): type the square feet as a number, like 150. \"\(t)\" can't be read." }
        }
        if let t = filled("months") {
            guard let m = Int(t), (0...12).contains(m) else { return "Months used this year: type a whole number from 0 to 12. \"\(t)\" can't be read." }
        }
        for cost in TaxToolsPage.costs {
            guard let t = filled(cost.key) else { continue }
            guard let c = Cents.parse(t), c >= 0 else { return "\(cost.label): type the amount as a number, like 14,400.00. \"\(t)\" can't be read." }
        }
        return nil
    }

    private func box(_ key: String, _ hint: String = "0") -> some View {
        TextField(hint, text: Binding(get: { typed[key] ?? "" }, set: { typed[key] = $0 })).fieldBox().multilineTextAlignment(.trailing)
    }

    @ViewBuilder private var homeOffice: some View {
        let worked = HomeOffice.work(current)
        VStack(alignment: .leading, spacing: 12) {
            Text("Home office for \(String(year))").font(.system(size: Z(15), weight: .bold))
            Text("For a part of a home used only and regularly for the business. Type the sizes and the year's costs of the whole home; the page works out both ways the IRS allows.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                Labeled("The office (square feet)") { box("office") }
                Labeled("The whole home (square feet)") { box("home") }
                Labeled("Months used this year") { box("months", "12") }.frame(width: Z(170))
            }
            Text("The year's costs of the whole home").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 10) {
                ForEach(TaxToolsPage.costs, id: \.key) { cost in Labeled("\(cost.label) ($)") { box(cost.key) } }
            }
            if let homeProblem { Label(homeProblem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
        }
        .card(padding: 18)
        HStack(alignment: .top, spacing: 14) {
            way("The simple way", "$5 for each square foot of the office, 300 square feet at most\(current.months < 12 ? ", for \(current.months) of 12 months" : "").", worked.simplifiedCents, larger: worked.isFilledIn && worked.simplifiedIsLarger)
            way("The office's share of the costs", worked.share > 0 ? "\(LineItem.quantityText((worked.share * 1000).rounded() / 10))% of \(money(current.expensesCents))\(current.months < 12 ? ", for \(current.months) of 12 months" : "")." : "Type both sizes to see the office's share.", worked.regularCents,
                larger: worked.isFilledIn && !worked.simplifiedIsLarger)
        }
        .fixedSize(horizontal: false, vertical: true)
        Text("Not counted here: depreciation of the home itself, which the second way also allows and which has tax to pay back when the home is sold. The deduction can't be more than the business earned in the year. It is for a sole owner or a partner; an S corporation pays its owner back through an expense plan instead. Take both figures to your accountant.")
            .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
    }

    private func way(_ title: String, _ how: String, _ cents: Int, larger: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: Z(13), weight: .bold))
                if larger { Chip(text: "The larger") }
            }
            Text(money(cents)).font(.system(size: Z(24), weight: .bold)).monospacedDigit()
            Text(how).font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .card(padding: 18)
    }

    private func saveHome() {
        if let homeProblem { model.say(homeProblem + " Nothing was saved.", isError: true); return }
        let inputs = current
        guard Confirm.ask("Save the home-office figures for \(String(year))?") else { return }
        guard let files else { return }
        do {
            try files.setHomeOfficeInputs(inputs, year: year)
            savedHome = inputs
            typed = TaxToolsPage.text(of: inputs)
            model.saved(in: resource)
            model.say("The home-office figures for \(String(year)) were saved")
        } catch { model.say("\(error)", isError: true) }
    }

    // MARK: sales tax

    @ViewBuilder private func sales(_ tax: SalesTax) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sales tax for \(String(year))").font(.system(size: Z(15), weight: .bold))
                Spacer(minLength: 8)
            }
            Flow(spacing: 28) {
                figure("Charged on invoices in \(String(year))", money(tax.chargedCents))
                figure("Sent to the state in \(String(year))", tax.category == nil ? "—" : money(tax.paidOverCents))
                figure("Held for the state now", tax.category == nil ? "—" : money(tax.heldCents), warn: tax.heldCents > 0)
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("You file") {
                    ChoiceMenu(choices: SalesTaxEvery.allCases.map { (value: $0, label: $0.label, depth: 0) },
                               selection: Binding(get: { tax.every }, set: { every in
                                   guard every != tax.every, Confirm.ask("File sales tax \(every.label.lowercased())?", message: "The year is then cut into those stretches. What was marked as filed stays marked under its own stretch.", button: "Change") else { return }
                                   change { try $0.setSalesTax(every: every, category: tax.category) }
                               })).frame(width: Z(190))
                }
                Labeled("Payments to the state are in the Ledger under") {
                    ChoiceMenu(choices: [(value: String?.none, label: "Not chosen", depth: 0)] + categories.map { (value: String?.some($0), label: $0, depth: 0) },
                               selection: Binding(get: { tax.category }, set: { category in
                                   guard category != tax.category, Confirm.ask(category.map { "Count \"\($0)\" as payments to the state?" } ?? "Choose no category?", message: "This only tells the page which Ledger category holds what you sent on. Nothing in the Ledger changes.", button: "Change") else { return }
                                   change { try $0.setSalesTax(every: tax.every, category: category) }
                               })).frame(width: Z(260))
                }
                Spacer(minLength: 0)
            }
            if tax.category == nil {
                Label("Choose the Ledger category you record payments to the state under (add one such as \"Sales tax\" in Settings if there is none). Until then the page can't say what was sent on.", systemImage: "info.circle")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 18)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("PERIOD").frame(maxWidth: .infinity, alignment: .leading)
                Text("INVOICES").frame(width: Z(80), alignment: .trailing)
                Text("TAXABLE SALES").frame(width: Z(120), alignment: .trailing)
                Text("TAX CHARGED").frame(width: Z(110), alignment: .trailing)
                Text("RETURN").frame(width: Z(190), alignment: .trailing)
            }
            .font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).padding(.bottom, 5)
            ForEach(tax.periods) { period in
                HStack(spacing: 10) {
                    Text(period.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(String(period.invoiceCount)).frame(width: Z(80), alignment: .trailing).foregroundStyle(p.muted)
                    Text(money(period.taxableSalesCents)).frame(width: Z(120), alignment: .trailing)
                    Text(money(period.taxCents)).frame(width: Z(110), alignment: .trailing).fontWeight(.semibold)
                    HStack(spacing: 6) {
                        if let filed = period.filedOn {
                            Text("Filed \(Says.shortDay(filed))").font(.system(size: Z(12))).foregroundStyle(p.positive)
                            Button("Not Filed") { if Confirm.ask("Mark \(period.name) as not filed?", button: "Not Filed") { change { try $0.markSalesTaxFiled(period: period.key, on: nil) } } }.buttonStyle(.appCompact)
                        } else if period.to < Clock.today() || period.taxCents != 0 {
                            Button("Mark Filed") { if Confirm.ask("Mark the return for \(period.name) as filed today?", button: "Mark Filed") { change { try $0.markSalesTaxFiled(period: period.key, on: Clock.today()) } } }.buttonStyle(.appCompact)
                        }
                    }
                    .frame(width: Z(190), alignment: .trailing)
                }
                .monospacedDigit().padding(.vertical, 7)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
        }
        .card(padding: 18)
        if tax.category != nil {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sent to the state in \(String(year))").font(.system(size: Z(15), weight: .bold)).padding(.bottom, 6)
                if tax.payments.isEmpty { Text("No payment in the Ledger under \"\(tax.category ?? "")\" this year.").foregroundStyle(p.muted) }
                ForEach(tax.payments) { payment in
                    HStack(spacing: 10) {
                        Text(Says.plainDay(payment.date)).foregroundStyle(p.muted).frame(width: Z(110), alignment: .leading)
                        Text(payment.counterparty).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(money(-payment.amountCents)).monospacedDigit()
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                }
            }
            .card(padding: 18)
        }
        Text("The page adds up the tax your invoices say they charged, by the day each is dated; a draft, an estimate and a void invoice charge nothing. It does not work the tax out or know your state's rates and dates. \"Held for the state\" is everything ever charged less everything ever recorded as sent.")
            .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
    }

    private func figure(_ label: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            Text(value).font(.system(size: Z(20), weight: .bold)).monospacedDigit().foregroundStyle(warn ? p.accentText : p.text)
        }
    }

    private func saveSalesTaxCSV() {
        guard let files else { return }
        do { if Files.save(try files.salesTaxCSV(year: year), as: "sales-tax-\(year).csv") { model.say("The sales tax table was saved") } } catch { model.say("\(error)", isError: true) }
    }
}

/// How one asset is written off.
struct AssetSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let asset: AssetLine
    let changed: () -> Void
    @State private var method = DepreciationMethod.notChosen
    @State private var use = "100"
    @State private var gone = ""
    @State private var problem: String?

    private var preview: AssetLine {
        var a = asset
        a.method = method
        a.businessUse = min(100, max(0, Double(use.trimmingCharacters(in: .whitespaces)) ?? 100))
        a.disposedOn = gone.isEmpty ? nil : gone
        return a
    }

    var body: some View {
        SheetBox(title: "Writing off \(asset.name)", width: 560) {
            Text("\(asset.placed.map { "Bought \(Says.plainDay($0))" } ?? "No purchase date") for \(Money.text(asset.costCents, cents: true)). Its name, date and cost are changed in the asset register of the Info page.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Labeled("Written off") { ChoiceMenu(choices: DepreciationMethod.choices.map { (value: $0, label: $0.label, depth: 0) }, selection: $method) }
            if method == .notChosen, let guess = DepreciationMethod.suggested(for: asset.typedClass) {
                HStack(spacing: 8) {
                    Text("Its class on the Info page says \"\(asset.typedClass)\": that is usually \"\(guess.short)\".").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                    Button("Use It") { method = guess }.buttonStyle(.appCompact)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Business use (%)") { TextField("100", text: $use).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(150))
                Labeled("Sold, scrapped or taken out on (optional)") { DayField(day: $gone, optional: true) }
            }
            let line = preview
            if let wrong = line.problem, method != .notChosen {
                Label("Nothing can be worked out yet: \(wrong).", systemImage: "exclamationmark.triangle").font(.system(size: Z(12))).foregroundStyle(p.negative)
            } else if !line.schedule.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Year by year").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    Flow(spacing: 6) { ForEach(line.schedule, id: \.year) { entry in Chip(text: "\(String(entry.year)): \(Money.text(entry.cents))") } }
                }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            method = asset.method
            use = LineItem.quantityText(asset.businessUse)
            gone = asset.disposedOn ?? ""
        }
    }

    private func save() {
        guard let share = Double(use.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")), (0...100).contains(share) else { problem = "Business use is a number from 0 to 100."; return }
        guard Confirm.ask("Save changes?", message: "\(asset.name) is written off as: \(method.label).") else { return }
        do { try files.setDepreciation(assetID: asset.id, method: method, businessUse: share, disposedOn: gone.isEmpty ? nil : gone); changed(); session.sheet = nil } catch { problem = "\(error)" }
    }
}
