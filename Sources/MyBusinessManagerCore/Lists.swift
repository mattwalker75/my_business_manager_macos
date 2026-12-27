// Lists: checklists with items and sub-items. Lists/lists.json holds the lists, Lists/list_items.json every item
// (the web version's two files, with each entry's place in the order, which only its database knew).
import Foundation

public struct Checklist: Identifiable, Equatable {
    public var id: Int
    public var title: String
    public var sortOrder: Int
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["list_id"]?.int else { return nil }
        self.id = id
        title = row["title"]?.string ?? ""
        sortOrder = row["sort_order"]?.int ?? 0
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }
}

public struct ChecklistItem: Identifiable, Equatable {
    public var id: Int
    public var listID: Int
    public var parentID: Int?
    public var text: String
    public var done: Bool
    public var sortOrder: Int

    init?(_ row: JSONObject) {
        guard let id = row["item_id"]?.int, let list = row["list_id"]?.int else { return nil }
        self.id = id
        listID = list
        parentID = row["parent_id"]?.int
        text = row["text"]?.string ?? ""
        done = row["is_done"]?.bool ?? ((row["is_done"]?.int ?? 0) != 0)
        sortOrder = row["sort_order"]?.int ?? 0
    }
}

extension ResourceStore {
    public static let listsFile = "Lists/lists.json"
    public static let listItemsFile = "Lists/list_items.json"

    public func checklists() throws -> [Checklist] {
        try rows(ResourceStore.listsFile).compactMap { Checklist($0) }
            .sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.id < $1.id }
    }

    @discardableResult
    public func createChecklist(title: String) throws -> Checklist {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("Give the list a name.") }
        var rows = try self.rows(ResourceStore.listsFile)
        let stamp = Clock.stamp()
        let order = (rows.compactMap { $0["sort_order"]?.int }.max() ?? -1) + 1
        let row = JSONObject([("list_id", .int(try newID("lists", among: rows, key: "list_id"))), ("title", .string(name)), ("sort_order", .int(order)),
                              ("created_at", .string(stamp)), ("updated_at", .string(stamp))])
        rows.append(row)
        try write(rows, to: ResourceStore.listsFile)
        return Checklist(row)!
    }

    public func renameChecklist(id: Int, to title: String) throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("Give the list a name.") }
        var rows = try self.rows(ResourceStore.listsFile)
        guard let i = rows.firstIndex(where: { $0["list_id"]?.int == id }) else { throw FileProblem("That list is no longer there.") }
        rows[i]["title"] = .string(name)
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: ResourceStore.listsFile)
    }

    /// Removes a list and every item in it.
    public func deleteChecklist(id: Int) throws {
        var items = try rows(ResourceStore.listItemsFile)
        var lists = try rows(ResourceStore.listsFile)
        lists.removeAll { $0["list_id"]?.int == id }
        // The list goes first and its items second. Should the second write fail, what is left is items of a
        // list that is gone: they are shown nowhere and are cleared here the next time any list is deleted.
        // (The other way round, a failure left the list there with every item gone, and no way back.)
        let listed = Set(lists.compactMap { $0["list_id"]?.int })
        items.removeAll { !listed.contains($0["list_id"]?.int ?? -1) }
        try write(lists, to: ResourceStore.listsFile)
        try write(items, to: ResourceStore.listItemsFile)
    }

    /// A list's items in their order (the order among items of the same parent is what matters).
    public func items(ofList listID: Int) throws -> [ChecklistItem] {
        try rows(ResourceStore.listItemsFile).compactMap { ChecklistItem($0) }.filter { $0.listID == listID }
            .sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.id < $1.id }
    }

    /// Adds an item at the end of its list (or of its parent's sub-items).
    @discardableResult
    public func addItem(toList listID: Int, text: String, parent: Int? = nil) throws -> ChecklistItem {
        guard try rows(ResourceStore.listsFile).contains(where: { $0["list_id"]?.int == listID }) else { throw FileProblem("That list is no longer there.") }
        var rows = try self.rows(ResourceStore.listItemsFile)
        if let parent, !rows.contains(where: { $0["item_id"]?.int == parent && $0["list_id"]?.int == listID }) {
            throw FileProblem("The item this was meant to go under is no longer in the list.")
        }
        let stamp = Clock.stamp()
        let order = (rows.filter { $0["list_id"]?.int == listID }.compactMap { $0["sort_order"]?.int }.max() ?? -1) + 1
        let row = JSONObject([("item_id", .int(try newID("list_items", among: rows, key: "item_id"))), ("list_id", .int(listID)),
                              ("parent_id", parent.map { .int($0) } ?? .null), ("text", .string(text.trimmingCharacters(in: .whitespacesAndNewlines))),
                              ("is_done", .bool(false)), ("sort_order", .int(order)), ("created_at", .string(stamp)), ("updated_at", .string(stamp))])
        rows.append(row)
        try write(rows, to: ResourceStore.listItemsFile)
        return ChecklistItem(row)!
    }

    public func updateItem(id: Int, text: String? = nil, done: Bool? = nil) throws {
        var rows = try self.rows(ResourceStore.listItemsFile)
        guard let i = rows.firstIndex(where: { $0["item_id"]?.int == id }) else { throw FileProblem("That item is no longer in the list.") }
        if let text { rows[i]["text"] = .string(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if let done { rows[i]["is_done"] = .bool(done) }
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: ResourceStore.listItemsFile)
    }

    /// Puts the items of a list in this order (each gets its place in `ids` as its order).
    public func reorderItems(ofList listID: Int, _ ids: [Int]) throws {
        var rows = try self.rows(ResourceStore.listItemsFile)
        let stamp = Clock.stamp()
        for (place, id) in ids.enumerated() {
            if let i = rows.firstIndex(where: { $0["item_id"]?.int == id && $0["list_id"]?.int == listID }) {
                rows[i]["sort_order"] = .int(place)
                rows[i]["updated_at"] = .string(stamp)
            }
        }
        try write(rows, to: ResourceStore.listItemsFile)
    }

    /// Removes an item and everything under it.
    public func deleteItem(id: Int) throws {
        var rows = try self.rows(ResourceStore.listItemsFile)
        var going: Set<Int> = [id]
        var grew = true
        while grew {
            grew = false
            for row in rows {
                if let item = row["item_id"]?.int, let parent = row["parent_id"]?.int, going.contains(parent), !going.contains(item) { going.insert(item); grew = true }
            }
        }
        rows.removeAll { going.contains($0["item_id"]?.int ?? -1) }
        try write(rows, to: ResourceStore.listItemsFile)
    }
}
