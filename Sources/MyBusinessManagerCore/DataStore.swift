// The data folder: one folder that holds everything. At its top are resources.json (the list of resources),
// settings.json, README.txt and images/ (the pictures behind the window); beside them is one folder per resource,
// named after it. There is no database: these files are the only copy.
import Foundation

public final class DataStore {
    public static let resourcesFile = "resources.json"
    public static let settingsFile = "settings.json"
    public static let readmeFile = "README.txt"
    public static let imagesFolder = "images"

    /// The folders every resource starts with (the same ones the web version made). Deeper folders (a year, a
    /// category, one per picture) are made when something is first saved there.
    public static let resourceFolders = [
        "BusinessInfo", "BusinessInfo/Logos", "BusinessInfo/Brand", "BusinessInfo/Resumes", "Bookmarks", "Documents",
        "Notes", "Invoices", "Bills", "Mileage", "Reports", "Financials", "Products_Services", "Contacts",
        "Meeting_Minutes", "Lists", "Images",
    ]

    public let root: URL
    /// How a deleted resource's folder leaves the data folder: to the Trash, so nothing is ever deleted for good.
    /// (Tests put their own mover here, so a test never fills the real Trash.)
    public var moveToTrash: (URL) throws -> Void = { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    /// What the person did to the records of this data folder, step by step, so that it can be undone (Undo.swift).
    public let journal = UndoJournal()
    /// Earlier versions of notes and records and what was deleted lately (History.swift). Each resource's is
    /// kept in its own folder, in `History/`.
    public let history = History()

    public init(root: URL) { self.root = root.standardizedFileURL }

    // MARK: what a folder is

    public enum Kind: Equatable {
        /// There is no such folder yet.
        case missing
        /// A folder with nothing in it.
        case empty
        /// A data folder of this app.
        case dataStore
        /// A folder the web version wrote (its data_store, or its whole program folder).
        case webVersion
        /// A folder with other things in it.
        case other
    }

    public static func kind(of url: URL) -> Kind {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder) else { return .missing }
        guard isFolder.boolValue else { return .other }
        if fm.fileExists(atPath: url.appendingPathComponent(resourcesFile).path) { return .dataStore }
        let names = ((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0 != ".DS_Store" && $0 != ".localized" }
        if names.isEmpty { return .empty }
        if fm.fileExists(atPath: url.appendingPathComponent("mbm.db").path) || fm.fileExists(atPath: url.appendingPathComponent("config.json").path) { return .webVersion }
        if let readme = try? String(contentsOf: url.appendingPathComponent(readmeFile), encoding: .utf8), readme.hasPrefix("my_business_manager") { return .webVersion }
        return .other
    }

    /// The data folder a folder is inside of, if any: the nearest folder above it that holds a resources.json.
    public static func dataFolder(above url: URL) -> URL? {
        var at = url.standardizedFileURL.deletingLastPathComponent()
        while at.path.count > 1 {
            if FileManager.default.fileExists(atPath: at.appendingPathComponent(resourcesFile).path) { return at }
            let up = at.deletingLastPathComponent()
            if up.path == at.path { break }
            at = up
        }
        return nil
    }

    /// Why a folder can't be the data folder, in words for the person; nil when it can.
    public static func problem(with url: URL) -> String? {
        switch kind(of: url) {
        case .missing, .empty:
            // A new data folder is never started inside another one (inside a resource's own folders, say, some
            // of which are kept empty): it would be carried along by that resource's backup, and deleting that
            // resource would move the data folder in use to the Trash.
            if let outer = dataFolder(above: url) {
                return "That folder is inside a My Business Manager data folder (\(outer.path)). A data folder can't be kept inside another one: choose a folder somewhere else."
            }
            return nil
        case .dataStore: return nil
        case .webVersion:
            return "That folder belongs to the web version of My Business Manager. Its data has to be brought over once with the import script; choose an empty folder for now."
        case .other:
            return "That folder already has other things in it. Choose an empty folder, or a folder that already holds My Business Manager data."
        }
    }

    /// Opens a data folder, making it first when the folder is missing or empty. `wallpaper` is the app's own
    /// picture, copied into images/ the first time.
    public static func open(_ url: URL, wallpaper: URL? = nil) throws -> DataStore {
        if let problem = problem(with: url) { throw FileProblem(problem) }
        let store = DataStore(root: url)
        try store.prepare(wallpaper: wallpaper)
        return store
    }

    func prepare(wallpaper: URL?) throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try fm.createDirectory(at: imagesURL, withIntermediateDirectories: true)
        } catch {
            throw FileProblem("Could not make the data folder at \(root.path): \(error.localizedDescription)")
        }
        try AtomicFile.writeIfMissing(Data(Guides.dataFolder.utf8), to: root.appendingPathComponent(DataStore.readmeFile))
        if let wallpaper, !fm.fileExists(atPath: imagesURL.appendingPathComponent(AppSettings.builtInWallpaper).path) {
            try? fm.copyItem(at: wallpaper, to: imagesURL.appendingPathComponent(AppSettings.builtInWallpaper))
        }
        if !fm.fileExists(atPath: settingsURL.path) { try saveSettings(AppSettings()) }
        if !fm.fileExists(atPath: resourcesURL.path) { try write([]) }
    }

    // MARK: places

    public var resourcesURL: URL { root.appendingPathComponent(DataStore.resourcesFile) }
    public var settingsURL: URL { root.appendingPathComponent(DataStore.settingsFile) }
    public var imagesURL: URL { root.appendingPathComponent(DataStore.imagesFolder, isDirectory: true) }
    public func folder(of resource: Resource) -> URL { root.appendingPathComponent(resource.dirName, isDirectory: true) }
    public func image(named name: String) -> URL? {
        AppSettings.isPlainFileName(name) ? imagesURL.appendingPathComponent(name) : nil
    }

    // MARK: settings

    public func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL), let json = try? JSON.parse(data) else { return AppSettings() }
        return AppSettings(json: json)
    }

    /// Why the settings file can't be used (it is there, but is not what the app wrote); nil when it is fine or
    /// not there yet.
    public func settingsProblem() -> String? {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return nil }
        guard let data = try? Data(contentsOf: settingsURL) else { return "settings.json in your data folder can't be opened." }
        return (try? JSON.parse(data))?.object == nil ? "settings.json in your data folder can't be read (it is damaged)." : nil
    }

    public static let damagedSettings = "settings.damaged.json"

    public func saveSettings(_ settings: AppSettings) throws {
        // A file that can't be read was shown as the app's own settings; saving over it would lose what it held
        // for good (the assistant's address and model, where the vault is, anything else in it). It is kept
        // beside the new one first.
        if settingsProblem() != nil {
            let keep = root.appendingPathComponent(DataStore.damagedSettings)
            try? FileManager.default.removeItem(at: keep)
            try FileManager.default.copyItem(at: settingsURL, to: keep)
        }
        try AtomicFile.write(JSON.data(settings.json), to: settingsURL)
    }

    /// Copies a picture the person chose into images/ and gives back the name it has there.
    public func addImage(from source: URL) throws -> String {
        let name = try Naming.freeName(in: imagesURL, for: "app-" + source.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: imagesURL.appendingPathComponent(name))
        } catch {
            throw FileProblem("Could not copy the picture: \(error.localizedDescription)")
        }
        return name
    }

    // MARK: resources

    /// Every resource in the list, archived ones too, in the order of the file.
    public func loadResources() throws -> [Resource] {
        let data: Data
        do { data = try Data(contentsOf: resourcesURL) } catch {
            throw FileProblem("The list of resources (\(DataStore.resourcesFile)) can't be read: \(error.localizedDescription)")
        }
        let json: JSONValue
        do { json = try JSON.parse(data) } catch {
            throw FileProblem("The list of resources (\(DataStore.resourcesFile)) is damaged. \(error)")
        }
        guard let rows = json.array else { throw FileProblem("The list of resources (\(DataStore.resourcesFile)) is not a list.") }
        return rows.compactMap { Resource(json: $0) }
    }

    /// The lines of the list as they are in the file, the ones the app can't read too.
    private func resourceLines() throws -> [JSONValue] {
        guard FileManager.default.fileExists(atPath: resourcesURL.path) else { return [] }
        let data = try Data(contentsOf: resourcesURL)
        guard let rows = try JSON.parse(data).array else { throw FileProblem("The list of resources (\(DataStore.resourcesFile)) is not a list.") }
        return rows
    }

    /// How many lines of the list the app can't read (no number, no name, no folder name, or a folder name that
    /// is not one plain name). Their resources are not shown; the lines themselves are kept as they are.
    public func unreadableResourceLines() -> Int {
        ((try? resourceLines()) ?? []).filter { Resource(json: $0) == nil }.count
    }

    /// Writes the list. What the file holds beyond what the app knows is kept: a key of a line the app does
    /// not use, and a whole line it can't read (a number written as text after a hand edit, say). Written from
    /// the resources alone, such a line was gone at the next add, rename or delete, and its resource with it
    /// (the folder stayed, in no list).
    private func write(_ resources: [Resource]) throws {
        let old = try resourceLines()
        var left = Dictionary(resources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lines: [JSONValue] = []
        for line in old {
            guard let was = Resource(json: line) else { lines.append(line); continue }          // can't be read: untouched
            guard let now = left.removeValue(forKey: was.id) else { continue }                   // taken out of the list
            if let fresh = now.json.object, let before = line.object { lines.append(.object(fresh.over(before))) } else { lines.append(now.json) }
        }
        for resource in resources where left[resource.id] != nil { lines.append(resource.json) }
        try AtomicFile.write(JSON.data(.array(lines)), to: resourcesURL)
    }

    /// The number for a new resource: one more than the highest in the list, counting the lines the app can't
    /// read as well (a number written as text is still a number that is taken).
    private func nextResourceID(_ all: [Resource]) -> Int {
        let hidden = ((try? resourceLines()) ?? []).compactMap { line -> Int? in
            line["business_id"]?.int ?? line["business_id"]?.string.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        }
        return ((all.map(\.id) + hidden).max() ?? 0) + 1
    }

    /// Brings an archived resource back into the list of those shown. (The Mac app never archives; a resource
    /// can only be marked so by a data folder that came from elsewhere. It was then shown nowhere, with its
    /// name still taken.)
    public func unarchiveResource(id: Int) throws {
        var all = try loadResources()
        guard let i = all.firstIndex(where: { $0.id == id }) else { throw FileProblem("That resource is no longer in the list.") }
        all[i].archivedAt = nil
        try write(all)
        try? makeFolders(for: all[i])
        makeVaultFolder(for: all[i])
    }

    /// Why a name can't be given to a resource, in words for the person; nil when it can. `id` is the resource
    /// being renamed (nil for a new one), so its own name and folder don't count against it.
    public func nameProblem(_ displayName: String, for id: Int? = nil) -> String? {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Type a name." }
        if name.count > 200 { return "That name is too long (200 characters at most)." }
        let dirName: String
        do { dirName = try Naming.fileOrFolderName(name) } catch { return "\(error)" }
        // the name is also its folder's name, and a folder's name has room for 255 bytes: letters with accents,
        // other scripts and emoji take two to four each (about 80 Chinese characters fill it)
        if dirName.utf8.count > 255 { return "That name is too long for a folder's name on the Mac. Shorten it." }
        // the top of the data folder also holds the app's own files; a resource can't take their names (the Mac
        // treats upper and lower case as the same name)
        let taken = [DataStore.imagesFolder, DataStore.readmeFile, DataStore.resourcesFile, DataStore.settingsFile, AISettings.defaultVaultFolder].map { $0.lowercased() }
        if taken.contains(dirName.lowercased()) || dirName.hasPrefix(".") { return "\"\(name)\" is kept for the app's own files. Choose another name." }
        guard let all = try? loadResources() else { return "The list of resources can't be read." }
        let others = all.filter { $0.id != id }
        if others.contains(where: { $0.name.lowercased() == name.lowercased() }) { return "There is already a resource named \"\(name)\"." }
        if others.contains(where: { $0.dirName.lowercased() == dirName.lowercased() }) {
            return "Another resource already uses the folder \"\(dirName)\". Choose a different name."
        }
        // something in the data folder that is not in the list is never taken over (its own folder, spelled with
        // other capitals, is not "something else")
        let own = all.first { $0.id == id }?.dirName.lowercased()
        if own != dirName.lowercased(), FileManager.default.fileExists(atPath: root.appendingPathComponent(dirName).path) {
            return "The data folder already has something named \"\(dirName)\" that is not in the list of resources. Move it away or choose a different name."
        }
        return nil
    }

    /// Makes a resource: its line in the list, then its folder with the starting folders and a guide.
    @discardableResult
    public func createResource(name displayName: String, type: ResourceType) throws -> Resource {
        if let problem = nameProblem(displayName) { throw FileProblem(problem) }
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let dirName = try Naming.fileOrFolderName(name)
        var all = try loadResources()
        let destination = root.appendingPathComponent(dirName, isDirectory: true)
        var slug = Naming.slug(name, fallback: "resource")
        let number = nextResourceID(all)
        if all.contains(where: { $0.slug == slug }) { slug += "-\(number)" }
        let resource = Resource(id: number, name: name, type: type, dirName: dirName, slug: slug, createdAt: Clock.stamp())
        do {
            try makeFolders(for: resource)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw FileProblem("Could not make the folder for \"\(name)\": \(error.localizedDescription)")
        }
        all.append(resource)
        do { try write(all) } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        // its own (empty) folder in the AI Vault, ready for files to be dropped in
        makeVaultFolder(for: resource)
        return resource
    }

    /// Makes whatever is missing of a resource's starting folders and its guide. Never changes what is there.
    public func makeFolders(for resource: Resource) throws {
        let fm = FileManager.default
        let top = folder(of: resource)
        try fm.createDirectory(at: top, withIntermediateDirectories: true)
        // the folder holds bank numbers, secrets and receipts in plain text: only this Mac's user may open it
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: top.path)
        for sub in DataStore.resourceFolders {
            try fm.createDirectory(at: top.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
        }
        try AtomicFile.writeIfMissing(Data(Guides.resource(named: resource.name).utf8), to: top.appendingPathComponent(DataStore.readmeFile))
    }

    // MARK: a resource's own settings

    public static let featuresFile = "feature_visibility.json"

    /// The pages turned off for a resource (Settings › Features): the keys of feature_visibility.json whose
    /// `enabled` is false. A page with no line in the file is on.
    public func disabledFeatures(of resource: Resource) -> Set<String> {
        guard let rows = (try? featureRows(of: resource)) ?? nil else { return [] }
        return Set(rows.filter { !$0.value }.keys)
    }

    /// Turns one page on or off for a resource and writes the file (sorted by key, as the web version wrote it).
    public func setFeature(_ key: String, enabled: Bool, for resource: Resource) throws {
        // a file that is there but can't be read is reported, never written over
        var rows = try featureRows(of: resource) ?? [:]
        rows[key] = enabled
        let json = JSONValue.array(rows.keys.sorted().map { .object([("feature_key", .string($0)), ("enabled", .bool(rows[$0] ?? true))]) })
        try AtomicFile.write(JSON.data(json), to: folder(of: resource).appendingPathComponent(DataStore.featuresFile), mode: 0o600)
    }

    /// nil when there is no file yet.
    private func featureRows(of resource: Resource) throws -> [String: Bool]? {
        let url = folder(of: resource).appendingPathComponent(DataStore.featuresFile)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url), let rows = (try? JSON.parse(data))?.array else {
            throw FileProblem("\(DataStore.featuresFile) in the folder of \"\(resource.name)\" can't be read, so it was left as it is.")
        }
        var out: [String: Bool] = [:]
        for row in rows {
            guard let key = row["feature_key"]?.string else { continue }
            // the web version's database wrote 1 and 0; its files wrote true and false
            out[key] = row["enabled"]?.bool ?? ((row["enabled"]?.int ?? 1) != 0)
        }
        return out
    }

    /// Renames a resource: the name shown, and its folder to match (Matt, December 2026). Nothing inside the
    /// folder is touched, so whatever is kept there comes along. If the list can't be saved, the folder is moved back.
    public func renameResource(id: Int, to newName: String) throws {
        if let problem = nameProblem(newName, for: id) { throw FileProblem(problem) }
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        var all = try loadResources()
        guard let i = all.firstIndex(where: { $0.id == id }) else { throw FileProblem("That resource is no longer in the list.") }
        let before = all[i]
        let dirName = try Naming.fileOrFolderName(name)
        all[i].name = name
        all[i].dirName = dirName
        var slug = Naming.slug(name, fallback: "resource")
        if all.contains(where: { $0.id != id && $0.slug == slug }) { slug += "-\(id)" }
        all[i].slug = slug
        let from = folder(of: before), to = folder(of: all[i])
        let fm = FileManager.default
        let moves = before.dirName != dirName
        if moves, fm.fileExists(atPath: from.path) {
            do {
                if before.dirName.lowercased() == dirName.lowercased() {
                    // only the capitals change: the Mac sees one name, so go by way of another
                    let between = root.appendingPathComponent(".renaming-\(ProcessInfo.processInfo.processIdentifier)-\(id)", isDirectory: true)
                    try fm.moveItem(at: from, to: between)
                    try fm.moveItem(at: between, to: to)
                } else {
                    try fm.moveItem(at: from, to: to)
                }
            } catch {
                throw FileProblem("Could not rename the folder \"\(before.dirName)\" to \"\(dirName)\": \(error.localizedDescription)")
            }
        }
        do { try write(all) } catch {
            if moves, fm.fileExists(atPath: to.path) { try? fm.moveItem(at: to, to: from) }
            throw error
        }
        try? makeFolders(for: all[i])
        // its folder in the AI Vault follows the new name, when there is one and nothing is in the way
        if moves {
            let vault = vaultRoot()
            let was = vault.appendingPathComponent(before.dirName, isDirectory: true), now = vault.appendingPathComponent(dirName, isDirectory: true)
            // (only a folder that may be a vault is moved, and only to one: with the data folder's parent as
            // the vault and a resource named like the data folder, "its vault folder" was the data folder
            // itself, and renaming the resource moved it away under the running app)
            if DataStore.mayBeResourceVault(was, dataFolder: root), DataStore.mayBeResourceVault(now, dataFolder: root), fm.fileExists(atPath: was.path) {
                if before.dirName.lowercased() == dirName.lowercased() {
                    let between = vault.appendingPathComponent(".renaming-\(ProcessInfo.processInfo.processIdentifier)-\(id)", isDirectory: true)
                    if (try? fm.moveItem(at: was, to: between)) != nil { try? fm.moveItem(at: between, to: now) }
                } else if !fm.fileExists(atPath: now.path) {
                    try? fm.moveItem(at: was, to: now)
                }
            }
            // (and when it had none, it gets one under the new name: the two names always match)
            makeVaultFolder(for: all[i])
        }
        // the guide inside names the resource: bring it along when the person has not written in it
        let guide = to.appendingPathComponent(DataStore.readmeFile)
        if let text = try? String(contentsOf: guide, encoding: .utf8), text == Guides.resource(named: before.name) {
            try? AtomicFile.write(Data(Guides.resource(named: name).utf8), to: guide)
        }
    }

    // MARK: the AI Vault

    /// The AI Vault: a folder of the person's own files that the assistant may read (and nothing else in the app
    /// shows). The one named in Settings, or "AI_Vault" inside the data folder. One folder per resource inside it.
    public func vaultRoot(_ settings: AppSettings? = nil) -> URL {
        let path = (settings ?? loadSettings()).ai.vaultPath
        if path.isEmpty { return root.appendingPathComponent(AISettings.defaultVaultFolder, isDirectory: true) }
        let full = (path as NSString).expandingTildeInPath
        let chosen = full.hasPrefix("/") ? URL(fileURLWithPath: full, isDirectory: true) : root.appendingPathComponent(full, isDirectory: true)
        return DataStore.mayBeVault(chosen, dataFolder: root) ? chosen : root.appendingPathComponent(AISettings.defaultVaultFolder, isDirectory: true)
    }

    /// Whether a folder may be the AI Vault. Any folder on the Mac may (Matt, December 26, 2026: "the AI Vault
    /// can be any directory on the computer", typically one outside the data folder), except the data folder
    /// itself: each resource's vault is the folder named like the resource inside the vault, so with the data
    /// folder as the vault that would be the resource's own folder, and the assistant could read its Logins &
    /// Secrets. (`Vault.never` keeps those two files out whatever the folder is.)
    public static func mayBeVault(_ folder: URL, dataFolder: URL) -> Bool {
        folder.resolvingSymlinksInPath().standardizedFileURL.path != dataFolder.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Whether a folder may be ONE RESOURCE's folder in the vault: not the data folder itself, and not a folder
    /// the data folder is inside. The vault may be any folder (Matt: "any directory on the computer"), also the
    /// data folder's parent; but with the parent as the vault, a resource named like the data folder would have
    /// the data folder itself as "its vault folder": every resource's records readable through it, and
    /// renaming that resource moved the data folder away under the running app.
    public static func mayBeResourceVault(_ folder: URL, dataFolder: URL) -> Bool {
        let chosen = folder.resolvingSymlinksInPath().standardizedFileURL.path, data = dataFolder.resolvingSymlinksInPath().standardizedFileURL.path
        return chosen != data && !data.hasPrefix(chosen + "/")
    }

    /// Makes a resource's own folder in the AI Vault when it is not there: an empty folder, named like the
    /// resource's folder in the data folder, for the person to put reference files into. Every resource has one
    /// (Matt, December 26, 2026: made when the resource is added, as the web version did, and renamed with it,
    /// so that the names always match). This is the APP keeping the folders in step; the assistant itself only
    /// ever reads the vault and can make nothing there. A vault kept somewhere else that is not there right now
    /// (a disk that is not plugged in, a folder that was moved) is not made up from nothing: only the vault
    /// inside the data folder is started when it is missing.
    @discardableResult
    public func makeVaultFolder(for resource: Resource, _ settings: AppSettings? = nil) -> Bool {
        let vault = vaultRoot(settings), fm = FileManager.default
        let ownDefault = vault.standardizedFileURL.path == root.appendingPathComponent(AISettings.defaultVaultFolder, isDirectory: true).standardizedFileURL.path
        var isFolder: ObjCBool = false
        guard ownDefault || (fm.fileExists(atPath: vault.path, isDirectory: &isFolder) && isFolder.boolValue) else { return false }
        // (through `vaultFolder(of:)`: never the data folder itself, even when the names would have it so)
        let folder = vaultFolder(of: resource, settings)
        if fm.fileExists(atPath: folder.path) { return true }
        return (try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil
    }

    /// The same for every resource: when a data folder is opened, and when another folder is chosen as the vault.
    public func makeVaultFolders(_ settings: AppSettings? = nil) {
        let s = settings ?? loadSettings()
        for resource in (try? loadResources()) ?? [] { makeVaultFolder(for: resource, s) }
    }

    /// A resource's own folder in the vault (named like its folder in the data folder, and renamed with it).
    /// Never the data folder itself, or a folder the data folder is inside (`mayBeResourceVault`): such a
    /// resource gets its folder in the app's own vault instead.
    public func vaultFolder(of resource: Resource, _ settings: AppSettings? = nil) -> URL {
        let wanted = vaultRoot(settings).appendingPathComponent(resource.dirName, isDirectory: true)
        if DataStore.mayBeResourceVault(wanted, dataFolder: root) { return wanted }
        return root.appendingPathComponent(AISettings.defaultVaultFolder, isDirectory: true).appendingPathComponent(resource.dirName, isDirectory: true)
    }

    /// Takes a resource out of the list and moves its folder to the Trash.
    public func deleteResource(id: Int) throws {
        var all = try loadResources()
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        let resource = all.remove(at: i)
        let top = folder(of: resource)
        if FileManager.default.fileExists(atPath: top.path) {
            do { try moveToTrash(top) } catch {
                throw FileProblem("Could not move the folder of \"\(resource.name)\" to the Trash: \(error.localizedDescription)")
            }
        }
        try write(all)
    }
}

/// The guides written into the data folder, for someone who opens it in the Finder.
enum Guides {
    static let dataFolder = """
    My Business Manager — data folder
    =================================

    This folder holds ALL the data of My Business Manager, as plain folders and
    files you can open in the Finder. There is no database: these files are the
    only copy, so back this folder up.

    AT THE TOP
    ----------

      README.txt        this guide
      resources.json    the list of your resources (businesses, projects and
                        personal workspaces)
      settings.json     the app's settings (look, reminders, AI)
      images/           the pictures shown behind the window
      <Resource_Name>/  one folder per resource, named after it with spaces
                        written as "_"

    INSIDE A RESOURCE
    -----------------

    Each resource's folder has its own README.txt that says what is where:
    BusinessInfo, Notes, Documents, Images, Financials, Contacts and so on.

    FILE NAMES
    ----------

    A file you add keeps its name; only spaces become "_":

        "My Logo.png"     ->  "My_Logo.png"
        "EIN Letter.pdf"  ->  "EIN_Letter.pdf"

    If the name is taken in that folder, "_1", "_2" … is added before the ending.

    CHANGING FILES BY HAND
    ----------------------

    The app reads these files when it opens and writes them when you save. Close
    the app before you change a file by hand, and keep a copy first: a file the
    app can't read is reported, never silently replaced.

    DELETING
    --------

    Deleting a resource in the app moves its folder to the Trash. Deleting a
    resource's folder here does not take it out of resources.json.

    """

    static func resource(named name: String) -> String {
        """
        \(name)
        \(String(repeating: "=", count: name.count))

        This folder holds everything about "\(name)" in My Business Manager.
        These files are the only copy of this data.

        Folders
        -------

          BusinessInfo/        One JSON file per Info section, plus Logos/, Resumes/
                               and Brand/.
          Notes/               Notes as plain text: <year>/<month>/<name>.md
          Meeting_Minutes/     One dated JSON file per meeting, plus folders.json.
          Documents/           Your documents, one folder per category.
          Images/              Your pictures, one folder per picture.
          Lists/               Checklists (lists.json, list_items.json).
          Contacts/            Contacts and their photos.
          Products_Services/   The catalog and each item's attached files.
          Invoices/, Bills/    Invoices, bills, payments, repeating templates and
                               attached files.
          Bookmarks/           bookmarks.json — saved websites in folders.
          Calendar/            Your own calendar events.
          AI/                  Saved conversations with the AI assistant.
          Notifications/       completions.json — reminders marked complete.
          Mileage/, Reports/   Kept empty. Mileage is in BusinessInfo/mileage.json;
                               reports are saved wherever you choose.
          Financials/
              budget.json      Budget lines.
              categories.json  Transaction categories.
              transactions.json
                               The ledger: every transaction, all years.
              <year>/transactions.csv
                               One year of it for a spreadsheet, written again
                               whenever that year changes: date, year, type,
                               category, counterparty, amount, notes, receipts_dir.
              <year>/receipts/<month>/<day>/<Counterparty>_<number>/
                               One folder per transaction, for its receipts.

        Files at this level
        -------------------

          login_data.json, login_folders.json
                               Logins & Secrets (plain text!).
          feature_visibility.json
                               What you turned off in Settings › Features.

        File names
        ----------

        A file you add keeps its name. Only spaces change, to underscores:
        "My Logo.png" -> "My_Logo.png".

        """
    }
}
