// The note editor: the note is shown as it reads (headings large, bold bold, bullets as bullets) and is changed
// with a bar of buttons and the usual keys, like any writing app. Nothing of this is kept in an app-only form:
// what is typed is turned into the same plain Markdown as before each time it changes (`NoteMarkup`), and that
// is what Save writes into the .md file.
//
// How it is built: the Mac's own text view (TextKit 1), where every character carries what it is (`.noteBold`,
// `.noteItalic`, `.noteCode`, `.noteLink`) and what its paragraph is (`.noteKind`, `.noteIndent`). Fonts and
// spacing are worked out from those marks (`NoteRich.attributes`), never the other way round, so what is drawn
// can't drift from what is saved. Bullets, numbers, the quote bar, the code ground and the line across are DRAWN
// (`NoteLayoutManager`), not characters, so they can't be half selected or deleted by mistake.
//
// The text always ends with one line break that is not part of the note (the "end mark"): with it even an empty
// last paragraph has a character to carry its kind, and no special case is needed. The insertion point can't go
// past it and it can't be deleted (`NoteEditorController`'s delegate methods).
import SwiftUI
import AppKit
import MyBusinessManagerCore

extension NSAttributedString.Key {
    static let noteKind = NSAttributedString.Key("mbm.note.kind")
    static let noteIndent = NSAttributedString.Key("mbm.note.indent")
    static let noteBold = NSAttributedString.Key("mbm.note.bold")
    static let noteItalic = NSAttributedString.Key("mbm.note.italic")
    static let noteCode = NSAttributedString.Key("mbm.note.code")
    static let noteUnderline = NSAttributedString.Key("mbm.note.underline")
    static let noteLink = NSAttributedString.Key("mbm.note.link")
    /// a link the editor made from an address written out: it follows the words when they are corrected
    static let noteAutoLink = NSAttributedString.Key("mbm.note.autolink")
    /// a numbered item that counts on across the empty line(s) before it (`NotePara.continues`)
    static let noteContinues = NSAttributedString.Key("mbm.note.continues")
    /// the title of a link written `[words](address "title")`, kept so that the file is written back as it was
    static let noteLinkTitle = NSAttributedString.Key("mbm.note.linktitle")
    /// on the first line of a block of code: the word after its opening backticks (```swift)
    static let noteCodeInfo = NSAttributedString.Key("mbm.note.codeinfo")
}

/// The colours the editor draws with, from the app's palette.
struct NoteLook: Equatable {
    var ink: NSColor
    var muted: NSColor
    var accent: NSColor
    var codeGround: NSColor
    var rule: NSColor

    init(_ p: Palette) {
        ink = NSColor(p.text); muted = NSColor(p.muted); accent = NSColor(p.accentText)
        codeGround = p.dark ? NSColor.white.withAlphaComponent(0.09) : NSColor(calibratedRed: 20 / 255, green: 33 / 255, blue: 58 / 255, alpha: 0.07)
        rule = NSColor(p.text).withAlphaComponent(0.28)
    }
}

enum NoteRich {
    static var size: CGFloat { Z(14) }
    static var listStep: CGFloat { Z(22) }
    static var listLead: CGFloat { Z(24) }

    static func name(_ kind: NoteKind) -> String {
        switch kind {
        case .body: return "body"
        case .heading(let n): return "h\(max(1, min(4, n)))"
        case .bullet: return "bullet"
        case .number: return "number"
        case .quote: return "quote"
        case .rule: return "rule"
        case .code: return "code"
        }
    }
    static func kind(_ name: String?) -> NoteKind {
        switch name {
        case "h1": return .heading(1)
        case "h2": return .heading(2)
        case "h3": return .heading(3)
        case "h4": return .heading(4)
        case "bullet": return .bullet
        case "number": return .number
        case "quote": return .quote
        case "rule": return .rule
        case "code": return .code
        default: return .body
        }
    }

    /// Where a paragraph's words begin, from the left edge.
    static func lead(_ kind: NoteKind, _ indent: Int) -> CGFloat {
        switch kind {
        case .bullet, .number: return listLead + CGFloat(indent) * listStep
        case .quote: return Z(14)
        case .code: return Z(10)
        default: return 0
        }
    }

