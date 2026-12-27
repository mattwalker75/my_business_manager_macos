// What the window shows and does: which data folder is open, the list of resources, the resource and the page in
// front, the settings, and every action a button takes. The views only draw this and call it.
import SwiftUI
import AppKit
import MyBusinessManagerCore

/// A question asked in a sheet: one line to type (a title, a new name), or words to type before something is
/// removed. `action` gets what was typed and gives back what went wrong, or nil when it is done.
struct Ask: Identifiable {
    let id = UUID()
    var title: String
    var message = ""
    /// the words over the box ("Note title")
    var label = ""
    var initial = ""
    var button = "Save"
    var danger = false
    /// When set, nothing is typed in freely: these exact words must be typed before the button works.
    var mustType: String?
    /// what to do when the sheet is put away without its button (Cancel)
    var cancelled: (() -> Void)?
    var action: (String) -> String?
}

/// A sheet with a form of its own (adding a document, a folder's name and notes, …).
struct Panel: Identifiable {
    let id = UUID()
    let view: AnyView
    init<V: View>(_ view: V) { self.view = AnyView(view) }
}

/// A sheet over the window.
enum Sheet: Identifiable, Equatable {
    case addResource
    case deleteResource(Resource)
    case ask(Ask)
    case panel(Panel)
    /// how to use one page: the Help button at the top right of every page
    case help(Page)
    var id: String {
        switch self {
        case .addResource: return "add"
        case .deleteResource(let r): return "delete-\(r.id)"
        case .ask(let a): return "ask-\(a.id)"
        case .panel(let p): return "panel-\(p.id)"
        case .help(let page): return "help-\(page.rawValue)"
        }
    }
    static func == (a: Sheet, b: Sheet) -> Bool { a.id == b.id }
}

/// A short line shown at the bottom of the window for a few seconds.
struct Notice: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var isError = false
}

/// "Save changes?" and the like. One place, so a test or a development run can answer for the person.
enum Confirm {
    static var answer: ((_ title: String, _ message: String, _ button: String) -> Bool)?

    @MainActor
    static func ask(_ title: String, message: String = "", button: String = "Save", danger: Bool = false) -> Bool {
        if let answer { return answer(title, message, button) }
        if Home.isTesting { return true }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = danger ? .warning : .informational
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        if danger { alert.buttons.first?.hasDestructiveAction = true }
        return alert.runModal() == .alertFirstButtonReturn
    }
}

@MainActor
final class AppModel: ObservableObject {
    enum Stage: Equatable {
        /// No data folder has been chosen on this Mac yet.
        case welcome
        /// The data folder that was chosen is not there (a disk not plugged in, a folder moved).
        case missing(String)
        /// The data folder is there but can't be opened: its path, and why (the list of resources is damaged, say).
        case damaged(String, String)
        case ready
    }

    @Published private(set) var stage: Stage = .welcome
    @Published private(set) var store: DataStore?
    /// Changes every time a data folder is opened: every window then goes back to Choose a resource.
    @Published private(set) var storeID = UUID()
    @Published private(set) var resources: [Resource] = []
    /// The pages turned off for each resource (by its id), from its feature_visibility.json.
    @Published private(set) var offPages: [Int: Set<String>] = [:]
    /// The settings as saved in the data folder.
    @Published private(set) var settings = AppSettings()
    /// Settings being tried out on the Settings page and not saved yet; the windows show these while they are set.
    @Published var preview: AppSettings?
    @Published var prefs: AppPrefs
    @Published var notice: Notice?
    /// The Assistant's own window (when Settings say it has one).
    let desk = AssistantDesk()
    /// The main windows that are open.
    private var sessions: [() -> WindowSession?] = []
    func register(_ session: WindowSession) { sessions.append { [weak session] in session } }

    /// How many windows other than `asking` hold words that are not saved (a note, minutes). Everything that
    /// draws every window again from nothing (another text size, another data folder) would drop those words
    /// without a question, so it is refused while there are any.
    func windowsWithUnsavedWords(otherThan asking: WindowSession? = nil) -> Int {
        var seen = Set<ObjectIdentifier>()
        return sessions.compactMap { $0() }.filter { $0 !== asking && seen.insert(ObjectIdentifier($0)).inserted && ($0.unsaved?() ?? false) }.count
    }
    /// Whether another window than `asking` shows Settings right now (a window that is really on the screen:
    /// one that was closed must never keep tried settings alive).
    func isOnSettings(otherThan asking: WindowSession) -> Bool {
        sessions.compactMap { $0() }.contains { $0 !== asking && $0.page == .settings && !$0.closed && $0.window?.isVisible != false }
    }
    static let unsavedElsewhere = "Another window has words that are not saved (a note, or minutes). Save or close them first: this would draw every window again, and they would be lost."

    /// Asked before the app quits: every window with unsaved words (a note, minutes) asks its own question.
    /// False means one of them said "stay".
    func mayQuit() -> Bool {
        for session in sessions.compactMap({ $0() }) where session.mayLeave?() == false { return false }
        // (a backup cut off half way leaves no backup: the unfinished file is not even kept)
        if backupRunning, !Confirm.ask("A backup is running", message: "The backup of your data is not finished. If you quit now it is not made; the next one runs when the app is next open. Wait a moment and quit again to let it finish.",
                                       button: "Quit Anyway", danger: true) { return false }
        return true
    }

    /// Shows a page of a resource in a main window: one that has the resource in front, else any (it then opens
    /// the resource), and brings that window forward. False when there is no main window, or it would not leave
    /// what it has unsaved.
    @discardableResult
    func show(_ page: Page, errand: String? = nil, of resource: Resource) -> Bool {
        let open = sessions.compactMap { $0() }
        sessions = open.map { s in { [weak s] in s } }
        guard let target = open.first(where: { $0.active?.id == resource.id }) ?? open.first else { return false }
        if target.active?.id != resource.id { target.open(resource) }
        guard target.active?.id == resource.id else { return true }
        target.go(page, errand: errand)
        target.window?.makeKeyAndOrderFront(nil)
        return true
    }

