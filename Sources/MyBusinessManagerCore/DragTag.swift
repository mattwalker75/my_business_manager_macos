// What a drag inside the app carries. A thing being dragged used to be only its number ("5"), so whatever
// took the drop read it as one of its own: picture 5 dropped on a Documents folder filed document 5, a
// contact dragged from another window's resource moved the contact with that number here, and a "5" dragged
// out of any other program did the same. Now the drag says what kind of thing it is and which resource it is
// from, and a place takes only its own.
import Foundation

public enum DragTag {
    static let mark = "mbm-drag"

    public static func text(_ kind: String, resource: Int, id: String) -> String { "\(mark)|\(kind)|\(resource)|\(id)" }
    public static func text(_ kind: String, resource: Int, id: Int) -> String { text(kind, resource: resource, id: String(id)) }

    /// The ids among what was dropped that are of this kind and from this resource. Anything else is left out.
    public static func ids(in items: [String], kind: String, resource: Int) -> [String] {
        items.compactMap { item in
            let parts = item.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, parts[0] == mark, parts[1] == kind, parts[2] == String(resource), !parts[3].isEmpty else { return nil }
            return parts[3]
        }
    }

    public static func numbers(in items: [String], kind: String, resource: Int) -> [Int] {
        ids(in: items, kind: kind, resource: resource).compactMap { Int($0) }
    }
}
