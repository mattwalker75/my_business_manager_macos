// The app: one window, its menus, and how the window is dressed (no title bar, the three window buttons moved a
// little into the menu panel). The development hooks at the end draw the window into a picture on a scratch folder.
import SwiftUI
import AppKit
import MyBusinessManagerCore

@main
struct MBMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        // one window per resource opened with "Open in a New Window" (the number is the resource's id); the window
        // the app starts with has none and begins on Choose a resource
        WindowGroup(AppVersion.name, id: MBMApp.windowID, for: Int.self) { $resourceID in
            WindowRoot(resourceID: resourceID).environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 860)
        .commands { AppCommands(model: model) }

        // the Assistant in a window of its own (Settings › The chat opens › In its own window): one for the app
        Window("Assistant", id: MBMApp.assistantWindowID) {
            AssistantWindow().environmentObject(model)
        }
        .defaultSize(width: 480, height: 700)
    }

    static let windowID = "main"
    static let assistantWindowID = "assistant"
}

/// One window: its own session (the resource and page in front), tied to the shared app.
struct WindowRoot: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var session = WindowSession()
    @Environment(\.openWindow) private var openWindow
    let resourceID: Int?
    var body: some View {
        RootView()
            .onReceive(NotificationCenter.default.publisher(for: DevelopmentHooks.openInNewWindow)) { note in
                // (a development hook: the first window opens another one, as its right-click menu would)
                if WindowSession.first === session, let id = note.object as? Int { openWindow(id: MBMApp.windowID, value: id) }
            }
            .onReceive(NotificationCenter.default.publisher(for: AssistantDesk.open)) { _ in openWindow(id: MBMApp.assistantWindowID) }
            .environmentObject(session)
            .focusedSceneObject(session)
            .background(WindowDresser(session: session))
            .navigationTitle(session.active?.name ?? AppVersion.name)
            .onAppear { session.attach(model, opening: resourceID) }
            .onChange(of: model.resources) { _, new in session.settle(with: new) }
            .onChange(of: model.storeID) { _, _ in session.startOver() }
    }
}

/// The menu bar. What a command does goes to the window in front.
struct AppCommands: Commands {
    @ObservedObject var model: AppModel
    @FocusedObject private var session: WindowSession?

    /// ⌘Z: when a box that is being typed in has something of its own to undo, that; else the last change to
    /// the records. (One key for both, as everywhere on the Mac: the typing comes first because it is in hand.)
    @MainActor static func undo(_ model: AppModel, back: Bool) {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView, let own = text.undoManager, back ? own.canUndo : own.canRedo {
            if back { own.undo() } else { own.redo() }
            return
        }
        if back { model.undoRecords() } else { model.redoRecords() }
    }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { session?.go(.settings) }.keyboardShortcut(",", modifiers: .command)
                .disabled(model.stage != .ready || session == nil)
        }
        CommandGroup(replacing: .newItem) {
            NewWindowButton()
            // (never over a sheet that is open: setting `sheet` replaces it, with what was typed in it)
            Button("Add Resource…") { if let session, session.sheet == nil { session.sheet = .addResource } }.keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.stage != .ready || session == nil || session?.sheet != nil)
        }
        // Undo: what is being typed in a box first (its own undo); with nothing to undo there, the last change to
        // the records. The second pair always means the records.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { AppCommands.undo(model, back: true) }.keyboardShortcut("z", modifiers: .command)
            Button("Redo") { AppCommands.undo(model, back: false) }.keyboardShortcut("z", modifiers: [.command, .shift])
            Divider()
            Button(model.undoWords.map { "Undo \($0.prefix(1).uppercased() + $0.dropFirst())" } ?? "Undo the Last Change to the Records") { model.undoRecords() }
                .keyboardShortcut("z", modifiers: [.command, .option]).disabled(model.undoWords == nil)
            Button(model.redoWords.map { "Redo \($0.prefix(1).uppercased() + $0.dropFirst())" } ?? "Redo") { model.redoRecords() }
                .keyboardShortcut("z", modifiers: [.command, .option, .shift]).disabled(model.redoWords == nil)
        }
        CommandGroup(after: .sidebar) {
            Button(model.prefs.menuOpen ? "Hide Menu" : "Show Menu") { model.toggleMenu() }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
        }
        CommandGroup(replacing: .help) {
            Button("Help for This Page") { if let session, session.sheet == nil { session.sheet = .help(session.page) } }.keyboardShortcut("?", modifiers: .command)
                .disabled(model.stage != .ready || session == nil || session?.sheet != nil || (session?.active == nil && session?.page != .settings))
        }
        CommandMenu("Go") {
            Button("Jump to a Page…") { session?.paletteOpen = true }.keyboardShortcut("k", modifiers: .command)
                .disabled(model.stage != .ready || session == nil)
            Button("Dashboard") { session?.go(.dashboard) }.keyboardShortcut("1", modifiers: .command)
                .disabled(session?.active == nil)
            Button("Assistant") { session?.openAssistant() }.keyboardShortcut("j", modifiers: .command)
                .disabled(session?.active == nil || !model.settings.ai.enabled)
            Button("Choose a Resource") { session?.closeResource() }.keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(model.stage != .ready || session == nil)
            if let session, let type = session.active?.type {
                Divider()
                ForEach(Nav.groups(for: type, disabled: model.offPages(for: session.active))) { group in
                    Menu(group.label) {
                        ForEach(group.pages) { page in Button(page.label(for: type)) { session.go(page) } }
                    }
                }
            }
        }
    }
}

