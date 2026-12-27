// The main window: the picture, then one of four things over it — the welcome (no data folder yet), "your data
// folder is missing", Choose a resource, or the shell (the menu on the left with its handle, and a page).
import SwiftUI
import AppKit
import MyBusinessManagerCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let palette = model.palette(systemIsDark: systemScheme == .dark)
        GeometryReader { geo in
            ZStack {
                Backdrop(size: geo.size)
                content.frame(width: geo.size.width, height: geo.size.height)
                if session.paletteOpen { CommandPalette().transition(.opacity) }
                if model.backupRunning { BackupRunningBar() }
                NoticeBar()
            }
            .environment(\.windowSize, geo.size)
            .coordinateSpace(name: WindowSpace.name)
        }
        // another text size: everything is drawn again at that size (each view reads the size when it is drawn)
        .id(model.shownSettings.textScale)
        // the Mac's own controls (menus, steppers, the Mode switch) come in three sizes: the nearest is used
        .controlSize(RootView.controls(model.shownSettings.textScale))
        .environment(\.palette, palette)
        .environmentObject(model.look)
        .foregroundStyle(palette.text)
        .font(.system(size: Z(13)))
        .tint(palette.accent)
        .ignoresSafeArea()
        // (the smallest size at which every page still fits beside the open menu)
        // (larger text needs a larger window, but never one larger than the screen)
        .frame(minWidth: min(Z(1100), RootView.screen.width), minHeight: min(Z(680), RootView.screen.height))
        // the Mac's own controls (sliders, pickers, colour wells) follow the app's mode, not only the Mac's
        .preferredColorScheme(model.shownSettings.theme == .system ? nil : (palette.dark ? .dark : .light))
        .sheet(item: $session.sheet) { sheet in
            Group {
                switch sheet {
                case .addResource: AddResourceSheet()
                case .deleteResource(let resource): DeleteResourceSheet(resource: resource)
                case .ask(let ask): AskSheet(ask: ask)
                case .panel(let panel): panel.view
                case .help(let page): HelpSheet(page: page)
                }
            }
            .environmentObject(model)
            .environmentObject(session)
            .environment(\.palette, palette)
            .foregroundStyle(palette.text)
            .tint(palette.accent)
            .controlSize(RootView.controls(model.shownSettings.textScale))
        }
    }

    static func controls(_ scale: Double) -> ControlSize { scale >= 1.2 ? .large : (scale <= 0.85 ? .small : .regular) }

    /// The room there is on the screen for a window.
    static var screen: CGSize { NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 860) }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .welcome: WelcomeView()
        case .missing(let path): MissingFolderView(path: path)
        case .damaged(let path, let reason): MissingFolderView(path: path, reason: reason)
        case .ready:
            if session.active == nil, session.page != .settings { ChooseResourceView() } else { Shell() }
        }
    }
}

