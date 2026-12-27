// Images: a picture library. Each picture is kept under Images/<its number>/ with its own name; Images/images.json
// lists them (name, folder, tags, notes) and Images/folders.json holds the page's folders — the web version's
// files, with each picture's tags added. A small copy for the grid is made beside the picture as .thumb.jpg.
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct PictureEntry: Identifiable, Equatable {
    public var id: Int
    public var folderID: Int?
    public var title: String
    public var notes: String?
    public var originalFilename: String
    /// inside the resource's folder: "Images/12/Storefront.jpg"
    public var filePath: String
    public var mimeType: String?
    public var byteSize: Int
    public var tags: [String]
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["image_id"]?.int, let path = row["file_path"]?.string else { return nil }
        self.id = id
        filePath = path
        folderID = row["folder_id"]?.int
        originalFilename = row["original_filename"]?.string ?? (path as NSString).lastPathComponent
        let named = row["title"]?.string ?? ""
        title = named.isEmpty ? originalFilename : named
        notes = row["notes"]?.string
        mimeType = row["mime_type"]?.string
        byteSize = row["byte_size"]?.int ?? 0
        tags = Tags.read(row["tags"])
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }
}

extension ResourceStore {
    public static let imagesFile = "Images/images.json"
    static let thumbName = ".thumb.jpg"
    static let thumbSide = 320