/// File › New Window: another window, starting on Choose a resource.
struct NewWindowButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("New Window") { openWindow(id: MBMApp.windowID) }.keyboardShortcut("n", modifiers: .command)
    }
}

extension AppModel {
    static let shared = AppModel()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // started from the command line (a development run) the app has no place in the Dock until it asks for one
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        // … and no icon of its own: show the one from the repository
        if Bundle.main.bundleURL.pathExtension != "app" {
            let png = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("icon/icon-1024.png")
            if let image = NSImage(contentsOf: png) { NSApp.applicationIconImage = image }
        }
        if !Home.isTesting { NSApp.activate(ignoringOtherApps: true) }
        // anything a backup was unpacked into to be looked at, and left by an earlier run
        if !Home.isTesting { DataStore.clearWorkFolder(); BringInWork.clear(); UndoJournal.sweepLeftovers() }
        DevelopmentHooks.run()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// On the way out: a copied secret comes off the clipboard, and Undo's copies of files as they were
    /// (Logins among them) are removed from the temporary folder.
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            SecretClipboard.clearNow()
            AppModel.shared.store?.journal.clear()
        }
    }

    /// ⌘Q with unsaved words in a note or in minutes asks first, as moving to another page does.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppModel.shared.mayQuit() } ? .terminateNow : .terminateCancel
    }
}

/// Stands in front of the window's own delegate to answer one question, "may this window close?", from the
/// window's session: a note or minutes with unsaved words asks before the red button or ⌘W closes the window
/// (they were dropped without a word; minutes are typed live during a meeting). Everything else goes on to the
/// delegate that was there.
final class CloseGuard: NSObject, NSWindowDelegate {
    private(set) weak var original: NSWindowDelegate?
    weak var session: WindowSession?
    init(original: NSWindowDelegate?, session: WindowSession?) {
        self.original = original
        self.session = session
    }
    override func responds(to selector: Selector!) -> Bool {
        selector == #selector(NSWindowDelegate.windowShouldClose(_:)) || super.responds(to: selector) || (original?.responds(to: selector) ?? false)
    }
    override func forwardingTarget(for selector: Selector!) -> Any? { original }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if MainActor.assumeIsolated({ session?.mayLeave?() == false }) { return false }
        var closes = true
        if let original, original.responds(to: #selector(NSWindowDelegate.windowShouldClose(_:))) { closes = original.windowShouldClose?(sender) ?? true }
        // (it closes: settings this window was only trying out go with it)
        if closes { MainActor.assumeIsolated { session?.closing() } }
        return closes
    }
}

