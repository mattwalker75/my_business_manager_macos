// The words in scans and photographs (version 1.1.0). A scanned PDF and a photographed receipt hold their text
// as a picture, so Search could not find them. The Mac reads the text itself (its own text recognition: nothing
// leaves the Mac), in the background, once per file; what was read is kept in the app's own folder (not the data
// folder: it can always be read again) until the file changes. Search and the assistant only ever look at what
// has already been read, so neither waits for it.
import AppKit
import CryptoKit
import PDFKit
import Vision
import MyBusinessManagerCore

enum ScanWords {
    /// Picture kinds the Mac can read text in.
    static let pictures: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "bmp", "gif"]
    /// At most this many pages of a scanned PDF are read (a long scan is read from its start).
    static let mostPages = 12

    static var folder: URL { Home.folder.appendingPathComponent("Words read in scans", isDirectory: true) }

    /// Whether a file is one whose words would have to be read off a picture.
    static func isScan(_ file: URL) -> Bool {
        let ending = file.pathExtension.lowercased()
        if pictures.contains(ending) { return true }
        if ending == "pdf" { return (PDFDocument(url: file)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return false
    }

    /// Where a file's words are kept: named after the file, its size and when it last changed, so that a file
    /// that was changed is read again.
    private static func place(for file: URL) -> URL? {
        guard let values = try? FileManager.default.attributesOfItem(atPath: file.path), let size = values[.size] as? Int, let changed = values[.modificationDate] as? Date else { return nil }
        let key = "\(file.standardizedFileURL.path)|\(size)|\(Int(changed.timeIntervalSince1970))"
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".txt")
    }

    /// The words already read in a file; nil when it has not been read yet (or is not there).
    static func alreadyRead(_ file: URL) -> String? {
        guard let place = place(for: file) else { return nil }
        return try? String(contentsOf: place, encoding: .utf8)
    }

    /// Reads the words in a picture or a scanned PDF now, keeps them, and gives them back ("" when it holds none).
    /// Slow (a second or so a page): only ever called away from the main thread.
    @discardableResult
    static func read(_ file: URL) -> String? {
        guard let place = place(for: file) else { return nil }
        if let had = try? String(contentsOf: place, encoding: .utf8) { return had }
        var words: [String] = []
        if file.pathExtension.lowercased() == "pdf" {
            guard let pdf = PDFDocument(url: file) else { return nil }
            for i in 0..<min(pdf.pageCount, mostPages) {
                guard let page = pdf.page(at: i) else { continue }
                // drawn at twice its size: small print is read much better
                let box = page.bounds(for: .mediaBox)
                let size = NSSize(width: max(1, box.width * 2), height: max(1, box.height * 2))
                let image = page.thumbnail(of: size, for: .mediaBox)
                if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { words.append(recognised(in: cg)) }
            }
        } else {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            words.append(recognised(in: cg))
        }
        let text = words.filter { !$0.isEmpty }.joined(separator: "\n")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? AtomicFile.write(Data(text.utf8), to: place, mode: 0o600)
        return text
    }

    /// The text the Mac recognises in a picture, line by line.
    static func recognised(in image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return "" }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// Every document and picture of a resource whose words are in a picture and have not been read yet.
    static func waiting(in files: ResourceStore) -> [URL] {
        var out: [URL] = []
        for doc in (try? files.documents()) ?? [] where doc.byteSize < 60_000_000 {
            let file = files.url(doc.filePath)
            if alreadyRead(file) == nil, FileManager.default.fileExists(atPath: file.path), isScan(file) { out.append(file) }
        }
        for picture in (try? files.pictures()) ?? [] {
            let file = files.url(picture.filePath)
            if alreadyRead(file) == nil, FileManager.default.fileExists(atPath: file.path), pictures.contains(file.pathExtension.lowercased()) { out.append(file) }
        }
        return out
    }
}