    static func font(_ kind: NoteKind, bold: Bool, italic: Bool, code: Bool) -> NSFont {
        var points = size, heavy = bold
        if case .heading(let level) = kind { points = Z([24, 20, 17, 15][max(1, min(4, level)) - 1]); heavy = true }
        if kind == .code || code { return .monospacedSystemFont(ofSize: kind == .code ? Z(12.5) : points - 1, weight: heavy ? .semibold : .regular) }
        let base = NSFont.systemFont(ofSize: points, weight: heavy ? .bold : .regular)
        return italic ? NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) : base
    }

    static func paragraphStyle(_ kind: NoteKind, _ indent: Int) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.paragraphSpacing = 3
        let lead = lead(kind, indent)
        style.firstLineHeadIndent = lead
        style.headIndent = lead
        switch kind {
        case .heading(let level): style.paragraphSpacingBefore = level <= 2 ? 10 : 6; style.paragraphSpacing = 4
        case .code: style.lineSpacing = 1; style.paragraphSpacing = 0; style.tailIndent = -10
        case .rule: style.minimumLineHeight = 16; style.maximumLineHeight = 16
        case .bullet, .number: style.paragraphSpacing = 2
        default: break
        }
        return style
    }

    /// Everything one stretch of words carries: what it is, and how that is drawn.
    static func attributes(_ kind: NoteKind, indent: Int, bold: Bool = false, italic: Bool = false, code: Bool = false, underline: Bool = false, link: String? = nil,
                           auto: Bool = false, continues: Bool = false, look: NoteLook) -> [NSAttributedString.Key: Any] {
        let plain = kind == .code || kind == .rule
        var a: [NSAttributedString.Key: Any] = [
            .noteKind: name(kind), .noteIndent: indent,
            .font: font(kind, bold: bold && !plain, italic: italic && !plain, code: code && !plain),
            .paragraphStyle: paragraphStyle(kind, indent),
            .foregroundColor: kind == .quote ? look.muted : look.ink,
        ]
        if continues, kind == .number { a[.noteContinues] = true }
        if plain { return a }
        if bold { a[.noteBold] = true }
        if italic { a[.noteItalic] = true }
        if code { a[.noteCode] = true; a[.backgroundColor] = look.codeGround }
        if underline, !code { a[.noteUnderline] = true; a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if let link, !link.isEmpty {
            a[.noteLink] = link
            a[.link] = URL(string: link) ?? link
            if auto { a[.noteAutoLink] = true }
        }
        return a
    }

    /// Whether a link is just its own address written out (what the editor links by itself).
    static func isOwnAddress(_ words: String, _ link: String?) -> Bool {
        guard let link, NoteMarkup.address(words) == link, let found = NoteMarkup.addresses(in: words).first else { return false }
        return found == words.startIndex..<words.endIndex
    }

    /// The note as the text view holds it: each paragraph followed by its line break; the last line break is the end mark.
    static func attributed(_ doc: [NotePara], look: NoteLook) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for para in doc.isEmpty ? [NotePara(.body)] : doc {
            for run in para.runs where para.kind != .rule {
                // (a line break inside a run can't be: one paragraph is one line of the file)
                let words = run.text.replacingOccurrences(of: "\n", with: " ")
                var a = attributes(para.kind, indent: para.indent, bold: run.bold, italic: run.italic, code: run.code, underline: run.underline, link: run.link,
                                   auto: run.title == nil && isOwnAddress(words, run.link), continues: para.continues, look: look)
                if let title = run.title, run.link != nil { a[.noteLinkTitle] = title }
                if let info = para.info { a[.noteCodeInfo] = info }
                out.append(NSAttributedString(string: words, attributes: a))
            }
            var end = attributes(para.kind, indent: para.indent, continues: para.continues, look: look)
            if let info = para.info { end[.noteCodeInfo] = info }
            out.append(NSAttributedString(string: "\n", attributes: end))
        }
        return out
    }

    /// The note read back from the text view (the end mark is left out).
    static func doc(from text: NSAttributedString) -> [NotePara] {
        let s = text.string as NSString
        var out: [NotePara] = []
        var at = 0
        while at < s.length {
            let whole = s.paragraphRange(for: NSRange(location: at, length: 0))
            let endsWithBreak = whole.length > 0 && s.character(at: NSMaxRange(whole) - 1) == 10
            let words = NSRange(location: whole.location, length: whole.length - (endsWithBreak ? 1 : 0))
            let kind = kind(text.attribute(.noteKind, at: whole.location, effectiveRange: nil) as? String)
            let indent = (text.attribute(.noteIndent, at: whole.location, effectiveRange: nil) as? Int) ?? 0
            var runs: [NoteRun] = []
            if words.length > 0 {
                text.enumerateAttributes(in: words, options: []) { a, range, _ in
                    runs.append(NoteRun(s.substring(with: range), bold: a[.noteBold] != nil, italic: a[.noteItalic] != nil, code: a[.noteCode] != nil, underline: a[.noteUnderline] != nil, link: a[.noteLink] as? String,
                                        title: a[.noteLink] == nil ? nil : a[.noteLinkTitle] as? String))
                }
            }
            // (a link's title belongs to the whole link: words typed into it afterwards carry the address but not the title)
            var from = 0
            while from < runs.count {
                var to = from + 1
                while to < runs.count, runs[to].link == runs[from].link { to += 1 }
                if runs[from].link != nil, let title = runs[from..<to].compactMap(\.title).first { for k in from..<to { runs[k].title = title } }
                from = to
            }
            out.append(NotePara(kind, indent: indent, runs, continues: text.attribute(.noteContinues, at: whole.location, effectiveRange: nil) != nil,
                                info: text.attribute(.noteCodeInfo, at: whole.location, effectiveRange: nil) as? String))
            at = NSMaxRange(whole)
        }
        return NoteMarkup.tidy(out.isEmpty ? [NotePara(.body)] : out)
    }
}

/// Draws what belongs to a paragraph's kind beside or behind its words.
final class NoteLayoutManager: NSLayoutManager {
    var look: NoteLook?