/// Dresses the window once it exists: content up to the top edge, the picture draggable, and the three window
/// buttons set a little in and down so they sit inside the menu panel (they are put back there after every resize,
/// because the Mac moves them home each time).
struct WindowDresser: NSViewRepresentable {
    let session: WindowSession
    func makeNSView(context: Context) -> NSView {
        let view = DresserView()
        view.session = session
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DresserView: NSView {
        weak var session: WindowSession?
        private var watching: [NSObjectProtocol] = []
        private var closeGuard: CloseGuard?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watching.forEach { NotificationCenter.default.removeObserver($0) }
            watching = []
            guard let window else { return }
            session?.window = window
            if !(window.delegate is CloseGuard) {
                closeGuard = CloseGuard(original: window.delegate, session: session)
                window.delegate = closeGuard
            }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            window.minSize = NSSize(width: 1100, height: 680)
            for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification] {
                watching.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                    if let window { WindowDresser.placeButtons(in: window) }
                })
            }
            DispatchQueue.main.async { [weak window] in if let window { WindowDresser.placeButtons(in: window) } }
        }
        deinit { watching.forEach { NotificationCenter.default.removeObserver($0) } }
    }

    /// Where the close button's left edge and the buttons' top edge go, from the window's top left corner.
    static let buttonInset = CGPoint(x: 24, y: 22)

    static func placeButtons(in window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton),
              let mini = window.standardWindowButton(.miniaturizeButton),
              let zoom = window.standardWindowButton(.zoomButton),
              let bar = close.superview, let container = bar.superview else { return }
        let step = mini.frame.minX - close.frame.minX
        let height = close.frame.height + 2 * buttonInset.y
        guard step > 0, window.frame.height > height else { return }
        var frame = container.frame
        frame.size.height = height
        frame.origin.y = window.frame.height - height
        container.frame = frame
        for (i, button) in [close, mini, zoom].enumerated() {
            button.setFrameOrigin(NSPoint(x: buttonInset.x + CGFloat(i) * step, y: (height - button.frame.height) / 2))
        }
    }
}