    /// Whether an AI key is saved in the Keychain (looked up once, and again when it is saved or removed).
    @Published private(set) var hasAIKey = AIKey.exists
    /// Saves the key, for the service whose address is given (the one in the Settings box when Save Key is pressed).
    func saveAIKey(_ key: String, for address: String? = nil) -> Bool {
        let host = AIService.host(of: address ?? settings.ai.baseURL)
        do {
            try AIKey.save(key)
            hasAIKey = true
            prefs.aiKeyHost = host.isEmpty ? nil : host
            try? prefs.save()
            say(host.isEmpty ? "The key is saved in this Mac's Keychain" : "The key is saved in this Mac's Keychain, for \(host)")
            return true
        } catch { say("\(error)", isError: true); return false }
    }

    /// The site the saved key belongs to. A key saved before this was kept (or put there by the import script)
    /// belongs to the service that stands in the SAVED settings; that is written down the first time it is asked.
    func aiKeyHost() -> String {
        if let host = prefs.aiKeyHost { return host }
        let host = AIService.host(of: settings.ai.baseURL)
        if hasAIKey, !host.isEmpty { prefs.aiKeyHost = host; try? prefs.save() }
        return host
    }

    /// The key to send to an address: the saved one when that address is the service it was saved for, and
    /// nothing otherwise.
    func aiKey(for address: String) -> String {
        AIService.mayHaveKey(address, savedFor: aiKeyHost()) ? AIKey.read() : ""
    }

    /// Why no key goes to an address that needs one, in words; nil when one does, or none is needed.
    func aiKeyProblem(for address: String) -> String? {
        if AIService.isLocal(address) || !hasAIKey { return nil }
        if AIService.mayHaveKey(address, savedFor: aiKeyHost()) { return nil }
        let own = AIService.host(of: address), saved = aiKeyHost()
        if own == saved { return "The saved key is only sent over https, and this address is plain http. Use the service's https address." }
        return "The saved key belongs to \(saved.isEmpty ? "another service" : saved), so it was not sent to \(own.isEmpty ? "this address" : own). Save this service's own key in Settings (it takes the place of the saved one)."
    }
    func removeAIKey() {
        guard Confirm.ask("Remove the AI key?", message: "It is taken out of this Mac's Keychain. The assistant stops working until a key is saved again.", button: "Remove", danger: true) else { return }
        AIKey.remove()
        hasAIKey = false
        prefs.aiKeyHost = nil
        try? prefs.save()
        say("The key was removed")
    }
    /// Development runs only (`MBM_SAMPLE=1`): the Dashboard shows example figures.
    var showsSample = false
    let look = Look()

    init() {
        prefs = AppPrefs.load()
        watchTheDay()
        if let path = prefs.dataFolder { openRemembered(path) }
        // before a data folder is open (the welcome, a missing folder) the window still shows the skyline
        if store == nil { applyLook() }
    }

    // MARK: the data folder

    /// The resources that are listed but whose folder is not in the data folder right now.
    @Published var missingFolders: Set<Int> = []

