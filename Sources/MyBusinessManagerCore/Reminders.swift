// Reminders: everything with a due date, gathered from the pages that hold it (invoices, bills, the Info page's
// licenses, domains, insurance, loans …, your own calendar events, and the action items of meeting minutes).
// Nothing is copied: a reminder is read from its source each time. What was marked complete is kept in
// Notifications/completions.json, and your own events in Calendar/calendar_events.json (the web version's names).
import Foundation

/// Where one kind of reminder comes from. GENERATED from the web version's notifications.sources.ts
/// (scratch/registry/reminders.json); change the generator, not the table.
public struct ReminderSource: Equatable {
    public let kind: String
    /// "invoices", "bills", "calendar_events", or the name of a section of the Info page
    public let section: String
    public let due: String
    public let title: String
    public let context: [String]
    public let label: String
    public let excludeColumn: String?
    public let excludeValues: [String]
    public let doneColumn: String?

    public static let all: [ReminderSource] = [
        ReminderSource(kind: "invoice", section: "invoices", due: "due_date", title: "customer_name", context: ["invoice_number", "total_cents"], label: "Invoice", excludeColumn: "status", excludeValues: ["paid", "void"], doneColumn: nil),
        ReminderSource(kind: "bill", section: "bills", due: "due_date", title: "vendor_name", context: ["bill_number", "amount_cents"], label: "Bill", excludeColumn: "status", excludeValues: ["paid", "void"], doneColumn: nil),
        ReminderSource(kind: "license", section: "licenses", due: "expires_date", title: "license_type", context: ["jurisdiction", "license_number"], label: "License / permit", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "trademark", section: "trademarks", due: "next_renewal_date", title: "mark", context: ["jurisdiction", "registration_number"], label: "Trademark / IP", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "domain", section: "domains", due: "expiry_date", title: "domain", context: ["registrar"], label: "Domain", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "loan", section: "loans", due: "next_payment_date", title: "lender", context: ["current_balance_cents"], label: "Loan payment", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "insurance", section: "insurance", due: "renewal_date", title: "carrier", context: ["policy_number", "coverage_type"], label: "Insurance renewal", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "compliance", section: "compliance", due: "due_date", title: "title", context: ["kind"], label: "Compliance event", excludeColumn: nil, excludeValues: [], doneColumn: "completed_at"),
        ReminderSource(kind: "recurring_expense", section: "recurring-expenses", due: "next_due_date", title: "label", context: ["frequency", "amount_cents"], label: "Recurring expense", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "software_license", section: "software", due: "renewal_date", title: "product", context: ["seats", "cost_cents"], label: "Software license", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "vehicle_registration", section: "vehicles", due: "registration_expiry", title: "make", context: ["model", "plate"], label: "Vehicle registration", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "warranty", section: "warranties", due: "expiry_date", title: "item", context: ["brand", "provider"], label: "Warranty", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "membership_renewal", section: "memberships", due: "renewal_date", title: "name", context: ["category", "cost_cents"], label: "Membership renewal", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "travel_id_expiry", section: "travel", due: "expiry_date", title: "doc_type", context: ["holder", "number"], label: "ID / document expiry", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "milestone", section: "milestones", due: "target_date", title: "name", context: ["status"], label: "Milestone", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "contract", section: "contracts", due: "end_date", title: "title", context: ["party", "status"], label: "Contract expiry", excludeColumn: "status", excludeValues: ["expired", "terminated"], doneColumn: nil),
        ReminderSource(kind: "equipment_maintenance", section: "equipment-maintenance", due: "next_service_date", title: "equipment", context: ["provider"], label: "Equipment service", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "registered_agent_renewal", section: "registered-agent", due: "renewal_date", title: "name", context: [], label: "Registered agent renewal", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "home_maintenance", section: "home-maintenance", due: "next_service_date", title: "item", context: ["provider"], label: "Home maintenance", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "calendar_event", section: "calendar_events", due: "event_date", title: "title", context: ["event_time", "notes"], label: "Calendar event", excludeColumn: nil, excludeValues: [], doneColumn: nil),
        ReminderSource(kind: "certification_expiry", section: "certifications", due: "expiry_date", title: "name", context: ["issuer"], label: "Certification expiry", excludeColumn: nil, excludeValues: [], doneColumn: nil),
    ]
}