    /// Which number a numbered paragraph has: one more than the numbered ones before it at its depth (deeper
    /// items in between don't count; anything else starts the list again).
    /// An item marked as counting on (`.noteContinues`: a list written with empty lines between its items)
    /// counts on across the empty line(s) just before it; without the mark an empty line ends the list.
    func number(ofParagraphAt start: Int, indent: Int) -> Int {
        guard let storage = textStorage else { return 1 }
        let s = storage.string as NSString
        var n = 1, at = start
        // may the empty lines just above be stepped over: for the item asked about, and again for each one reached that way
        var across = start < storage.length && storage.attribute(.noteContinues, at: start, effectiveRange: nil) != nil
        while at > 0 {
            let before = s.paragraphRange(for: NSRange(location: at - 1, length: 0))
            let kind = NoteRich.kind(storage.attribute(.noteKind, at: before.location, effectiveRange: nil) as? String)
            let depth = (storage.attribute(.noteIndent, at: before.location, effectiveRange: nil) as? Int) ?? 0
            if across, kind == .body, before.length <= 1 { at = before.location; continue }
            if kind.isList, depth > indent { at = before.location; across = false; continue }
            guard kind == .number, depth == indent else { break }
            n += 1
            at = before.location
            across = storage.attribute(.noteContinues, at: before.location, effectiveRange: nil) != nil
        }
        return n
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let look, storage.length > 0 else { return }
        let s = storage.string as NSString
        enumerateLineFragments(forGlyphRange: glyphsToShow) { rect, _, container, glyphs, _ in
            let chars = self.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            guard chars.location < storage.length else { return }
            let kind = NoteRich.kind(storage.attribute(.noteKind, at: chars.location, effectiveRange: nil) as? String)
            if kind == .body { return }
            let indent = (storage.attribute(.noteIndent, at: chars.location, effectiveRange: nil) as? Int) ?? 0
            let first = s.paragraphRange(for: NSRange(location: chars.location, length: 0)).location == chars.location
            let left = origin.x + rect.minX + container.lineFragmentPadding, top = origin.y + rect.minY
            let width = container.size.width - 2 * container.lineFragmentPadding
            switch kind {
            case .bullet, .number:
                guard first else { return }
                let font = NoteRich.font(.body, bold: false, italic: false, code: false)
                let mark = kind == .bullet ? (indent % 2 == 0 ? "•" : "◦") : "\(self.number(ofParagraphAt: chars.location, indent: indent))."
                let drawn = NSAttributedString(string: mark, attributes: [.font: kind == .bullet ? NSFont.systemFont(ofSize: NoteRich.size + 3, weight: .bold) : NSFont.monospacedDigitSystemFont(ofSize: NoteRich.size, weight: .regular),
                                                                          .foregroundColor: kind == .bullet ? look.ink.withAlphaComponent(0.75) : look.muted])
                let baseline = top + self.location(forGlyphAt: glyphs.location).y
                let lead = NoteRich.lead(kind, indent)
                // a bullet sits a little before the words; a number ends there, so that 9. and 10. line up
                let x = kind == .bullet ? left + lead - Z(14) : left + lead - Z(6) - drawn.size().width
                let own = (drawn.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) ?? font
                drawn.draw(at: NSPoint(x: x, y: baseline - own.ascender))
            case .quote:
                look.rule.setFill()
                NSBezierPath(roundedRect: NSRect(x: left + 2, y: top, width: 3, height: rect.height), xRadius: 1.5, yRadius: 1.5).fill()
            case .code:
                look.codeGround.setFill()
                NSRect(x: left, y: top, width: width, height: rect.height).fill()
            case .rule:
                look.rule.setFill()
                NSRect(x: left, y: (top + rect.height / 2).rounded(), width: width, height: 1).fill()
            default: break
            }
        }
    }
}

/// What the bar shows for where the insertion point is.
struct NoteFormat: Equatable {
    var bold = false
    var italic = false
    var code = false
    var underline = false
    var kind: NoteKind = .body
    /// the address of the link the insertion point is in, or the selection is part of
    var link: String?
    var hasSelection = false
}

final class NoteTextView: NSTextView {
    weak var controller: NoteEditorController?

