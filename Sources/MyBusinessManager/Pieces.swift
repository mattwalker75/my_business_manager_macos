// Small pieces the pages share: the sheet that asks for a line of text, a two-way switch, a row that can be
// chosen, tags laid out in rows, and dates said in words.
import SwiftUI
import AppKit
import MyBusinessManagerCore

/// A sheet with one box: a title to type, a new name, or the words that must be typed before something is removed.
struct AskSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let ask: Ask
    @State private var typed = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var ready: Bool {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let must = ask.mustType { return t.lowercased() == must.lowercased() }
        return !t.isEmpty
    }

    var body: some View {
        SheetBox(title: ask.title) {
            if !ask.message.isEmpty { Text(ask.message).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 5) {
                let label = ask.mustType.map { "Type \($0) to confirm" } ?? ask.label
                if !label.isEmpty { Text(label).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted) }
                TextField(ask.mustType ?? ask.label, text: $typed).fieldBox().focused($focused).onSubmit(go)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { ask.cancelled?(); session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(ask.button, action: go).buttonStyle(AppButtonStyle(kind: ask.danger ? .danger : .primary)).disabled(!ready)
            }
        }
        .onAppear { typed = ask.initial; focused = true }
    }

    private func go() {
        guard ready else { return }
        problem = ask.action(typed.trimmingCharacters(in: .whitespacesAndNewlines))
        if problem == nil { session.sheet = nil }
    }
}

extension Binding where Value: RandomAccessCollection & MutableCollection, Value.Index == Int {
    /// One row of a list, for the boxes of a form. Never write `$rows[i]` (or `ForEach($rows)`) for rows that can
    /// go away: when a row is removed, or the whole list is replaced by a shorter one, the boxes of the row that
    /// is gone are asked for their words once more before they leave the window, and a plain `$rows[i]` then
    /// reaches past the end of the list and the app quits (it did for Matt, December 25, 2026). This gives the
    /// boxes of a row that is gone `fallback` to show, and drops what they write.
    func row(_ i: Int, or fallback: Value.Element) -> Binding<Value.Element> {
        Binding<Value.Element>(
            get: { wrappedValue.indices.contains(i) ? wrappedValue[i] : fallback },
            set: { new in if wrappedValue.indices.contains(i) { wrappedValue[i] = new } })
    }
}

extension Binding where Value: RandomAccessCollection & MutableCollection, Value.Index == Int, Value.Element: Identifiable {
    /// The same, for rows that have a name of their own: the row is found by its id each time, wherever it is now.
    func row(id: Value.Element.ID, or fallback: Value.Element) -> Binding<Value.Element> {
        Binding<Value.Element>(
            get: { wrappedValue.first { $0.id == id } ?? fallback },
            set: { new in if let i = wrappedValue.firstIndex(where: { $0.id == id }) { wrappedValue[i] = new } })
    }
}