    /// Why a resource can't be opened right now; nil when it can.
    func cannotOpen(_ resource: Resource) -> String? {
        guard let store else { return "No data folder is open." }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: store.folder(of: resource).path, isDirectory: &isFolder), isFolder.boolValue {
            if missingFolders.contains(resource.id) { missingFolders.remove(resource.id); try? store.makeFolders(for: resource) }
            return nil
        }
        missingFolders.insert(resource.id)
        return "The folder of \"\(resource.name)\" is not in your data folder (\(Paths.short(store.folder(of: resource)))). Nothing is lost by this app: put the folder back where it was, then open it again. Until then it is not opened, so that no empty one is started in its place."
    }

    /// The settings the window is drawn with: the ones being tried out, else the saved ones.
    var shownSettings: AppSettings { preview ?? settings }

    /// The app's own skyline picture: inside the built app, or in the repository in a development run.
    static var builtInWallpaper: URL? {
        let name = AppSettings.builtInWallpaper
        if let inApp = Bundle.main.resourceURL?.appendingPathComponent("Wallpaper/\(name)"), FileManager.default.fileExists(atPath: inApp.path) { return inApp }
        let inRepo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Wallpaper/\(name)")
        return FileManager.default.fileExists(atPath: inRepo.path) ? inRepo : nil
    }

    /// A folder remembered from last time is only ever opened, never made: if it is gone (a disk that is not
    /// plugged in), starting an empty one in its place would look as if everything had been lost.
    private func openRemembered(_ path: String) {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard DataStore.kind(of: url) == .dataStore else { stage = .missing(path); return }
        // The folder is there. If it can't be opened, the reason is kept and shown: it used to be thrown away,
        // and the screen said the folder "can't be found… plug the disk in", with Try Again changing nothing.
        do { try open(url) } catch { stage = .damaged(path, "\(error)") }
    }

    func tryRememberedFolderAgain() {
        switch stage {
        case .missing(let path), .damaged(let path, _): openRemembered(path)
        default: break
        }
    }

    /// From "Your data folder is not there": the folder chosen in its place. One that already holds the data is
    /// opened. An EMPTY one (the remembered path itself, when a disk's empty mount point was left behind, or the
    /// wrong folder picked) would start a brand-new data folder, which on that screen looks exactly like
    /// "everything is gone": so that is asked first. False when the person said no.
    @discardableResult
    func useInPlaceOfMissing(_ picked: URL) throws -> Bool {
        if let problem = DataStore.problem(with: picked) { throw FileProblem(problem) }
        if DataStore.kind(of: picked) != .dataStore {
            guard Confirm.ask("Start a new, empty data folder?",
                              message: "\(Paths.short(picked)) is empty: your data is not in it. Using it starts over with nothing in the app (the data you had is not touched, wherever it is). If you were looking for your data, press Cancel and choose the folder that holds resources.json.",
                              button: "Start Empty", danger: true) else { return false }
        }
        try useDataFolder(picked)
        return true
    }

    // MARK: the day

    /// The day it is on this Mac, as the windows last heard. The Dashboard and the Calendar are drawn from it:
    /// left open overnight they kept yesterday's date, "today" and "overdue by" until something was clicked.
    @Published private(set) var day = Clock.today()
    private var dayWatch: NSObjectProtocol?

    private func watchTheDay() {
        // (the Mac says when the day changes, also on waking from sleep when it changed meanwhile)
        dayWatch = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.dayMayHaveChanged() }
        }
    }

    /// A new day: the pages are drawn again for it, what is due is read again, and the recurring templates run.
    func dayMayHaveChanged(today: String = Clock.today()) {
        guard today != day else { return }
        day = today
        guard store != nil else { return }
        runRecurring()
        for resource in resources { saved(in: resource) }
        publishDueDates()
        backUpIfDue()
    }

    /// Uses `url` as the data folder from now on: opens it, or makes it when it is missing or empty.
    func useDataFolder(_ url: URL) throws {
        if windowsWithUnsavedWords() > 0 { throw FileProblem("A window has words that are not saved (a note, or minutes). Save or close them first: opening another data folder closes what every window has open.") }
        try open(url)
        prefs.dataFolder = store?.root.path
        try? prefs.save()
    }

    private func open(_ url: URL) throws {
        let opened = try DataStore.open(url, wallpaper: AppModel.builtInWallpaper)
        let list = try opened.loadResources()
        // a resource brought over by the import script has the web version's folders: whatever the Mac app's own
        // set is missing (and its guide) is made now; nothing that is there is changed
        // A resource whose own folder is not there (moved in the Finder, not yet brought down by a syncing
        // service) is NOT given a new, empty one: that showed it as if it had never held anything, and new
        // entries began at 1 again. It is listed, and says its folder is missing, until the folder is back.
        var gone = Set<Int>()
        for resource in list where resource.archivedAt == nil {
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: opened.folder(of: resource).path, isDirectory: &isFolder), isFolder.boolValue { try? opened.makeFolders(for: resource) }
            else { gone.insert(resource.id) }
        }
        missingFolders = gone
        // every resource has its own (empty) folder in the AI Vault, named like its folder here
        opened.makeVaultFolders()
        // what the person does from here on can be undone, one turn of the window at a time
        opened.journal.isOn = !Home.isTesting || AppModel.undoInTests
        opened.journal.groupsByTurn = !Home.isTesting
        // (earlier versions and what was deleted: kept from here on, in the app's own folder)
        opened.history.isOn = !Home.isTesting || AppModel.historyInTests
        store = opened
        refreshUndo()
        // (the Assistant's own window was about a resource of the folder that is being left)
        desk.choose(nil)
        resources = list
        readFeatures()
        settings = opened.loadSettings()
        preview = nil
        storeID = UUID()
        stage = .ready
        applyLook()
        runRecurring()
        readScans(after: 2)
        // (a little after the window is up: a backup that is due, the calendar file, the Mac's notifications)
        if !Home.isTesting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.publishDueDates(); self?.backUpIfDue() }
        }
        // half-written files left by a crash or a power cut (never the file itself) are cleared, away from the window
        if !Home.isTesting { let root = opened.root; Task.detached(priority: .utility) { AtomicFile.sweep(root) } }
        // (said after the rest, so that it is what stays on the screen)
        if let problem = opened.settingsProblem() {
            say("\(problem) The app's own settings are shown instead. If you save Settings, the unreadable file is kept beside the new one as \(DataStore.damagedSettings).", isError: true)
        }
    }

    // MARK: recurring invoices and bills

    private var recurringDay = ""
    private var recurringTimer: Timer?

    /// Makes the invoices and bills whose templates are due, in every resource: when a data folder is opened, and
    /// again when a new day starts while the app stays open (looked at once an hour, as the web version did).
    func runRecurring() {
        recurringDay = Clock.today()
        var invoices = 0, bills = 0, problems: [String] = []
        for resource in resources where resource.archivedAt == nil {
            guard let files = files(of: resource) else { continue }
            do {
                // (the app's own doing, not the person's: not a step of Undo, and no earlier version in the History:
                // restoring such a version set a template's next day back, and its invoice was made again)
                let made: (invoices: Int, bills: Int, problems: [String])
                if let store { made = try store.journal.unrecorded { try store.history.unrecorded { try files.generateDue() } } } else { made = try files.generateDue() }
                // what the History kept longer than it keeps things goes now, whether or not its page is ever opened
                files.tidyHistory()
                problems += made.problems
                guard made.invoices + made.bills > 0 else { continue }
                invoices += made.invoices
                bills += made.bills
                saved(in: resource)
            } catch { problems.append("The recurring templates of \(resource.name) could not be run: \(error)") }
        }
        // what went wrong is said (it used to fail without a word), ahead of what was made
        if !problems.isEmpty {
            say(problems.count == 1 ? problems[0] : "\(problems.count) recurring templates could not be run. The first: \(problems[0])", isError: true)
        } else if invoices + bills > 0 {
            let parts = [invoices > 0 ? "\(invoices) invoice\(invoices == 1 ? "" : "s")" : "", bills > 0 ? "\(bills) bill\(bills == 1 ? "" : "s")" : ""].filter { !$0.isEmpty }
            say("Recurring templates made \(parts.joined(separator: " and "))")
        }
        if recurringTimer == nil, !Home.isTesting {
            recurringTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    // (the Mac's own word that the day changed comes first; this is for when it was missed)
                    guard let self, self.store != nil else { return }
                    self.backUpIfDue()
                    self.dayMayHaveChanged()
                    if Clock.today() != self.recurringDay { self.runRecurring() }
                }
            }
        }
    }

    /// Reads the list of resources again from the data folder.
    /// The resources marked archived (by a data folder that came from elsewhere; the Mac app never archives).
    var archived: [Resource] { resources.filter { $0.archivedAt != nil }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    /// Lines of the list of resources the app can't read: their resources are not shown (and are left alone).
    var unreadableResources: Int { store?.unreadableResourceLines() ?? 0 }

    /// Brings an archived resource back among the ones shown, after the person agrees.
    func bringBack(_ resource: Resource) {
        guard let store else { return }
        guard Confirm.ask("Bring \"\(resource.name)\" back?", message: "It is shown again with the other resources. Nothing it holds is changed.", button: "Bring Back") else { return }
        do {
            try store.unarchiveResource(id: resource.id)
            resources = try store.loadResources()
            readFeatures()
            say("\"\(resource.name)\" is back")
        } catch { say("\(error)", isError: true) }
    }

    func reload() {
        guard let store else { return }
        do { resources = try store.loadResources(); readFeatures() } catch { say("\(error)", isError: true) }
    }

    // MARK: the look

    /// Where the picture behind the window is: the one named in settings from the data folder's images, the
    /// app's own skyline when that is the one named and the copy is missing, or none.
    func wallpaperURL(for s: AppSettings) -> URL? {
        guard let name = s.backgroundImage else { return nil }
        if let inStore = store?.image(named: name), FileManager.default.fileExists(atPath: inStore.path) { return inStore }
        return name == AppSettings.builtInWallpaper ? AppModel.builtInWallpaper : nil
    }

    func applyLook() {
        let s = shownSettings
        TextScale.value = CGFloat(s.textScale)
        look.show(wallpaperURL(for: s))
        look.groundColor = Color(hex: s.backgroundColor)
    }

    func palette(systemIsDark: Bool) -> Palette {
        let s = shownSettings
        let dark: Bool
        switch s.theme {
        case .light: dark = false
        case .dark: dark = true
        case .system: dark = systemIsDark
        }
        return Palette(dark: dark, accent: Color(hex: s.accentColor) ?? Color(hex: AppSettings.defaultAccent)!, opacity: s.surfaceOpacity)
    }

    // MARK: settings

    /// Saves settings to the data folder after the person agrees. False when they said no or it could not be saved.
    @discardableResult
    func saveSettings(_ new: AppSettings, asking: Bool = true) -> Bool {
        guard let store else { return false }
        if asking, !Confirm.ask("Save these settings?", message: "They are kept in settings.json in your data folder.") { return false }
        do {
            try store.saveSettings(new)
            // another folder chosen as the AI Vault gets a folder for each resource too
            if new.ai.vaultPath != settings.ai.vaultPath { store.makeVaultFolders(new) }
            let was = settings
            settings = new
            preview = nil
            holdsSize = false
            applyLook()
            say("Settings saved")
            // the calendar file and the Mac's notifications follow their switches at once
            if was.macNotifications, !new.macNotifications { DueNotifications.stop() }
            if was.calendarFile, !new.calendarFile { try? FileManager.default.removeItem(at: AppModel.calendarFileURL) }
            publishDueDates()
            return true
        } catch {
            say("\(error)", isError: true)
            return false
        }
    }

    /// "Put a password on backups" is saved the moment it is flipped, apart from whatever else is being
    /// tried on the Settings page. It was a tried setting like the others, while its password went into the
    /// Keychain at once with a notice of its own: leaving Settings without Save left the switch off, and the
    /// backups believed sealed were plain .zip files (second review, C6).
    @discardableResult
    func setBackupProtect(_ on: Bool) -> Bool {
        guard let store else { return false }
        var next = settings
        next.backup.protect = on
        do {
            try store.saveSettings(next)
            settings = next
            if var tried = preview {
                tried.backup.protect = on
                preview = tried == next ? nil : tried
            }
            say(on ? "Saved: backups are sealed with the password from now on" : "Saved: backups are plain .zip files from now on")
            return true
        } catch {
            say("\(error)", isError: true)
            return false
        }
    }

    func toggleMenu() {
        withAnimation(.easeInOut(duration: 0.22)) { prefs.menuOpen.toggle() }
        try? prefs.save()
    }

    // MARK: resources

    /// The resources of one kind, by name. Archived ones are left out.
    func resources(of type: ResourceType) -> [Resource] {
        resources.filter { $0.type == type && $0.archivedAt == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Puts away settings that were only being tried out. A tried TEXT SIZE is the exception while another
    /// window holds words that are not saved: going back to the saved size draws every window again from
    /// nothing, and those words would be gone (trying the size was allowed because nothing was unsaved then;
    /// the typing began afterwards). The rest is put back, the size stays as it is for now, and it goes back by
    /// itself once nothing is unsaved (`releaseHeldSize`).
    func dropPreview() {
        guard let tried = preview else { return }
        if tried.textScale != settings.textScale, windowsWithUnsavedWords() > 0 {
            var only = settings
            only.textScale = tried.textScale
            preview = only
            holdsSize = true
            applyLook()
            say("The text size stays as it is for now: a window has words that are not saved (a note, or minutes), and changing the size would lose them. It goes back once they are saved or closed.", isError: true)
            return
        }
        holdsSize = false
        preview = nil
        applyLook()
    }

    /// A tried text size is still showing only because a window had unsaved words when it was to be put back.
    private(set) var holdsSize = false

    /// Asked whenever something was saved or a window moved on: a text size that was held is put back once no
    /// window has unsaved words any more.
    func releaseHeldSize() {
        guard holdsSize, windowsWithUnsavedWords() == 0 else { return }
        holdsSize = false
        if let tried = preview {
            var rest = tried
            rest.textScale = settings.textScale
            // (only the size was held, unless more was tried in Settings since: that stays)
            preview = rest == settings ? nil : rest
            applyLook()
        }
    }

    /// Makes a resource: its line in the list and its folder.
    func addResource(name: String, type: ResourceType) throws -> Resource {
        guard let store else { throw FileProblem("No data folder is open.") }
        let made = try store.createResource(name: name, type: type)
        resources = try store.loadResources()
        readFeatures()
        return made
    }

    // MARK: a resource's files

    /// The files of a resource. Pages read and write through this.
    func files(of resource: Resource) -> ResourceStore? {
        store.map { ResourceStore($0, resource) }
    }

    /// Goes up each time something of a resource is saved, so every window showing it reads it again.
    @Published private(set) var saves: [Int: Int] = [:]
    // MARK: backups on a schedule, and the due dates published (Keeping.swift)

    /// A backup is being made right now: shown in every window, and quitting asks first.
    @Published var backupRunning = false
    /// the day the last backup was made in this run (so that Settings shows it without looking in the folder again)
    @Published var lastBackup: String?
    var backupProblemSaid: String?
    var duePublisher: Task<Void, Never>?

    // MARK: reading the words in scans and photographs

    private var scanReader: Task<Void, Never>?
    /// how many scans and photographs are still to be read (shown on the Search page while it is above 0)
    @Published private(set) var scansWaiting = 0

    /// Reads the words in the scans and photographs that have not been read yet, in the background and one at a
    /// time. Started when a data folder is opened and a little after anything is saved (a document was added).
    func readScans(after seconds: Double = 0) {
        guard !Home.isTesting || AppModel.readsScansInTests else { return }
        scanReader?.cancel()
        let stores = resources.filter { $0.archivedAt == nil && !missingFolders.contains($0.id) }.compactMap { files(of: $0) }
        scanReader = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            if Task.isCancelled { return }
            let waiting = await Task.detached(priority: .utility) { stores.flatMap { ScanWords.waiting(in: $0) } }.value
            self?.scansWaiting = waiting.count
            for (i, file) in waiting.enumerated() {
                if Task.isCancelled { return }
                await Task.detached(priority: .utility) { ScanWords.read(file) }.value
                self?.scansWaiting = waiting.count - i - 1
            }
        }
    }
    /// (a test that is about the reading itself sets this; the others never start it)
    static var readsScansInTests = false

    // MARK: undo

    /// What Undo and Redo would take back or do again, in words for the menu; nil when there is nothing.
    @Published private(set) var undoWords: String?
    @Published private(set) var redoWords: String?
    static var undoInTests = false
    /// A test that is about the History page switches this on; the others keep no history.
    static var historyInTests = false

    func refreshUndo() {
        let u = store?.journal.undoName, r = store?.journal.redoName
        if u != undoWords { undoWords = u }
        if r != redoWords { redoWords = r }
    }

    /// Takes back the last change to the records (not the typing in a box: that has its own undo).
    func undoRecords() { moveInHistory(back: true) }
    func redoRecords() { moveInHistory(back: false) }

    private func moveInHistory(back: Bool) {
        guard let store else { return }
        if windowsWithUnsavedWords() > 0 {
            say("A window has words that are not saved (a note, or minutes). Save or close them first: undoing changes the records under them.", isError: true)
            return
        }
        do {
            let step = try back ? store.journal.undo() : store.journal.redo()
            if step.touchedLedger, let resource = resources.first(where: { $0.id == step.resourceID }), let files = files(of: resource) {
                files.noteChange("undone", back ? "Undone: \(step.name)" : "Done again: \(step.name)")
            }
            reload()
            for resource in resources { saves[resource.id, default: 0] += 1 }
            say(back ? "Undone: \(step.name)" : "Done again: \(step.name)")
        } catch { say("\(error)", isError: true) }
        refreshUndo()
    }

    func saved(in resource: Resource) {
        saves[resource.id, default: 0] += 1
        // (after this turn of the window: the step it made is closed by then)
        DispatchQueue.main.async { [weak self] in self?.refreshUndo() }
        readScans(after: 4)
        publishDueDatesSoon()
        // (after the page that saved has taken its own note of it)
        if holdsSize { DispatchQueue.main.async { [weak self] in self?.releaseHeldSize() } }
    }

    // MARK: one resource's own settings

    private func readFeatures() {
        guard let store else { offPages = [:]; return }
        var all: [Int: Set<String>] = [:]
        for r in resources { all[r.id] = store.disabledFeatures(of: r) }
        offPages = all
    }

    /// The page keys turned off for a resource.
    func offPages(for resource: Resource?) -> Set<String> { resource.flatMap { offPages[$0.id] } ?? [] }

    /// Turns a page on or off for one resource, at once: it only shows or hides the page in the menu, and what the
    /// page holds is never touched, so there is nothing to ask about (Matt, December 2026). False when it failed.
    @discardableResult
    func setPage(_ page: Page, on: Bool, for resource: Resource) -> Bool {
        guard let store else { return false }
        do {
            try store.setFeature(page.rawValue, enabled: on, for: resource)
            offPages[resource.id] = store.disabledFeatures(of: resource)
            return true
        } catch {
            say("\(error)", isError: true)
            return false
        }
    }

    /// Turns one group of the Info page on or off for a resource (its key is "bigroup:<the group>").
    @discardableResult
    func setFeature(_ key: String, on: Bool, for resource: Resource) -> Bool {
        guard let store else { return false }
        do {
            try store.setFeature(key, enabled: on, for: resource)
            offPages[resource.id] = store.disabledFeatures(of: resource)
            return true
        } catch {
            say("\(error)", isError: true)
            return false
        }
    }

    /// Why a resource can't be given this name (another has it, its folder is taken, …); nil when it can.
    func nameProblem(_ name: String, renaming resource: Resource? = nil) -> String? {
        store?.nameProblem(name, for: resource?.id)
    }

    /// Renames a resource and its folder, after the person agrees. Gives back what went wrong, or nil.
    func renameResource(_ resource: Resource, to newName: String) -> String? {
        guard let store else { return "No data folder is open." }
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = store.nameProblem(name, for: resource.id) { return problem }
        let folder = (try? Naming.fileOrFolderName(name)) ?? name
        guard Confirm.ask("Rename \"\(resource.name)\" to \"\(name)\"?", message: "Its folder in your data folder is renamed too, from \"\(resource.dirName)\" to \"\(folder)\". Everything in it stays as it is.", button: "Rename") else { return nil }
        do {
            try store.renameResource(id: resource.id, to: name)
            resources = try store.loadResources()
            readFeatures()
            say("Renamed to \"\(name)\"")
            return nil
        } catch { return "\(error)" }
    }

    /// Takes a resource out of the list and moves its folder to the Trash. False when it could not be done.
    @discardableResult
    func deleteResource(_ resource: Resource) -> Bool {
        guard let store else { return false }
        do {
            try store.deleteResource(id: resource.id)
            resources = try store.loadResources()
            readFeatures()
            say("\"\(resource.name)\" was deleted. Its folder is in the Trash.")
            return true
        } catch {
            say("\(error)", isError: true)
            return false
        }
    }

    // MARK: the Dashboard

    /// What the Dashboard shows. The figures come from the Ledger, the reminders and the other pages as each is
    /// built; until then a resource has nothing to show.
    func dashboard(for resource: Resource?) -> DashboardData {
        var data = showsSample ? DashboardData.sample : DashboardData(year: Calendar.current.component(.year, from: Clock.now()))
        data.leadDays = settings.leadDays
        // the five notes and documents changed last (the pages that are off are left out)
        if let resource, let files = files(of: resource) {
            let off = offPages(for: resource)
            var recent: [(stamp: String, item: DashboardData.Recent)] = []
            if !off.contains(Page.notes.rawValue) {
                for n in (try? files.notes()) ?? [] {
                    recent.append((n.updatedAt, .init(id: "note-\(n.id)", symbol: Page.notes.symbol, title: n.title, detail: "Note · \(Says.day(n.updatedAt).lowercased())", page: .notes)))
                }
            }
            if !off.contains(Page.documents.rawValue) {
                for d in (try? files.documents()) ?? [] {
                    recent.append((d.updatedAt, .init(id: "doc-\(d.id)", symbol: Page.documents.symbol, title: d.title, detail: "Document · \(Says.day(d.updatedAt).lowercased())", page: .documents)))
                }
            }
            data.recent = recent.sorted { $0.stamp > $1.stamp }.prefix(5).map(\.item)
            // everything due within the lead time or already late: invoices, bills, the Info page's dates, events,
            // action items (what was completed or snoozed is left out)
            let today = Clock.today()
            let until = Aging.day(today, plus: settings.leadDays) ?? today
            let dues = files.reminders(to: until, today: today, off: off, snoozed: snoozed[resource.id] ?? []).map { r -> DashboardData.Due in
                let when = DashboardData.when(r.dueDate, today: today, leadDays: settings.leadDays) ?? (words: r.dueDate, late: r.isOverdue)
                return .init(id: r.id, kind: r.isOverdue ? "Overdue" : DashboardData.short(r.kind), title: r.title, detail: r.detail, when: when.words, overdue: when.late, page: r.page, reminder: r)
            }
            if !showsSample || !dues.isEmpty { data.dues = dues }
            // this year's money, from the ledger: income is only what counts as income (an owner's money in is shown apart)
            if !off.contains(Page.ledger.rawValue), let txns = try? files.transactions(), !txns.isEmpty {
                let year = Calendar.current.component(.year, from: Clock.now())
                var income = 0, expenses = 0, owner = 0
                var months = Array(repeating: (income: 0, expenses: 0), count: 12)
                for t in txns where t.year == year {
                    let month = (Int(t.date.dropFirst(5).prefix(2)) ?? 1) - 1
                    guard (0..<12).contains(month) else { continue }
                    // (the same question Reports asks, so that the two pages show the same figures)
                    switch Reports.side(t.type, cents: t.amountCents) {
                    case .income: income += t.amountCents; months[month].income += t.amountCents
                    case .expense: expenses += -t.amountCents; months[month].expenses += -t.amountCents
                    case .equity: owner += t.amountCents
                    }
                }
                data.year = year
                data.income = income
                data.expenses = expenses
                data.ownerContributions = owner
                data.months = months
                data.hasLedger = true
            }
        }
        return data
    }

    // MARK: reminders

    /// Reminders put aside until the app is opened again, by resource (the web version forgot them at sign-out).
    @Published private(set) var snoozed: [Int: Set<String>] = [:]

    func snooze(_ r: Reminder, in resource: Resource) {
        snoozed[resource.id, default: []].insert(r.id)
        saved(in: resource)
    }

    /// Marks a reminder complete (asking first); one that repeats moves on to its next date.
    @discardableResult
    func complete(_ r: Reminder, in resource: Resource) -> Bool {
        guard let files = files(of: resource) else { return false }
        guard Confirm.ask("Mark as complete?", message: "\"\(r.title)\" (\(r.kindLabel.lowercased()), \(r.dueDate)) is not shown again for that date. One that repeats moves on to its next date.", button: "Complete") else { return false }
        do { try files.completeReminder(r) } catch { say("\(error)", isError: true); return false }
        saved(in: resource)
        return true
    }

    /// Moves what a reminder is about to another day (asking first).
    @discardableResult
    func reschedule(_ r: Reminder, to day: String, in resource: Resource) -> Bool {
        guard let files = files(of: resource), day != r.dueDate else { return false }
        guard Confirm.ask("Move to \(day)?", message: "\"\(r.title)\" moves from \(r.dueDate) to \(day), where it is kept (\(r.page.label(for: resource.type))).", button: "Move") else { return false }
        do { try files.rescheduleReminder(r, to: day) } catch { say("\(error)", isError: true); return false }
        saved(in: resource)
        return true
    }

    // MARK: notices

    func say(_ text: String, isError: Bool = false) {
        let n = Notice(text: text, isError: isError)
        notice = n
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 7 : 3.5)) { [weak self] in
            if self?.notice?.id == n.id { self?.notice = nil }
        }
    }
}

