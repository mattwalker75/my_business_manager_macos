// Copying a secret. The clipboard is shared with everything on the Mac: clipboard-history tools keep what
// passes through it, and the Mac offers it to the person's other Apple devices. A secret is therefore marked
// as one (the mark clipboard tools agree on: they then do not record it), kept off the other devices, and
// taken off the clipboard again after a while, unless something else was copied in the meantime.
import AppKit

@MainActor
enum SecretClipboard {
    /// how long a copied secret stays on the clipboard
    nonisolated static let keptFor: TimeInterval = 90
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    static func copy(_ secret: String, to board: NSPasteboard = .general, keptFor seconds: TimeInterval = SecretClipboard.keptFor) {
        // (this Mac only: not handed to the person's other devices)
        board.prepareForNewContents(with: .currentHostOnly)
        board.setString(secret, forType: .string)
        board.setString("", forType: concealed)
        let mine = board.changeCount
        pending = (board, mine)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            // still what this app put there: taken off. Anything copied since is not the app's to clear.
            if board.changeCount == mine { board.clearContents() }
            if pending?.count == mine { pending = nil }
        }
    }

    /// the secret last put on a clipboard that may still be there
    private static var pending: (board: NSPasteboard, count: Int)?

    /// Takes a copied secret off the clipboard now, when it is still what the app put there. Called when the
    /// app quits: the 90 seconds only run while the app does, and closing the window right after copying left
    /// the password on the clipboard for good.
    static func clearNow() {
        guard let p = pending else { return }
        if p.board.changeCount == p.count { p.board.clearContents() }
        pending = nil
    }
}
