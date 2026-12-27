// The Ledger's Books menu (version 1.1.0): rules for bank lines, reconciling with a statement, locking the
// books, and the history of changes. Each is a sheet over the Ledger; the work itself is in Books.swift (core).
import SwiftUI
import MyBusinessManagerCore

// MARK: rules

/// The rules for bank lines: the list, and a form for one of them.
struct RulesSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let categories: [String]
    @State private var rules: [BankRule] = []
    /// the rule in the form: nil = none, 0 = a new one
    @State private var editing: Int?
    @State private var contains = ""
    @State private var name = ""
    @State private var category = ""
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Rules for bank lines", width: 720) {
            Text("A rule files a bank line for you: when the bank's words for a new line contain the words you give, the line gets your name for it and its category in the statement review. You still look at it before anything is added. In the review, \"Always file it like this\" makes a rule from a line.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            if rules.isEmpty, editing == nil {
                EmptyHint(symbol: "list.bullet.rectangle", title: "No rules yet", detail: "Add one here, or make one from a line the next time you review a statement.")
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(rules) { rule in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Contains \"\(rule.contains)\"").fontWeight(.semibold).lineLimit(1)
                                    Text([rule.name.map { "Named: \($0)" }, rule.category.map { "Filed under: \($0)" }].compactMap { $0 }.joined(separator: "  ·  "))
                                        .font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                IconButton(symbol: "pencil", label: "Change the rule for \(rule.contains)") { open(rule) }
                                IconButton(symbol: "trash", label: "Delete the rule for \(rule.contains)", danger: true) { delete(rule) }
                            }
                            .padding(.vertical, 7)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(maxHeight: Z(240))
            }
            if editing != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text(editing == 0 ? "New rule" : "Change the rule").font(.system(size: Z(13), weight: .bold))
                    Labeled("When the bank's words contain these whole words (capitals and numbers don't matter)") { TextField("DOCKSIDE OFFICES", text: $contains).fieldBox() }
                    HStack(alignment: .top, spacing: 12) {
                        Labeled("Name it (optional)") { TextField("Studio rent", text: $name).fieldBox() }
                        Labeled("File it under (optional)") {
                            ChoiceMenu(choices: [(value: "", label: "Leave the category alone", depth: 0)] + (categories + (category.isEmpty || categories.contains(category) ? [] : [category])).map { (value: $0, label: $0, depth: 0) }, selection: $category)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Cancel") { editing = nil; problem = nil }.buttonStyle(.app)
                        Button(editing == 0 ? "Add the Rule" : "Save the Rule") { save() }.buttonStyle(.appPrimary).disabled(contains.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(12)
                .background(p.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(p.fieldEdge))
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if editing == nil { Button { open(nil) } label: { Label("New Rule", systemImage: "plus") }.buttonStyle(.app) }
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear(perform: load)
    }

    private func load() { rules = (try? files.bankRules()) ?? [] }
    private func open(_ rule: BankRule?) {
        editing = rule?.id ?? 0
        contains = rule?.contains ?? ""; name = rule?.name ?? ""; category = rule?.category ?? ""
        problem = nil
    }
    private func save() {
        if editing != 0, !Confirm.ask("Save changes?", message: "Save the changes to the rule for \"\(contains.trimmingCharacters(in: .whitespaces))\"?") { return }
        do {
            try files.saveBankRule(id: editing == 0 ? nil : editing, contains: contains, name: name, category: category)
            editing = nil
            problem = nil
            load()
        } catch { problem = "\(error)" }
    }
    private func delete(_ rule: BankRule) {
        guard Confirm.ask("Delete this rule?", message: "The rule for \"\(rule.contains)\" is taken away. Transactions it already named and filed stay as they are.", button: "Delete", danger: true) else { return }
        do { try files.deleteBankRule(id: rule.id); load() } catch { problem = "\(error)" }
    }
}

// MARK: reconcile

/// Holding the Ledger against a statement's closing balance.
struct ReconcileSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    /// something was recorded: the page reads again
    let changed: () -> Void
    @State private var day = ""
    @State private var closing = ""
    @State private var opening = ""
    @State private var check: ReconcileCheck?
    @State private var done: [Reconciliation] = []
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Reconcile with a statement", width: 760) {
            Text("Type the last day of a bank statement and the closing balance printed on it. The app adds up the Ledger to that day and tells you whether the two agree to the cent. A check for duplicates finds a line that is there twice; only this finds one that is missing or mistyped.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 12) {
                Labeled("Statement's last day") { DayField(day: $day) }
                Labeled("Closing balance ($)") { TextField("0.00", text: $closing).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(150))
                Labeled("Opening balance ($)") { TextField("0.00", text: $opening).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(150))
                    .help("What the account held before the first transaction in the Ledger. Set it once; 0 if the Ledger starts with the account.")
                Button("Check") { run() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(closing.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let check {
                HStack(alignment: .top, spacing: 18) {
                    figure("The Ledger, to \(Says.shortDay(check.statementDate))", Money.text(check.ledgerCents, cents: true), p.text)
                    figure("The statement", Money.text(check.closingCents, cents: true), p.text)
                    figure(check.agrees ? "They agree" : "Apart by", check.agrees ? "✓" : Money.text(abs(check.differenceCents), cents: true), check.agrees ? p.positive : p.negative)
                    Spacer()
                }
                if !check.agrees {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(check.hints, id: \.self) { hint in
                            Label(hint, systemImage: "lightbulb").font(.system(size: Z(12))).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text(check.since.map { "The \(check.lines.count) transaction\(check.lines.count == 1 ? "" : "s") since they last agreed (\(Says.shortDay($0))):" } ?? "The \(check.lines.count) transaction\(check.lines.count == 1 ? "" : "s") up to that day:")
                        .font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(check.lines) { t in
                                HStack(spacing: 10) {
                                    Text(t.date).monospacedDigit().frame(width: Z(84), alignment: .leading)
                                    Text(t.counterparty).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(t.shownCategory ?? "").foregroundStyle(p.muted).lineLimit(1).frame(width: Z(150), alignment: .leading)
                                    Text(Money.signed(t.amountCents)).monospacedDigit().foregroundStyle(t.amountCents < 0 ? p.negative : p.positive).frame(width: Z(110), alignment: .trailing)
                                }
                                .padding(.vertical, 5)
                                .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                            }
                        }
                    }
                    .frame(height: Z(180))
                }
            } else if !done.isEmpty {
                Text("Reconciled so far").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(done) { r in
                            HStack {
                                Image(systemName: "checkmark.seal").foregroundStyle(p.positive)
                                Text("Statement of \(Says.shortDay(r.statementDate))")
                                Spacer()
                                Text(Money.text(r.closingCents, cents: true)).monospacedDigit()
                                Text("checked \(Says.day(r.reconciledAt).lowercased())").font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(150), alignment: .trailing)
                            }
                            .padding(.vertical, 6)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(maxHeight: Z(180))
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(check?.agrees == true ? "Close" : "Done") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                if let check, check.agrees {
                    Button { mark(check) } label: { Label("Mark as Reconciled", systemImage: "checkmark.seal") }.buttonStyle(.appPrimary)
                }
            }
        }
        .onAppear {
            done = (try? files.reconciliations()) ?? []
            let held = files.openingBalance()
            opening = held == 0 ? "" : Cents.plain(held)
            problem = files.booksProblem()
            day = ReconcileSheet.lastMonthEnd()
        }
    }

    /// The last day of last month: the statement most often in hand.
    static func lastMonthEnd(today: String = Clock.today()) -> String {
        LedgerPeriod.lastMonth.days(today: today)?.to ?? today
    }

    private func figure(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted)
            Text(value).font(.system(size: Z(20), weight: .bold)).monospacedDigit().foregroundStyle(color)
        }
    }

    private func run() {
        problem = nil
        guard let cents = Cents.parse(closing) else { problem = "Type the closing balance as a number, like 2,755.00 (with a minus sign if the account is overdrawn)."; return }
        do {
            let typed = opening.trimmingCharacters(in: .whitespaces)
            let start = typed.isEmpty ? 0 : Cents.parse(typed)
            guard let start else { problem = "Type the opening balance as a number, or leave it empty for 0."; return }
            // (a changed opening balance is kept, so it asks first, as every save does; second review, B24)
            if start != files.openingBalance() {
                guard Confirm.ask("Save the opening balance?", message: "\(Money.text(start, cents: true)) is kept as what the account held before the first transaction in the Ledger. The Forecast starts from it too.", button: "Save and Check") else { return }
                try files.setOpeningBalance(start)
            }
            check = try files.reconcileCheck(through: day, closing: cents)
        } catch { problem = "\(error)" }
    }

    private func mark(_ check: ReconcileCheck) {
        guard Confirm.ask("Mark as reconciled?", message: "The Ledger agrees with the statement of \(Says.shortDay(check.statementDate)): \(Money.text(check.closingCents, cents: true)). This is recorded; nothing in the Ledger is changed.", button: "Mark as Reconciled") else { return }
        do {
            try files.markReconciled(through: check.statementDate, closing: check.closingCents)
            done = (try? files.reconciliations()) ?? []
            self.check = nil
            closing = ""
            changed()
        } catch { problem = "\(error)" }
    }
}

