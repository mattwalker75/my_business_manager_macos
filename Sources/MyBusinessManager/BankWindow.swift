// Getting a statement from a bank. A bank is a name and the address of its website. "Open" shows that website
// in a window of its own, where the person signs in on the bank's own pages and uses the bank's own Download or
// Export; the app only waits for a statement file to come down and hands it to the Ledger. The app never reads
// what is typed into the bank's pages, and the window forgets the sign-in when it closes (nothing is kept).
// A bank that refuses to work in such a window can be opened in the person's own browser instead; the app then
// watches the Downloads folder for a statement.
import SwiftUI
import AppKit
import WebKit
import MyBusinessManagerCore

/// The endings of the files a bank offers for a statement.
enum StatementFiles {
    static let endings: Set<String> = ["csv", "ofx", "qfx", "qbo"]
    static func isOne(_ name: String) -> Bool { endings.contains((name as NSString).pathExtension.lowercased()) }
}

/// One bank's website in a window, and what comes down from it.
@MainActor
final class BankSession: NSObject, ObservableObject, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate {
    let bank: Bank
    let webView: WKWebView
    /// a statement file that came down, and whether it is a copy of the app's own to delete after reading
    /// (it answers whether the file was read as a statement; when it was not, why is said in this window, which stays open)
    private let got: (URL, Bool) -> Bool
    @Published var note = ""
    @Published var noteIsProblem = false
    @Published var loading = false
    @Published var canGoBack = false
    @Published var address = ""
    @Published var watching = false
    private var destinations: [ObjectIdentifier: URL] = [:]
    private var watcher: Timer?
    private var seen: Set<String> = []
    /// the size of each new file at the last look, to see that it has stopped growing
    private var sizes: [String: Int] = [:]

    /// Whether a file that appeared in Downloads is finished: it holds something, it was the same size at the
    /// look before, and the browser's own "still coming" file is not beside it.
    nonisolated static func isSettled(_ name: String, size: Int, before: Int?, beside names: Set<String>) -> Bool {
        guard size > 0, before == size else { return false }
        let stem = (name as NSString).deletingPathExtension
        return !names.contains { other in
            other != name && (other.hasPrefix(name) || other.hasPrefix(stem + ".")) && [".part", ".crdownload", ".download", ".partial", ".tmp"].contains { other.lowercased().hasSuffix($0) }
        }
    }
    private var watchUntil = Date()