    // only plain words are taken in (pasted or dropped): they take the look of where they land
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    /// Words from elsewhere may end their lines the Windows way ("\r\n"), the old Mac way ("\r") or with the
    /// line and paragraph marks some programs copy. A note's lines end with "\n" and nothing else: the "\r" used
    /// to stay in the note, unseen, until it was saved and opened again (Return on an "empty" list item made
    /// that way added another item, because the item was not empty).
    static func plainLines(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\u{2028}" || $0 == "\u{2029}" }) else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
    }
    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let words = string as? String { return super.insertText(NoteTextView.plainLines(words), replacementRange: replacementRange) }
        if let rich = string as? NSAttributedString, rich.string.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\u{2028}" || $0 == "\u{2029}" }) {
            return super.insertText(NoteTextView.plainLines(rich.string), replacementRange: replacementRange)
        }
        super.insertText(string, replacementRange: replacementRange)
    }
    /// A paste or a drop of plain words comes in through here.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string, let words = pboard.string(forType: .string) else { return super.readSelection(from: pboard, type: type) }
        insertText(NoteTextView.plainLines(words), replacementRange: selectedRange())
        return true
    }

    override func insertNewline(_ sender: Any?) {
        if controller?.returnPressed() == true { return }
        super.insertNewline(sender)
        controller?.afterReturn()
    }
    override func deleteBackward(_ sender: Any?) {
        if controller?.backspacePressed() == true { return }
        super.deleteBackward(sender)
    }
    override func insertTab(_ sender: Any?) {
        if controller?.tabPressed(back: false) == true { return }
        super.insertTab(sender)
    }
    override func insertBacktab(_ sender: Any?) {
        if controller?.tabPressed(back: true) == true { return }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "b": controller?.toggle(.noteBold); return true
            case "i": controller?.toggle(.noteItalic); return true
            case "u": controller?.toggle(.noteUnderline); return true
            case "e": controller?.toggle(.noteCode); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// The editor behind the window's bar: it holds the text view, makes the changes the bar asks for, and says what
/// the note is as Markdown each time it changes.
@MainActor
final class NoteEditorController: NSObject, ObservableObject, NSTextViewDelegate, @preconcurrency NSTextStorageDelegate {
    @Published private(set) var format = NoteFormat()
    let storage = NSTextStorage()
    let layout = NoteLayoutManager()
    let view: NoteTextView
    let scroll = NSScrollView()
    /// the note as Markdown, as last loaded or last changed here
    private(set) var markdown = ""
    /// told each time the person changes the note
    var changed: ((String) -> Void)?
    /// a link to a record of the app was clicked (another note, an invoice, a contact): the page goes there
    var followRecord: ((AssistantLink) -> Void)?
    /// the bar's "link to a record" button was pressed: the page offers the records to choose from
    var pickRecord: (() -> Void)?
    private var loading = false
    var look: NoteLook { didSet { if look != oldValue { applyLook() } } }

    init(look: NoteLook) {
        self.look = look
        let container = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), textContainer: container)
        super.init()
        layout.look = look
        storage.delegate = self
        view.controller = self
        view.delegate = self
        view.isRichText = true
        view.importsGraphics = false
        view.allowsUndo = true
        view.usesFontPanel = false
        view.usesRuler = false
        view.drawsBackground = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isContinuousSpellCheckingEnabled = true
        view.textContainerInset = NSSize(width: 6, height: 10)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.minSize = NSSize(width: 0, height: 0)
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = view
        // (as wide as the scrolling area is now, so that it stays exactly as wide when the area is resized: a text
        // view that starts wider than its area never wraps its lines)
        view.frame = NSRect(origin: .zero, size: scroll.contentSize)
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        applyLook()
        load("")
    }

    private func applyLook() {
        layout.look = look
        view.insertionPointColor = look.accent
        view.linkTextAttributes = [.foregroundColor: look.accent, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        view.selectedTextAttributes = [.backgroundColor: look.accent.withAlphaComponent(0.28)]
        if storage.length > 0 {
            storage.beginEditing()
            restyle(NSRange(location: 0, length: storage.length))
            storage.endEditing()
            view.needsDisplay = true
        }
    }

    // MARK: the note in and out

    /// Shows a note (its Markdown). Nothing is told to `changed`: showing a note is not changing it.
    func load(_ text: String) {
        loading = true
        storage.setAttributedString(NoteRich.attributed(NoteMarkup.read(text), look: look))
        loading = false
        markdown = text
        view.undoManager?.removeAllActions()
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.scrollToBeginningOfDocument(nil)
        refreshFormat()
    }

    func focus() { view.window?.makeFirstResponder(view) }

    /// The last place the insertion point may be: just before the end mark.
    private var end: Int { max(0, storage.length - 1) }
    private var string: NSString { storage.string as NSString }
    private func paragraph(at location: Int) -> NSRange { string.paragraphRange(for: NSRange(location: min(location, end), length: 0)) }
    private func kind(at location: Int) -> NoteKind { NoteRich.kind(storage.attribute(.noteKind, at: min(location, end), effectiveRange: nil) as? String) }
    private func indent(at location: Int) -> Int { (storage.attribute(.noteIndent, at: min(location, end), effectiveRange: nil) as? Int) ?? 0 }

    // MARK: keeping the drawing in step with the marks

    /// Works out fonts, spacing and colours again for the paragraphs that touch `range`, from what each
    /// character is. A paragraph is of one kind: its first character's. (Called inside an edit of the storage.)
    private func restyle(_ range: NSRange) {
        guard storage.length > 0 else { return }
        let s = string
        let start = min(range.location, storage.length - 1)
        let whole = s.paragraphRange(for: NSRange(location: start, length: min(range.length, storage.length - start)))
        var at = whole.location
        while at < NSMaxRange(whole) {
            let para = s.paragraphRange(for: NSRange(location: at, length: 0))
            var kind = NoteRich.kind(storage.attribute(.noteKind, at: para.location, effectiveRange: nil) as? String)
            let indent = kind.isList ? max(0, min(NoteMarkup.deepest, (storage.attribute(.noteIndent, at: para.location, effectiveRange: nil) as? Int) ?? 0)) : 0
            // a line across the page that is typed on becomes ordinary text
            if kind == .rule, para.length > 1 { kind = .body }
            if kind != .code { linkAddresses(in: para) }
            let continues = kind == .number && storage.attribute(.noteContinues, at: para.location, effectiveRange: nil) != nil
            let info = kind == .code ? storage.attribute(.noteCodeInfo, at: para.location, effectiveRange: nil) : nil
            var pieces: [(NSRange, [NSAttributedString.Key: Any])] = []
            storage.enumerateAttributes(in: para, options: []) { a, r, _ in
                var fresh = NoteRich.attributes(kind, indent: indent, bold: a[.noteBold] != nil, italic: a[.noteItalic] != nil, code: a[.noteCode] != nil, underline: a[.noteUnderline] != nil,
                                                link: a[.noteLink] as? String, auto: a[.noteAutoLink] != nil, continues: continues, look: look)
                // what is only kept so that the file is written back as it was travels with the words
                if fresh[.noteLink] != nil, let title = a[.noteLinkTitle] { fresh[.noteLinkTitle] = title }
                if kind == .code, let info { fresh[.noteCodeInfo] = info }
                pieces.append((r, fresh))
            }
            for (r, a) in pieces { storage.setAttributes(a, range: r) }
            // the line break at its end is only a line break
            if para.length > 0, s.character(at: NSMaxRange(para) - 1) == 10 {
                var end = NoteRich.attributes(kind, indent: indent, continues: continues, look: look)
                if kind == .code, let info { end[.noteCodeInfo] = info }
                storage.setAttributes(end, range: NSRange(location: NSMaxRange(para) - 1, length: 1))
            }
            at = NSMaxRange(para)
        }
    }

    /// A web address typed out ("https://…") is a link to itself (Matt, December 2026), and stays one as it is
    /// typed on, shortened or corrected. Such a link carries a mark of its own (`.noteAutoLink`): every time the
    /// paragraph changes, the marked links are taken away and made again from the words as they are now, so the
    /// address always is what is written. (Guessing which links were the editor's own from their words left a
    /// corrected address pointing at the misspelled one, and took the address off a link written by hand whose
    /// words were the start of it.) A link that was given a name of its own has no mark and is left alone.
    private func linkAddresses(in para: NSRange) {
        var mine: [NSRange] = []
        storage.enumerateAttribute(.noteLink, in: para, options: []) { value, range, _ in
            guard value != nil else { return }
            var marked = false
            storage.enumerateAttribute(.noteAutoLink, in: range, options: []) { mark, _, stop in if mark != nil { marked = true; stop.pointee = true } }
            if marked { mine.append(range) }
        }
        for range in mine {
            storage.removeAttribute(.noteLink, range: range)
            storage.removeAttribute(.noteAutoLink, range: range)
            storage.removeAttribute(.link, range: range)
        }
        let text = string.substring(with: para)
        guard text.range(of: "http", options: .caseInsensitive) != nil else { return }
        for found in NoteMarkup.addresses(in: text) {
            var range = NSRange(found, in: text)
            range.location += para.location
            // not inside words marked as code, and not over (any part of) a link with a name of its own
            var free = true
            storage.enumerateAttributes(in: range, options: []) { a, _, stop in if a[.noteCode] != nil || a[.noteLink] != nil { free = false; stop.pointee = true } }
            guard free else { continue }
            storage.addAttribute(.noteLink, value: NoteMarkup.address(String(text[found])), range: range)
            storage.addAttribute(.noteAutoLink, value: true, range: range)
        }
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters), !loading else { return }
        restyle(editedRange)
    }

    /// One change to what the characters are (not to the words), as a step Undo takes back.
    private func change(_ range: NSRange, _ work: () -> Void) {
        guard range.length > 0, view.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        work()
        restyle(range)
        storage.endEditing()
        view.didChangeText()
        refreshTyping()
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard !loading else { return }
        markdown = NoteMarkup.write(NoteRich.doc(from: storage))
        changed?(markdown)
        refreshFormat()
    }

    func textViewDidChangeSelection(_ notification: Notification) { refreshTyping() }

    /// The insertion point never goes past the end mark.
    func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange) -> NSRange {
        let location = min(new.location, end)
        return NSRange(location: location, length: min(new.length, end - location))
    }

    /// … and the end mark is never typed over or deleted.
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        replacementString == nil || NSMaxRange(range) <= end
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let address = (link as? URL)?.absoluteString ?? (link as? String) ?? ""
        // (a link to a record of the app is followed inside the app)
        if let record = AssistantLink(address) { followRecord?(record); return true }
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return true }
        NSWorkspace.shared.open(url)
        return true
    }

    // MARK: what is typed next, and what the bar shows

    /// What the next character typed will be: of the paragraph's kind, and with the look of the character before
    /// the insertion point (a link is not carried on past its end).
    private func refreshTyping() {
        guard storage.length > 0 else { return }
        let selection = view.selectedRange()
        if selection.length == 0 {
            let para = paragraph(at: selection.location)
            var bold = false, italic = false, code = false, underline = false
            var link: String?
            var auto = false
            if selection.location > para.location {
                let before = storage.attributes(at: selection.location - 1, effectiveRange: nil)
                bold = before[.noteBold] != nil; italic = before[.noteItalic] != nil; code = before[.noteCode] != nil; underline = before[.noteUnderline] != nil
                if let l = before[.noteLink] as? String, (storage.attribute(.noteLink, at: selection.location, effectiveRange: nil) as? String) == l { link = l; auto = before[.noteAutoLink] != nil }
            }
            // What a paragraph keeps without showing it (a numbered item that counts on across an empty line,
            // the word after a code block's backticks) is read by `restyle` from the paragraph's FIRST
            // character. A character typed at the very start becomes that first character, so it has to
            // carry both: without them the list was renumbered and the word dropped (second review, D1).
            let paraKind = kind(at: para.location), first = min(para.location, end)
            let continues = paraKind == .number && storage.attribute(.noteContinues, at: first, effectiveRange: nil) != nil
            var typing = NoteRich.attributes(paraKind, indent: indent(at: para.location), bold: bold, italic: italic, code: code, underline: underline, link: link, auto: auto, continues: continues, look: look)
            if paraKind == .code, let info = storage.attribute(.noteCodeInfo, at: first, effectiveRange: nil) { typing[.noteCodeInfo] = info }
            view.typingAttributes = typing
        }
        refreshFormat()
    }

    private func refreshFormat() {
        guard storage.length > 0 else { return }
        let selection = view.selectedRange()
        var f = NoteFormat()
        f.kind = kind(at: paragraph(at: selection.location).location)
        f.hasSelection = selection.length > 0
        if selection.length == 0 {
            let typing = view.typingAttributes
            f.bold = typing[.noteBold] != nil; f.italic = typing[.noteItalic] != nil; f.code = typing[.noteCode] != nil; f.underline = typing[.noteUnderline] != nil
            f.link = (typing[.noteLink] as? String) ?? linkRange(at: selection.location).map { storage.attribute(.noteLink, at: $0.location, effectiveRange: nil) as? String ?? "" }
        } else {
            f.bold = every(.noteBold, in: selection); f.italic = every(.noteItalic, in: selection); f.code = every(.noteCode, in: selection); f.underline = every(.noteUnderline, in: selection)
            f.link = storage.attribute(.noteLink, at: selection.location, effectiveRange: nil) as? String
        }
        if case .heading = f.kind { f.bold = true }
        if f != format { format = f }
    }

    /// Whether every character of the range (line breaks aside) has the mark.
    private func every(_ key: NSAttributedString.Key, in range: NSRange) -> Bool {
        var all = true, any = false
        let s = string
        storage.enumerateAttribute(key, in: range, options: []) { value, r, stop in
            if s.substring(with: r).allSatisfy(\.isNewline) { return }
            any = true
            if value == nil { all = false; stop.pointee = true }
        }
        return all && any
    }

    /// The whole link the place is in (or touches the end of).
    private func linkRange(at location: Int) -> NSRange? {
        for at in [location, location - 1] where at >= 0 && at < end {
            var range = NSRange()
            if storage.attribute(.noteLink, at: at, longestEffectiveRange: &range, in: NSRange(location: 0, length: storage.length)) != nil { return range }
        }
        return nil
    }

    // MARK: what the bar's buttons do

    /// Bold, italic or code: for the words selected; with nothing selected, for what is typed next.
    func toggle(_ key: NSAttributedString.Key) {
        let selection = view.selectedRange()
        let kind = kind(at: paragraph(at: selection.location).location)
        if kind == .code || kind == .rule { return }
        if selection.length == 0 {
            let typing = view.typingAttributes
            let on = typing[key] == nil
            view.typingAttributes = NoteRich.attributes(kind, indent: indent(at: paragraph(at: selection.location).location),
                                                        bold: key == .noteBold ? on : typing[.noteBold] != nil, italic: key == .noteItalic ? on : typing[.noteItalic] != nil,
                                                        code: key == .noteCode ? on : typing[.noteCode] != nil, underline: key == .noteUnderline ? on : typing[.noteUnderline] != nil,
                                                        link: typing[.noteLink] as? String, look: look)
            refreshFormat()
            return
        }
        let on = !every(key, in: selection)
        change(selection) {
            if on { storage.addAttribute(key, value: true, range: selection) } else { storage.removeAttribute(key, range: selection) }
        }
    }

    /// The paragraphs the selection touches, each with its line break.
    private func paragraphs(in selection: NSRange) -> NSRange {
        string.paragraphRange(for: NSRange(location: min(selection.location, end), length: min(selection.length, end - min(selection.location, end))))
    }

    /// Makes the paragraphs selected a heading, a list, a quote, code or ordinary text. Choosing what they
    /// already all are turns them back into ordinary text.
    func set(_ kind: NoteKind) {
        let range = paragraphs(in: view.selectedRange())
        var all = true
        var at = range.location
        while at < NSMaxRange(range) { let p = string.paragraphRange(for: NSRange(location: at, length: 0)); if self.kind(at: p.location) != kind { all = false }; at = NSMaxRange(p) }
        let to: NoteKind = all && kind != .body ? .body : kind
        change(range) {
            storage.addAttribute(.noteKind, value: NoteRich.name(to), range: range)
            if !to.isList { storage.addAttribute(.noteIndent, value: 0, range: range) }
            if to == .code { for key in [NSAttributedString.Key.noteBold, .noteItalic, .noteCode, .noteUnderline, .noteLink] { storage.removeAttribute(key, range: range) } }
        }
    }

    /// Moves list items in or out.
    func indent(by step: Int) {
        let range = paragraphs(in: view.selectedRange())
        change(range) {
            var at = range.location
            while at < NSMaxRange(range) {
                let p = string.paragraphRange(for: NSRange(location: at, length: 0))
                if kind(at: p.location).isList { storage.addAttribute(.noteIndent, value: max(0, min(NoteMarkup.deepest, indent(at: p.location) + step)), range: p) }
                at = NSMaxRange(p)
            }
        }
    }

    /// What the link box starts with: the words that are (or would be) the link, and the address it has now.
    func linkDraft() -> (name: String, address: String) {
        let range = linkTarget()
        guard range.length > 0 else { return ("", "") }
        return (string.substring(with: range), (storage.attribute(.noteLink, at: range.location, effectiveRange: nil) as? String) ?? "")
    }

    /// The words the link box is about: the selection, or the link the insertion point is in. A link stays inside
    /// one paragraph, so a selection that runs on into the next one counts only as far as the end of its first.
    /// The box shows these words and `link` changes these words: both ask here, so that what is shown is what is
    /// compared (before, the box showed two paragraphs' words, they never matched the one paragraph that was
    /// there, and pressing Save wrote the second paragraph's words into the first).
    func linkTarget() -> NSRange {
        var range = view.selectedRange()
        if range.length == 0, let inside = linkRange(at: range.location) { range = inside }
        if range.length > 0 { range = NSIntersectionRange(range, NSRange(location: range.location, length: max(0, NSMaxRange(paragraph(at: range.location)) - 1 - range.location))) }
        return range
    }

    /// Makes the selected words a link to `address`, changes the link the insertion point is in, or (with nothing
    /// selected and no link there) puts a new link in. `name` is the words to show for it: when it differs from
    /// the words that are there, they are replaced; with no name the address itself is shown. An address of nil
    /// or "" takes the link away and leaves the words.
    func link(_ address: String?, name: String? = nil) {
        // (a link to a record of the app is kept as it is; a web address is put in order)
        let clean = AssistantLink(address ?? "") != nil ? address : Bookmarks.address(address)
        let range = linkTarget()
        let shown = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        let there = range.length > 0 ? string.substring(with: range) : ""
        if let clean, range.length == 0 || (!shown.isEmpty && shown != there) {
            // new words for the link (or a link where there were no words)
            let words = shown.isEmpty ? clean : shown
            guard view.shouldChangeText(in: range, replacementString: words) else { return }
            let para = paragraph(at: range.location)
            let before = range.length > 0 ? storage.attributes(at: range.location, effectiveRange: nil) : view.typingAttributes
            storage.replaceCharacters(in: range, with: NSAttributedString(string: words, attributes: NoteRich.attributes(
                kind(at: para.location), indent: indent(at: para.location), bold: before[.noteBold] != nil, italic: before[.noteItalic] != nil, underline: before[.noteUnderline] != nil, link: clean,
                auto: NoteRich.isOwnAddress(words, clean), look: look)))
            view.didChangeText()
            view.setSelectedRange(NSRange(location: range.location + (words as NSString).length, length: 0))
            return
        }
        change(range) {
            // (another address, or none: the title that went with the old one goes)
            storage.removeAttribute(.noteLinkTitle, range: range)
            if let clean { storage.addAttribute(.noteLink, value: clean, range: range) } else { storage.removeAttribute(.noteLink, range: range) }
        }
    }

    /// A line across the page, under the paragraph the insertion point is in.
    func insertRule() {
        let para = paragraph(at: view.selectedRange().location)
        let at = NSMaxRange(para)                                    // after the paragraph's own line break
        let rule = NSAttributedString(string: "\n", attributes: NoteRich.attributes(.rule, indent: 0, look: look))
        // (under the last paragraph: that paragraph gets a line break of its own, the line across follows, and
        // the end mark becomes an empty ordinary paragraph to go on typing in)
        if at > end {
            let added = NSMutableAttributedString(string: "\n", attributes: NoteRich.attributes(kind(at: para.location), indent: indent(at: para.location), look: look))
            added.append(rule)
            guard view.shouldChangeText(in: NSRange(location: end, length: 0), replacementString: "\n\n") else { return }
            storage.beginEditing()
            storage.insert(added, at: end)
            storage.setAttributes(NoteRich.attributes(.body, indent: 0, look: look), range: NSRange(location: storage.length - 1, length: 1))
            storage.endEditing()
            view.didChangeText()
            view.setSelectedRange(NSRange(location: end, length: 0))
            return
        }
        guard view.shouldChangeText(in: NSRange(location: at, length: 0), replacementString: "\n") else { return }
        storage.insert(rule, at: at)
        view.didChangeText()
        view.setSelectedRange(NSRange(location: min(at + 1, end), length: 0))
    }

    // MARK: keys

    /// Return in an empty list item, quote or code line steps out of it instead of adding another.
    func returnPressed() -> Bool {
        let selection = view.selectedRange()
        guard selection.length == 0 else { return false }
        let para = paragraph(at: selection.location)
        let kind = kind(at: para.location)
        guard para.length <= 1, kind.isList || kind == .quote || kind == .code else { return false }
        if kind.isList, indent(at: para.location) > 0 { indent(by: -1) } else { set(.body) }
        return true
    }

    /// After Return at the end of a heading (or on a line across), what follows is ordinary text.
    func afterReturn() {
        let para = paragraph(at: view.selectedRange().location)
        let kind = kind(at: para.location)
        var isHeading = false
        if case .heading = kind { isHeading = true }
        if para.length <= 1, isHeading || kind == .rule { set(.body) }
    }

    /// Backspace at the start of a list item, heading, quote or code line makes it ordinary text (a deeper list
    /// item first moves out) instead of joining it to the line above.
    func backspacePressed() -> Bool {
        let selection = view.selectedRange()
        guard selection.length == 0 else { return false }
        let para = paragraph(at: selection.location)
        let kind = kind(at: para.location)
        guard selection.location == para.location, kind != .body, kind != .rule else { return false }
        if kind.isList, indent(at: para.location) > 0 { indent(by: -1) } else { set(.body) }
        return true
    }

    /// Tab moves a list item in (Shift-Tab out); in code it types three spaces.
    func tabPressed(back: Bool) -> Bool {
        let kind = kind(at: paragraph(at: view.selectedRange().location).location)
        if kind.isList { indent(by: back ? -1 : 1); return true }
        if kind == .code, !back { view.insertText("   ", replacementRange: view.selectedRange()); return true }
        return back
    }
}