// MARK: lock

/// Locking the books through a day, and unlocking them.
struct LockSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let files: ResourceStore
    let years: [Int]
    let changed: () -> Void
    @State private var day = ""
    @State private var locked: String?
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "Lock the books", width: 560) {
            Text("Once a year is finished and its return is filed, lock the books through its last day. No transaction dated on or before that day can then be added, changed or deleted, so the figures behind the return can't drift by a slip of the hand. When a correction does come later, unlock, make it, and lock again: each of those is written into the history of changes.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            if let locked {
                Label("Locked through \(Says.shortDay(locked)).", systemImage: "lock.fill").font(.system(size: Z(14), weight: .semibold))
            } else {
                Label("The books are open: every transaction can be changed.", systemImage: "lock.open").font(.system(size: Z(14), weight: .semibold))
            }
            HStack(alignment: .bottom, spacing: 12) {
                Labeled(locked == nil ? "Lock through" : "Lock through another day") { DayField(day: $day) }
                Button { lock() } label: { Label(locked == nil ? "Lock" : "Move the Lock", systemImage: "lock") }.buttonStyle(.appPrimary).disabled(day.isEmpty || day == locked)
                Spacer()
                if locked != nil { Button { unlock() } label: { Label("Unlock", systemImage: "lock.open") }.buttonStyle(.app) }
            }
            if !years.isEmpty {
                Flow(spacing: 6) {
                    ForEach(years.filter { $0 < Calendar.current.component(.year, from: Clock.now()) }.prefix(4), id: \.self) { year in
                        Button { day = "\(year)-12-31" } label: { Chip(text: "End of \(String(year))") }.buttonStyle(.plain)
                    }
                }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            locked = files.lockedThrough()
            problem = files.booksProblem()
            day = locked ?? "\(Calendar.current.component(.year, from: Clock.now()) - 1)-12-31"
        }
    }

    private func lock() {
        guard Confirm.ask("Lock the books through \(Says.shortDay(day))?", message: "Transactions dated on or before that day can't be added, changed or deleted until the books are unlocked.", button: "Lock") else { return }
        do { try files.lockBooks(through: day); locked = files.lockedThrough(); problem = nil; changed() } catch { problem = "\(error)" }
    }
    private func unlock() {
        guard Confirm.ask("Unlock the books?", message: "Every transaction can be changed again, the ones of finished years too. Lock the books again once the correction is made.", button: "Unlock", danger: true) else { return }
        do { try files.unlockBooks(); locked = files.lockedThrough(); problem = nil; changed() } catch { problem = "\(error)" }
    }
}

