// A file looked at in a window of the app's own: what the Mac's Quick Look window shows, under a bar with the
// app's buttons. The Mac's own preview window (`.quickLookPreview`) takes no button from an app, and the one that
// was wanted there is Show in Finder: Matt, December 27, 2026, reading a document the assistant made and then
// wanting the file itself without going back to the chat for it.
import SwiftUI
import AppKit
import Quartz
import MyBusinessManagerCore

/// The preview window. There is one at a time, as with the Mac's own: another file takes its place (and its
/// size and position on the screen); the same file again only brings it forward.
@MainActor
enum FilePreviews {
    private(set) static var window: NSWindow?
    private(set) static var showing: URL?
    private static var closer: NSObjectProtocol?
    /// where the person left the window, for the next file in this run of the app
    private static var lastFrame: NSRect?

    static func show(_ url: URL, palette: Palette) {
        if let window, showing?.path == url.path {
            bringForward(window)
            return
        }
        close()
        // (the screen the window in front is on)
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        let size = NSSize(width: min(Z(820), screen.width - 60), height: min(Z(980), screen.height - 60))
        let made = PreviewWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        made.title = url.lastPathComponent
        made.isReleasedWhenClosed = false
        // (the Mac's own parts of the window, its title bar and the preview's controls, follow the app's mode)
        made.appearance = NSAppearance(named: palette.dark ? .darkAqua : .aqua)
        made.contentView = NSHostingView(rootView: FilePreviewView(url: url, palette: palette, opener: opener(of: url)))
        if let lastFrame { made.setFrame(lastFrame, display: false) } else { made.setContentSize(size); made.center() }
        closer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: made, queue: .main) { [weak made] _ in
            Task { @MainActor in
                // (closed by the person; a window that `close()` here put away has already been forgotten)
                guard let made, window === made else { return }
                forget()
            }
        }
        window = made
        showing = url
        bringForward(made)
    }

    /// (a test makes the window and never puts it on the screen)
    private static func bringForward(_ window: NSWindow) {
        if !Home.isTesting { window.makeKeyAndOrderFront(nil) }
    }

    static func close() {
        guard let old = window else { return }
        forget()
        old.close()
    }

    private static func forget() {
        if let window { lastFrame = window.frame }
        if let closer { NotificationCenter.default.removeObserver(closer) }
        closer = nil
        window = nil
        showing = nil
    }

    /// The name of the app the Mac opens this kind of file with ("Preview"), for the button that hands it over.
    static func opener(of url: URL) -> String? {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return nil }
        let name = FileManager.default.displayName(atPath: app.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Where a file is, in the bar's own words: the name of its folder.
    static func place(of url: URL) -> String { "In \(url.deletingLastPathComponent().lastPathComponent)" }
}

/// Esc puts the window away, as it does the Mac's own preview.
private final class PreviewWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { close() }
}

/// The bar (the file's name, where it is, the buttons) and the file under it.
struct FilePreviewView: View {
    let url: URL
    let palette: Palette
    let opener: String?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: Files.symbol(for: url.lastPathComponent)).font(.system(size: Z(20))).foregroundStyle(palette.accentText).frame(width: Z(26))
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent).font(.system(size: Z(13), weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(FilePreviews.place(of: url)).font(.system(size: Z(11.5))).foregroundStyle(palette.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Label("Show in Finder", systemImage: "folder") }
                    .buttonStyle(AppButtonStyle(kind: .primary, compact: true))
                    .help("Opens the folder this file is in, with the file picked out")
                if let opener {
                    Button("Open with \(opener)") { NSWorkspace.shared.open(url) }
                        .buttonStyle(AppButtonStyle(compact: true))
                        .help("Hands the file to \(opener)")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(palette.sheet)
            Rectangle().fill(palette.rule).frame(height: 1)
            QuickLookFile(url: url)
        }
        .environment(\.palette, palette)
        .foregroundStyle(palette.text)
        .frame(minWidth: Z(520), minHeight: Z(420))
    }
}

/// The Mac's own drawing of a file (a PDF's pages, a text, a table, a picture): it only shows, it runs nothing.
private struct QuickLookFile: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .normal) else { return NSView() }
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
