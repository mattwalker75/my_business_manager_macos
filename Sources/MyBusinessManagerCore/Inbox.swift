// Getting pictures and scans into the app from outside: a folder they arrive in (an "inbox": AirDrop's
// Downloads, a folder iCloud Drive or a scanner fills), looked through when asked. The app only reads that
// folder; a file is copied into the data folder by the page it is added on.
import Foundation

public struct InboxFile: Identifiable, Equatable {
    public var url: URL
    public var bytes: Int
    public var changed: Date
    public var isPicture: Bool
    public var id: String { url.path }
    public var name: String { url.lastPathComponent }
}

public enum Inbox {
    public static let pictureEndings: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "webp"]
    public static let scanEndings: Set<String> = ["pdf"]

    /// The files of a folder (not of the folders inside it) that can be taken in, the newest first: pictures, and
    /// scans as PDFs too unless only pictures are wanted. Hidden files and the app's own half-written ones are
    /// left out. Nothing when the folder is not there.
    public static func files(in folder: URL, picturesOnly: Bool) -> [InboxFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return all.compactMap { url -> InboxFile? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            let ending = url.pathExtension.lowercased()
            let picture = pictureEndings.contains(ending)
            guard picture || (!picturesOnly && scanEndings.contains(ending)), !AtomicFile.isLeftover(url.lastPathComponent) else { return nil }
            return InboxFile(url: url, bytes: values.fileSize ?? 0, changed: values.contentModificationDate ?? .distantPast, isPicture: picture)
        }.sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.name < $1.name }
    }

    /// Why a folder can't be the inbox, in words; nil when it can. Not the data folder or anything inside it:
    /// "take in" would offer the app its own files.
    public static func problem(with folder: URL, dataFolder: URL?) -> String? {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else { return "That folder is not there right now (\(folder.path))." }
        if let dataFolder {
            let own = dataFolder.resolvingSymlinksInPath().standardizedFileURL.path, there = folder.resolvingSymlinksInPath().standardizedFileURL.path
            if there == own || there.hasPrefix(own + "/") { return "Choose a folder outside your data folder: what is in there is already the app's." }
        }
        return nil
    }

    /// A name for something that arrives with none (pasted, or sent from a phone): "Pasted 2026-12-26 at 19.30.12.png".
    public static func name(_ word: String, ending: String, at date: Date = Clock.now()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(word) \(f.string(from: date)).\(ending)"
    }
}
