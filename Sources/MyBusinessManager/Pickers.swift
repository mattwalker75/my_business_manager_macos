// Choosing a day and choosing a time, the same way everywhere in the app: a box that shows what is chosen, and a
// click opens a roomy window of the app's own (Matt, December 2026: "a larger, polished window" for every date) —
// a whole month to click in for a day; hours and minutes to click for a time.
import SwiftUI
import AppKit
import MyBusinessManagerCore

/// The days of one month laid out in weeks, with the days of the months beside it that fill the first and last week.
enum MonthGrid {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = Calendar.current.firstWeekday
        return c
    }

    static func day(_ text: String) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, Clock.isRealDay(String(text.prefix(10))) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
    static func text(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Six weeks of days ("2026-12-25"), the first of them in the week that holds the 1st.
    static func days(year: Int, month: Int) -> [String] {
        let cal = calendar
        guard let first = cal.date(from: DateComponents(year: year, month: month, day: 1, hour: 12)) else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0 - lead, to: first).map(text) }
    }

    /// "S M T W T F S", starting with the Mac's first day of the week.
    static var weekdays: [String] {
        let names = calendar.veryShortWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return (0..<7).map { names[($0 + start) % 7] }
    }

    /// What a typed date means: 12/25/2026, 12/25/26, 2026-12-25, Dec 25 2026, December 25, 2026.
    static func typed(_ words: String) -> String? {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if Clock.isRealDay(t) { return t }
        for format in ["M/d/yyyy", "M/d/yy", "M-d-yyyy", "MMM d yyyy", "MMM d, yyyy", "MMMM d yyyy", "MMMM d, yyyy", "d MMM yyyy", "d MMMM yyyy"] {
            let f = DateFormatter()
            f.calendar = calendar
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            f.isLenient = false
            if let date = f.date(from: t), let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) {
                let year = calendar.component(.year, from: noon)
                if (1900...2200).contains(year) { return text(noon) }
            }
        }
        return nil
    }

    /// "Thu, Dec 10, 2026"
    static func words(_ day: String) -> String {
        guard let date = MonthGrid.day(day) else { return day }
        let f = DateFormatter()
        f.calendar = calendar
        f.dateFormat = "EEE, MMM d, yyyy"
        return f.string(from: date)
    }
}

/// A day, kept as 2026-12-25. An optional one can be left unset.
struct DayField: View {
    @Environment(\.palette) private var p
    @Binding var day: String
    var optional = false
    @State private var showing = false

    var body: some View {
        HStack(spacing: 4) {
            Button { showing.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "calendar").font(.system(size: Z(12))).foregroundStyle(p.accentText)
                    Text(day.isEmpty ? "Choose a date" : MonthGrid.words(day)).foregroundStyle(day.isEmpty ? p.muted : p.text).lineLimit(1).fixedSize()
                    Image(systemName: showing ? "chevron.up" : "chevron.down").font(.system(size: Z(9), weight: .bold)).foregroundStyle(p.muted)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(day.isEmpty ? "Choose a date" : "Date: \(MonthGrid.words(day)). Change")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                CalendarBox(day: $day, optional: optional) { showing = false }
                    .environment(\.palette, p)
            }
            if optional, !day.isEmpty { IconButton(symbol: "xmark.circle", label: "No date") { day = "" } }
        }
    }
}

/// The window a date is chosen in: a month to click in, arrows for the month and the year, Today, and a box to
/// type a date into.
struct CalendarBox: View {
    @Environment(\.palette) private var p
    @Binding var day: String
    var optional = false
    let close: () -> Void
    @State private var year = 2026
    @State private var month = 1
    @State private var typed = ""
    @State private var typedWrong = false

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    var body: some View {
        let today = Clock.today()
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                arrow("chevron.left.2", "The year before") { year -= 1 }
                arrow("chevron.left", "The month before") { step(-1) }
                Spacer(minLength: 4)
                Text(verbatim: "\(CalendarBox.months[month - 1]) \(year)").font(.system(size: Z(18), weight: .bold)).foregroundStyle(p.text)
                Spacer(minLength: 4)
                arrow("chevron.right", "The month after") { step(1) }
                arrow("chevron.right.2", "The year after") { year += 1 }
            }
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(Array(MonthGrid.weekdays.enumerated()), id: \.offset) { _, name in
                        Text(name).font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).frame(width: Z(46))
                    }
                }
                let days = MonthGrid.days(year: year, month: month)
                ForEach(0..<6, id: \.self) { week in
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { i in
                            let d = days[week * 7 + i]
                            let inMonth = Int(d.dropFirst(5).prefix(2)) == month
                            let chosen = d == day
                            Button { day = d; close() } label: {
                                Text(verbatim: "\(Int(d.suffix(2)) ?? 0)")
                                    .font(.system(size: Z(15), weight: chosen || d == today ? .bold : .regular)).monospacedDigit()
                                    .frame(width: Z(46), height: Z(40))
                                    .foregroundStyle(chosen ? Color.white : (inMonth ? p.text : p.muted.opacity(0.55)))
                                    .background(chosen ? p.accent : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(d == today && !chosen ? p.accent : Color.clear, lineWidth: 1.5))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(DayPress())
                            .accessibilityLabel(MonthGrid.words(d) + (chosen ? ", chosen" : ""))
                        }
                    }
                }
            }
            Rectangle().fill(p.rule).frame(height: 1)
            HStack(spacing: 8) {
                Button("Today") { day = today; close() }.buttonStyle(.app)
                if optional { Button("No Date") { day = ""; close() }.buttonStyle(.app) }
                Spacer(minLength: 4)
                TextField("or type it: 12/25/2026", text: $typed)
                    .textFieldStyle(.plain).frame(width: Z(150))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(typedWrong ? p.negative : p.fieldEdge))
                    .onSubmit {
                        if let found = MonthGrid.typed(typed) { day = found; close() } else { typedWrong = true }
                    }
                    .onChange(of: typed) { _, _ in typedWrong = false }
                    .help("Type a date and press Return")
            }
        }
        .padding(18)
        .frame(width: Z(382))
        .background(p.sheet)
        .foregroundStyle(p.text)
        .preferredColorScheme(p.dark ? .dark : .light)
        .onAppear {
            let shown = MonthGrid.day(day) ?? Date()
            year = MonthGrid.calendar.component(.year, from: shown)
            month = MonthGrid.calendar.component(.month, from: shown)
        }
    }

    private func step(_ by: Int) {
        var m = month + by, y = year
        if m < 1 { m = 12; y -= 1 }
        if m > 12 { m = 1; y += 1 }
        month = m; year = y
    }

    private func arrow(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.text)
                .frame(width: Z(30), height: Z(30))
                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

