// The AI Vault: a folder of the person's own files (old minutes, reports, flyers) that the assistant may read and
// that no page of the app shows. One folder per resource inside the vault; nothing here ever writes into it
// except making that folder when it is missing.
import Foundation

public struct Vault {
    /// The resource's own folder in the vault.
    public let folder: URL
    /// Reads what only the app can (a PDF, an old Word file).
    public var extra: ((URL) -> String?)?

    static let skipped: Set<String> = ["node_modules"]
    static let mostListed = 2_000
    static let mostHits = 50
    static let biggestRead = 10 * 1024 * 1024
    static let around = 240

    public init(folder: URL, extra: ((URL) -> String?)? = nil) {
        self.folder = folder
        self.extra = extra
    }

    /// Makes the resource's folder in the vault when it is not there (and can be made). The APP makes these
    /// empty folders (when a resource is added or renamed, `DataStore.makeVaultFolder`; Settings › Show in
    /// Finder). Nothing the assistant does calls this: the files in the vault are the person's reference
    /// material, which the assistant reads and never changes (Matt, December 26, 2026: "the access to the AI
    /// Vault should be read-only"). Looking in a vault that has no folder for the resource simply finds nothing.
    @discardableResult
    public func make() -> Bool {
        (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
    }

    private static func stamp(_ url: URL) -> String {
        Clock.stamp((try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0))
    }
    private static func size(_ url: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }

    private func entries(of dir: URL) -> [(url: URL, isFolder: Bool)] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") && !Vault.skipped.contains($0) && !ResourceStore.isPrivateName($0) }
        return names.compactMap { name -> (url: URL, isFolder: Bool)? in
            let url = dir.appendingPathComponent(name)
            // a link is not followed: it can lead out of the vault (to Logins & Secrets, to anywhere), and two
            // links to each other would be walked without end
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { return nil }
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            return (url, isDir.boolValue)
        }
        .sorted { a, b in a.isFolder != b.isFolder ? a.isFolder : a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending }
    }

    private func relative(_ url: URL) -> String {
        let base = folder.standardizedFileURL.path, full = url.standardizedFileURL.path
        return full.hasPrefix(base + "/") ? String(full.dropFirst(base.count + 1)) : url.lastPathComponent
    }

    /// The folders and files of the vault, nested, folders first.
    public func tree() -> [JSONValue] {
        var count = 0
        func walk(_ dir: URL) -> [JSONValue] {
            var out: [JSONValue] = []
            for entry in entries(of: dir) {
                if count >= Vault.mostListed { break }
                count += 1
                if entry.isFolder {
                    out.append(.object([("kind", .string("directory")), ("relativePath", .string(relative(entry.url))), ("name", .string(entry.url.lastPathComponent)), ("children", .array(walk(entry.url)))]))
                } else {
                    out.append(.object([("kind", .string("file")), ("relativePath", .string(relative(entry.url))), ("name", .string(entry.url.lastPathComponent)),
                                        ("size", .int(Vault.size(entry.url))), ("modified", .string(Vault.stamp(entry.url))), ("ext", .string("." + entry.url.pathExtension.lowercased()))]))
                }
            }
            return out
        }
        return walk(folder)
    }

