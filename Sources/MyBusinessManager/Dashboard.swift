// The Dashboard: the year's net income, income against expenses by month, what is due soon, shortcuts, and what
// was changed last. While a resource has no money recorded yet, a "Getting started" card leads to the first steps.
import SwiftUI
import Charts
import MyBusinessManagerCore

struct DashboardPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var startedHidden = false

    var body: some View {
        let data = model.dashboard(for: session.active)
        VStack(spacing: 0) {
            PageHeader(title: "Dashboard", subtitle: DashboardPage.today()) {
                if model.settings.ai.enabled, session.active != nil {
                    Button { session.openAssistant() } label: { Label("Ask the Assistant", systemImage: "sparkles") }.buttonStyle(.appPrimary)
                        .help("Ask the AI assistant about \(session.active?.name ?? "this resource")")
                }
            }
            ScrollView {
                VStack(spacing: 16) {
                    if !data.hasMoney, !startedHidden { GettingStarted { startedHidden = true } }
                    HStack(alignment: .top, spacing: 16) {
                        NetIncomeCard(data: data).frame(width: Z(310))
                        MonthsCard(data: data)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 16) {
                        DuesCard(data: data)
                        VStack(spacing: 16) {
                            QuickActions()
                            RecentCard(data: data)
                        }
                        .frame(width: Z(340))
                    }
                }
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
        .id(session.active?.id)
    }

    static func today() -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: Clock.now())
    }
}

private struct CardTitle: View {
    @Environment(\.palette) private var p
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.muted) }
}

private struct NetIncomeCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let data: DashboardData
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Net income · \(String(data.year))")
            Text(Money.text(data.net)).font(.system(size: Z(38), weight: .bold)).monospacedDigit()
                .foregroundStyle(data.net < 0 ? p.negative : p.text)
                .padding(.top, 4).padding(.bottom, 10)
            row("Income", Money.text(data.income), p.positive)
            row("Expenses", Money.text(data.expenses), p.negative)
            HStack {
                Text("Owner contributions (not income)")
                Spacer()
                Text(Money.text(data.ownerContributions)).monospacedDigit()
            }
            .font(.system(size: Z(12))).foregroundStyle(p.muted)
            .padding(.vertical, 7).overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            if !model.offPages(for: session.active).contains(Page.reports.rawValue) {
                Button("Open reports") { session.go(.reports) }.buttonStyle(.plain)
                    .font(.system(size: Z(13), weight: .semibold)).foregroundStyle(p.accentText).padding(.top, 6)
            }
        }
        .card(padding: 20)
    }
    private func row(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(color).monospacedDigit()
        }
        .padding(.vertical, 7).overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }
}

private struct MonthsCard: View {
    @Environment(\.palette) private var p
    let data: DashboardData
    private struct Bar: Identifiable {
        let id: String
        let month: String
        let kind: String
        let dollars: Double
    }
    /// Two bars a month. A month is named by its place in the year ("0" … "11"), not its letter, so the chart
    /// keeps June and July, and March and May, apart; the letters are drawn by the axis.
    private var bars: [Bar] {
        var out: [Bar] = []
        for (i, m) in data.months.enumerated() {
            out.append(Bar(id: "\(i)i", month: "\(i)", kind: "Income", dollars: Double(m.income) / 100))
            out.append(Bar(id: "\(i)e", month: "\(i)", kind: "Expenses", dollars: Double(m.expenses) / 100))
        }
        return out
    }
    var body: some View {
        let letters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardTitle("Income vs expenses by month")
                Spacer()
                legend("Income", p.chartMain)
                legend("Expenses", p.chartSecond)
            }
            if data.hasMoney {
                Chart(bars) { bar in
                    BarMark(x: .value("Month", bar.month), y: .value("Dollars", bar.dollars), width: .fixed(9))
                        .foregroundStyle(bar.kind == "Income" ? p.chartMain : p.chartSecond)
                        .position(by: .value("Kind", bar.kind), axis: .horizontal, span: .fixed(22))
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel { if let s = value.as(String.self), let i = Int(s), i < letters.count { Text(letters[i]).font(.system(size: Z(11))).foregroundStyle(p.muted) } }
                    }
                }
                .chartYAxis(.hidden)
                .chartLegend(.hidden)
                .frame(minHeight: Z(170))
                .accessibilityLabel("Bar chart: income and expenses for each month of \(String(data.year))")
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "chart.bar").font(.system(size: Z(26), weight: .light)).foregroundStyle(p.muted)
                    Text("No money recorded yet this year.").foregroundStyle(p.muted)
                }
                .frame(maxWidth: .infinity, minHeight: Z(170))
            }
        }
        .card(padding: 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: Z(9), height: Z(9))
            Text(text).font(.system(size: Z(12))).foregroundStyle(p.muted)
        }
    }
}