/// The menu, its handle and the page.
struct Shell: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    var body: some View {
        HStack(spacing: 0) {
            if model.prefs.menuOpen {
                Sidebar()
                    .frame(width: Z(236))
                    .padding(.leading, 10).padding(.vertical, 10)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            DrawerHandle()
            PageView().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        // the assistant lies over the right side of the page, so no page is ever squeezed by it
        .overlay(alignment: .trailing) {
            if session.chatOpen, model.settings.ai.beside, let resource = session.active {
                AssistantPanel(chat: session.chat, resource: resource, host: AssistantHost(
                    close: { withAnimation(.easeInOut(duration: 0.2)) { session.chatOpen = false } },
                    go: { page, errand in session.go(page, errand: errand) }))
                    .frame(width: Z(420))
                    // (a click on the panel's own ground stays in the panel, and does not reach the page under it)
                    .contentShape(Rectangle()).onTapGesture {}
                    .glass(radius: 20, solid: true)
                    .padding(.vertical, 10).padding(.trailing, 10)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }
}

/// The page in front.
struct PageView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    var body: some View {
        switch session.page {
        case .dashboard: DashboardPage()
        case .settings: SettingsPage()
        case .notes: if let r = session.active { NotesPage(resource: r).id(r.id) }
        case .lists: if let r = session.active { ListsPage(resource: r).id(r.id) }
        case .documents: if let r = session.active { DocumentsPage(resource: r).id(r.id) }
        case .images: if let r = session.active { ImagesPage(resource: r).id(r.id) }
        case .meetingMinutes: if let r = session.active { MinutesPage(resource: r).id(r.id) }
        case .ledger: if let r = session.active { LedgerPage(resource: r).id(r.id) }
        case .invoices: if let r = session.active { PapersPage(resource: r, kind: .invoice).id("invoices-\(r.id)") }
        case .bills: if let r = session.active { PapersPage(resource: r, kind: .bill).id("bills-\(r.id)") }
        case .businessInfo: if let r = session.active { InfoPage(resource: r).id("info-\(r.id)") }
        case .contacts: if let r = session.active { ContactsPage(resource: r).id("contacts-\(r.id)") }
        case .productsServices: if let r = session.active { CatalogPage(resource: r).id("catalog-\(r.id)") }
        case .bookmarks: if let r = session.active { BookmarksPage(resource: r).id("bookmarks-\(r.id)") }
        case .logins: if let r = session.active { LoginsPage(resource: r).id("logins-\(r.id)") }
        case .calendar: if let r = session.active { CalendarPage(resource: r).id("calendar-\(r.id)") }
        case .search: if let r = session.active { SearchPage(resource: r).id("search-\(r.id)") }
        case .backup: if let r = session.active { BackupPage(resource: r).id("backup-\(r.id)") }
        case .budget: if let r = session.active { BudgetPage(resource: r).id("budget-\(r.id)") }
        case .reports: if let r = session.active { ReportsPage(resource: r).id("reports-\(r.id)") }
        case .forecast: if let r = session.active { ForecastPage(resource: r).id("forecast-\(r.id)") }
        case .checkup: if let r = session.active { CheckupPage(resource: r).id("checkup-\(r.id)") }
        case .taxTools: if let r = session.active { TaxToolsPage(resource: r).id("taxtools-\(r.id)") }
        case .history: if let r = session.active { HistoryPage(resource: r).id("history-\(r.id)") }
        }
    }
}

/// The small tab between the menu and the page: a click closes the menu to give the page the whole window, and
/// opens it again. (Also View › Hide Menu, ⌃⌘S.)
struct DrawerHandle: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var hovering = false
    var body: some View {
        let open = model.prefs.menuOpen
        Button { model.toggleMenu() } label: {
            Image(systemName: open ? "chevron.compact.left" : "chevron.compact.right")
                .font(.system(size: Z(15), weight: .semibold))
                .foregroundStyle(hovering ? p.text : p.muted)
                .frame(width: Z(14), height: Z(64))
                .glass(radius: 7, menu: true, shadow: false)
                .frame(width: Z(18))
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(open ? "Hide the menu" : "Show the menu")
        .accessibilityLabel(open ? "Hide the menu" : "Show the menu")
    }
}

/// The menu on the left: the resource in front (click to switch), Dashboard, the groups of pages, Settings.
struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    var body: some View {
        // two boxes: the pages of the resource, which scroll when the window is short, and under them a box of its
        // own for what is always there and does not scroll (Matt, December 2026: it has to be plain to see that
        // Assistant and Settings are not part of the list that scrolls)
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Color.clear.frame(height: Z(30)) // the window's three buttons sit here
                if let active = session.active {
                    ResourceSwitcher(resource: active).padding(.bottom, 8)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            MenuRow(page: .dashboard, label: "Dashboard")
                            ForEach(Nav.groups(for: active.type, disabled: model.offPages(for: active))) { group in
                                GroupLabel(group.label).padding(.horizontal, 10).padding(.top, 13).padding(.bottom, 3)
                                ForEach(group.pages) { page in MenuRow(page: page, label: page.label(for: active.type)) }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                } else {
                    // Settings opened from Choose a resource: the way back
                    Button { session.closeResource() } label: { MenuRowLabel(symbol: "square.grid.2x2", label: "Choose a resource", active: false) }
                        .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 12)
            .frame(maxHeight: .infinity, alignment: .top)
            .glass(radius: 20, menu: true)

            VStack(alignment: .leading, spacing: 2) {
                if session.active != nil, model.settings.ai.enabled {
                    Button { session.openAssistant() } label: { MenuRowLabel(symbol: "sparkles", label: "Assistant", active: session.chatOpen) }
                        .buttonStyle(.plain).help("Ask the AI assistant about \(session.active?.name ?? "this resource") (⌘J)")
                }
                MenuRow(page: .settings, label: "Settings")
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .glass(radius: 16, menu: true)
        }
    }
}

struct MenuRow: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    let page: Page
    let label: String
    var body: some View {
        Button { session.go(page) } label: { MenuRowLabel(symbol: page.symbol, label: label, active: session.page == page) }
            .buttonStyle(.plain)
    }
}

struct MenuRowLabel: View {
    @Environment(\.palette) private var p
    let symbol: String
    let label: String
    let active: Bool
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: Z(13), weight: .regular)).frame(width: Z(18))
                .opacity(active ? 1 : 0.8)
            Text(label).font(.system(size: Z(13), weight: active ? .semibold : .regular)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(active ? p.onSelection : p.text)
        .padding(.horizontal, 10).frame(height: Z(28))
        .background(active ? p.selection : (hovering ? p.hover : .clear), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

/// The resource in front, at the top of the menu. A click lists the others by kind, and "Manage resources…".
struct ResourceSwitcher: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.openWindow) private var openWindow
    let resource: Resource
    @State private var showing = false
    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 10) {
                ResourceBadge(resource: resource)
                VStack(alignment: .leading, spacing: 0) {
                    Text(resource.name).font(.system(size: Z(13), weight: .semibold)).lineLimit(1)
                    Text(resource.type.label).font(.system(size: Z(11))).foregroundStyle(p.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: Z(10), weight: .semibold)).foregroundStyle(p.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(p.field.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(p.rule))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Switch to another resource")
        .accessibilityLabel("Switch resource (now: \(resource.name))")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Now working in").font(.system(size: Z(11))).foregroundStyle(.secondary).padding(.horizontal, 8)
                Text(resource.name).font(.system(size: Z(13), weight: .semibold)).padding(.horizontal, 8)
                Text("Right-click a resource to open it in a window of its own.").font(.system(size: Z(11))).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.bottom, 6)
                Divider()
                ForEach(ResourceType.allCases) { type in
                    let items = model.resources(of: type)
                    if !items.isEmpty {
                        Text(type.plural.uppercased()).font(.system(size: Z(10), weight: .semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 8).padding(.top, 8)
                        ForEach(items) { r in
                            Button { showing = false; session.open(r) } label: {
                                HStack(spacing: 8) {
                                    ResourceBadge(resource: r, side: 20)
                                    Text(r.name).lineLimit(1)
                                    Spacer(minLength: 12)
                                    if r.id == resource.id { Image(systemName: "checkmark").font(.system(size: Z(11), weight: .semibold)) }
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Open") { showing = false; session.open(r) }
                                Button("Open in a New Window") { showing = false; openWindow(id: MBMApp.windowID, value: r.id) }
                            }
                        }
                    }
                }
                Divider().padding(.top, 6)
                Button { showing = false; session.closeResource() } label: {
                    Label("Manage resources…", systemImage: "square.grid.2x2").padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .frame(minWidth: Z(250), alignment: .leading)
        }
    }
}

/// ⌘K: a box to type in and the pages of the resource in front; Return opens the first, Escape closes.
struct CommandPalette: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var query = ""
    @FocusState private var focused: Bool

    private var pages: [Page] {
        guard let type = session.active?.type else { return [.settings] }
        let all = Nav.pages(for: type, disabled: model.offPages(for: session.active))
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return all }
        return all.filter { $0.label(for: type).lowercased().contains(q) || $0.keywords.lowercased().contains(q) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture { session.paletteOpen = false }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                    TextField("Jump to a page", text: $query)
                        .textFieldStyle(.plain).font(.system(size: Z(16)))
                        .focused($focused)
                        .onSubmit { if let first = pages.first { session.go(first) } }
                }
                .padding(.horizontal, 6).padding(.bottom, 6)
                .overlay(alignment: .bottom) { Rectangle().fill(p.rule).frame(height: 1) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(pages) { page in
                            Button { session.go(page) } label: {
                                MenuRowLabel(symbol: page.symbol, label: page.label(for: session.active?.type), active: page == pages.first && !query.isEmpty)
                            }
                            .buttonStyle(.plain)
                        }
                        if pages.isEmpty { Text("No page matches \"\(query)\".").foregroundStyle(p.muted).padding(10) }
                    }
                }
                .frame(maxHeight: Z(360))
            }
            .padding(14)
            .frame(width: Z(460))
            .glass(radius: 16)
            .padding(.top, 90)
        }
        .onAppear { focused = true }
        .onExitCommand { session.paletteOpen = false }
    }
}

