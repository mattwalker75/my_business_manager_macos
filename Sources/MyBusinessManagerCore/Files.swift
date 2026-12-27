// Writing files safely, the naming rules for folders and files, and the two clocks the files use.
import Foundation

public struct FileProblem: Error, CustomStringConvertible, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

public enum AtomicFile {
    /// Writes the whole file under another name in the same folder, then swaps it in: a reader sees the old
    /// file or the new one, never half of one. `mode` (for example 0o600) is set before the swap, so a private
    /// file is never readable by others, not even for a moment.
    public static func write(_ data: Data, to url: URL, mode: Int? = nil) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temp = folder.appendingPathComponent(".\(url.lastPathComponent).tmp-\(ProcessInfo.processInfo.processIdentifier)-\(UInt32.random(in: 0...UInt32.max))")
        do {
            try data.write(to: temp)
            if let mode { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: temp.path) }
            // on the disk before it takes the old file's place: swapped in while still only in the Mac's memory,
            // a power cut in the next seconds could leave the NEW name on a file that is short or empty
            if let handle = try? FileHandle(forWritingTo: temp) { try? handle.synchronize(); try? handle.close() }
            guard rename(temp.path, url.path) == 0 else {
                throw FileProblem("Could not save \(url.lastPathComponent): \(String(cString: strerror(errno))).")
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    /// Whether a name is one of the app's own half-written files: ".<name>.tmp-<process>-<number>".
    public static func isLeftover(_ name: String) -> Bool {
        guard name.hasPrefix("."), let mark = name.range(of: ".tmp-", options: .backwards), mark.lowerBound > name.index(after: name.startIndex) else { return false }
        let parts = name[mark.upperBound...].split(separator: "-", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }

    /// Takes away the half-written files the app left behind when it was stopped between writing a file and
    /// swapping it in (a crash, a power cut). Each is a copy that never became the file: the file itself is as
    /// it was before that save. Only names of the app's own pattern, and only ones older than `age` seconds, so
    /// that a save going on right now is never touched. Gives back how many went.
    @discardableResult
    public static func sweep(_ folder: URL, olderThan age: TimeInterval = 86_400) -> Int {
        var gone = 0
        let now = Date()
        for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]) ?? FileManager.DirectoryEnumerator() {
            guard isLeftover(url.lastPathComponent), let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            if now.timeIntervalSince(values.contentModificationDate ?? now) < age { continue }
            if (try? FileManager.default.removeItem(at: url)) != nil { gone += 1 }
        }
        return gone
    }

    /// Puts a copy of `file` at `url`, in place of whatever is there. The copy is made under another name in the
    /// same folder first and only swapped in once it is whole: if the copy fails (no room, no permission, the
    /// original gone), what was at `url` is still there. Copying a file onto itself leaves it as it is.
    public static func copy(_ file: URL, to url: URL) throws {
        let name = url.lastPathComponent
        guard FileManager.default.fileExists(atPath: file.path) else { throw FileProblem("\(file.lastPathComponent) is no longer there, so no copy was made.") }
        if file.standardizedFileURL.resolvingSymlinksInPath().path == url.standardizedFileURL.resolvingSymlinksInPath().path { return }
        let folder = url.deletingLastPathComponent()
        let temp = folder.appendingPathComponent(".\(name).tmp-\(ProcessInfo.processInfo.processIdentifier)-\(UInt32.random(in: 0...UInt32.max))")
        do {
            try FileManager.default.copyItem(at: file, to: temp)
            guard rename(temp.path, url.path) == 0 else { throw FileProblem(String(cString: strerror(errno))) }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            let why = (error as? FileProblem).map { "\($0)" } ?? error.localizedDescription
            throw FileProblem("Could not save the copy as \(name): \(why) Nothing was changed.")
        }
    }

    /// Writes the file only when there is none yet (a guide the person may have edited is never written over).
    @discardableResult
    public static func writeIfMissing(_ data: Data, to url: URL) throws -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return false }
        try write(data, to: url)
        return true
    }
}