    init(bank: Bank, got: @escaping (URL, Bool) -> Bool) {
        self.bank = bank
        self.got = got
        let config = WKWebViewConfiguration()
        // nothing of the visit is kept once the window is closed: no cookies, no saved sign-in
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: config)
        // some banks turn away a browser they don't know; this is how Safari on a Mac names itself
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    func start() {
        guard let url = URL(string: bank.url) else { return }
        if url.isFileURL { webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent()) } else { webView.load(URLRequest(url: url)) }
    }

    func stop() {
        watcher?.invalidate()
        watcher = nil
        webView.stopLoading()
    }

    func say(_ words: String, problem: Bool = false) {
        note = words
        noteIsProblem = problem
    }

    // MARK: the bank's pages

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { settle() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { settle() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        settle()
        // a download that starts from a link ends the page load with "frame load interrupted": not a problem
        let code = (error as NSError).code
        if code != 102, code != NSURLErrorCancelled { say("The page could not be opened: \(error.localizedDescription)", problem: true) }
    }
    private func settle() {
        loading = false
        canGoBack = webView.canGoBack
        address = webView.url?.host ?? ""
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        decisionHandler(action.shouldPerformDownload ? .download : .allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let http = response.response as? HTTPURLResponse
        let disposition = (http?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
        let mime = (response.response.mimeType ?? "").lowercased()
        let name = response.response.suggestedFilename ?? ""
        let statement = StatementFiles.isOne(name) || ["text/csv", "application/csv", "application/x-ofx", "application/vnd.intu.qfx", "application/x-qfx", "application/vnd.intu.qbo"].contains(mime)
        decisionHandler(disposition.contains("attachment") || statement || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    /// A link that wants a window of its own opens in this one (banks do that for statements).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = bank.name
        alert.informativeText = message
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = bank.name
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    // MARK: what comes down

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager bank files/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let to = folder.appendingPathComponent(suggestedFilename.isEmpty ? "statement.csv" : suggestedFilename)
        destinations[ObjectIdentifier(download)] = to
        say("Getting \(to.lastPathComponent)…")
        completionHandler(to)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = destinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        if StatementFiles.isOne(file.lastPathComponent) || BankSession.looksLikeAStatement(file) {
            say("\(file.lastPathComponent) came down and was handed to the Ledger.")
            if !got(file, true) {
                say("\(file.lastPathComponent) came down, but it can't be read as a statement (the Ledger's window says why). Try the bank's other file kinds: CSV, or the one for Quicken (QFX / OFX).", problem: true)
            }
        } else {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
            say("\"\(file.lastPathComponent)\" is not a statement the Ledger can read. Choose CSV, or the Quicken format (QFX / OFX), on the bank's download page.", problem: true)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let file = destinations.removeValue(forKey: ObjectIdentifier(download)) { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        say("The download did not finish: \(error.localizedDescription)", problem: true)
    }

    /// A file with no telling ending that still starts like a statement.
    static func looksLikeAStatement(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        let head = String(decoding: (try? handle.read(upToCount: 4000)) ?? Data(), as: UTF8.self)
        if Statement.isOFX(head) { return true }
        let first = head.split(whereSeparator: \.isNewline).first.map { $0.lowercased() } ?? ""
        return first.contains(",") && first.contains("date") && (first.contains("amount") || first.contains("debit") || first.contains("credit"))
    }

    // MARK: the person's own browser instead

    /// Opens the bank in the Mac's own browser and watches the Downloads folder for a statement for 20 minutes.
    func useOwnBrowser() {
        guard let url = URL(string: bank.url) else { return }
        NSWorkspace.shared.open(url)
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        seen = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        watchUntil = Date().addingTimeInterval(20 * 60)
        watching = true
        say("Opened in your browser. Sign in there and download the statement; the Ledger takes it from your Downloads folder as soon as it is there.")
        watcher?.invalidate()
        watcher = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.lookInDownloads(folder) }
        }
    }

    private func lookInDownloads(_ folder: URL) {
        if Date() > watchUntil {
            watcher?.invalidate()
            watcher = nil
            watching = false
            say("Stopped watching the Downloads folder. A statement can still be dropped onto the Ledger.")
            return
        }
        let now = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        // A new file that is a statement and is no longer being written: a browser may put the final name down
        // first and fill it after (with a .part / .crdownload / .download file beside it), so a file is taken
        // only when it holds something and is the same size on two looks running.
        for name in now.subtracting(seen).sorted() where StatementFiles.isOne(name) {
            let size = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int) ?? 0
            guard BankSession.isSettled(name, size: size, before: sizes[name], beside: now) else { sizes[name] = size; continue }
            seen.insert(name)
            sizes[name] = nil
            say("\(name) appeared in Downloads and was handed to the Ledger.")
            if !got(folder.appendingPathComponent(name), false) {
                say("\(name) appeared in Downloads, but it can't be read as a statement (the Ledger's window says why). Still watching for another.", problem: true)
            }
        }
    }
}

private struct BankWeb: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// What the bank's window shows: a strip that says what to do, and the bank's website under it.
struct BankBrowser: View {
    @ObservedObject var bank: BankSession
    let latest: String?
    let close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Button { bank.webView.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!bank.canGoBack).help("Back")
                    Button { bank.webView.reload() } label: { Image(systemName: "arrow.clockwise") }.help("Load the page again")
                    Image(systemName: "lock.fill").font(.system(size: Z(10))).foregroundStyle(.secondary)
                    Text(bank.address.isEmpty ? bank.bank.name : "\(bank.bank.name) · \(bank.address)").font(.system(size: Z(13), weight: .semibold)).lineLimit(1)
                    if bank.loading { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Use My Browser Instead") { bank.useOwnBrowser() }.help("For a bank that won't work in this window: opens it in your own browser and watches your Downloads folder")
                    Button("Done", action: close).keyboardShortcut(.cancelAction)
                }
                Text("Sign in, then use the bank's own Download or Export and choose CSV (or Quicken: QFX / OFX). As soon as the file has come down, this window closes and the Ledger shows it for review, with what you already have left out."
                     + (latest.map { " Your latest transaction in the Ledger is \($0)." } ?? "") + " What you type here goes only to the bank; nothing about your sign-in is kept.")
                    .font(.system(size: Z(12))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !bank.note.isEmpty {
                    Label(bank.note, systemImage: bank.noteIsProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").font(.system(size: Z(12), weight: .semibold))
                        .foregroundStyle(bank.noteIsProblem ? Color.red : Color.green).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            BankWeb(webView: bank.webView)
        }
        .frame(minWidth: Z(820), minHeight: Z(560))
    }
}

/// The bank windows that are open (a window is kept alive here until it is closed).
@MainActor
enum BankWindows {
    private static var open: [ObjectIdentifier: (window: NSWindow, session: BankSession, closer: NSObjectProtocol)] = [:]
    private(set) static var last: BankSession?

    @discardableResult
    static func show(_ bank: Bank, latest: String?, got: @escaping (URL, Bool) -> Bool) -> BankSession {
        // once a statement has come down and been read, the bank's window has done its work: it closes, and the
        // Ledger takes over. A file that is not a statement leaves it open (no signing in a second time).
        var closeWindow: () -> Void = {}
        let session = BankSession(bank: bank) { file, ours in
            let read = got(file, ours)
            if read { closeWindow() }
            return read
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 780), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "\(bank.name): get a statement"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BankBrowser(bank: session, latest: latest) { [weak window] in window?.close() })
        window.center()
        closeWindow = { [weak window] in window?.close() }
        let key = ObjectIdentifier(window)
        let closer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            Task { @MainActor in
                if let entry = open.removeValue(forKey: key) {
                    entry.session.stop()
                    NotificationCenter.default.removeObserver(entry.closer)
                }
            }
        }
        open[key] = (window, session, closer)
        last = session
        window.makeKeyAndOrderFront(nil)
        session.start()
        return session
    }
}

/// Get from bank, with no bank set yet: where to set it, or a file to read instead.
struct NoBankSheet: View {
    @EnvironmentObject private var session: WindowSession
    /// reads a statement file chosen from the Mac
    let chooseFile: () -> Void
    /// goes to Settings, where the bank is kept
    let settings: () -> Void
    var body: some View {
        SheetBox(title: "Get from bank", width: 520) {
            Text("No bank is set for this resource yet. Give its name and the address of its website in Settings, under \"Only for this resource\", then come back here. A statement file you already have can be read straight away.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button { session.sheet = nil; chooseFile() } label: { Label("Read a File I Already Have…", systemImage: "doc") }.buttonStyle(.app)
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button { session.sheet = nil; settings() } label: { Label("Open Settings", systemImage: "slider.horizontal.3") }.buttonStyle(.appPrimary)
            }
        }
    }
}

/// Settings › Only for this resource › Bank: the one bank whose statements are brought into the Ledger.
struct BanksCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var bank: Bank?
    @State private var name = ""
    @State private var url = ""
    @State private var problem: String?

    private var files: ResourceStore? { model.files(of: resource) }
    private var allowFiles: Bool { !(ProcessInfo.processInfo.environment[Home.environmentKey] ?? "").isEmpty }
    private var changed: Bool { name.trimmingCharacters(in: .whitespaces) != (bank?.name ?? "") || url.trimmingCharacters(in: .whitespaces) != (bank?.url ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "building.columns").foregroundStyle(p.accentText)
                Text("Bank").font(.system(size: Z(15), weight: .bold))
            }
            Text("The bank account this Ledger is kept against: its name and the address of the bank's website. Ledger › Get from bank opens that website in a window where you sign in yourself and download the statement; the window then closes and the statement is shown for review, with only what is new to add. Your user name and password are never asked for or kept by this app.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 10) {
                Labeled("Bank") { TextField("First National", text: $name).fieldBox() }.frame(width: Z(230))
                Labeled("Its website") { TextField("mybank.com", text: $url).fieldBox() }
                Button(bank == nil ? "Set Bank" : "Save Changes") {
                    if bank != nil, !Confirm.ask("Save changes?", message: "Save the changes to the bank?") { return }
                    run { try $0.setBank(name: name, url: url, allowFiles: allowFiles) }
                }
                .buttonStyle(.appPrimary).disabled(!changed || name.trimmingCharacters(in: .whitespaces).isEmpty || url.trimmingCharacters(in: .whitespaces).isEmpty)
                if bank != nil {
                    Button("Remove") {
                        guard Confirm.ask("Remove the bank?", message: "\"\(bank?.name ?? "")\" is no longer this Ledger's bank. Its transactions stay in the Ledger.", button: "Remove", danger: true) else { return }
                        run { try $0.removeBank() }
                    }
                    .buttonStyle(.appDanger)
                }
            }
            if let bank { Text(bank.lastImportAt.map { "A statement was last brought in \(Says.day($0).lowercased())." } ?? "No statement has been brought in yet.").font(.system(size: Z(12))).foregroundStyle(p.muted) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
        }
        .card(padding: 20)
        .onAppear { read() }
        .onChange(of: resource) { _, _ in read() }
    }

    private func read() {
        bank = (try? files?.bank()) ?? nil
        name = bank?.name ?? ""
        url = bank?.url ?? ""
    }
    private func run(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files); problem = nil; read() } catch { problem = "\(error)" }
        model.saved(in: resource)
    }
}