// MARK: history

/// What was done to the Ledger, the latest first.
struct HistorySheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let changes: [LedgerChange]
    @State private var find = ""

    static func word(_ what: String) -> (label: String, symbol: String) {
        switch what {
        case "added": return ("Added", "plus.circle")
        case "changed": return ("Changed", "pencil.circle")
        case "deleted": return ("Deleted", "minus.circle")
        case "imported": return ("Statement", "square.and.arrow.down")
        case "locked": return ("Locked", "lock")
        case "unlocked": return ("Unlocked", "lock.open")
        case "reconciled": return ("Reconciled", "checkmark.seal")
        case "approved": return ("From the assistant", "sparkles")
        case "undone": return ("Undone", "arrow.uturn.backward.circle")
        default: return (what.capitalized, "circle")
        }
    }

    var body: some View {
        let words = find.lowercased().split(separator: " ")
        let shown = changes.filter { c in words.allSatisfy { (c.summary + " " + (c.before ?? "") + " " + HistorySheet.word(c.what).label).lowercased().contains($0) } }
        SheetBox(title: "History of changes", width: 760) {
            Text("Every transaction added, changed or deleted, every statement brought in, and every time the books were locked, unlocked or reconciled, since this version of the app. The Ledger is the record; this is how it got that way.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            FindBox(text: $find, prompt: "Find a name, an amount, a day…", width: 300)
            if shown.isEmpty {
                EmptyHint(symbol: "clock.arrow.circlepath", title: changes.isEmpty ? "Nothing yet" : "Nothing found", detail: changes.isEmpty ? "Changes are written here from now on." : "No change holds every word typed.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown.prefix(500)) { c in
                            let w = HistorySheet.word(c.what)
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: w.symbol).foregroundStyle(c.what == "deleted" || c.what == "unlocked" ? p.negative : p.accentText).frame(width: Z(20)).padding(.top, 1)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(w.label): \(c.summary)").fixedSize(horizontal: false, vertical: true)
                                    if let before = c.before { Text("Before: \(before)").font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true) }
                                }
                                Spacer(minLength: 8)
                                Text(Says.day(c.at)).font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(96), alignment: .trailing)
                            }
                            .padding(.vertical, 6)
                            .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
                        }
                    }
                }
                .frame(height: Z(360))
            }
            HStack {
                Text(changes.count == 1 ? "1 change" : "\(changes.count) changes").font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
    }
}