/// Two or three words side by side, one of them chosen (Preview | Edit).
struct Switcher<Value: Hashable>: View {
    @Environment(\.palette) private var p
    let choices: [(Value, String)]
    @Binding var choice: Value
    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.0) { value, label in
                Button { choice = value } label: {
                    Text(label).font(.system(size: Z(13), weight: .semibold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .foregroundStyle(choice == value ? p.text : p.muted)
                        .background(choice == value ? (p.dark ? Color.white.opacity(0.16) : Color.white) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: .black.opacity(choice == value ? 0.12 : 0), radius: 1.5, y: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(p.dark ? Color.white.opacity(0.07) : Color(20, 33, 58, 0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// A row in a list that can be chosen: it shows when the mouse is over it and when it is the one chosen.
struct ChoiceRow<Content: View>: View {
    @Environment(\.palette) private var p
    let chosen: Bool
    let action: () -> Void
    @ViewBuilder var content: Content
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(chosen ? p.selection : (hovering ? p.hover : .clear), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A small rounded word: a tag, a kind, a state.
struct Chip: View {
    @Environment(\.palette) private var p
    let text: String
    var fill: Color?
    var ink: Color?
    var body: some View {
        Text(text).font(.system(size: Z(11), weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 2)
            .foregroundStyle(ink ?? p.muted)
            .background(fill ?? (p.dark ? Color.white.opacity(0.10) : Color(20, 33, 58, 0.09)), in: Capsule())
    }
}

/// Lays things out left to right and starts a new row when the width runs out (tags).
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = place(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placed = place(subviews, in: bounds.width)
        for (view, at) in zip(subviews, placed.points) { view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: .unspecified) }
    }
    private func place(_ subviews: Subviews, in width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + rowHeight)
    }
}

/// A place where nothing is yet: a symbol, a line, and what to do.
struct EmptyHint: View {
    @Environment(\.palette) private var p
    let symbol: String
    let title: String
    var detail = ""
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: Z(30), weight: .light)).foregroundStyle(p.muted)
            Text(title).font(.system(size: Z(15), weight: .semibold))
            if !detail.isEmpty { Text(detail).foregroundStyle(p.muted).multilineTextAlignment(.center).frame(maxWidth: Z(360)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

enum Says {
    /// "Today", "Yesterday", "Dec 22" or "Dec 22, 2025" for a stamp from a file.
    static func day(_ stamp: String, now: Date = Clock.now()) -> String {
        guard let date = Clock.date(fromStamp: stamp) else { return "" }
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "Today" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: y) { return "Yesterday" }
        let f = DateFormatter()
        f.dateFormat = cal.component(.year, from: date) == cal.component(.year, from: now) ? "MMM d" : "MMM d, yyyy"
        return f.string(from: date)
    }
    /// "Dec 1, 2026" for a stamp from a file.
    static func fullDay(_ stamp: String) -> String {
        guard let date = Clock.date(fromStamp: stamp) else { return "" }
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        return f.string(from: date)
    }
    /// "today at 2:14 PM", "Dec 22 at 9:05 AM"
    static func moment(_ stamp: String, now: Date = Clock.now()) -> String {
        guard let date = Clock.date(fromStamp: stamp) else { return "" }
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return "\(day(stamp, now: now).lowercased() == "today" ? "today" : (day(stamp, now: now) == "Yesterday" ? "yesterday" : day(stamp, now: now))) at \(f.string(from: date))"
    }
    /// A day of the files ("2026-12-22") as a date at noon; nil when it is not a day.
    static func date(_ day: String) -> Date? { MonthGrid.day(day) }
    /// "Dec 22, 2026" for a day of the files ("2026-12-22").
    static func plainDay(_ day: String) -> String {
        guard let date = MonthGrid.day(day) else { return day }
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        return f.string(from: date)
    }
    /// "Dec 22" for a day of the files.
    static func shortDay(_ day: String) -> String {
        guard let date = MonthGrid.day(day) else { return day }
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f.string(from: date)
    }
    /// "December 2026"
    static func month(_ year: Int, _ month: Int) -> String {
        let names = DateFormatter().monthSymbols ?? []
        return (1...12).contains(month) && names.count == 12 ? "\(names[month - 1]) \(year)" : "\(year)"
    }
}

/// A button that looks like the page's other buttons and opens a menu of things to do. (The Mac's own menu
/// button drew as plain coloured words beside the app's buttons.)
struct MenuButton: View {
    struct Item {
        var title: String
        var disabled = false
        var action: () -> Void
        init(_ title: String, disabled: Bool = false, _ action: @escaping () -> Void) { self.title = title; self.disabled = disabled; self.action = action }
    }
    let title: String
    let symbol: String
    /// nil is a line between two groups
    let items: [Item?]

    var body: some View {
        Button { show() } label: {
            HStack(spacing: 6) {
                Label(title, systemImage: symbol)
                Image(systemName: "chevron.down").font(.system(size: Z(9), weight: .bold))
            }
        }
        .buttonStyle(.app)
        .accessibilityLabel("\(title): a menu")
    }

    private final class Runner: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }

    private func show() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var runners: [Runner] = []
        for item in items {
            guard let item else { menu.addItem(.separator()); continue }
            let runner = Runner(item.action)
            runners.append(runner)
            let entry = NSMenuItem(title: item.title, action: #selector(Runner.run), keyEquivalent: "")
            entry.target = runner
            entry.isEnabled = !item.disabled
            menu.addItem(entry)
        }
        // (shown where the mouse is, just under the button; the menu is followed until something is chosen)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        withExtendedLifetime(runners) {}
    }
}