public struct Reminder: Identifiable, Equatable {
    public var kind: String
    public var kindLabel: String
    public var sourceID: String
    /// YYYY-MM-DD
    public var dueDate: String
    /// minus when it is past
    public var daysUntil: Int
    public var title: String
    public var detail: String
    /// the page it is kept on, and for the Info page the section
    public var page: Page
    public var section: String?
    public var id: String { "\(kind):\(sourceID):\(dueDate)" }
    public var isOverdue: Bool { daysUntil < 0 }
}

/// An event of your own on the calendar.
public struct CalendarEvent: Identifiable, Equatable {
    public var id: Int
    public var title: String
    public var date: String
    /// "14:30", or nothing
    public var time: String?
    public var notes: String?

    init?(_ row: JSONObject) {
        guard let id = row["event_id"]?.int else { return nil }
        self.id = id
        title = row["title"]?.string ?? ""
        date = String((row["event_date"]?.string ?? "").prefix(10))
        time = row["event_time"]?.string
        notes = row["notes"]?.string
    }
}

public enum Reminders {
    /// The day one step after `due`, keeping the end of the month (January 31 → February 28 → March 31).
    /// Only the 31st, and February's last day, mean "the end of the month": something due on the 30th stays on
    /// the 30th (April 30 → May 30), as the web version had it after its own fix. Treating every last day of a
    /// month as the month's end moved April 30 to May 31 and wrote that into the record.
    public static func rollForward(_ due: String, _ frequency: Frequency, times: Int = 1) -> String {
        let parts = due.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return due }
        let next = Recurring.advance(due, frequency, every: times)
        let lastOfItsMonth = Aging.day(due, plus: 1).map({ $0.dropFirst(5).prefix(2) != due.dropFirst(5).prefix(2) }) == true
        if frequency != .weekly, lastOfItsMonth, parts[2] == 31 || parts[1] == 2 {
            return Recurring.advanceAnchored(due, frequency, every: times, anchorDay: 31)
        }
        return next
    }

    /// "annual" and "yearly", "monthly", "quarterly", "weekly" → how often; nothing for "once" or anything else.
    public static func frequency(_ word: String?) -> Frequency? {
        switch (word ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
        case "weekly": return .weekly
        case "monthly": return .monthly
        case "quarterly": return .quarterly
        case "annual", "yearly", "annually": return .yearly
        default: return nil
        }
    }
}

extension ResourceStore {
    public static let eventsFile = "Calendar/calendar_events.json"
    public static let completionsFile = "Notifications/completions.json"

    // MARK: your own events

    public func events() throws -> [CalendarEvent] {
        try rows(ResourceStore.eventsFile).compactMap { CalendarEvent($0) }.sorted { $0.date != $1.date ? $0.date < $1.date : ($0.time ?? "") < ($1.time ?? "") }
    }

