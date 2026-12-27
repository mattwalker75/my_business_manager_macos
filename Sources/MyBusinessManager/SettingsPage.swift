// Settings: where the data folder is, the look (light or dark, the accent colour, how solid the panels are, the
// picture behind the window), how far ahead reminders look, and what this copy of the app is. Changes to the look
// show at once so they can be judged, and are only kept when Save is pressed and confirmed.
import SwiftUI
import AppKit
import MyBusinessManagerCore

struct SettingsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p

    /// What is being tried out, or the saved settings when nothing has been changed. It is kept by the app, not by
    /// this page, so it survives whatever redraws the window (a change of mode does) and is the same in every window.
    private var draft: AppSettings { model.preview ?? model.settings }
    private var changed: Bool { model.preview != nil }

    /// Changes what is being tried out. It shows at once; nothing is written until Save.
    private func change(_ edit: (inout AppSettings) -> Void) {
        var next = draft
        edit(&next)
        if next.textScale != model.shownSettings.textScale, model.windowsWithUnsavedWords(otherThan: session) > 0 {
            model.say(AppModel.unsavedElsewhere, isError: true)
            return
        }
        model.preview = next == model.settings ? nil : next
        model.applyLook()
    }
    private func binding<T>(_ path: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { draft[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Settings", subtitle: changed ? "Changes are showing but not saved yet" : (session.active == nil ? "For every resource on this Mac" : "For every resource. The settings of \(session.active?.name ?? "") alone are at the bottom.")) {
                Button("Put Back") { model.dropPreview() }.buttonStyle(.app).disabled(!changed)
                    .help("Go back to the settings as they were last saved")
                Button("Save") { model.saveSettings(draft) }.buttonStyle(.appPrimary).disabled(!changed)
            }
            ScrollView {
                VStack(spacing: 16) {
                    dataFolder
                    backups
                    appearance
                    reminders
                    taxFigures
                    AICard(draft: draft, change: change)
                    about
                    // below everything that is for all resources: what belongs to the one that is open
                    if let resource = session.active { ResourceSettings(resource: resource) }
                }
                .frame(maxWidth: Z(760))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 28).padding(.top, 2)
            }
        }
    }

    private func title(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(p.accentText)
            Text(text).font(.system(size: Z(15), weight: .bold))
        }
    }
    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
    }

    // MARK: data folder

    private var dataFolder: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Data folder", "folder")
            Text("Everything you enter is kept in this one folder, as plain folders and files. There is no database: this folder is the only copy, so keep it somewhere you back up.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(model.store.map { Paths.short($0.root) } ?? "").lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                Button("Show in Finder") { if let root = model.store?.root { NSWorkspace.shared.activateFileViewerSelecting([root]) } }.buttonStyle(.app)
                Button("Change…") { changeFolder() }.buttonStyle(.app)
            }
            Text("Change… opens another data folder, or starts a new one in an empty folder. It does not move anything. To move your data, quit the app, move this folder in the Finder, then open the app and choose the folder where it is now.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 20)
    }

    private func changeFolder() {
        guard let picked = Paths.chooseFolder(startingAt: model.store?.root.deletingLastPathComponent()) else { return }
        // (paths are compared as text at this moment: the same folder can be spelled with or without a closing slash)
        if picked.standardizedFileURL.path == model.store?.root.path { return }
        if let problem = DataStore.problem(with: picked) { model.say(problem, isError: true); return }
        let isStore = DataStore.kind(of: picked) == .dataStore
        let message = isStore
            ? "The app will show the resources kept in \(Paths.short(picked)). Your current data folder stays where it is, untouched."
            : "A new, empty data folder is started in \(Paths.short(picked)). Your current data folder stays where it is, untouched."
        guard Confirm.ask("Use this folder for your data?", message: message, button: "Use This Folder") else { return }
        do {
            try model.useDataFolder(picked)
            model.say("Now using \(Paths.short(picked))")
        } catch { model.say("\(error)", isError: true) }
    }

    // MARK: appearance

    private static let accents = ["#0A5BD3", "#0E7C86", "#1B7449", "#6A3EA1", "#B4520F", "#B02A4C", "#3F4F68"]

    private var appearance: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Appearance", "paintpalette")
            VStack(alignment: .leading, spacing: 6) {
                label("Mode")
                Picker("Mode", selection: binding(\.theme)) { ForEach(ThemeMode.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: Z(360))
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Text size")
                HStack(spacing: 10) {
                    StopSlider(stops: TextScale.choices, value: draft.textScale) { to in change { $0.textScale = to } }
                    Button("Reset") { change { $0.textScale = 1 } }.buttonStyle(.app).disabled(abs(draft.textScale - 1) < 0.001)
                        .help("Back to the size the app was designed at")
                }
                Text("For every page, the menu and Choose a resource. Click a mark or drag the knob; it shows when you let go, and Save keeps it.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Accent colour")
                HStack(spacing: 8) {
                    ForEach(SettingsPage.accents, id: \.self) { hex in
                        Button { change { $0.accentColor = hex } } label: {
                            Circle().fill(Color(hex: hex) ?? .blue).frame(width: Z(24), height: Z(24))
                                .overlay(Circle().strokeBorder(p.text, lineWidth: draft.accentColor == hex ? 2.5 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Accent colour \(hex)")
                    }
                    ColorPicker("Another colour", selection: Binding(
                        get: { Color(hex: draft.accentColor) ?? .blue },
                        set: { picked in change { $0.accentColor = picked.hex } }), supportsOpacity: false)
                        .labelsHidden().padding(.leading, 6)
                    Text("for buttons, links and the page you are on").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Panels")
                HStack(spacing: 10) {
                    Text("Clear").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    Slider(value: binding(\.surfaceOpacity), in: 0.35...1).frame(maxWidth: Z(300))
                    Text("Solid").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    Text("\(Int((draft.surfaceOpacity * 100).rounded()))%").font(.system(size: Z(12))).monospacedDigit().foregroundStyle(p.muted)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Behind the window")
                HStack(spacing: 8) {
                    Button("The Skyline") { change { $0.backgroundImage = AppSettings.builtInWallpaper } }.buttonStyle(.app)
                        .disabled(draft.backgroundImage == AppSettings.builtInWallpaper)
                    Button("Choose a Picture…") { choosePicture() }.buttonStyle(.app)
                    Button("No Picture") { change { $0.backgroundImage = nil } }.buttonStyle(.app).disabled(draft.backgroundImage == nil)
                }
                HStack(spacing: 8) {
                    ColorPicker("Colour", selection: Binding(
                        get: { Color(hex: draft.backgroundColor) ?? p.ground },
                        set: { picked in change { $0.backgroundColor = picked.hex } }), supportsOpacity: false)
                        .labelsHidden()
                    Text(draft.backgroundImage == nil ? "The colour shown instead of a picture" : "The colour shown if the picture can't be found")
                        .font(.system(size: Z(12))).foregroundStyle(p.muted)
                    if !draft.backgroundColor.isEmpty {
                        Button("Use the App's Own") { change { $0.backgroundColor = "" } }.buttonStyle(.appCompact)
                    }
                }
                if let name = draft.backgroundImage, name != AppSettings.builtInWallpaper {
                    Text("Picture: \(name), kept in the images folder of your data folder").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
            }
        }
        .card(padding: 20)
    }

    private func choosePicture() {
        guard let store = model.store, let picked = Paths.choosePicture() else { return }
        guard let image = NSImage(contentsOf: picked), image.isValid, image.size.width > 0 else {
            model.say("That file isn't a picture the app can read.", isError: true)
            return
        }
        do { let name = try store.addImage(from: picked); change { $0.backgroundImage = name } } catch { model.say("\(error)", isError: true) }
    }

    // MARK: reminders

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Reminders", "bell")
            Text("How many days ahead a due date starts to show on the Dashboard and the Calendar.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("30", text: Binding(
                    get: { String(draft.leadDays) },
                    set: { typed in change { $0.leadDays = min(3650, Int(typed.filter(\.isNumber).prefix(4)) ?? 0) } }))
                    .fieldBox().frame(width: Z(80)).multilineTextAlignment(.trailing)
                Stepper("Days ahead", value: binding(\.leadDays), in: 0...3650).labelsHidden()
                Text(draft.leadDays == 1 ? "day ahead" : "days ahead")
            }
            Rectangle().fill(p.rule).frame(height: 1).padding(.vertical, 2)
            HStack(alignment: .top, spacing: 10) {
                Toggle("", isOn: Binding(get: { draft.macNotifications }, set: { on in setNotifications(on) })).toggleStyle(.switch).labelsHidden()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show due dates as notifications on this Mac").fontWeight(.semibold)
                    Text("On the day something is due, at nine in the morning, and a week before: also while the app is closed. The Mac asks once whether the app may show notifications.")
                        .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Toggle("", isOn: binding(\.calendarFile)).toggleStyle(.switch).labelsHidden()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep the due dates as a calendar file").fontWeight(.semibold)
                    Text("A file every calendar program reads, kept up to date by the app. In Apple Calendar choose File, New Calendar Subscription and give it the file's address (Copy Its Address below); your phone then shows the dates too if that calendar is shared. If your calendars are kept in iCloud, the titles of what is due go there with them.")
                        .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                    if model.settings.calendarFile {
                        HStack(spacing: 8) {
                            Button("Show the File in Finder") {
                                model.publishDueDates()
                                NSWorkspace.shared.activateFileViewerSelecting([AppModel.calendarFileURL])
                            }.buttonStyle(.appCompact)
                            Button("Copy Its Address") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(AppModel.calendarFileURL.absoluteString, forType: .string)
                                model.say("The calendar file's address was copied")
                            }.buttonStyle(.appCompact)
                        }
                    } else if draft.calendarFile {
                        Text("Save the settings to start the file.").font(.system(size: Z(12))).foregroundStyle(p.accentText)
                    }
                }
            }
        }
        .card(padding: 20)
    }

    /// Notifications: the Mac is asked first; a "no" (or a copy of the app that can't show any) leaves the switch off.
    private func setNotifications(_ on: Bool) {
        guard on else { change { $0.macNotifications = false }; return }
        guard DueNotifications.available else { model.say("Notifications work in the installed app. This copy of it can't show any.", isError: true); return }
        DueNotifications.ask { allowed in
            if allowed { change { $0.macNotifications = true } }
            else { model.say("The Mac did not allow notifications for this app. Allow them in System Settings, Notifications, My Business Manager, then switch this on again.", isError: true) }
        }
    }

    // MARK: backups by themselves

    private var backups: some View {
        let backup = draft.backup
        return VStack(alignment: .leading, spacing: 10) {
            title("Backups by themselves", "clock.arrow.circlepath")
            Text("The data folder is the only copy of your records. With this on, the app saves a backup of all of it (every resource and the settings, one .zip) into a folder you choose, as often as you say. Choose a folder on another disk, or one a cloud service keeps a copy of. While a backup runs, every window says so: don't quit the app until it is done.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(get: { backup.enabled }, set: { on in change { $0.backup.enabled = on } })).toggleStyle(.switch).labelsHidden()
                Text(backup.enabled ? "On" : "Off").fontWeight(.semibold)
                Spacer(minLength: 8)
                if let last = model.lastBackupWords(model.settings.backup) { Text("Last backup: \(last)").font(.system(size: Z(12))).foregroundStyle(p.muted) }
                else if model.settings.backup.enabled { Text("No backup made yet").font(.system(size: Z(12))).foregroundStyle(p.muted) }
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    label("How often")
                    ChoiceMenu(choices: BackupEvery.allCases.map { (value: $0, label: $0.label, depth: 0) }, selection: Binding(get: { backup.every }, set: { v in change { $0.backup.every = v } })).frame(width: Z(170))
                }
                VStack(alignment: .leading, spacing: 3) {
                    label("Keep the last")
                    ChoiceMenu(choices: [3, 5, 10, 30].map { (value: $0, label: "\($0) backups", depth: 0) } + ([3, 5, 10, 30].contains(backup.keep) ? [] : [(value: backup.keep, label: "\(backup.keep) backups", depth: 0)]),
                               selection: Binding(get: { backup.keep }, set: { v in change { $0.backup.keep = v } })).frame(width: Z(150))
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 3) {
                label("Into this folder")
                HStack(spacing: 8) {
                    Text(backup.folder.isEmpty ? "No folder chosen yet" : (backup.folder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(backup.folder.isEmpty ? p.muted : p.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                    Button("Choose…") {
                        if let picked = Paths.chooseFolder(startingAt: backup.folder.isEmpty ? nil : URL(fileURLWithPath: backup.folder), message: "Choose the folder the backups go into: best on another disk.") {
                            change { $0.backup.folder = picked.path }
                        }
                    }.buttonStyle(.app)
                    Button { model.backUpNow(draft.backup) } label: { Label("Back Up Now", systemImage: "arrow.down.doc") }.buttonStyle(.app).disabled(backup.folder.isEmpty || model.backupRunning)
                }
            }
            if backup.enabled, let problem = model.store?.backupProblem(backup) {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            }
            Rectangle().fill(p.rule).frame(height: 1).padding(.vertical, 2)
            // a password on every backup the app makes (optional)
            HStack(spacing: 10) {
                // (this switch is saved at once, with its own question: `AppModel.setBackupProtect` says why)
                Toggle("", isOn: Binding(get: { backup.protect }, set: { on in
                    if on, !BackupPassword.exists {
                        // none saved yet: asked for straight away, and the switch goes on once it is saved
                        session.sheet = .panel(Panel(BackupPasswordSheet(saved: { model.setBackupProtect(true); passwordTick += 1 })))
                    } else if on {
                        if Confirm.ask("Put a password on backups?", message: "Every backup the app makes from now on is a sealed file that only the saved password opens. This is saved at once, apart from the other settings.", button: "Turn On") { model.setBackupProtect(true) }
                    } else if Confirm.ask("Stop putting a password on backups?", message: "Backups made from now on are plain .zip files that anyone who has them can open. This is saved at once, apart from the other settings.", button: "Turn Off", danger: true) {
                        model.setBackupProtect(false)
                    }
                    passwordTick += 1
                })).toggleStyle(.switch).labelsHidden()
                VStack(alignment: .leading, spacing: 1) {
                    Text("Put a password on backups").fontWeight(.semibold)
                    Text(passwordWords(backup)).font(.system(size: Z(12))).foregroundStyle(backup.protect && !BackupPassword.exists ? p.negative : p.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(BackupPassword.exists ? "Change the Password…" : "Set the Password…") { session.sheet = .panel(Panel(BackupPasswordSheet(sealsNow: backup.protect, saved: { passwordTick += 1 }))) }.buttonStyle(.app)
                if BackupPassword.exists, !backup.protect {
                    Button("Forget It") {
                        if Confirm.ask("Forget the saved password?", message: "It is taken out of this Mac's Keychain. Backups already sealed with it still need it: keep your note of it.", button: "Forget It", danger: true) { BackupPassword.remove(); passwordTick += 1 }
                    }.buttonStyle(.app)
                }
            }
            .id(passwordTick)
            Text("With this on, Save a Backup, Save Everything and the backups made by themselves are sealed files (.mbmbackup) that only the password opens: right for a backup kept in the cloud or on a disk that leaves the house. The year-end package and Export Everything are for other people and stay plain .zip files.")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Text("Older backups than the ones kept are moved to the Trash, never deleted for good, and only the app's own (named like the data folder, with the day). A backup is put back by unzipping it and choosing that folder as the data folder (one with a password is opened first, on the Backup page).")
                .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 20)
    }

    @State private var passwordTick = 0

    private func passwordWords(_ backup: BackupSettings) -> String {
        if backup.protect { return BackupPassword.exists ? "On. The password is saved in this Mac's Keychain." : "On, but no password is saved on this Mac: no backup is made until one is set." }
        return BackupPassword.exists ? "Off. A password is still saved on this Mac." : "Off. Backups are plain .zip files that anyone who has them can open."
    }

    // MARK: tax figures

    private var taxFigures: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Mileage rates", "car")
            Text("The IRS's rate for a business mile, used by the mileage log of the Info page. The app has the rates through \(MonthGrid.words(MileageRates.knownThrough)); a newer one can be added when the IRS names it.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                let own = model.store?.ownMileageRates() ?? []
                Text(own.isEmpty ? "None added by you" : "\(own.count) added by you, the latest \(LineItem.quantityText(own.last?.cents ?? 0))¢ a mile through \(MonthGrid.words(own.last?.to ?? ""))")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer(minLength: 8)
                Button("Mileage Rates…") { session.sheet = .panel(Panel(MileageRatesSheet())) }.buttonStyle(.app)
            }
        }
        .card(padding: 20)
    }

    // MARK: about

    private var about: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("About this copy", "info.circle")
            fact("App", "\(AppVersion.name) \(AppVersion.version)")
            fact("Data folder", model.store.map { Paths.short($0.root) } ?? "")
            fact("Settings saved here", model.store.map { Paths.short($0.settingsURL) } ?? "")
            fact("Resources", "\(model.resources.filter { $0.archivedAt == nil }.count)")
            fact("Kept on this Mac only", Paths.short(AppPrefs.file) + " (where the data folder is, and whether the menu is open)")
        }
        .card(padding: 20)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).foregroundStyle(p.muted).frame(width: Z(150), alignment: .leading)
            Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// A slider that only rests on its marks: a click on the line, or the knob let go, lands on the nearest one. The
/// new value is handed over when the mouse is let go, not while it moves: choosing a text size draws the whole
/// window again, which would take the knob out of the hand in the middle of a drag.
struct StopSlider: View {
    @Environment(\.palette) private var p
    let stops: [Double]
    let value: Double
    let chosen: (Double) -> Void
    /// where the knob is while it is being dragged
    @State private var dragging: Double?

    private func nearest(to share: CGFloat) -> Double {
        guard let first = stops.first, let last = stops.last, last > first else { return value }
        let wanted = first + Double(min(1, max(0, share))) * (last - first)
        return stops.min { abs($0 - wanted) < abs($1 - wanted) } ?? value
    }
    private func share(of stop: Double) -> CGFloat {
        guard let first = stops.first, let last = stops.last, last > first else { return 0 }
        return CGFloat((min(last, max(first, stop)) - first) / (last - first))
    }
    private func step(_ by: Int) {
        let at = stops.enumerated().min { abs($0.element - value) < abs($1.element - value) }?.offset ?? 0
        let to = stops[max(0, min(stops.count - 1, at + by))]
        if to != value { chosen(to) }
    }

    var body: some View {
        let shown = dragging ?? value
        let knob = Z(18)
        HStack(spacing: Z(10)) {
            // a small letter at the small end, a large one at the large end
            Text(verbatim: "A").font(.system(size: Z(11), weight: .semibold)).foregroundStyle(p.muted).fixedSize()
            GeometryReader { geo in
                let run = max(1, geo.size.width - knob)
                ZStack(alignment: .leading) {
                    Capsule().fill(p.fieldEdge).frame(height: 4).padding(.horizontal, knob / 2)
                    Capsule().fill(p.accent).frame(width: share(of: shown) * run, height: 4).padding(.leading, knob / 2)
                    // a mark at every place the knob can rest
                    ForEach(stops, id: \.self) { stop in
                        Circle().fill(stop <= shown ? p.accent : p.muted.opacity(0.55))
                            .frame(width: 6, height: 6)
                            .offset(x: knob / 2 + share(of: stop) * run - 3)
                    }
                    Circle().fill(Color.white)
                        .overlay(Circle().strokeBorder(p.accent, lineWidth: 2))
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                        .frame(width: knob, height: knob)
                        .offset(x: share(of: shown) * run)
                }
                .frame(height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in dragging = nearest(to: (g.location.x - knob / 2) / run) }
                    .onEnded { g in
                        let to = nearest(to: (g.location.x - knob / 2) / run)
                        dragging = nil
                        if to != value { chosen(to) }
                    })
            }
            .frame(width: Z(300), height: Z(22))
            .accessibilityElement()
            .accessibilityLabel("Text size")
            .accessibilityValue("\(Int((value * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in step(direction == .increment ? 1 : -1) }
            Text(verbatim: "A").font(.system(size: Z(19), weight: .semibold)).foregroundStyle(p.muted).fixedSize()
            // what the knob stands on (it follows the knob while it is dragged)
            Text(verbatim: "\(Int((shown * 100).rounded()))%").font(.system(size: Z(14), weight: .semibold)).monospacedDigit().foregroundStyle(p.text)
                .frame(width: Z(48), alignment: .leading)
        }
    }
}