private struct DuesCard: View {
    /// Goes to where the thing is kept: the page, and for the Info page its section, for the calendar its day.
    private func open(_ due: DashboardData.Due) {
        var errand: String?
        if let r = due.reminder {
            if let section = r.section { errand = "section|\(section)" } else if r.page == .calendar { errand = "day|\(r.dueDate)" }
        }
        session.go(due.page, errand: errand)
    }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let data: DashboardData
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CardTitle("Upcoming due dates")
                Spacer()
                Text("Next \(data.leadDays) days").font(.system(size: Z(12))).foregroundStyle(p.muted)
            }
            .padding(.bottom, 8)
            if data.dues.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: Z(26), weight: .light)).foregroundStyle(p.muted)
                    Text("Nothing is due in the next \(data.leadDays) days.").foregroundStyle(p.muted)
                }
                .frame(maxWidth: .infinity, minHeight: Z(120))
            }
            ForEach(data.dues) { due in
                HStack(spacing: 8) {
                    Button { open(due) } label: {
                        HStack(spacing: 12) {
                            KindChip(kind: due.kind)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(due.title).fontWeight(.semibold).lineLimit(1)
                                Text(due.detail).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text(due.when).font(.system(size: Z(12), weight: due.overdue ? .semibold : .regular))
                        .foregroundStyle(due.overdue ? p.negative : p.muted).lineLimit(1)
                    if let reminder = due.reminder, let resource = session.active {
                        HStack(spacing: 0) {
                            IconButton(symbol: "checkmark.circle", label: "Mark \(due.title) complete") { model.complete(reminder, in: resource) }
                            IconButton(symbol: "moon.zzz", label: "Put \(due.title) aside until the app is opened again") { model.snooze(reminder, in: resource) }
                        }
                    }
                }
                .padding(.vertical, 7)
                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
            }
        }
        .card(padding: 20)
    }
}

/// The coloured word in front of a reminder: what kind of thing is due.
struct KindChip: View {
    @Environment(\.palette) private var p
    let kind: String
    var body: some View {
        let c = KindChip.colors(kind, dark: p.dark)
        Text(kind).font(.system(size: Z(11), weight: .semibold)).lineLimit(1)
            .frame(width: Z(78)).padding(.vertical, 2)
            .foregroundStyle(c.text).background(c.fill, in: Capsule())
    }
    static func colors(_ kind: String, dark: Bool) -> (fill: Color, text: Color) {
        switch kind.lowercased() {
        case "overdue": return dark ? (Color(255, 120, 120, 0.20), Color(255, 184, 184)) : (Color(253, 228, 228), Color(151, 27, 27))
        case "bill": return dark ? (Color(255, 190, 100, 0.18), Color(255, 212, 154)) : (Color(255, 239, 214), Color(133, 71, 0))
        case "invoice": return dark ? (Color(110, 170, 255, 0.20), Color(185, 214, 255)) : (Color(225, 236, 255), Color(11, 74, 174))
        case "domain", "license", "insurance": return dark ? (Color(90, 210, 150, 0.18), Color(165, 235, 198)) : (Color(223, 243, 234), Color(19, 92, 61))
        default: return dark ? (Color(170, 140, 255, 0.22), Color(211, 196, 255)) : (Color(235, 230, 251), Color(79, 46, 156))
        }
    }
}

private struct QuickActions: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("Quick actions")
            let actions: [(String, String, Page)] = [
                ("Add transaction", Page.ledger.symbol, .ledger), ("New note", Page.notes.symbol, .notes),
                ("Upload document", Page.documents.symbol, .documents), (session.active?.type == .personal ? "New bill" : "New invoice", Page.invoices.symbol, session.active?.type == .personal ? .bills : .invoices),
            ]
            let off = model.offPages(for: session.active)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(actions.filter { !off.contains($0.2.rawValue) }, id: \.0) { action in
                    Button { session.go(action.2, errand: "new") } label: {
                        Label(action.0, systemImage: action.1).labelStyle(.titleOnly).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.app)
                }
            }
        }
        .card(padding: 20)
    }
}

private struct RecentCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let data: DashboardData
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Recently updated").padding(.bottom, 8)
            if data.recent.isEmpty {
                Text("Notes and documents you change show up here.").foregroundStyle(p.muted).padding(.vertical, 8)
            }
            ForEach(data.recent) { item in
                Button { session.go(item.page) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).foregroundStyle(p.muted).frame(width: Z(18))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                            Text(item.detail).font(.system(size: Z(12))).foregroundStyle(p.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 20)
    }
}

/// Shown while the resource has no money recorded: the first things to do. Close puts it away until the app is
/// opened again.
private struct GettingStarted: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Getting started").font(.system(size: Z(15), weight: .bold))
                Spacer()
                IconButton(symbol: "xmark", label: "Put this card away", action: close)
            }
            Text("A few first steps for \(session.active?.name ?? "this resource"):").foregroundStyle(p.muted)
            let off = model.offPages(for: session.active)
            HStack(spacing: 8) {
                if !off.contains(Page.businessInfo.rawValue) { Button { session.go(.businessInfo) } label: { Label("Fill in \(session.active?.type.infoLabel ?? "the Info page")", systemImage: Page.businessInfo.symbol) }.buttonStyle(.app) }
                if !off.contains(Page.ledger.rawValue) { Button { session.go(.ledger) } label: { Label("Record a transaction", systemImage: Page.ledger.symbol) }.buttonStyle(.app) }
                if !off.contains(Page.contacts.rawValue) { Button { session.go(.contacts) } label: { Label("Add a contact", systemImage: Page.contacts.symbol) }.buttonStyle(.app) }
                if !off.contains(Page.documents.rawValue) { Button { session.go(.documents) } label: { Label("Upload a document", systemImage: Page.documents.symbol) }.buttonStyle(.app) }
            }
        }
        .card(padding: 20)
    }
}