/// The short line at the bottom of the window after something was done, or could not be.
/// Shown at the top of every window while a backup is being made.
struct BackupRunningBar: View {
    @Environment(\.palette) private var p
    var body: some View {
        VStack {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Backing up your data. You can keep working; don't quit the app until this goes away.").fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .glass(radius: 12)
            .padding(.top, 10)
            Spacer()
        }
        .allowsHitTesting(false)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct NoticeBar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    var body: some View {
        VStack {
            Spacer()
            if let notice = model.notice {
                HStack(spacing: 8) {
                    Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(notice.isError ? p.negative : p.positive)
                    Text(notice.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: Z(560))
                .glass(radius: 12)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.notice)
        .allowsHitTesting(false)
    }
}

/// The first run on this Mac: where should the data live?
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var folder = Home.proposedDataFolder
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: Z(64), height: Z(64)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to My Business Manager").font(.system(size: Z(26), weight: .bold))
                    Text("First, choose where your data lives.").font(.system(size: Z(14))).foregroundStyle(p.muted)
                }
            }
            Text("Everything you enter is kept in one folder, as plain folders and files you can open in the Finder. There is no database, so that folder is the only copy: put it somewhere you back up.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Data folder").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                HStack(spacing: 8) {
                    Text(Paths.short(folder)).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                    Button("Choose…") { if let picked = Paths.chooseFolder(startingAt: folder) { folder = picked; problem = DataStore.problem(with: picked) } }
                        .buttonStyle(.app)
                }
                Text(hint).font(.system(size: Z(12))).foregroundStyle(problem == nil ? p.muted : p.negative).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(DataStore.kind(of: folder) == .dataStore ? "Open This Folder" : "Create My Data Folder") { start() }
                    .buttonStyle(.appPrimary)
                    .disabled(problem != nil)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: Z(600))
        .glass(radius: 22)
    }

    private var hint: String {
        if let problem { return problem }
        switch DataStore.kind(of: folder) {
        case .dataStore: return "This folder already holds My Business Manager data. The app will open it."
        default: return "The folder is made for you. You can change it later in Settings."
        }
    }

    private func start() {
        do { try model.useDataFolder(folder) } catch { problem = "\(error)" }
    }
}