/// The editor in the window.
struct NoteEditorView: NSViewRepresentable {
    @ObservedObject var controller: NoteEditorController
    @Binding var text: String
    /// which note this is: another note is shown from its top, with nothing to undo
    var noteID: Int
    var look: NoteLook

    final class Shown { var noteID: Int? }
    func makeCoordinator() -> Shown { Shown() }

    func makeNSView(context: Context) -> NSScrollView {
        controller.changed = { new in if text != new { text = new } }
        return controller.scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        controller.look = look
        controller.changed = { new in if text != new { text = new } }
        // shown again only when it is another note, or its words were changed from outside (AI Polish, a reload)
        if context.coordinator.noteID != noteID || text != controller.markdown {
            context.coordinator.noteID = noteID
            controller.load(text)
        }
    }
}

/// The bar over a note: the paragraph's style, then the looks of words, lists, links.
struct NoteBar: View {
    @ObservedObject var editor: NoteEditorController
    @Environment(\.palette) private var p
    @State private var linking = false
    @State private var address = ""
    @State private var shown = ""

    private static let styles: [(value: NoteKind, label: String, depth: Int)] = [
        (.body, "Ordinary Text", 0), (.heading(1), "Heading 1", 0), (.heading(2), "Heading 2", 0), (.heading(3), "Heading 3", 0), (.heading(4), "Heading 4", 0),
    ]