/// A day lights up a little while the mouse is down on it.
private struct DayPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

/// A time of day, or none. A click opens a window to choose it in; it starts from the time it is now.
struct TimeField: View {
    @Environment(\.palette) private var p
    @Binding var time: String
    @State private var showing = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                // (nothing chosen yet: it starts from the time on the clock. A time that is there but can't be
                // read stays as it is: looking at the clock is not choosing a time)
                if time.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { time = TimeOfDay.now() }
                showing.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "clock").font(.system(size: Z(12))).foregroundStyle(p.accentText)
                    Text(time.isEmpty ? "Set the time" : time).foregroundStyle(time.isEmpty ? p.muted : p.text).monospacedDigit().lineLimit(1).fixedSize()
                    Image(systemName: showing ? "chevron.up" : "chevron.down").font(.system(size: Z(9), weight: .bold)).foregroundStyle(p.muted)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(time.isEmpty ? "Set the time" : "Time: \(time). Change")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                ClockBox(time: $time) { showing = false }.environment(\.palette, p)
            }
            Button("Now") { time = TimeOfDay.now() }.buttonStyle(.appCompact).help("Set it to the time it is now")
            if !time.isEmpty { IconButton(symbol: "xmark.circle", label: "No time") { time = "" } }
        }
    }
}

/// The window a time is chosen in: the hour, the minutes, AM or PM, each a click.
struct ClockBox: View {
    @Environment(\.palette) private var p
    @Binding var time: String
    let close: () -> Void

    private var now: (hour: Int, minute: Int, pm: Bool) { TimeOfDay.parts(time) ?? TimeOfDay.parts(TimeOfDay.now()) ?? (12, 0, true) }
    private func set(hour: Int? = nil, minute: Int? = nil, pm: Bool? = nil) {
        let t = now
        time = TimeOfDay.text(hour: hour ?? t.hour, minute: minute ?? t.minute, pm: pm ?? t.pm)
    }

    var body: some View {
        let t = now
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Text(time.isEmpty ? "—" : time).font(.system(size: Z(30), weight: .bold)).monospacedDigit().foregroundStyle(p.text)
                Spacer(minLength: 8)
                Switcher(choices: [(false, "AM"), (true, "PM")], choice: Binding(get: { t.pm }, set: { set(pm: $0) }))
            }
            if !time.isEmpty, TimeOfDay.parts(time) == nil {
                Text("This is not a time the app can read, so it is left as it is. Choose a time below to put another in its place.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            group("Hour") {
                grid((1...12).map { ($0, "\($0)") }, chosen: t.hour) { set(hour: $0) }
            }
            group("Minutes") {
                grid(stride(from: 0, to: 60, by: 5).map { ($0, String(format: ":%02d", $0)) }, chosen: t.minute) { set(minute: $0) }
                HStack(spacing: 6) {
                    Text("To the minute").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    Spacer(minLength: 4)
                    Button { time = TimeOfDay.moved(TimeOfDay.parts(time) == nil ? TimeOfDay.now() : time, by: -1) } label: { Image(systemName: "minus").frame(width: Z(26), height: Z(18)) }
                        .buttonStyle(.appCompact).help("One minute earlier").accessibilityLabel("One minute earlier")
                    Button { time = TimeOfDay.moved(TimeOfDay.parts(time) == nil ? TimeOfDay.now() : time, by: 1) } label: { Image(systemName: "plus").frame(width: Z(26), height: Z(18)) }
                        .buttonStyle(.appCompact).help("One minute later").accessibilityLabel("One minute later")
                }
            }
            Rectangle().fill(p.rule).frame(height: 1)
            HStack(spacing: 8) {
                Button("Now") { time = TimeOfDay.now() }.buttonStyle(.app).help("The time it is now")
                Button("No Time") { time = ""; close() }.buttonStyle(.app)
                Spacer()
                Button("Done") { close() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: Z(360))
        .background(p.sheet)
        .foregroundStyle(p.text)
        .preferredColorScheme(p.dark ? .dark : .light)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Twelve choices in two rows of six.
    private func grid(_ choices: [(Int, String)], chosen: Int, pick: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 4) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(choices[(row * 6)..<min(choices.count, row * 6 + 6)], id: \.0) { value, label in
                        Button { pick(value) } label: {
                            Text(label).font(.system(size: Z(14), weight: value == chosen ? .bold : .regular)).monospacedDigit()
                                .frame(width: Z(50), height: Z(34))
                                .foregroundStyle(value == chosen ? Color.white : p.text)
                                .background(value == chosen ? p.accent : p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(value == chosen ? Color.clear : p.fieldEdge))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
