// Contacts, Products / Services, Bookmarks, and Logins & Secrets. Each is a table file with the web version's
// name and keys: Contacts/contacts.json (with folders.json and categories.json, and a photo in Contacts/<number>/),
// Products_Services/products_services.json (files in <number>/attachments/), Bookmarks/bookmarks.json (a tree,
// exactly as the web version wrote it), and login_data.json with login_folders.json at the top of the resource.
import Foundation

// MARK: Contacts

public struct Contact: Identifiable, Equatable {
    public var id: Int
    public var folderID: Int?
    public var categoryID: Int?
    public var name: String
    public var businessName: String?
    public var phone: String?
    public var address: String?
    public var email: String?
    public var socialURL: String?
    public var websiteURL: String?
    public var notes: String?
    public var imageFilename: String?
    public var createdAt: String
    public var updatedAt: String

    public init(id: Int = 0, name: String = "") {
        self.id = id
        self.name = name
        createdAt = ""
        updatedAt = ""
    }

    init?(_ row: JSONObject) {
        guard let id = row["contact_id"]?.int else { return nil }
        self.id = id
        folderID = row["folder_id"]?.int
        categoryID = row["category_id"]?.int
        name = row["name"]?.string ?? ""
        businessName = row["business_name"]?.string
        phone = row["phone"]?.string
        address = row["address"]?.string
        email = row["email"]?.string
        socialURL = row["social_url"]?.string
        websiteURL = row["website_url"]?.string
        notes = row["notes"]?.string
        imageFilename = row["image_filename"]?.string
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    /// Two letters for a contact with no photo.
    public var initials: String {
        let letters = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }
}

extension CategoryKind {
    public static let contacts = CategoryKind(file: "Contacts/categories.json", table: "contact_categories",
                                              defaults: ["Customer", "Vendor", "Partner", "Contractor", "Employee", "Lead", "Service Provider", "Personal", "Other"])
}

extension ResourceStore {
    public static let contactsFile = "Contacts/contacts.json"