/// What one window is showing: the resource and page in front, a sheet, the ⌘K list. Each window has its own, so
/// two resources can be open side by side; the data folder, the list of resources and the settings are shared.
@MainActor
final class WindowSession: ObservableObject {
    @Published private(set) var active: Resource?
    @Published var page: Page = .dashboard
    @Published var sheet: Sheet?
    @Published var paletteOpen = false

    /// Waits until no sheet is open over this window. Something that finishes later (an AI suggestion) and has
    /// a sheet of its own to show asks here first: setting `sheet` while another is open replaces it, and
    /// whatever was typed in that one is gone. False when the wait was called off (the page was left).
    func whenFree() async -> Bool {
        while sheet != nil {
            if Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return !Task.isCancelled
    }
    /// The assistant's panel beside the page, and this window's chat.
    @Published var chatOpen = false
    let chat = ChatState()
    private(set) weak var model: AppModel?
    /// the Mac's window this is (set once the window exists), to bring it forward
    weak var window: NSWindow?
    /// Set by a page that has unsaved words: asked before the window shows something else. False = stay.
    var mayLeave: (() -> Bool)? { didSet { if mayLeave == nil { unsaved = nil } } }
    /// Whether the page in front holds words that are not saved (asked without asking the person anything).
    var unsaved: (() -> Bool)?
    /// What a page should start with when it is opened from elsewhere ("new": the Dashboard's New note).
    @Published var errand: String?
    /// The window opened first, for the development hooks.
    static weak var first: WindowSession?

    /// Ties the window to the app. `opening` is the resource a window opened with "Open in a New Window" starts on.
    func attach(_ model: AppModel, opening resourceID: Int?) {
        guard self.model == nil else { return }
        self.model = model
        model.register(self)
        if WindowSession.first == nil { WindowSession.first = self }
        if let resourceID, let resource = model.resources.first(where: { $0.id == resourceID && $0.archivedAt == nil }) { active = resource }
    }

    /// Shows the assistant: beside the page, or in its own window (about the resource in front here), as
    /// Settings say.
    func openAssistant() {
        guard let model, let resource = active else { return }
        paletteOpen = false
        if model.settings.ai.beside {
            withAnimation(.easeInOut(duration: 0.2)) { chatOpen.toggle() }
        } else {
            chatOpen = false
            model.desk.show(resource)
        }
    }

    /// A chat is about one resource: another resource in front starts with an empty one.
    private func endChat() {
        chatOpen = false
        chat.reset()
    }

    func open(_ resource: Resource) {
        if let why = model?.cannotOpen(resource) { model?.say(why, isError: true); return }
        if active != nil, mayLeave?() == false { return }
        mayLeave = nil
        leaveSettings()
        if resource.id != active?.id { endChat() }
        active = resource
        page = .dashboard
        paletteOpen = false
    }

    /// Back to Choose a resource.
    func closeResource() {
        if mayLeave?() == false { return }
        mayLeave = nil
        leaveSettings()
        endChat()
        active = nil
        page = .dashboard
        paletteOpen = false
    }

    func go(_ page: Page, errand: String? = nil) {
        paletteOpen = false
        if page != self.page {
            if mayLeave?() == false { return }
            mayLeave = nil
        }
        if page != .settings { leaveSettings() }
        self.errand = errand
        self.page = page
        model?.releaseHeldSize()
    }

    /// Makes a resource and opens it here. Gives back what went wrong in words for the person, or nil.
    func addResource(name: String, type: ResourceType) -> String? {
        guard let model else { return "No data folder is open." }
        do {
            let made = try model.addResource(name: name, type: type)
            sheet = nil
            open(made)
            return nil
        } catch { return "\(error)" }
    }

    func deleteResource(_ resource: Resource) {
        sheet = nil
        model?.deleteResource(resource)
    }

    /// Called when the list of resources changes: a window showing one that is gone goes back to choosing.
    func settle(with resources: [Resource]) {
        guard let active else { return }
        if let still = resources.first(where: { $0.id == active.id && $0.archivedAt == nil }) {
            if still != active {
                // renamed in another window: its folder has another name now, and a form left open here would
                // save into the old one. The form is closed, and why is said.
                if still.dirName != active.dirName, sheet != nil {
                    sheet = nil
                    model?.say("\"\(active.name)\" was renamed to \"\(still.name)\" in another window, so the form that was open here was closed without saving. Open it again.", isError: true)
                }
                self.active = still
            }
        } else {
            leaveSettings()
            endChat()
            self.active = nil
            page = .dashboard
            sheet = nil
        }
    }

    /// Settings being tried out belong to the window that is on Settings: only that window puts them away,
    /// when it goes elsewhere, when its resource goes, and when it closes. (Any window opening a resource used
    /// to put another window's tried settings back without a word; and closing the window that was trying a
    /// look left it showing on all the others.)
    /// With two windows on Settings the tried settings are the same in both (`AppModel.preview` is one for
    /// the app), so they are put away only when the LAST of them leaves: the first to leave used to take
    /// them from under the other, whose "not saved yet" vanished with its changes (second review, E23).
    func leaveSettings() {
        if page == .settings, model?.isOnSettings(otherThan: self) != true { model?.dropPreview() }
        model?.releaseHeldSize()
    }

    /// The window was closed (it must never count as a window that is on Settings again).
    private(set) var closed = false
    /// The window is closing.
    func closing() {
        mayLeave = nil
        leaveSettings()
        closed = true
    }

    /// Called when another data folder is opened.
    func startOver() {
        endChat()
        active = nil
        page = .dashboard
        sheet = nil
        paletteOpen = false
    }
}

/// The Dashboard's figures. Money is in cents.
struct DashboardData: Equatable {
    struct Due: Identifiable, Equatable {
        let id: String
        let kind: String
        let title: String
        let detail: String
        let when: String
        var overdue = false
        var page: Page
        /// what it was made from, so that it can be completed, snoozed or opened where it is kept
        var reminder: Reminder?
    }
    struct Recent: Identifiable, Equatable {
        let id: String
        let symbol: String
        let title: String
        let detail: String
        var page: Page
    }
    var year: Int
    var income = 0
    var expenses = 0
    var ownerContributions = 0
    /// twelve months: income and expenses
    var months: [(income: Int, expenses: Int)] = Array(repeating: (0, 0), count: 12)
    var dues: [Due] = []
    var recent: [Recent] = []
    var leadDays = 30