    var body: some View {
        let f = editor.format
        let plain = f.kind == .code || f.kind == .rule
        // groups of buttons that go onto a second row together when the window is narrow, so that the bar never
        // pushes the page wider than the window
        Flow(spacing: 8) {
            ChoiceMenu(choices: NoteBar.styles + (NoteBar.styles.contains { $0.value == f.kind } ? [] : [(value: f.kind, label: NoteBar.name(f.kind), depth: 0)]),
                       selection: Binding(get: { f.kind }, set: { kind in editor.focus(); if kind != f.kind { editor.set(kind) } }))
                .frame(width: Z(150)).help("Make the paragraph a heading or ordinary text")
            group {
                BarButton(text: "B", on: f.bold, help: "Bold (⌘B)") { editor.focus(); editor.toggle(.noteBold) }.disabled(plain)
                BarButton(symbol: "italic", on: f.italic, help: "Italic (⌘I)") { editor.focus(); editor.toggle(.noteItalic) }.disabled(plain)
                BarButton(symbol: "underline", on: f.underline, help: "Underline (⌘U)") { editor.focus(); editor.toggle(.noteUnderline) }.disabled(plain)
                BarButton(symbol: "chevron.left.forwardslash.chevron.right", on: f.code, help: "Code: letters as typed, in a typewriter face (⌘E)") { editor.focus(); editor.toggle(.noteCode) }.disabled(plain)
            }
            group {
                BarButton(symbol: "list.bullet", on: f.kind == .bullet, help: "Bulleted list") { editor.focus(); editor.set(.bullet) }
                BarButton(symbol: "list.number", on: f.kind == .number, help: "Numbered list") { editor.focus(); editor.set(.number) }
                BarButton(symbol: "decrease.indent", help: "Move a list item out (Shift-Tab)") { editor.focus(); editor.indent(by: -1) }.disabled(!f.kind.isList)
                BarButton(symbol: "increase.indent", help: "Move a list item in (Tab)") { editor.focus(); editor.indent(by: 1) }.disabled(!f.kind.isList)
            }
            group {
                BarButton(symbol: "text.quote", on: f.kind == .quote, help: "Quote") { editor.focus(); editor.set(.quote) }
                BarButton(symbol: "curlybraces", on: f.kind == .code, help: "A block of code") { editor.focus(); editor.set(.code) }
                BarButton(symbol: "minus", help: "A line across the page") { editor.focus(); editor.insertRule() }
                BarButton(symbol: "link", on: f.link != nil, help: f.link != nil ? "Change or remove the link" : (f.hasSelection ? "Make the selected words a link" : "Put in a link")) {
                    let draft = editor.linkDraft()
                    address = draft.address
                    // (an address typed out shows itself: no name to offer)
                    shown = draft.name == draft.address ? "" : draft.name
                    linking = true
                }
                .disabled(plain)
                .popover(isPresented: $linking, arrowEdge: .bottom) { linkBox(f) }
                if editor.pickRecord != nil {
                    BarButton(symbol: "arrow.up.right.square", help: "Link to a record: another note, a contact, an invoice, a document… The selected words become the link; with nothing selected, the record's name is put in.") { editor.pickRecord?() }
                        .disabled(plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A few buttons that belong together, in one rounded box.
    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 2) { content() }
            .padding(3)
            .background(p.field.opacity(0.7), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(p.rule))
    }

    private var divider: some View { Rectangle().fill(p.rule).frame(width: 1, height: Z(18)).padding(.horizontal, 3) }

    static func name(_ kind: NoteKind) -> String {
        switch kind {
        case .body: return "Ordinary Text"
        case .heading(let n): return "Heading \(n)"
        case .bullet: return "Bulleted List"
        case .number: return "Numbered List"
        case .quote: return "Quote"
        case .rule: return "Line"
        case .code: return "Code"
        }
    }

    private func linkBox(_ f: NoteFormat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(f.link != nil ? "Change this link" : "Add a link").font(.system(size: Z(14), weight: .bold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Web address").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                TextField("example.com/page", text: $address).fieldBox().frame(width: Z(340)).onSubmit { applyLink() }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Words to show for it (a friendly name)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                TextField("Leave empty to show the address itself", text: $shown).fieldBox().frame(width: Z(340)).onSubmit { applyLink() }
            }
            HStack {
                if f.link != nil { Button("Remove Link") { linking = false; editor.link(nil); editor.focus() }.buttonStyle(.appDanger) }
                Spacer()
                Button("Cancel") { linking = false; editor.focus() }.buttonStyle(.app)
                Button(f.link != nil ? "Change" : "Add") { applyLink() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(Bookmarks.address(address) == nil)
            }
        }
        .padding(18)
        // (the app's own ground and colours, like the calendar's window)
        .background(p.sheet)
        .foregroundStyle(p.text)
        .environment(\.palette, p)
        .preferredColorScheme(p.dark ? .dark : .light)
    }

    private func applyLink() {
        guard Bookmarks.address(address) != nil else { return }
        linking = false
        editor.link(address, name: shown)
        editor.focus()
    }
}

/// One button of the bar: lit while what it stands for is on.
struct BarButton: View {
    @Environment(\.palette) private var p
    @Environment(\.isEnabled) private var enabled
    var symbol: String?
    var text: String?
    var on = false
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol { Image(systemName: symbol).font(.system(size: Z(12.5), weight: .medium)) } else { Text(text ?? "").font(.system(size: Z(14), weight: .bold)) }
            }
            .frame(width: Z(28), height: Z(24))
            .foregroundStyle(on ? p.onSelection : p.text)
            .background(on ? p.selection : (hovering && enabled ? p.hover : .clear), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
