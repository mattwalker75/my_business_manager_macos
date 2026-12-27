// What Tab and Return do in the minutes box, as in the web version: Tab indents by three spaces (a "- " line
// becomes a point under the one above), Shift-Tab takes an indent away, and Return on a "- " line starts the next
// point; Return on an empty point steps it out one level, and at the top level ends the list.
// Places in the text are counted the way the Mac's text views count them (UTF-16), so a caret stays where it was.
import Foundation

public enum BulletKeys {
    public static let indent = "   "

    private static func line(in text: NSString, around selection: NSRange) -> NSRange {
        let start = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
        var end = NSMaxRange(selection)
        // (up to, not past, the line's own ending)
        let rest = text.range(of: "\n", options: [], range: NSRange(location: end, length: text.length - end))
        end = rest.location == NSNotFound ? text.length : rest.location
        return NSRange(location: start, length: end - start)
    }

    /// Tab (or Shift-Tab): the new text and where the caret goes. `selection` is what is selected (length 0: a caret).
    public static func tab(_ value: String, selection: NSRange, shift: Bool) -> (text: String, caret: Int) {
        let text = value as NSString
        let lines = line(in: text, around: selection)
        let block = text.substring(with: lines)
        let step = (indent as NSString).length
        // several lines selected: every one of them moves
        if selection.length > 0, text.substring(with: selection).contains("\n") {
            let before = block.components(separatedBy: "\n")
            let after = before.map { l -> String in
                if !shift { return indent + l }
                let lead = l.prefix(while: { $0 == " " }).count
                return String(l.dropFirst(min(lead, step)))
            }
            let changed = after.joined(separator: "\n")
            let out = text.replacingCharacters(in: lines, with: changed)
            // The caret stays where the selection ended, counted inside its own (the last) line: so many
            // characters in, less what that line lost in front of it, and never before the line's start.
            // (Counted from the whole block's change, a selection that ended at the start of a line landed
            // before the start of the text, and the text view then put it at the very end.)
            let lastWas = (before[before.count - 1] as NSString).length, lastIs = (after[after.count - 1] as NSString).length
            let lastStartWas = NSMaxRange(lines) - lastWas
            let lastStartIs = lines.location + (changed as NSString).length - lastIs
            let inLine = NSMaxRange(selection) - lastStartWas
            return (out, lastStartIs + max(0, min(lastIs, inLine + (lastIs - lastWas))))
        }
        if shift {
            let lead = block.prefix(while: { $0 == " " }).count
            let strip = min(lead, step)
            if strip == 0 { return (value, selection.location) }
            return (text.replacingCharacters(in: lines, with: String(block.dropFirst(strip))), max(lines.location, selection.location - strip))
        }
        let isBullet = block.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("-")
        if isBullet {
            // the whole point moves in, to sit under the one above
            return (text.replacingCharacters(in: NSRange(location: lines.location, length: 0), with: indent), selection.location + step)
        }
        return (text.replacingCharacters(in: selection, with: indent), selection.location + step)
    }

    /// Return: the new text and caret, or nil when the line is not a point (an ordinary new line is then made).
    public static func enter(_ value: String, selection: NSRange) -> (text: String, caret: Int)? {
        let text = value as NSString
        let lines = line(in: text, around: selection)
        let full = text.substring(with: lines)
        let lead = String(full.prefix(while: { $0 == " " || $0 == "\t" }))
        let afterLead = full.dropFirst(lead.count)
        guard afterLead.hasPrefix("-") else { return nil }
        var content = afterLead.dropFirst()
        if content.first == " " || content.first == "\t" { content = content.dropFirst() }
        if content.trimmingCharacters(in: .whitespaces).isEmpty {
            // an empty point: one level out, or no point at all at the top level
            let step = (indent as NSString).length
            let replaced = (lead as NSString).length >= step ? String(lead.dropFirst(indent.count)) + "- " : ""
            return (text.replacingCharacters(in: lines, with: replaced), lines.location + (replaced as NSString).length)
        }
        let insert = "\n" + lead + "- "
        return (text.replacingCharacters(in: selection, with: insert), selection.location + (insert as NSString).length)
    }
}