    /// Files whose name or words hold any of the question's words.
    public func search(_ query: String) -> [JSONValue] {
        let words = query.lowercased().split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        guard !words.isEmpty else { return [] }
        var hits: [JSONValue] = []
        func walk(_ dir: URL) {
            for entry in entries(of: dir) {
                if hits.count >= Vault.mostHits { return }
                if entry.isFolder { walk(entry.url); continue }
                let name = entry.url.lastPathComponent
                let inName = words.contains { name.lowercased().contains($0) }
                var snippet: String?
                if FileWords.isReadable(entry.url), Vault.size(entry.url) <= Vault.biggestRead, let text = FileWords.read(entry.url, with: extra) {
                    let lower = text.lowercased()
                    if let word = words.first(where: { lower.contains($0) }), let found = lower.range(of: word) {
                        let at = lower.distance(from: lower.startIndex, to: found.lowerBound)
                        let start = max(0, at - Vault.around), end = min(text.count, at + word.count + Vault.around)
                        let piece = text[text.index(text.startIndex, offsetBy: start)..<text.index(text.startIndex, offsetBy: end)]
                        snippet = (start > 0 ? "…" : "") + piece.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") + (end < text.count ? "…" : "")
                    }
                }
                guard inName || snippet != nil else { continue }
                var hit = JSONObject([("relativePath", .string(relative(entry.url))), ("absolutePath", .string(entry.url.path)), ("name", .string(name)),
                                      ("ext", .string("." + entry.url.pathExtension.lowercased())), ("size", .int(Vault.size(entry.url))), ("modified", .string(Vault.stamp(entry.url))),
                                      ("matchedOn", .string(inName && snippet != nil ? "both" : (inName ? "filename" : "content")))])
                if let snippet { hit["snippet"] = .string(snippet) }
                hits.append(.object(hit))
            }
        }
        walk(folder)
        return hits
    }

    /// The place a path inside the vault names. A path that leads out of the resource's folder (.., a link to
    /// somewhere else) is refused: the assistant reads the vault and nothing beside it.
    /// The files of Logins & Secrets. They are never listed, searched or read through the vault, wherever the
    /// vault's folder is (it could be pointed at a resource's own folder by a slip in Settings).
    static let never: Set<String> = ["login_data.json", "login_folders.json", "1099_details.json"]

    public func resolve(_ relativePath: String) throws -> URL {
        let cleaned = relativePath.trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { throw FileProblem("No file was named.") }
        let base = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let wanted = (cleaned.hasPrefix("/") ? URL(fileURLWithPath: cleaned) : folder.appendingPathComponent(cleaned)).resolvingSymlinksInPath().standardizedFileURL.path
        guard wanted == base || wanted.hasPrefix(base + "/") else { throw FileProblem("\"\(relativePath)\" is outside the AI Vault folder of this resource.") }
        // (by the name as it was asked for AND as the disk spells it, capitals or not: "LOGIN_DATA.JSON" names the same file)
        if ResourceStore.isPrivateName((wanted as NSString).lastPathComponent) || ResourceStore.isPrivateName((cleaned as NSString).lastPathComponent) {
            throw FileProblem("\"\(relativePath)\" is not something the assistant may read.")
        }
        return URL(fileURLWithPath: wanted)
    }

    /// One file's words, with where it is on disk. A picture or a kind that can't be read gives its path and a note.
    public func read(_ relativePath: String) throws -> JSONValue {
        let url = try resolve(relativePath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { throw FileProblem("\"\(relativePath)\" is not in the AI Vault.") }
        if isDir.boolValue { throw FileProblem("\"\(relativePath)\" is a folder, not a file.") }
        let ending = url.pathExtension.lowercased()
        var out = JSONObject([("relativePath", .string(relative(url))), ("absolutePath", .string(url.path)), ("ext", .string("." + ending)), ("size", .int(Vault.size(url))), ("modified", .string(Vault.stamp(url)))])
        let isPicture = FileWords.isPicture(url)
        out["isImage"] = .bool(isPicture)
        if isPicture {
            out["isExtractable"] = .bool(false); out["text"] = .string("")
            out["note"] = .string("This is a picture; what it shows can't be read. Give the user its path: \(url.path)")
        } else if Vault.size(url) > 3 * Vault.biggestRead {
            out["isExtractable"] = .bool(false); out["text"] = .string("")
            out["note"] = .string("This file is too big to read here. Its path: \(url.path)")
        } else if let text = FileWords.read(url, with: extra) {
            out["isExtractable"] = .bool(true); out["text"] = .string(text)
        } else {
            out["isExtractable"] = .bool(false); out["text"] = .string("")
            out["note"] = .string("The words of \(ending.isEmpty ? "this kind of" : "." + ending) files can't be read. Its path: \(url.path)")
        }
        return .object(out)
    }
}