    /// whether the ledger has anything at all (the Getting started card goes away once it does)
    var hasLedger = false
    var net: Int { income - expenses }
    var hasMoney: Bool { hasLedger || income != 0 || expenses != 0 || ownerContributions != 0 }

    /// One word for a kind of reminder, to fit the small coloured label.
    static func short(_ kind: String) -> String {
        ["invoice": "Invoice", "bill": "Bill", "license": "License", "trademark": "Trademark", "domain": "Domain", "loan": "Loan", "insurance": "Insurance", "compliance": "Compliance",
         "recurring_expense": "Expense", "software_license": "Software", "vehicle_registration": "Vehicle", "warranty": "Warranty", "membership_renewal": "Membership", "travel_id_expiry": "ID",
         "milestone": "Milestone", "contract": "Contract", "equipment_maintenance": "Equipment", "registered_agent_renewal": "Agent", "home_maintenance": "Home", "calendar_event": "Event",
         "certification_expiry": "Certificate", "action_item": "Action", "tax_paperwork": "Tax"][kind] ?? "Reminder"
    }

    /// How a due date reads beside today: "Overdue by 4 days", "Today", "Mon, Dec 28 · in 3 days". Nothing when the
    /// day is further off than the lead time, or is not a day.
    static func when(_ day: String, today: String, leadDays: Int) -> (words: String, late: Bool)? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date: (String) -> Date? = { iso in
            let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, Clock.isRealDay(String(iso.prefix(10))) else { return nil }
            return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
        guard let due = date(day), let now = date(today), let days = cal.dateComponents([.day], from: now, to: due).day, days <= leadDays else { return nil }
        if days < 0 { return ("Overdue by \(-days) day\(days == -1 ? "" : "s")", true) }
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.dateFormat = "EEE, MMM d"
        let name = f.string(from: due)
        return (days == 0 ? "\(name) · today" : (days == 1 ? "\(name) · tomorrow" : "\(name) · in \(days) days"), false)
    }

