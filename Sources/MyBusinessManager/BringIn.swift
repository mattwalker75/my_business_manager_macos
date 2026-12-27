// More ways to get a picture or a scan into the app than choosing a file: the clipboard (a screenshot, a
// picture copied anywhere), a folder things arrive in (AirDrop's Downloads, an iCloud Drive or scanner folder),
// and an iPhone or iPad near the Mac (the Mac's own Continuity Camera: Take Photo, Scan Documents). Used by
// Images and Documents; each page adds what comes in the way it adds a chosen file.
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MyBusinessManagerCore

/// The "More ways" button beside a page's Add button.
struct BringInButton: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    /// only pictures (Images), or scans as PDFs too (Documents)
    let picturesOnly: Bool
    /// the files to add: where they are now (a temporary file for something pasted or sent from a phone)
    let take: ([URL]) -> Void

    var body: some View {
        Button { helper.show(items: items, picturesOnly: picturesOnly, take: take) } label: {
            HStack(spacing: 6) {
                Label("More ways", systemImage: "square.and.arrow.down.on.square")
                Image(systemName: "chevron.down").font(.system(size: Z(9), weight: .bold))
            }
        }
        .buttonStyle(.app)
        .help("Paste from the clipboard, take in from a folder, or use an iPhone or iPad as the camera or scanner")
        .accessibilityLabel("More ways to add: a menu")
        .background(DeviceImportHost(helper: helper))
    }

    @State private var helper = DeviceImportHelper()

    private var items: [MenuButton.Item] {
        [MenuButton.Item("Paste from the Clipboard", disabled: !Clipboard.hasSomething(picturesOnly: picturesOnly)) {
            let got = Clipboard.files(picturesOnly: picturesOnly)
            if got.isEmpty { model.say(picturesOnly ? "There is no picture on the clipboard." : "There is no picture or PDF on the clipboard.", isError: true) } else { take(got) }
        },
         MenuButton.Item("From the Inbox Folder…") {
            session.sheet = .panel(Panel(InboxSheet(picturesOnly: picturesOnly, take: take)))
        }]
    }
}

/// Where things brought in without a file of their own are written first. Emptied when the app starts.
enum BringInWork {
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("My Business Manager brought in", isDirectory: true) }
    static func write(_ data: Data, word: String, ending: String) -> URL? {
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return nil }
        let at = dir.appendingPathComponent(Inbox.name(word, ending: ending))
        return (try? data.write(to: at)) == nil ? nil : at
    }
    static func clear() { try? FileManager.default.removeItem(at: folder) }
}

enum Clipboard {
    private static func wanted(_ url: URL, picturesOnly: Bool) -> Bool {
        let ending = url.pathExtension.lowercased()
        return Inbox.pictureEndings.contains(ending) || (!picturesOnly && Inbox.scanEndings.contains(ending))
    }

    static func hasSomething(picturesOnly: Bool, _ board: NSPasteboard = .general) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], urls.contains(where: { wanted($0, picturesOnly: picturesOnly) }) { return true }
        if !picturesOnly, board.data(forType: .pdf) != nil { return true }
        return board.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    /// What is on a pasteboard as files to add: files copied in the Finder as they are; a picture (or a PDF)
    /// copied as such written to a temporary file first.
    static func files(picturesOnly: Bool, _ board: NSPasteboard = .general, word: String = "Pasted") -> [URL] {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            let good = urls.filter { wanted($0, picturesOnly: picturesOnly) }
            if !good.isEmpty { return good }
        }
        if !picturesOnly, let pdf = board.data(forType: .pdf), let at = BringInWork.write(pdf, word: word, ending: "pdf") { return [at] }
        if let png = board.data(forType: .png), let at = BringInWork.write(png, word: word, ending: "png") { return [at] }
        if let images = board.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage] {
            return images.compactMap { image in
                guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return nil }
                return BringInWork.write(png, word: word, ending: "png")
            }
        }
        return []
    }
}