    public func pictures() throws -> [PictureEntry] {
        try rows(ResourceStore.imagesFile).compactMap { PictureEntry($0) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Whether a file is a picture the Mac can read.
    public static func isReadablePicture(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { return false }
        return CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
    }

    /// Copies a picture into Images/<its number>/ under its own name and adds it to the list.
    @discardableResult
    public func addPicture(from source: URL, folder: Int? = nil, title: String = "", tags: [String] = [], notes: String = "") throws -> PictureEntry {
        try mustBeThere()
        guard ResourceStore.isReadablePicture(source) else { throw FileProblem("\"\(source.lastPathComponent)\" isn't a picture the app can read.") }
        if let folder, !(try folders(.images)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        var rows = try self.rows(ResourceStore.imagesFile)
        let id = try newID("images", among: rows, key: "image_id")
        let into = url("Images/\(id)")
        try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        let original = source.lastPathComponent
        let stored = try Naming.freeName(in: into, for: original)
        do { try FileManager.default.copyItem(at: source, to: into.appendingPathComponent(stored)) } catch {
            try? FileManager.default.removeItem(at: into)
            throw FileProblem("Could not copy \"\(original)\": \(error.localizedDescription)")
        }
        noteCreated(into.appendingPathComponent(stored))
        let size = (try? FileManager.default.attributesOfItem(atPath: into.appendingPathComponent(stored).path)[.size] as? Int) ?? 0
        let stamp = Clock.stamp()
        let tidyTitle = title.trimmingCharacters(in: .whitespacesAndNewlines), tidyNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let row = JSONObject([
            ("image_id", .int(id)), ("folder_id", folder.map { .int($0) } ?? .null), ("title", .optional(tidyTitle.isEmpty ? nil : tidyTitle)),
            ("notes", .optional(tidyNotes.isEmpty ? nil : tidyNotes)), ("original_filename", .string(original)), ("file_path", .string("Images/\(id)/\(stored)")),
            ("mime_type", .optional(UTType(filenameExtension: source.pathExtension)?.preferredMIMEType)), ("byte_size", .int(size)),
            ("tags", Tags.json(Tags.tidy(tags))), ("created_at", .string(stamp)), ("updated_at", .string(stamp)),
        ])
        rows.append(row)
        do { try write(rows, to: ResourceStore.imagesFile) } catch {
            try? FileManager.default.removeItem(at: into)
            throw error
        }
        return PictureEntry(row)!
    }

    public func updatePicture(id: Int, title: String, notes: String, folder: Int?, tags: [String]) throws {
        if let folder, !(try folders(.images)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        var rows = try self.rows(ResourceStore.imagesFile)
        guard let i = rows.firstIndex(where: { $0["image_id"]?.int == id }) else { throw FileProblem("That picture is no longer in the list.") }
        let tidyTitle = title.trimmingCharacters(in: .whitespacesAndNewlines), tidyNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        rows[i]["title"] = .optional(tidyTitle.isEmpty ? nil : tidyTitle)
        rows[i]["notes"] = .optional(tidyNotes.isEmpty ? nil : tidyNotes)
        rows[i]["folder_id"] = folder.map { .int($0) } ?? .null
        rows[i]["tags"] = Tags.json(Tags.tidy(tags))
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: ResourceStore.imagesFile)
    }

    public func movePictures(_ ids: [Int], to folder: Int?) throws {
        if let folder, !(try folders(.images)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        var rows = try self.rows(ResourceStore.imagesFile)
        for i in rows.indices where ids.contains(rows[i]["image_id"]?.int ?? -1) {
            rows[i]["folder_id"] = folder.map { .int($0) } ?? .null
            rows[i]["updated_at"] = .string(Clock.stamp())
        }
        try write(rows, to: ResourceStore.imagesFile)
    }

    /// Takes pictures out of the list and moves each one's file to the Trash: with its folder (and the small
    /// copy in it) when the folder is the picture's own. One that can't go stays in the list and the others
    /// still go (as for documents).
    public func deletePictures(_ ids: [Int]) throws {
        var rows = try self.rows(ResourceStore.imagesFile)
        var gone = Set<Int>(), stuck: [String] = [], why = ""
        for row in rows {
            guard let id = row["image_id"]?.int, ids.contains(id) else { continue }
            do {
                if let what = pictureTrash(for: row, among: rows) { try trash(what) }
                gone.insert(id)
            } catch {
                stuck.append(row["title"]?.string ?? row["original_filename"]?.string ?? "picture \(id)")
                why = "\(error)"
            }
        }
        if !gone.isEmpty {
            rows.removeAll { gone.contains($0["image_id"]?.int ?? -1) }
            try write(rows, to: ResourceStore.imagesFile)
        }
        if !stuck.isEmpty { throw ResourceStore.leftBehind(stuck, deleted: gone.count, why: why) }
    }

    /// What goes to the Trash with a picture: found by where its FILE is, not by its number. The app keeps each
    /// picture in a folder of its own (`Images/<number>/<file>`), and that whole folder goes when no other
    /// picture's file is in it. A file kept anywhere else (a list written by hand, or numbers and folders that
    /// no longer agree) goes alone: taking `Images/<number>` then left the file behind, or took the folder of
    /// another picture.
    func pictureTrash(for row: JSONObject, among rows: [JSONObject]) -> URL? {
        guard let path = row["file_path"]?.string, !path.trimmingCharacters(in: .whitespaces).isEmpty, !path.contains("..") else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 3, parts[0] == "Images" else { return url(path) }
        let own = parts[0] + "/" + parts[1] + "/"
        let shared = rows.contains { $0["image_id"]?.int != row["image_id"]?.int && ($0["file_path"]?.string ?? "").hasPrefix(own) }
        return shared ? url(path) : url(parts[0] + "/" + parts[1])
    }

    /// The small copy of a picture, when it has been made.
    public func thumbnailThere(of picture: PictureEntry) -> URL? {
        let thumb = url(picture.filePath).deletingLastPathComponent().appendingPathComponent(ResourceStore.thumbName)
        return FileManager.default.fileExists(atPath: thumb.path) ? thumb : nil
    }

    /// The small copy of a picture for the grid, made once and kept beside the picture; nothing when one can't
    /// be made (the file is gone, or is not a picture after all). This reads the whole picture, so the grid asks
    /// for it away from the main thread (`Thumbs`); asked for while the page was drawn, the first look at many
    /// large photographs stopped the window.
    public func makeThumbnail(of picture: PictureEntry) -> URL? {
        let made = thumbnail(of: picture)
        return made.lastPathComponent == ResourceStore.thumbName ? made : nil
    }

    /// The small copy, made now when there is none yet. The picture itself when a small copy can't be made.
    public func thumbnail(of picture: PictureEntry) -> URL {
        let original = url(picture.filePath)
        let thumb = original.deletingLastPathComponent().appendingPathComponent(ResourceStore.thumbName)
        if FileManager.default.fileExists(atPath: thumb.path) { return thumb }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: ResourceStore.thumbSide * 2]
        guard let source = CGImageSourceCreateWithURL(original as CFURL, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let out = CGImageDestinationCreateWithURL(thumb as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return original }
        CGImageDestinationAddImage(out, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(out) ? thumb : original
    }
}
