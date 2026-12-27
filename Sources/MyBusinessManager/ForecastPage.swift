// Forecast: where the balance is likely to stand over the next 30, 60 and 90 days, from what is known to be
// coming. The figures and their rules are in the core (Forecast.swift); this page shows them and lets a line
// be left out to see what happens without it.
import SwiftUI
import Charts
import MyBusinessManagerCore

struct ForecastPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @State private var forecast: Forecast?
    /// lines left out for now ("what if this one does not come"); never kept
    @State private var without: Set<String> = []

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Forecast", subtitle: "Where the balance is likely to stand over the next 90 days") {
                Button { saveCSV() } label: { Label("CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(forecast?.items.isEmpty != false)
                Button { everyday() } label: { Label("Everyday Money…", systemImage: "cart") }.buttonStyle(.app)
                    .help("Add a monthly figure for money in and out that has no entry anywhere")
            }
            ScrollView {
                VStack(spacing: 14) {
                    if let forecast {
                        figures(forecast)
                        chart(forecast)
                        if let day = forecast.firstDayBelowZero(without: without) {
                            Label("On \(Says.plainDay(day)) the balance would go below zero\(without.isEmpty ? "" : " (with the unticked lines left out)").", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
                        }
                        list(forecast)
                    }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .onAppear { reload() }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
        .onChange(of: model.day) { _, _ in reload() }
    }

    private func reload() {
        guard let files else { return }
        do {
            let made = try files.forecast(off: model.offPages(for: resource))
            forecast = made
            without = without.filter { id in made.items.contains { $0.id == id } }
        } catch { model.say("\(error)", isError: true) }
    }

    // MARK: the three figures

    private func figures(_ f: Forecast) -> some View {
        let windows = [30, 60, 90].map { f.window($0, without: without) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                Text(Money.text(f.startCents, cents: true)).font(.system(size: Z(15), weight: .bold)).monospacedDigit().foregroundStyle(f.startCents < 0 ? p.negative : p.text)
                Text("in the Ledger").font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer(minLength: 0)
                if !without.isEmpty { Button("Tick all \(without.count) again") { without = [] }.buttonStyle(.plain).foregroundStyle(p.accentText).font(.system(size: Z(12), weight: .semibold)) }
            }
            HStack(alignment: .top, spacing: compact ? 10 : 14) { ForEach(windows, id: \.days) { window($0) } }
        }
        .card(padding: 18)
    }

    private func window(_ w: ForecastWindow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("In \(w.days) days").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            Text(Money.text(w.endCents)).font(.system(size: Z(24), weight: .bold)).monospacedDigit().foregroundStyle(w.endCents < 0 ? p.negative : p.text).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 10) {
                Label(Money.text(w.inCents), systemImage: "arrow.down.left").foregroundStyle(p.positive)
                Label(Money.text(w.outCents), systemImage: "arrow.up.right").foregroundStyle(p.negative)
            }
            .font(.system(size: Z(12), weight: .semibold)).monospacedDigit()
            Text(w.lowCents < min(w.endCents, forecastStart) ? "Lowest \(Money.text(w.lowCents)) on \(Says.shortDay(w.lowDay))" : " ").font(.system(size: Z(12))).foregroundStyle(w.lowCents < 0 ? p.negative : p.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(p.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    private var forecastStart: Int { forecast?.startCents ?? 0 }

    // MARK: the line

    private func chart(_ f: Forecast) -> some View {
        let line = f.balances(without: without)
        let points: [(date: Date, dollars: Double)] = line.compactMap { point in Says.date(point.day).map { ($0, Double(point.cents) / 100) } }
        let low = points.map(\.dollars).min() ?? 0, high = points.map(\.dollars).max() ?? 0
        // the picture is drawn round the figures themselves (a line that barely moves at the top of a scale from
        // zero says nothing), with zero in it only when the balance comes near it
        let room = max((high - low) * 0.25, max(abs(high), abs(low)) * 0.02, 50)
        let floor = low < 0 || low - room < 0 ? min(0, low - room) : low - room, ceiling = high + room
        let marks: [Date] = [15, 30, 45, 60, 75].compactMap { Aging.day(f.today, plus: $0).flatMap(Says.date) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("The balance, day by day").font(.system(size: Z(15), weight: .bold))
            Chart {
                ForEach(points, id: \.date) { point in
                    AreaMark(x: .value("Day", point.date), yStart: .value("Floor", floor), yEnd: .value("Balance", point.dollars)).foregroundStyle(p.accent.opacity(0.10)).interpolationMethod(.stepEnd)
                    LineMark(x: .value("Day", point.date), y: .value("Balance", point.dollars)).foregroundStyle(p.accent).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.stepEnd)
                }
                // (only when zero is inside what is drawn: with the whole balance below zero the scale ends
                // under it, and the line was drawn above the chart, across its heading; second review, C10)
                if low < 0, floor <= 0, ceiling >= 0 { RuleMark(y: .value("Zero", 0)).foregroundStyle(p.negative.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            }
            .chartYScale(domain: floor...ceiling)
            .chartYAxis { AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(p.rule)
                AxisValueLabel { if let d = value.as(Double.self) { Text(Money.text(Int(d * 100))).font(.system(size: Z(10))).foregroundStyle(p.muted) } }
            } }
            .chartXAxis { AxisMarks(values: marks) { value in
                AxisGridLine().foregroundStyle(p.rule)
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: Z(10))).foregroundStyle(p.muted)
            } }
            .frame(height: Z(190))
            .accessibilityLabel("Line chart: the forecast balance for each of the next 90 days")
        }
        .card(padding: 18)
    }

    // MARK: what it counts

    private func list(_ f: Forecast) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("What is counted").font(.system(size: Z(15), weight: .bold))
                Spacer(minLength: 8)
                Text("Untick a line to see the forecast without it").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            if f.items.isEmpty && f.otherInCents == 0 && f.otherOutCents == 0 {
                EmptyHint(symbol: "calendar.badge.clock", title: "Nothing is known to be coming", detail: "Open invoices, unpaid bills, recurring templates and the Info page's recurring expenses show here as they are entered.").frame(height: Z(150))
            }
            ForEach(ForecastItem.Kind.allCases, id: \.self) { kind in
                let items = f.items.filter { $0.kind == kind }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            GroupLabel(kind.label)
                            Spacer(minLength: 8)
                            let sum = items.filter { !without.contains($0.id) }.reduce(0) { $0 + $1.cents }
                            Text(Money.text(sum, cents: true)).font(.system(size: Z(12), weight: .semibold)).monospacedDigit().foregroundStyle(sum < 0 ? p.negative : p.positive)
                        }
                        ForEach(items) { item in row(item) }
                    }
                }
            }
            if f.otherInCents > 0 || f.otherOutCents > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "cart").foregroundStyle(p.accentText)
                    Text("Everyday money, spread over each month: \(Money.text(f.otherInCents)) in, \(Money.text(f.otherOutCents)) out").fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Change…") { everyday() }.buttonStyle(.appCompact)
                }
                .padding(.top, 4)
            }
        }
        .card(padding: 18)
    }

    private func row(_ item: ForecastItem) -> some View {
        let on = !without.contains(item.id)
        return HStack(spacing: 10) {
            Button { if on { without.insert(item.id) } else { without.remove(item.id) } } label: {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: Z(15))).foregroundStyle(on ? p.accent : p.muted)
            }
            .buttonStyle(.plain).help(on ? "Leave this out of the forecast for now" : "Count this again")
            Text(Says.shortDay(item.day)).font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(64), alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title.isEmpty ? item.kind.label : item.title).lineLimit(1).foregroundStyle(on ? p.text : p.muted)
                if !item.detail.isEmpty { Text(item.detail).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Text(Money.text(item.cents, cents: true)).monospacedDigit().foregroundStyle(!on ? p.muted : (item.cents < 0 ? p.negative : p.positive)).strikethrough(!on)
            if let page = item.page, !model.offPages(for: resource).contains(page.rawValue) {
                IconButton(symbol: "arrow.right.circle", label: "Go to \(page.label(for: resource.type))") { session.go(page, errand: item.errand) }
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    private func everyday() {
        guard let files else { return }
        session.sheet = .panel(Panel(EverydaySheet(files: files) { reload(); model.saved(in: resource) }))
    }

    private func saveCSV() {
        guard let f = forecast else { return }
        let data = CSV.data(header: ["day", "what", "title", "detail", "amount", "counted"],
                            rows: f.items.map { [$0.day, $0.kind.label, $0.title, $0.detail, Cents.plain($0.cents), without.contains($0.id) ? "no" : "yes"] })
        if Files.save(data, as: "forecast-\(f.today).csv") { model.say("The forecast's list was saved") }
    }
}

/// The monthly figure for money that has no entry anywhere.
struct EverydaySheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let changed: () -> Void
    @State private var moneyIn = ""
    @State private var moneyOut = ""
    @State private var usual: Int?
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Everyday money", width: 520) {
            Text("The forecast counts what has an entry: invoices, bills, what recurs. Money that comes and goes with no entry ahead of time (card purchases, fuel, cash sales) can be added here as a figure for a month. It is spread evenly over the days. Leave out what the forecast already lists.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                Labeled("Other money in, a month ($)") { TextField("0", text: $moneyIn).fieldBox().multilineTextAlignment(.trailing) }
                Labeled("Other money out, a month ($)") { TextField("0", text: $moneyOut).fieldBox().multilineTextAlignment(.trailing) }
            }
            if let usual {
                HStack(spacing: 8) {
                    Text("The last three whole months averaged \(Money.text(usual)) a month out that no bill accounts for.").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                    Button("Use It") { moneyOut = Cents.plain(usual) }.buttonStyle(.appCompact)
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
            let kept = files.forecastOther()
            moneyIn = kept.inCents == 0 ? "" : Cents.plain(kept.inCents)
            moneyOut = kept.outCents == 0 ? "" : Cents.plain(kept.outCents)
            usual = files.usualEverydayOut()
        }
    }

    private func save() {
        func read(_ typed: String) -> Int? { typed.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : Cents.parse(typed) }
        guard let a = read(moneyIn), let b = read(moneyOut), a >= 0, b >= 0 else { problem = "Type each amount as a number, without a minus sign."; return }
        guard Confirm.ask("Save the everyday money?", message: "\(Money.text(a)) in and \(Money.text(b)) out a month are added to the forecast.") else { return }
        do { try files.setForecastOther(inCents: a, outCents: b); changed(); session.sheet = nil } catch { problem = "\(error)" }
    }
}