// MARK: - an iPhone or iPad as the camera or scanner

/// Shows the menu, and is what the Mac hands a photo or a scan from a nearby iPhone or iPad to. The Mac itself
/// offers "Take Photo" and "Scan Documents" in the menu when a device is near; the app only receives the result.
final class DeviceImportHelper {
    fileprivate weak var view: DeviceImportView?

    private final class Runner: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }

    func show(items: [MenuButton.Item], picturesOnly: Bool, take: @escaping ([URL]) -> Void) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var runners: [Runner] = []
        for item in items {
            let runner = Runner(item.action)
            runners.append(runner)
            let entry = NSMenuItem(title: item.title, action: #selector(Runner.run), keyEquivalent: "")
            entry.target = runner
            entry.isEnabled = !item.disabled
            menu.addItem(entry)
        }
        if let view, let window = view.window {
            view.picturesOnly = picturesOnly
            view.take = take
            // the Mac fills this entry with what the devices near it can do, for the view that is first in line
            window.makeFirstResponder(view)
            menu.addItem(.separator())
            let device = NSMenuItem(title: "From iPhone or iPad", action: nil, keyEquivalent: "")
            device.identifier = NSMenuItem.importFromDeviceIdentifier
            menu.addItem(device)
            if let event = NSApp.currentEvent { NSMenu.popUpContextMenu(menu, with: event, for: view) } else { menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        withExtendedLifetime(runners) {}
    }
}

private struct DeviceImportHost: NSViewRepresentable {
    let helper: DeviceImportHelper
    func makeNSView(context: Context) -> DeviceImportView {
        let view = DeviceImportView()
        helper.view = view
        return view
    }
    func updateNSView(_ view: DeviceImportView, context: Context) { helper.view = view }
}

final class DeviceImportView: NSView, NSServicesMenuRequestor {
    var picturesOnly = true
    var take: (([URL]) -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }          // never in the way of the button over it

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if let returnType, sendType == nil {
            if NSImage.imageTypes.contains(returnType.rawValue) { return self }
            if !picturesOnly, returnType == .pdf { return self }
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool {
        let got = Clipboard.files(picturesOnly: picturesOnly, pasteboard, word: "From iPhone")
        guard !got.isEmpty else { return false }
        // (handed over after the Mac's own panel has closed)
        DispatchQueue.main.async { [take] in take?(got) }
        return true
    }
}

// MARK: - the inbox folder

/// What is waiting in the inbox folder, to tick and add.
struct InboxSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let picturesOnly: Bool
    let take: ([URL]) -> Void
    @State private var found: [InboxFile] = []
    @State private var ticked: Set<String> = []
    @State private var thenTrash = false
    @State private var problem: String?

    private var folder: URL? { model.prefs.inboxFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    var body: some View {
        SheetBox(title: "From the inbox folder", width: 620) {
            Text("A folder on this Mac that pictures and scans arrive in: the Downloads folder (where AirDrop from a phone lands), a folder of iCloud Drive, or the one your scanner saves to. What you tick is copied into \(session.active?.name ?? "the resource"); the folder itself is only read.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(folder.map { Paths.short($0) } ?? "No folder chosen yet").lineLimit(1).truncationMode(.middle).foregroundStyle(folder == nil ? p.muted : p.text)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
                    .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                Button("Choose…") { choose() }.buttonStyle(.app)
                Button { look() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.app).disabled(folder == nil).help("Look in the folder again")
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            if folder != nil, problem == nil {
                if found.isEmpty {
                    EmptyHint(symbol: "tray", title: "Nothing is waiting", detail: picturesOnly ? "No pictures are in that folder." : "No pictures or PDFs are in that folder.").frame(height: Z(140))
                } else {
                    HStack {
                        Text("\(found.count) waiting, the newest first").font(.system(size: Z(12))).foregroundStyle(p.muted)
                        Spacer()
                        Button(ticked.count == found.count ? "Untick All" : "Tick All") { ticked = ticked.count == found.count ? [] : Set(found.map(\.id)) }.buttonStyle(.appCompact)
                    }
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(found) { file in row(file) }
                        }
                    }
                    // (a height of its own: a list that is filled in after the sheet opens would otherwise stay the height of an empty one)
                    .frame(height: min(Z(300), CGFloat(found.count) * Z(46)))
                    HStack(spacing: 6) {
                        Toggle("", isOn: $thenTrash).toggleStyle(.switch).labelsHidden().controlSize(.small)
                        Text("Then move the ones added from that folder to the Trash").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Close") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(ticked.isEmpty ? "Add" : "Add \(ticked.count)") { add() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(ticked.isEmpty)
            }
        }
        .onAppear(perform: look)
    }

    private func row(_ file: InboxFile) -> some View {
        let on = ticked.contains(file.id)
        return Button { if on { ticked.remove(file.id) } else { ticked.insert(file.id) } } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: Z(16))).foregroundStyle(on ? p.accent : p.muted)
                Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: Z(26), height: Z(26))
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.name).lineLimit(1).truncationMode(.middle)
                    Text("\(file.changed.formatted(date: .abbreviated, time: .shortened)) · \(Files.size(file.bytes))").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
    }

    private func choose() {
        guard let picked = Paths.chooseFolder(startingAt: folder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first, message: "Choose the folder pictures and scans arrive in on this Mac.") else { return }
        if let wrong = Inbox.problem(with: picked, dataFolder: model.store?.root) { problem = wrong; return }
        model.prefs.inboxFolder = picked.path
        try? model.prefs.save()
        look()
    }

    private func look() {
        guard let folder else { found = []; return }
        problem = Inbox.problem(with: folder, dataFolder: model.store?.root)
        found = problem == nil ? Inbox.files(in: folder, picturesOnly: picturesOnly) : []
        ticked = ticked.filter { id in found.contains { $0.id == id } }
    }

    private func add() {
        let chosen = found.filter { ticked.contains($0.id) }.map(\.url)
        guard !chosen.isEmpty else { return }
        if thenTrash, !Confirm.ask("Add \(chosen.count) and move the originals to the Trash?", message: "Each is copied into the data folder first. Its file in \(folder.map { Paths.short($0) } ?? "the folder") then goes to the Mac's Trash.", button: "Add and Move") { return }
        let trashAfter = thenTrash, store = model.store, model = model
        // how many entries there were under each file name before, to see afterwards which copies were made
        func counts() -> [String: Int] {
            guard let resource = session.active, let files = model.files(of: resource) else { return [:] }
            var out: [String: Int] = [:]
            for name in ((try? files.pictures()) ?? []).map(\.originalFilename) + ((try? files.documents()) ?? []).map(\.originalFilename) { out[name, default: 0] += 1 }
            return out
        }
        let before = counts()
        session.sheet = nil
        take(chosen)
        guard trashAfter, let store else { return }
        // Only an original whose copy is in the data folder now is moved: one that was refused stays where it
        // is. A single file is not added at once: the page opens its Add sheet for it (a title, a category).
        // The originals were looked at one turn later, before that sheet was answered, so with one file the
        // move never happened although it had been asked for and agreed to (second review, A11). Now the
        // look waits until that sheet is put away: added, the original goes; cancelled, it stays.
        let window = session
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            if window.sheet != nil { _ = await window.whenFree() }
            let after = counts()
            var left = 0
            for url in chosen {
                let name = url.lastPathComponent
                if (after[name] ?? 0) > (before[name] ?? 0), (try? store.moveToTrash(url)) != nil { continue }
                left += 1
            }
            if left > 0 { model.say("\(left) of the originals stayed in the folder (not added yet, or the Trash would not take it).") }
        }
    }
}