/// For development runs on a scratch folder (never with real data): set `MBM_HOME` to a scratch folder, then
///   MBM_DATA=<folder>      use (or make) this data folder without asking
///   MBM_SAMPLE=1           make three example resources when there are none, and show example Dashboard figures
///   MBM_OPEN=<name>        open the resource with this name
///   MBM_PAGE=<page key>    show this page (dashboard, settings, notes, …)
///   MBM_ERRAND=<errand>    hand the page an errand (find|words for Search and the Ledger, section|name for Info, day|date for the Calendar, 1099file|year for Reports)
///   MBM_MENU=closed        start with the menu closed
///   MBM_THEME=dark|light   try this mode without saving it
///   MBM_SHEET=add|delete|palette   show this sheet (delete: for the open resource) or the ⌘K list
///   MBM_ASK=<question>     open the assistant and ask it this (empty: only open it); point settings.json at a stand-in service first
///   MBM_NEWWINDOW=<name>   also open this resource in a window of its own
///   MBM_SCROLL=bottom      scroll the page to its end first (bottom-300: stop 300 points short of it)
///   MBM_CLICK="x,y;x,y"    press the mouse at these places (points from the window's top left corner);
///                          "x,y,n" presses in the window that MBM_SNAP draws as n-window.png (the preview window)
///   MBM_CONFIRM=yes|no     answer every "Save?" question this way instead of showing it
///   MBM_WINDOW=1280x860    the window's size
///   MBM_SNAP=<folder>      after a moment draw the app's own windows into PNG files there, then quit
enum DevelopmentHooks {
    static let openInNewWindow = Notification.Name("mbm.dev.openInNewWindow")
    @MainActor
    static func run() {
        let env = ProcessInfo.processInfo.environment
        guard !Home.isTesting, !(env[Home.environmentKey] ?? "").isEmpty else { return }
        let model = AppModel.shared
        if let answer = env["MBM_CONFIRM"] { Confirm.answer = { _, _, _ in answer == "yes" } }
        if let data = env["MBM_DATA"], !data.isEmpty { try? model.useDataFolder(URL(fileURLWithPath: data, isDirectory: true)) }
        if env["MBM_SAMPLE"] == "1", model.stage == .ready {
            model.showsSample = true
            if model.resources.isEmpty {
                for (name, type) in [("Harbor Lane Studio LLC", ResourceType.business), ("Pinecrest Events Inc", .business), ("Lake House Build", .project), ("Neighborhood Board", .project), ("Household", .personal)] {
                    _ = try? model.addResource(name: name, type: type)
                }
            }
        }
        if env["MBM_MENU"] == "closed" { model.prefs.menuOpen = false }
        if let theme = env["MBM_THEME"], let mode = ThemeMode(rawValue: theme) {
            var s = model.settings
            s.theme = mode
            model.preview = s
            model.applyLook()
        }
        // what belongs to a window waits until the first window is there
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard let session = WindowSession.first else { return }
            if let name = env["MBM_OPEN"], let resource = model.resources.first(where: { $0.name == name }) {
                // (example data is not something the person changed: it leaves no earlier versions)
                if env["MBM_SAMPLE"] == "1", let files = model.files(of: resource) { model.store?.history.unrecorded { Sample.fill(files) } ?? Sample.fill(files) }
                session.open(resource)
            }
            if let errand = env["MBM_ERRAND"], !errand.isEmpty { session.errand = errand }
            if let key = env["MBM_PAGE"], let page = Page(rawValue: key) { session.page = page }
            if let name = env["MBM_NEWWINDOW"], let resource = model.resources.first(where: { $0.name == name }) {
                NotificationCenter.default.post(name: DevelopmentHooks.openInNewWindow, object: resource.id)
            }
            // MBM_ASK=<question>: open the assistant and ask it (an empty one only opens it)
            if let ask = env["MBM_ASK"], let resource = session.active {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    session.openAssistant()
                    if !ask.isEmpty { (model.settings.ai.beside ? session.chat : model.desk.chat).send(ask, model: model, resource: resource) }
                }
            }
            switch env["MBM_SHEET"] {
            case "add": session.sheet = .addResource
            case "delete": if let r = session.active ?? model.resources.first { session.sheet = .deleteResource(r) }
            case "palette": session.paletteOpen = true
            default: break
            }
        }
        // MBM_SCROLL=bottom: scrolls the page's scrolling area to its end before anything is pressed or drawn
        if let how = env["MBM_SCROLL"], how.hasPrefix("bottom") {
            let short = Double(how.dropFirst("bottom".count).replacingOccurrences(of: "-", with: "")) ?? 0 // "bottom-300": stop 300 points short
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                guard let top = NSApp.windows.first(where: { $0.isVisible })?.contentView else { return }
                var found: [NSScrollView] = []
                func look(_ v: NSView) { if let s = v as? NSScrollView { found.append(s) }; v.subviews.forEach(look) }
                look(top)
                // the page's own scrolling area is the largest one
                guard let scroll = found.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }), let doc = scroll.documentView else { return }
                let y = doc.isFlipped ? max(0, doc.frame.height - scroll.contentView.bounds.height - short) : short
                doc.scroll(NSPoint(x: 0, y: y))
            }
        }
        // MBM_CLICK="x,y;x,y": presses the mouse at these places (points from the window's top left corner), one
        // after another, as a person would — to check that a control really answers a click
        if let clicks = env["MBM_CLICK"] {
            let points = clicks.split(separator: ";").map { $0.split(separator: ",").compactMap { Double($0) } }.filter { $0.count == 2 || $0.count == 3 }
            for (i, pt) in points.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2 + Double(i) * 0.5) {
                    // (a third number names a window by its place in the app's list: a window of the app's own
                    // that is not the main one, such as the preview of a file)
                    let named = pt.count == 3 ? NSApp.windows.indices.contains(Int(pt[2])) ? NSApp.windows[Int(pt[2])] : nil : nil
                    if pt.count == 3, named?.isVisible != true { return }
                    guard let w = named ?? NSApp.windows.first(where: { $0.isVisible && $0.attachedSheet == nil }) ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
                    let target = w.attachedSheet ?? w
                    let height = target.contentView?.bounds.height ?? 0
                    let at = NSPoint(x: pt[0], y: height - pt[1])
                    for (kind, n) in [(NSEvent.EventType.leftMouseDown, 1), (.leftMouseUp, 2)] {
                        if let e = NSEvent.mouseEvent(with: kind, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber, context: nil, eventNumber: n, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0) {
                            NSApp.postEvent(e, atStart: false)
                        }
                    }
                }
            }
        }
        if let size = env["MBM_WINDOW"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: size[0], height: size[1]))
            }
        }
        if let folder = env["MBM_SNAP"], !folder.isEmpty {
            let wait = Double(env["MBM_SNAP_WAIT"] ?? "") ?? 2.0
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                for (i, w) in NSApp.windows.enumerated() where w.isVisible {
                    guard let view = w.contentView?.superview ?? w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(i)-window.png"))
                }
                for w in NSApp.windows { if let sheet = w.attachedSheet { w.endSheet(sheet) } }
                WindowSession.first?.sheet = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
            }
        }
    }
}