    /// Every contact, by name.
    public func contacts() throws -> [Contact] {
        try rows(ResourceStore.contactsFile).compactMap { Contact($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The row of a contact as the web version wrote it, with the names of its folder and category beside their numbers.
    private func row(_ c: Contact) -> JSONObject {
        let folder = c.folderID.flatMap { id in (try? folders(.contacts))?.first { $0.id == id }?.name }
        let category = c.categoryID.flatMap { id in (try? rows(CategoryKind.contacts.file))?.first { $0["category_id"]?.int == id }?["name"]?.string }
        return JSONObject([
            ("contact_id", .int(c.id)), ("folder_id", c.folderID.map { .int($0) } ?? .null), ("category_id", c.categoryID.map { .int($0) } ?? .null), ("name", .string(c.name)),
            ("business_name", .optional(c.businessName)), ("phone", .optional(c.phone)), ("address", .optional(c.address)), ("email", .optional(c.email)),
            ("social_url", .optional(c.socialURL)), ("website_url", .optional(c.websiteURL)), ("notes", .optional(c.notes)), ("image_filename", .optional(c.imageFilename)),
            ("folder_name", .optional(folder)), ("category_name", .optional(category)), ("created_at", .string(c.createdAt)), ("updated_at", .string(c.updatedAt)),
        ])
    }

    /// Adds a contact (`id` 0) or saves a changed one. Its photo is not touched here.
    @discardableResult
    public func saveContact(_ input: Contact) throws -> Contact {
        var c = input
        c.name = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.name.isEmpty { throw FileProblem("Give the contact a name.") }
        c.businessName = tidy(c.businessName); c.phone = tidy(c.phone); c.address = tidy(c.address); c.email = tidy(c.email)
        c.socialURL = tidy(c.socialURL); c.websiteURL = tidy(c.websiteURL); c.notes = tidy(c.notes)
        var all = try rows(ResourceStore.contactsFile)
        let stamp = Clock.stamp()
        c.updatedAt = stamp
        // (a folder is looked for when the contact is put INTO it: a new contact, or one moved by this save.
        // Another window may have deleted the folder a moment ago; second review, D8)
        let before = c.id == 0 ? nil : all.first { $0["contact_id"]?.int == c.id }.flatMap { Contact($0) }?.folderID
        if let folder = c.folderID, folder != before { try folderMustBeThere(.contacts, folder) }
        if c.id == 0 {
            c.id = try newID("contacts", among: all, key: "contact_id")
            c.createdAt = stamp
            c.imageFilename = nil
            all.append(row(c))
        } else {
            guard let i = all.firstIndex(where: { $0["contact_id"]?.int == c.id }), let old = Contact(all[i]) else { throw FileProblem("That contact is no longer there.") }
            c.createdAt = old.createdAt
            c.imageFilename = old.imageFilename
            all[i] = row(c)
        }
        try write(all, to: ResourceStore.contactsFile)
        return c
    }

    public func moveContacts(_ ids: [Int], to folder: Int?) throws {
        if let folder { try folderMustBeThere(.contacts, folder) }
        var all = try rows(ResourceStore.contactsFile)
        for i in all.indices {
            guard let id = all[i]["contact_id"]?.int, ids.contains(id), var c = Contact(all[i]) else { continue }
            c.folderID = folder
            all[i] = row(c)
        }
        try write(all, to: ResourceStore.contactsFile)
    }

    /// Removes a contact; its photo goes to the Trash.
    public func deleteContact(id: Int) throws {
        let all = try rows(ResourceStore.contactsFile)
        guard all.contains(where: { $0["contact_id"]?.int == id }) else { return }
        try discard(folder: url("Contacts/\(id)"))
        try write(all.filter { $0["contact_id"]?.int != id }, to: ResourceStore.contactsFile)
    }

    public func contactPhoto(_ c: Contact) -> URL? {
        guard let name = c.imageFilename else { return nil }
        let at = url("Contacts/\(c.id)/\(name)")
        return FileManager.default.fileExists(atPath: at.path) ? at : nil
    }

    /// Gives a contact a photo (the one it had goes to the Trash), or takes its photo away (`source` nil).
    /// Saves a contact together with a change of photo. The photo is looked at BEFORE anything is written: a
    /// picture the Mac can't read used to stop the save half way, with the new contact already added and the
    /// sheet still open as if it had not been, so that Add a second time made a second one.
    @discardableResult
    public func saveContact(_ input: Contact, photo: URL?, removePhoto: Bool = false) throws -> Contact {
        if let photo, !ResourceStore.isReadablePicture(photo) {
            throw FileProblem("\"\(photo.lastPathComponent)\" is not a picture this Mac can read, so nothing was saved. Choose another picture, or take the photo off and save without one.")
        }
        let saved = try saveContact(input)
        if let photo { try setContactPhoto(id: saved.id, from: photo) } else if removePhoto { try setContactPhoto(id: saved.id, from: nil) }
        return saved
    }

    public func setContactPhoto(id: Int, from source: URL?) throws {
        var all = try rows(ResourceStore.contactsFile)
        guard let i = all.firstIndex(where: { $0["contact_id"]?.int == id }), var c = Contact(all[i]) else { throw FileProblem("That contact is no longer there.") }
        if let source, !ResourceStore.isReadablePicture(source) { throw FileProblem("\"\(source.lastPathComponent)\" is not a picture this Mac can read.") }
        if let old = contactPhoto(c) { try trash(old) }
        c.imageFilename = try source.map { try copyIn($0, to: url("Contacts/\(id)")).name }
        c.updatedAt = Clock.stamp()
        all[i] = row(c)
        try write(all, to: ResourceStore.contactsFile)
    }

    /// The list as a .csv.
    public func contactsCSV(_ list: [Contact]) -> Data {
        let folders = (try? self.folders(.contacts)) ?? [], categories = (try? self.categories(.contacts)) ?? []
        return CSV.data(header: ["name", "business", "category", "folder", "phone", "email", "address", "website", "social", "notes"], rows: list.map { c in
            [c.name, c.businessName ?? "", categories.first { $0.id == c.categoryID }?.name ?? "", FolderTree.path(of: c.folderID, in: folders), c.phone ?? "", c.email ?? "", c.address ?? "",
             c.websiteURL ?? "", c.socialURL ?? "", c.notes ?? ""]
        })
    }
}

// MARK: Products / Services

public struct CatalogItem: Identifiable, Equatable {
    public var id: Int
    /// "product" or "service"
    public var kind: String
    public var name: String
    public var sku: String?
    public var priceCents: Int?
    public var description: String?
    public var productURL: String?
    /// "active", "discontinued" or "draft"
    public var status: String
    public var createdDate: String?
    public var notes: String?
    public var createdAt: String
    public var updatedAt: String

    public static let kinds = ["product", "service"], statuses = ["active", "draft", "discontinued"]

    public init(id: Int = 0, kind: String = "product", name: String = "") {
        self.id = id
        self.kind = kind
        self.name = name
        status = "active"
        createdAt = ""
        updatedAt = ""
    }

    init?(_ row: JSONObject) {
        guard let id = row["item_id"]?.int else { return nil }
        self.id = id
        kind = row["kind"]?.string ?? "product"
        name = row["name"]?.string ?? ""
        sku = row["sku"]?.string
        priceCents = Cents.from(row["price"]) ?? row["price_cents"]?.int
        description = row["description"]?.string
        productURL = row["product_url"]?.string
        status = row["status"]?.string ?? "active"
        createdDate = row["created_date"]?.string
        notes = row["notes"]?.string
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    var row: JSONObject {
        JSONObject([
            ("item_id", .int(id)), ("kind", .string(kind)), ("name", .string(name)), ("sku", .optional(sku)), ("price", priceCents.map { Cents.json($0) } ?? .null),
            ("description", .optional(description)), ("product_url", .optional(productURL)), ("status", .string(status)), ("created_date", .optional(createdDate)),
            ("notes", .optional(notes)), ("created_at", .string(createdAt)), ("updated_at", .string(updatedAt)),
        ])
    }
}

extension ResourceStore {
    public static let catalogFile = "Products_Services/products_services.json"

    /// The catalog, by name.
    public func catalog() throws -> [CatalogItem] {
        try rows(ResourceStore.catalogFile).compactMap { CatalogItem($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Adds an item (`id` 0) or saves a changed one.
    @discardableResult
    public func saveCatalogItem(_ input: CatalogItem) throws -> CatalogItem {
        var item = input
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.name.isEmpty { throw FileProblem("Give it a name.") }
        guard CatalogItem.kinds.contains(item.kind) else { throw FileProblem("It has to be a product or a service.") }
        guard CatalogItem.statuses.contains(item.status) else { throw FileProblem("\"\(item.status)\" is not a state it can have.") }
        if let price = item.priceCents, price < 0 { throw FileProblem("The price can't be below zero.") }
        item.createdDate = try optionalDay(item.createdDate, called: "date")
        item.sku = tidy(item.sku); item.description = tidy(item.description); item.productURL = tidy(item.productURL); item.notes = tidy(item.notes)
        var all = try rows(ResourceStore.catalogFile)
        let stamp = Clock.stamp()
        item.updatedAt = stamp
        if item.id == 0 {
            item.id = try newID("products_services", among: all, key: "item_id")
            item.createdAt = stamp
            all.append(item.row)
        } else {
            guard let i = all.firstIndex(where: { $0["item_id"]?.int == item.id }) else { throw FileProblem("That item is no longer there.") }
            item.createdAt = CatalogItem(all[i])?.createdAt ?? stamp
            all[i] = item.row.over(all[i])
        }
        try write(all, to: ResourceStore.catalogFile)
        return item
    }

    /// Removes an item; its files go to the Trash.
    public func deleteCatalogItem(id: Int) throws {
        let all = try rows(ResourceStore.catalogFile)
        guard all.contains(where: { $0["item_id"]?.int == id }) else { return }
        try discard(folder: url("Products_Services/\(id)"))
        try write(all.filter { $0["item_id"]?.int != id }, to: ResourceStore.catalogFile)
    }

    private func catalogFolder(_ id: Int) -> URL { url("Products_Services/\(id)/attachments") }
    public func catalogFiles(_ id: Int) -> [Receipt] { filesIn(catalogFolder(id)) }
    @discardableResult
    public func addCatalogFile(_ id: Int, from source: URL) throws -> Receipt { try copyIn(source, to: catalogFolder(id)) }
    public func catalogFileCounts(_ ids: [Int]) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for id in ids { let n = catalogFiles(id).count; if n > 0 { out[id] = n } }
        return out
    }

    /// The catalog as a .csv: kind, name, sku, price, status, created, url, description, notes.
    public func catalogCSV(_ list: [CatalogItem]) -> Data {
        CSV.data(header: ["kind", "name", "sku", "price", "status", "created", "url", "description", "notes"], rows: list.map {
            [$0.kind, $0.name, $0.sku ?? "", $0.priceCents.map { Cents.plain($0) } ?? "", $0.status, $0.createdDate ?? "", $0.productURL ?? "", $0.description ?? "", $0.notes ?? ""]
        })
    }
}

// MARK: Bookmarks

/// A bookmark or a folder of them. The file is the tree itself, as the web version wrote it.
public struct BookmarkNode: Identifiable, Equatable {
    public var id: Int
    public var parentID: Int?
    public var isFolder: Bool
    public var title: String
    public var url: String?
    public var notes: String?
    public var sortOrder: Int
    public var children: [BookmarkNode]

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.int else { return nil }
        self.id = id
        parentID = json["parentId"]?.int
        isFolder = json["kind"]?.string == "folder"
        title = json["title"]?.string ?? ""
        url = json["url"]?.string
        notes = json["notes"]?.string
        sortOrder = json["sortOrder"]?.int ?? 0
        children = (json["children"]?.array ?? []).compactMap { BookmarkNode($0) }
    }

    var json: JSONValue {
        .object([("id", .int(id)), ("parentId", parentID.map { .int($0) } ?? .null), ("kind", .string(isFolder ? "folder" : "entry")), ("title", .string(title)), ("url", .optional(url)),
                 ("notes", .optional(notes)), ("sortOrder", .int(sortOrder)), ("children", .array(children.map(\.json)))])
    }

    /// How many bookmarks (not folders) are in it, at any depth.
    public var entryCount: Int { isFolder ? children.reduce(0) { $0 + $1.entryCount } : 1 }
}

public enum Bookmarks {
    /// Every node of a tree in one list.
    public static func flat(_ nodes: [BookmarkNode]) -> [BookmarkNode] { nodes.flatMap { [$0] + flat($0.children) } }

    /// The folders as they are offered in a menu: each after its parent, with how deep it sits.
    public static func folders(_ nodes: [BookmarkNode], depth: Int = 0) -> [(node: BookmarkNode, depth: Int)] {
        nodes.filter(\.isFolder).flatMap { [(node: $0, depth: depth)] + folders($0.children, depth: depth + 1) }
    }

    /// "example.com" for "https://www.example.com/page".
    public static func host(_ url: String?) -> String {
        guard let url, let host = URL(string: url)?.host else { return url ?? "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// A typed address with "https://" put in front when it has no scheme; nil when it is not an address.
    public static func address(_ typed: String?) -> String? {
        let t = typed?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if t.isEmpty { return nil }
        let full = t.contains("://") || t.hasPrefix("mailto:") ? t : "https://\(t)"
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto", "ftp"].contains(scheme) else { return nil }
        return full
    }

    /// A file written flat (every folder and bookmark at the top, each naming the one it sits in) is put together
    /// as a tree. The import script writes bookmarks that way; a file that is already a tree is left as it is.
    static func nested(_ top: [BookmarkNode]) -> [BookmarkNode] {
        guard top.contains(where: { $0.parentID != nil }) else { return top }
        let ids = Set(top.map(\.id))
        func parent(of n: BookmarkNode) -> Int? { n.parentID.flatMap { ids.contains($0) && $0 != n.id ? $0 : nil } }
        var inside: [Int: [BookmarkNode]] = [:]
        for n in top { if let p = parent(of: n) { inside[p, default: []].append(n) } }
        func build(_ n: BookmarkNode, _ depth: Int) -> BookmarkNode {
            var node = n
            if depth < 60 { node.children = n.children + (inside[n.id] ?? []).map { build($0, depth + 1) } }
            return node
        }
        return top.filter { parent(of: $0) == nil }.map { build($0, 0) }
    }

    static func tidy(_ nodes: [BookmarkNode], parent: Int?) -> [BookmarkNode] {
        nodes.sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.title.localizedStandardCompare($1.title) == .orderedAscending }.enumerated().map { i, n in
            var node = n
            node.parentID = parent
            node.sortOrder = i
            node.children = tidy(n.children, parent: n.id)
            return node
        }
    }

    static func change(_ nodes: inout [BookmarkNode], id: Int, _ work: (inout BookmarkNode) -> Void) -> Bool {
        for i in nodes.indices {
            if nodes[i].id == id { work(&nodes[i]); return true }
            if change(&nodes[i].children, id: id, work) { return true }
        }
        return false
    }

    static func take(_ nodes: inout [BookmarkNode], id: Int) -> BookmarkNode? {
        if let i = nodes.firstIndex(where: { $0.id == id }) { return nodes.remove(at: i) }
        for i in nodes.indices { if let found = take(&nodes[i].children, id: id) { return found } }
        return nil
    }
}

extension ResourceStore {
    public static let bookmarksFile = "Bookmarks/bookmarks.json"

    /// The tree, each level in its order.
    public func bookmarks() throws -> [BookmarkNode] {
        let at = url(ResourceStore.bookmarksFile)
        guard FileManager.default.fileExists(atPath: at.path) else { return [] }
        guard let bytes = try? Data(contentsOf: at) else { throw FileProblem("The bookmarks of \"\(resource.name)\" can't be read.") }
        let json: JSONValue
        do { json = try JSON.parse(bytes) } catch { throw FileProblem("The bookmarks file of \"\(resource.name)\" is damaged, so it was left as it is. \(error)") }
        guard let list = json.array else { throw FileProblem("The bookmarks file of \"\(resource.name)\" is not a list, so it was left as it is.") }
        return Bookmarks.tidy(Bookmarks.nested(list.compactMap { BookmarkNode($0) }), parent: nil)
    }

    private func writeBookmarks(_ tree: [BookmarkNode]) throws {
        try put(JSON.data(.array(Bookmarks.tidy(tree, parent: nil).map(\.json))), to: url(ResourceStore.bookmarksFile), mode: 0o600)
    }

    private func checkedBookmark(title: String, url: String?, isFolder: Bool) throws -> (title: String, url: String?) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { throw FileProblem(isFolder ? "Give the folder a name." : "Give the bookmark a title.") }
        if isFolder { return (t, nil) }
        guard let address = Bookmarks.address(url) else { throw FileProblem("Type the web address, like example.com or https://example.com/page.") }
        return (t, address)
    }

    /// Adds a bookmark or a folder at the end of a folder (`parent` nil: at the top).
    @discardableResult
    public func addBookmark(parent: Int?, isFolder: Bool, title: String, url: String? = nil, notes: String? = nil) throws -> BookmarkNode {
        let ok = try checkedBookmark(title: title, url: url, isFolder: isFolder)
        var tree = try bookmarks()
        let flat = Bookmarks.flat(tree)
        if let parent, !flat.contains(where: { $0.id == parent && $0.isFolder }) { throw FileProblem("That folder is no longer there.") }
        let id = try newID("bookmarks", among: flat.map { JSONObject([("id", .int($0.id))]) }, key: "id")
        var node = BookmarkNode(.object([("id", .int(id))]))!
        node.parentID = parent
        node.isFolder = isFolder
        node.title = ok.title
        node.url = ok.url
        node.notes = tidy(notes)
        node.sortOrder = Int.max / 2
        if let parent { _ = Bookmarks.change(&tree, id: parent) { $0.children.append(node) } } else { tree.append(node) }
        try writeBookmarks(tree)
        return node
    }

    /// Changes a bookmark or folder; `parent` moves it (a folder can't go inside itself).
    public func updateBookmark(id: Int, title: String, url: String?, notes: String?, parent: Int??) throws {
        var tree = try bookmarks()
        guard let old = Bookmarks.flat(tree).first(where: { $0.id == id }) else { throw FileProblem("That bookmark is no longer there.") }
        let ok = try checkedBookmark(title: title, url: url, isFolder: old.isFolder)
        _ = Bookmarks.change(&tree, id: id) { $0.title = ok.title; $0.url = ok.url; $0.notes = self.tidy(notes) }
        if let parent, parent != old.parentID {
            if let to = parent {
                if to == id || Bookmarks.flat(old.children).contains(where: { $0.id == to }) { throw FileProblem("A folder can't be moved into itself.") }
                guard Bookmarks.flat(tree).contains(where: { $0.id == to && $0.isFolder }) else { throw FileProblem("That folder is no longer there.") }
            }
            guard var moved = Bookmarks.take(&tree, id: id) else { return }
            moved.sortOrder = Int.max / 2
            if let to = parent { _ = Bookmarks.change(&tree, id: to) { $0.children.append(moved) } } else { tree.append(moved) }
        }
        try writeBookmarks(tree)
    }

    /// Moves a bookmark or folder one place up (-1) or down (+1) among the others in its folder.
    public func moveBookmark(id: Int, by step: Int) throws {
        var tree = try bookmarks()
        func shift(_ nodes: inout [BookmarkNode]) -> Bool {
            if let i = nodes.firstIndex(where: { $0.id == id }) {
                let j = i + step
                if nodes.indices.contains(j) { nodes.swapAt(i, j); for k in nodes.indices { nodes[k].sortOrder = k } }
                return true
            }
            for i in nodes.indices { if shift(&nodes[i].children) { return true } }
            return false
        }
        if shift(&tree) { try writeBookmarks(tree) }
    }

    /// Removes a bookmark, or a folder with everything in it.
    public func deleteBookmark(id: Int) throws {
        var tree = try bookmarks()
        if Bookmarks.take(&tree, id: id) != nil { try writeBookmarks(tree) }
    }
}

// MARK: Logins & Secrets

/// A login: what it is for, where, and the secret itself in plain words (a password, a PIN, recovery codes).
public struct Login: Identifiable, Equatable {
    public var id: Int
    public var description: String
    public var url: String?
    public var secret: String?
    public var folderID: Int?
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["login_id"]?.int else { return nil }
        self.id = id
        description = row["description"]?.string ?? ""
        url = row["url"]?.string
        secret = row["secret"]?.string
        folderID = row["folder_id"]?.int
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }

    /// The first line of what it is for: its name in the list.
    public var title: String { Invoice.firstLine(description) }
}

extension ResourceStore {
    public static let loginsFile = "login_data.json"

    /// Every login, by what it is for.
    public func logins() throws -> [Login] {
        try rows(ResourceStore.loginsFile).compactMap { Login($0) }.sorted { $0.description.localizedStandardCompare($1.description) == .orderedAscending }
    }

    private func row(_ l: Login) -> JSONObject {
        let folder = l.folderID.flatMap { id in (try? folders(.logins))?.first { $0.id == id }?.name }
        return JSONObject([("login_id", .int(l.id)), ("description", .string(l.description)), ("url", .optional(l.url)), ("secret", .optional(l.secret)),
                           ("folder_id", l.folderID.map { .int($0) } ?? .null), ("folder_name", .optional(folder)), ("created_at", .string(l.createdAt)), ("updated_at", .string(l.updatedAt))])
    }

    /// Adds a login (`id` nil) or changes one. The secret is kept exactly as typed, line breaks and all.
    @discardableResult
    public func saveLogin(id: Int?, description: String, url: String?, secret: String?, folder: Int?) throws -> Login {
        let words = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty { throw FileProblem("Say what the login is for.") }
        var all = try rows(ResourceStore.loginsFile)
        let stamp = Clock.stamp()
        var login = Login(JSONObject([("login_id", .int(id ?? 0))]))!
        if let id {
            guard let i = all.firstIndex(where: { $0["login_id"]?.int == id }), let old = Login(all[i]) else { throw FileProblem("That login is no longer there.") }
            if let folder, folder != old.folderID { try folderMustBeThere(.logins, folder) }
            login = old
            all.remove(at: i)
        } else {
            if let folder { try folderMustBeThere(.logins, folder) }
            login.id = try newID("logins", among: all, key: "login_id")
            login.createdAt = stamp
        }
        login.description = words
        login.url = tidy(url)
        login.secret = (secret ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : secret
        login.folderID = folder
        login.updatedAt = stamp
        all.append(row(login))
        try write(all, to: ResourceStore.loginsFile)
        return login
    }

    public func moveLogins(_ ids: [Int], to folder: Int?) throws {
        if let folder { try folderMustBeThere(.logins, folder) }
        var all = try rows(ResourceStore.loginsFile)
        for i in all.indices {
            guard let id = all[i]["login_id"]?.int, ids.contains(id), var l = Login(all[i]) else { continue }
            l.folderID = folder
            all[i] = row(l)
        }
        try write(all, to: ResourceStore.loginsFile)
    }

    public func deleteLogin(id: Int) throws {
        let all = try rows(ResourceStore.loginsFile)
        guard all.contains(where: { $0["login_id"]?.int == id }) else { return }
        try write(all.filter { $0["login_id"]?.int != id }, to: ResourceStore.loginsFile)
    }
}