public enum Naming {
    /// The name of a folder or a file on disk: the name as typed, with spaces turned into underscores and nothing
    /// else changed. Refuses a name that could not be a single folder ("/", "..", nothing at all).
    public static func fileOrFolderName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw FileProblem("Type a name.") }
        if trimmed == "." || trimmed == ".." { throw FileProblem("\"\(trimmed)\" can't be used as a name.") }
        if trimmed.contains("/") || trimmed.contains("\\") { throw FileProblem("A name can't contain / or \\.") }
        if trimmed.unicodeScalars.contains(where: { $0.value == 0 }) { throw FileProblem("That name has a character that can't be used.") }
        return trimmed.replacingOccurrences(of: " ", with: "_")
    }

    /// A short lower-case form of a name ("Café Río LLC" → "cafe-rio-llc"). A name with no Latin letters or
    /// digits gets `<fallback>-<a number from the clock>`.
    public static func slug(_ name: String, fallback: String) -> String {
        var out = ""
        var lastWasDash = true
        for scalar in name.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars {
            if scalar.value >= 0x0300, scalar.value <= 0x036F { continue } // accents
            let isPlain = (scalar.value >= 0x61 && scalar.value <= 0x7A) || (scalar.value >= 0x30 && scalar.value <= 0x39)
            if isPlain { out.unicodeScalars.append(scalar); lastWasDash = false }
            else if !lastWasDash { out += "-"; lastWasDash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "\(fallback)-\(Int(Date().timeIntervalSince1970 * 1000))" : out
    }

    /// A file name that is free in `folder`: the name itself, or with _1, _2 … before its last ending.
    public static func freeName(in folder: URL, for fileName: String) throws -> String {
        let name = try fileOrFolderName(fileName)
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.appendingPathComponent(name).path) { return name }
        let dot = name.lastIndex(of: ".")
        let stem: String, ending: String
        if let dot, dot != name.startIndex { stem = String(name[..<dot]); ending = String(name[dot...]) } else { stem = name; ending = "" }
        for n in 1..<1_000_000 {
            let candidate = "\(stem)_\(n)\(ending)"
            if !fm.fileExists(atPath: folder.appendingPathComponent(candidate).path) { return candidate }
        }
        throw FileProblem("Could not find a free name for \"\(fileName)\".")
    }
}

public enum Clock {
    /// The moment it is. Everything that asks "what day, what year is it?" asks here, never `Date()` itself.
    ///
    /// In a test run, and only there, `MBM_TEST_NOW=2027-03-15` makes it that day (time goes on from there),
    /// so that the whole suite can be run as of another date. A test that only passed on the day it was
    /// written stopped INSTALL_APP.sh the night it was written (December 27, 2026: a bill "paid today" under
    /// a forecast made for the 26th). The app itself never looks at the variable.
    public static func now() -> Date { Date().addingTimeInterval(pretendedOffset) }
    private static let pretendedOffset: TimeInterval = {
        guard Home.isTesting, let day = ProcessInfo.processInfo.environment["MBM_TEST_NOW"], isRealDay(String(day.prefix(10))) else { return 0 }
        let parts = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        let calendar = Calendar.current, real = Date()
        var wanted = calendar.dateComponents([.hour, .minute, .second], from: real)
        wanted.year = parts[0]; wanted.month = parts[1]; wanted.day = parts[2]
        return (calendar.date(from: wanted) ?? real).timeIntervalSince(real)
    }()

    /// The moment now, as the files keep it: "2026-12-25 21:30:00", world time (UTC), as the web version wrote it.
    public static func stamp(_ date: Date = Clock.now()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: date)
    }

    /// The moment a stamp in a file names (stamps are world time).
    /// The day on this Mac at the moment a stamp names: a stamp is world time, so "2027-01-01 02:00:00" is still
    /// December 31 on a Mac in New York. Anything that asks "which day, which year was this done?" asks this,
    /// never the stamp's own first ten letters (a payment marked on New Year's Eve counted in the next year).
    public static func localDay(ofStamp stamp: String?, calendar: Calendar = .current) -> String? {
        guard let stamp else { return nil }
        if let date = date(fromStamp: stamp) { return today(date, calendar: calendar) }
        // (a plain day, as some older files hold)
        return isRealDay(String(stamp.prefix(10))) ? String(stamp.prefix(10)) : nil
    }

    public static func date(fromStamp stamp: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: stamp)
    }

    /// Today as this Mac sees it: "2026-12-25". Never taken from world time, or an evening in the US would be tomorrow.
    public static func today(_ date: Date = Clock.now(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// A real day written as 2026-02-28 (not "", not 2026-02-31).
    public static func isRealDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return false }
        let back = cal.dateComponents([.year, .month, .day], from: date)
        return back.year == y && back.month == m && back.day == d
    }
}
