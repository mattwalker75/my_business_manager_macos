// The app looking after the data by itself (version 1.1.0): backups on a schedule, the Mac's own notifications
// for due dates, and the due dates as a calendar file. The rules and the files are in the core (Keeping.swift);
// this is what runs them.
import AppKit
import UserNotifications
import MyBusinessManagerCore

extension AppModel {
    // MARK: backups on a schedule

    /// Makes the scheduled backup when one is due. Looked at when a data folder is opened, every hour, and when
    /// the day changes. Does nothing in a test, or while one is running.
    func backUpIfDue() {
        guard !Home.isTesting, let store, !backupRunning, settings.backup.enabled else { return }
        guard store.backupIsDue(settings.backup) else {
            // (switched on, and the folder is not there: said once, so that "no backups for a month" is not a surprise)
            if let problem = store.backupProblem(settings.backup), backupProblemSaid != problem { backupProblemSaid = problem; say("The scheduled backup was not made. \(problem)", isError: true) }
            return
        }
        runBackup(settings.backup, announce: false)
    }

    /// Makes a backup now, with the settings as they are shown (Settings › Back Up Now).
    func backUpNow(_ backup: BackupSettings) {
        guard let store else { return }
        if let problem = store.backupProblem(backup) { say(problem, isError: true); return }
        guard !backupRunning else { say("A backup is already running."); return }
        runBackup(backup, announce: true)
    }

    private func runBackup(_ backup: BackupSettings, announce: Bool) {
        guard let store else { return }
        // (read here, on the main thread: the Mac may ask the person to allow it)
        let password = backup.protect ? BackupPassword.read() : nil
        backupRunning = true
        Task {
            let result = await AppModel.inBackground { try store.runScheduledBackup(backup, password: password) }
            backupRunning = false
            switch result {
            case .success(let file):
                backupProblemSaid = nil
                lastBackup = Clock.today()
                if announce { say("The backup was saved: \(file.lastPathComponent)") }
            case .failure(let error):
                // A backup made by itself that keeps failing for the same reason says so once a day, not at
                // every hourly look (a password switch with no password readable on this Mac, a full disk:
                // the same words every hour; second review, A17). One asked for by hand always answers.
                let mark = "\(Clock.today())|\(error)"
                if announce || backupProblemSaid != mark { say("The backup could not be made. \(error)", isError: true) }
                backupProblemSaid = mark
            }
        }
    }

    static func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
        await Task.detached(priority: .utility) { Result { try work() } }.value
    }

    /// When the latest of the app's own backups in the chosen folder was made, in words; nil when there is none.
    func lastBackupWords(_ backup: BackupSettings) -> String? {
        guard let store, !backup.folder.isEmpty else { return nil }
        let folder = URL(fileURLWithPath: (backup.folder as NSString).expandingTildeInPath, isDirectory: true)
        guard let day = store.keptBackups(in: folder).first?.day, let age = Aging.days(from: day, to: Clock.today()) else { return nil }
        return age <= 0 ? "today" : (age == 1 ? "yesterday" : "\(age) days ago")
    }

    // MARK: the due dates, for the Mac's notifications and for the calendar file

    /// Everything that is due from today on, in every resource, the soonest first.
    func dueEverywhere(days ahead: Int = 400) -> [(resource: String, reminder: Reminder)] {
        let today = Clock.today()
        guard let until = Aging.day(today, plus: ahead) else { return [] }
        var out: [(resource: String, reminder: Reminder)] = []
        for resource in resources where resource.archivedAt == nil && !missingFolders.contains(resource.id) {
            guard let files = files(of: resource) else { continue }
            for r in files.reminders(from: today, to: until, today: today, off: offPages(for: resource)) { out.append((resource.name, r)) }
        }
        return out.sorted { $0.reminder.dueDate != $1.reminder.dueDate ? $0.reminder.dueDate < $1.reminder.dueDate : $0.reminder.title < $1.reminder.title }
    }

    static var calendarFileURL: URL { Home.folder.appendingPathComponent("Calendar/My Business Manager due dates.ics") }

    /// Brings the calendar file and the Mac's notifications in step with what is due now. Called when a data
    /// folder is opened, when the day changes, and a little after anything is saved.
    func publishDueDates() {
        guard store != nil else { return }
        let wantsFile = settings.calendarFile, wantsNotes = settings.macNotifications
        guard wantsFile || wantsNotes else { return }
        let due = dueEverywhere()
        if wantsFile {
            let text = CalendarFeed.ics(due)
            let at = AppModel.calendarFileURL
            try? FileManager.default.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
            // (only when it differs: a calendar that watches the file is not woken for nothing)
            if (try? String(contentsOf: at, encoding: .utf8))?.components(separatedBy: "\r\n").filter({ !$0.hasPrefix("DTSTAMP") }) != text.components(separatedBy: "\r\n").filter({ !$0.hasPrefix("DTSTAMP") }) {
                try? AtomicFile.write(Data(text.utf8), to: at)
            }
        }
        if wantsNotes { DueNotifications.schedule(due, leadDays: settings.leadDays) }
    }

    /// Asked a little after something was saved (one write of the file for a run of saves).
    func publishDueDatesSoon() {
        guard settings.calendarFile || settings.macNotifications, !Home.isTesting else { return }
        duePublisher?.cancel()
        duePublisher = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { self?.publishDueDates() }
        }
    }
}

/// Due dates as the Mac's own notifications, so that they show while the app is closed. The Mac keeps at most
/// 64 waiting for one app, so the soonest are handed over: each on its due day at nine in the morning, and the
/// ones that are still a while off once more a week before.
enum DueNotifications {
    /// Notifications need the app to be a real application (not a test run or the development binary).
    static var available: Bool { !Home.isTesting && Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    /// Asks the Mac, the first time, whether the app may show notifications; `then` gets the answer.
    static func ask(_ then: @escaping @MainActor (Bool) -> Void) {
        guard available else { Task { @MainActor in then(false) }; return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in Task { @MainActor in then(granted) } }
    }

    /// What would be handed to the Mac for a list of due dates: (when, title, words), the soonest first.
    static func plan(_ due: [(resource: String, reminder: Reminder)], today: String = Clock.today(), most: Int = 60) -> [(day: String, title: String, body: String, id: String)] {
        var out: [(day: String, title: String, body: String, id: String)] = []
        for item in due {
            let r = item.reminder
            guard r.dueDate >= today else { continue }
            let id = "\(item.resource)|\(r.kind)|\(r.sourceID)|\(r.dueDate)"
            out.append((r.dueDate, "Due today: \(r.title)", "\(r.kindLabel) · \(item.resource)", id + "|day"))
            if let week = Aging.day(r.dueDate, plus: -7), week > today { out.append((week, "Due in a week: \(r.title)", "\(r.kindLabel) · \(item.resource) · due \(r.dueDate)", id + "|week")) }
        }
        return Array(out.sorted { $0.day != $1.day ? $0.day < $1.day : $0.title < $1.title }.prefix(most))
    }

    static func schedule(_ due: [(resource: String, reminder: Reminder)], leadDays: Int) {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        let planned = plan(due)
        center.removeAllPendingNotificationRequests()
        for item in planned {
            let parts = item.day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            var when = DateComponents()
            when.year = parts[0]; when.month = parts[1]; when.day = parts[2]; when.hour = 9
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    static func stop() {
        guard available else { return }
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