    /// Adds an event (`id` nil) or changes one. The time is kept as "HH:MM" on a 24-hour clock, or nothing; it
    /// may be given any way the app reads a time ("14:30", "2:30 PM"), which is how the clock hands it over.
    @discardableResult
    public func saveEvent(id: Int?, title: String, date: String, time: String? = nil, notes: String? = nil) throws -> CalendarEvent {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("Give the event a title.") }
        let day = String(date.trimmingCharacters(in: .whitespaces).prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("\"\(date)\" isn't a real date.") }
        var clock: String?
        if let t = tidy(time) {
            guard let read = TimeOfDay.clock24(t) else { throw FileProblem("\"\(t)\" is not a time the app can read. Choose the time with the clock, or leave it empty.") }
            clock = read
        }
        var all = try rows(ResourceStore.eventsFile)
        let stamp = Clock.stamp()
        var row: JSONObject
        if let id {
            guard let i = all.firstIndex(where: { $0["event_id"]?.int == id }) else { throw FileProblem("That event is no longer there.") }
            row = all.remove(at: i)
        } else {
            row = JSONObject([("event_id", .int(try newID("calendar_events", among: all, key: "event_id")))])
            row["created_at"] = .string(stamp)
        }
        row["title"] = .string(name)
        row["event_date"] = .string(day)
        row["event_time"] = .optional(clock)
        row["notes"] = .optional(tidy(notes))
        row["updated_at"] = .string(stamp)
        // the web version's order of keys
        let ordered = JSONObject(["event_id", "title", "event_date", "event_time", "notes", "created_at", "updated_at"].compactMap { key in row[key].map { (key, $0) } })
        all.append(ordered)
        try write(all, to: ResourceStore.eventsFile)
        return CalendarEvent(ordered)!
    }

    public func deleteEvent(id: Int) throws {
        let all = try rows(ResourceStore.eventsFile)
        guard all.contains(where: { $0["event_id"]?.int == id }) else { return }
        try write(all.filter { $0["event_id"]?.int != id }, to: ResourceStore.eventsFile)
    }

    // MARK: reminders

    private func completedKeys() -> Set<String> {
        Set(((try? rows(ResourceStore.completionsFile)) ?? []).compactMap { row in
            guard let kind = row["source_kind"]?.string, let due = row["due_date"]?.string else { return nil }
            let source = row["source_id"]?.string ?? row["source_id"]?.int.map(String.init) ?? ""
            return "\(kind):\(source):\(due.prefix(10))"
        })
    }

    /// Everything due on or before `to` (and, when `from` is given, not before it), the earliest first. Things
    /// marked complete, things in `snoozed` (by id), and what belongs to a page or a group of the Info page that is
    /// turned off (`off`) are left out. A kind of thing this kind of resource doesn't have never shows.
    public func reminders(from: String? = nil, to: String, today: String = Clock.today(), off: Set<String> = [], snoozed: Set<String> = []) -> [Reminder] {
        let done = completedKeys()
        var out: [Reminder] = []
        func add(_ r: Reminder) {
            if r.dueDate > to { return }
            if let from, r.dueDate < from { return }
            if done.contains(r.id) || snoozed.contains(r.id) { return }
            out.append(r)
        }
        func days(_ due: String) -> Int { Aging.days(from: today, to: due) ?? 0 }
        let infoOn = !off.contains(Page.businessInfo.rawValue)
        for source in ReminderSource.all {
            switch source.section {
            case "invoices":
                guard resource.type != .personal, !off.contains(Page.invoices.rawValue) else { continue }
                for i in (try? invoices()) ?? [] where i.isOwed {
                    guard let due = i.dueDate, Clock.isRealDay(due) else { continue }
                    add(Reminder(kind: source.kind, kindLabel: source.label, sourceID: String(i.id), dueDate: due, daysUntil: days(due), title: "Invoice \(i.number) · \(i.customerLine)",
                                 detail: "Invoices · \(InfoValue.money(i.totalCents))", page: .invoices, section: nil))
                }
            case "bills":
                guard !off.contains(Page.bills.rawValue) else { continue }
                for b in (try? bills()) ?? [] where !b.isPaid && !b.isVoid {
                    guard let due = b.dueDate, Clock.isRealDay(due) else { continue }
                    add(Reminder(kind: source.kind, kindLabel: source.label, sourceID: String(b.id), dueDate: due, daysUntil: days(due), title: b.vendorName + (b.number.map { " · bill \($0)" } ?? ""),
                                 detail: "Bills · \(InfoValue.money(b.amountCents))", page: .bills, section: nil))
                }
            case "calendar_events":
                guard !off.contains(Page.calendar.rawValue) else { continue }
                for e in (try? events()) ?? [] where Clock.isRealDay(e.date) {
                    add(Reminder(kind: source.kind, kindLabel: source.label, sourceID: String(e.id), dueDate: e.date, daysUntil: days(e.date), title: e.title,
                                 detail: [e.time.map(TimeOfDay.shown) ?? "", e.notes ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), page: .calendar, section: nil))
                }
            default:
                guard infoOn, let section = InfoRegistry.section(source.section, for: resource.type), !off.contains("bigroup:\(section.groupKey)") else { continue }
                let rows: [JSONObject] = section.isSingleton ? (((try? infoRecord(section)) ?? nil).map { [$0] } ?? []) : ((try? self.rows(section.file)) ?? [])
                for row in rows {
                    guard let due = row[source.due]?.string.map({ String($0.prefix(10)) }), Clock.isRealDay(due) else { continue }
                    if let column = source.excludeColumn, let value = row[column]?.string, source.excludeValues.contains(value) { continue }
                    if let column = source.doneColumn, let value = row[column], !value.isNull { continue }
                    let shown: (String) -> String? = { column in
                        guard let field = section.field(column) else { return row[column]?.string }
                        let text = InfoValue.shown(row, field)
                        return text == "—" ? nil : InfoFormWords.words(text)
                    }
                    let context = source.context.compactMap(shown).joined(separator: " · ")
                    add(Reminder(kind: source.kind, kindLabel: source.label, sourceID: section.isSingleton ? "1" : String(row[section.pk]?.int ?? 0), dueDate: due, daysUntil: days(due),
                                 title: shown(source.title) ?? source.label, detail: [section.label, context].filter { !$0.isEmpty }.joined(separator: " · "), page: .businessInfo, section: section.name))
                }
            }
        }
        // the action items of meeting minutes that have a due date
        if resource.type != .personal, !off.contains(Page.meetingMinutes.rawValue) {
            for m in (try? minutes()) ?? [] {
                for (i, a) in m.actionItems.enumerated() where Clock.isRealDay(a.due) {
                    add(Reminder(kind: "action_item", kindLabel: "Action item", sourceID: "\(m.id):\(i)", dueDate: a.due, daysUntil: days(a.due),
                                 title: a.description.isEmpty ? "(action item)" : a.description,
                                 detail: [a.owner.isEmpty ? "" : "Owner: \(a.owner)", "From minutes \(m.meetingDate)" + (m.subtitle.isEmpty ? "" : " (\(m.subtitle))")].filter { !$0.isEmpty }.joined(separator: " · "),
                                 page: .meetingMinutes, section: nil))
                }
            }
        }
        // the tax paperwork of the Check-up page: what has a date and is not ticked yet
        if !off.contains(Page.checkup.rawValue), paperworkReminds() {
            for year in paperworkYearsToRemindOf(today: today) {
                for item in (try? taxPaperwork(year: year, today: today, off: off)) ?? [] where !item.done && !item.automatic && item.reminds {
                    guard let due = item.due else { continue }
                    add(Reminder(kind: ResourceStore.paperworkKind, kindLabel: "Tax paperwork", sourceID: "\(year):\(item.key)", dueDate: due, daysUntil: days(due), title: item.title,
                                 detail: "Check-up · tax year \(year)", page: .checkup, section: "paperwork|\(year)"))   // (with its year: "Open" led to the list of the year in front, where a line of the year before is not)
                }
            }
        }
        return out.sorted { $0.dueDate != $1.dueDate ? $0.dueDate < $1.dueDate : $0.id < $1.id }
    }

    static let paperworkKind = "tax_paperwork"

    /// The tax years whose paperwork is reminded of: the one in front (last year's until the end of April),
    /// and the one before it only when its list was ever used (a tick or a line of the person's own). Without
    /// that second rule, someone who starts using the app would be met by last year's dates, all long past.
    func paperworkYearsToRemindOf(today: String) -> [Int] {
        let front = ResourceStore.paperworkYear(on: today)
        let before = (try? JSON.parse(Data(contentsOf: url(ResourceStore.checkupFile))))?["paperwork"]?[String(front - 1)]
        let used = !(before?["ticked"]?.array ?? []).isEmpty || !(before?["own"]?.array ?? []).isEmpty
        return used ? [front - 1, front] : [front]
    }

    /// Marks a reminder complete so that it is not shown again for that date. One that repeats (a compliance event,
    /// a recurring expense, home or equipment maintenance) moves on to its next date; a one-time compliance event
    /// is marked done on its own row.
    public func completeReminder(_ r: Reminder) throws {
        // a line of the tax paperwork is ticked where it is kept, on the Check-up page's list
        if r.kind == ResourceStore.paperworkKind {
            let parts = r.sourceID.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let year = Int(parts[0]) else { throw FileProblem("That line of the tax paperwork is no longer there.") }
            try tickPaperwork(year: year, key: parts[1], on: true)
            return
        }
        var done = try rows(ResourceStore.completionsFile)
        if !done.contains(where: { $0["source_kind"]?.string == r.kind && ($0["source_id"]?.string ?? $0["source_id"]?.int.map(String.init)) == r.sourceID && $0["due_date"]?.string == r.dueDate }) {
            done.append(JSONObject([("source_kind", .string(r.kind)), ("source_id", .string(r.sourceID)), ("due_date", .string(r.dueDate)), ("completed_at", .string(Clock.stamp()))]))
            try write(done, to: ResourceStore.completionsFile)
        }
        guard ["compliance", "recurring_expense", "home_maintenance", "equipment_maintenance"].contains(r.kind), let name = r.section,
              let section = InfoRegistry.section(name, for: resource.type), let id = Int(r.sourceID) else { return }
        var all = try rows(section.file)
        guard let i = all.firstIndex(where: { $0[section.pk]?.int == id }) else { return }
        switch r.kind {
        case "compliance":
            if let how = Reminders.frequency(all[i]["recurrence"]?.string) { all[i]["due_date"] = .string(Reminders.rollForward(r.dueDate, how)) }
            // (a date, so the day on this Mac: a world-time stamp said December 26 for something done on the
            // evening of the 25th)
            else { all[i]["completed_at"] = .string(Clock.today()) }
        case "recurring_expense":
            guard let how = Reminders.frequency(all[i]["frequency"]?.string) else { return }
            all[i]["next_due_date"] = .string(Reminders.rollForward(r.dueDate, how))
        default:
            let word = (all[i]["frequency"]?.string ?? "").trimmingCharacters(in: .whitespaces).lowercased()
            let next: String? = word == "semiannual" ? Reminders.rollForward(r.dueDate, .quarterly, times: 2) : Reminders.frequency(word).map { Reminders.rollForward(r.dueDate, $0) }
            all[i]["service_date"] = .string(r.dueDate)
            all[i]["next_service_date"] = .optional(next)
        }
        try write(all, to: section.file)
    }

    /// Moves what a reminder is about to another day, where it is kept (an invoice's due date, a license's expiry,
    /// an event's day, an action item's due date).
    public func rescheduleReminder(_ r: Reminder, to newDate: String) throws {
        let day = String(newDate.trimmingCharacters(in: .whitespaces).prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("\"\(newDate)\" isn't a real date.") }
        if r.kind == ResourceStore.paperworkKind {
            // a line of the person's own has a date of its own; the others are the IRS's dates
            let parts = r.sourceID.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let year = Int(parts[0]), parts[1].hasPrefix("own-") else {
                throw FileProblem("That date is the IRS's own, so it can't be moved. When it is done, mark it complete; to see it later, snooze it.")
            }
            try movePaperwork(year: year, key: parts[1], to: day)
            return
        }
        if r.kind == "action_item" {
            let parts = r.sourceID.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, var m = try minutes().first(where: { $0.id == parts[0] }), m.actionItems.indices.contains(parts[1]) else { throw FileProblem("That action item is no longer there.") }
            m.actionItems[parts[1]].due = day
            _ = try saveMinutes(m)
            return
        }
        guard let source = ReminderSource.all.first(where: { $0.kind == r.kind }), let id = Int(r.sourceID) else { throw FileProblem("That kind of reminder can't be moved.") }
        let file: String, key: String
        switch source.section {
        case "invoices": (file, key) = (ResourceStore.invoicesFile, "invoice_id")
        case "bills": (file, key) = (ResourceStore.billsFile, "bill_id")
        case "calendar_events": (file, key) = (ResourceStore.eventsFile, "event_id")
        default:
            guard let section = InfoRegistry.section(source.section, for: resource.type) else { throw FileProblem("That kind of reminder can't be moved.") }
            if section.isSingleton {
                guard var record = try infoRecord(section) else { throw FileProblem("That entry is no longer there.") }
                record[source.due] = .string(day)
                try put(JSON.data(.object(record)), to: url(section.file), mode: 0o600)
                return
            }
            (file, key) = (section.file, section.pk)
        }
        var all = try rows(file)
        guard let i = all.firstIndex(where: { $0[key]?.int == id }) else { throw FileProblem("That entry is no longer there.") }
        all[i][source.due] = .string(day)
        try write(all, to: file)
    }
}

/// Words for a value kept as a key ("tax_federal_estimated" → "Tax federal estimated").
enum InfoFormWords {
    static func words(_ option: String) -> String {
        guard option.contains("_"), option == option.lowercased() else { return option }
        let spaced = option.replacingOccurrences(of: "_", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }
}

extension InfoValue {
    /// "$1,234.56"
    public static func money(_ cents: Int) -> String {
        let a = abs(cents), whole = String(a / 100)
        var grouped = ""
        for (i, c) in whole.reversed().enumerated() { if i > 0, i % 3 == 0 { grouped.append(",") }; grouped.append(c) }
        return (cents < 0 ? "−$" : "$") + String(grouped.reversed()) + "." + String(format: "%02d", a % 100)
    }
}