/// The data folder remembered from last time is not there.
struct MissingFolderView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let path: String
    /// why the folder, which IS there, can't be opened (nil: it is not there)
    var reason: String?
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(reason == nil ? "Your data folder is not there" : "Your data folder can't be opened", systemImage: reason == nil ? "externaldrive.badge.questionmark" : "exclamationmark.triangle")
                .font(.system(size: Z(22), weight: .bold))
            Text(reason == nil ? "My Business Manager keeps your data in this folder, and it can't be found right now:" : "My Business Manager keeps your data in this folder. The folder is there, but it could not be opened:")
                .fixedSize(horizontal: false, vertical: true)
            Text(path).font(.system(size: Z(12), design: .monospaced)).textSelection(.enabled)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            if let reason {
                Text(reason).foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Text("Nothing has been changed or deleted: your records are still in the folder. If you changed a file there by hand, put it right (or put back the copy from a backup) and press Try Again.")
                    .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("If it is on a disk that is not plugged in, plug it in and try again. If you moved or renamed the folder, choose it where it is now. Nothing has been changed or deleted.")
                    .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let problem { Text(problem).foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if reason != nil { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path, isDirectory: true)]) }.buttonStyle(.app) }
                Spacer()
                Button(reason == nil ? "Choose the Folder…" : "Choose Another Folder…") {
                    guard let picked = Paths.chooseFolder(startingAt: URL(fileURLWithPath: path).deletingLastPathComponent()) else { return }
                    do { try model.useInPlaceOfMissing(picked) } catch { problem = "\(error)" }
                }
                .buttonStyle(.app)
                Button("Try Again") { model.tryRememberedFolderAgain() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: Z(600))
        .glass(radius: 22)
    }
}

enum Paths {
    /// "/Users/matt/My Business Data" → "~/My Business Data"
    static func short(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }

    @MainActor
    static func chooseFolder(startingAt start: URL? = nil, message: String = "Choose an empty folder, or a folder that already holds My Business Manager data.") -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = message
        if let start { panel.directoryURL = FileManager.default.fileExists(atPath: start.path) ? start : start.deletingLastPathComponent() }
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func choosePicture() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use This Picture"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