    static func == (a: DashboardData, b: DashboardData) -> Bool {
        a.year == b.year && a.income == b.income && a.expenses == b.expenses && a.ownerContributions == b.ownerContributions
            && a.dues == b.dues && a.recent == b.recent && a.months.map(\.income) == b.months.map(\.income) && a.months.map(\.expenses) == b.months.map(\.expenses)
    }

    /// Example figures for development pictures (`MBM_SAMPLE=1`); never shown otherwise.
    static var sample: DashboardData {
        var d = DashboardData(year: 2026)
        let inc = [5200, 6100, 4800, 7400, 6900, 8200, 7700, 9100, 6400, 8800, 7900, 7900]
        let exp = [2900, 3400, 2600, 3100, 3600, 2800, 3300, 3900, 2700, 3500, 3200, 3150]
        d.months = zip(inc, exp).map { ($0 * 100, $1 * 100) }
        d.income = inc.reduce(0, +) * 100
        d.expenses = exp.reduce(0, +) * 100
        d.ownerContributions = 500_000
        d.dues = [
            Due(id: "1", kind: "Overdue", title: "Invoice #1038 · Marlow & Co", detail: "Invoices · $1,850.00", when: "Overdue by 4 days", overdue: true, page: .invoices),
            Due(id: "2", kind: "Bill", title: "Hartwell Insurance: general liability", detail: "Bills · $412.00", when: "Mon, Dec 28 · in 3 days", page: .bills),
            Due(id: "3", kind: "Invoice", title: "Invoice #1042 · Pinecrest Dental", detail: "Invoices · $3,200.00", when: "Wed, Dec 30 · in 5 days", page: .invoices),
            Due(id: "4", kind: "Domain", title: "harborlanestudio.example", detail: "Business Info · Domains", when: "Sat, Jan 9 · in 15 days", page: .businessInfo),
            Due(id: "5", kind: "Compliance", title: "Q4 estimated tax payment", detail: "Business Info · Compliance & tax calendar", when: "Fri, Jan 15 · in 21 days", page: .businessInfo),
        ]
        d.recent = [
            Recent(id: "1", symbol: "note.text", title: "Year-end checklist", detail: "Note · today", page: .notes),
            Recent(id: "2", symbol: "folder", title: "Operating_Agreement_2026.pdf", detail: "Document · yesterday", page: .documents),
            Recent(id: "3", symbol: "note.text", title: "Call with the CPA", detail: "Note · Dec 22", page: .notes),
        ]
        return d
    }
}
