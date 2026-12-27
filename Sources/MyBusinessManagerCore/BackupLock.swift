// A password on a backup. The backup's .zip is sealed with AES-256-GCM (the Mac's own CryptoKit) under a key
// made from the password with PBKDF2-HMAC-SHA256 (the Mac's own CommonCrypto), and saved as a .mbmbackup file.
// Without the password nobody opens it, the app included: there is no way round it and no copy of the password
// in the file.
//
// The file, so that it can be read without this app if it ever has to be:
//   "MBMBACKUP1\n"            11 bytes
//   salt                      16 bytes, random
//   rounds                    4 bytes, big-endian: how many rounds of PBKDF2
//   then pieces, each:        4 bytes big-endian = n, 1 byte (1 for the last piece, else 0),
//                             n bytes sealed, 16 bytes tag
//   a piece is sealed with the nonce 0x00000000 + its number (8 bytes, big-endian, from 0), and with its number
//   and its last-piece byte as the authenticated extra data, so pieces can't be dropped, repeated or reordered.
import Foundation
import CryptoKit
import CommonCrypto

public enum BackupLock {
    public static let fileExtension = "mbmbackup"
    static let magic = Data("MBMBACKUP1\n".utf8)
    /// Rounds of PBKDF2 for a new file (a test lowers it to stay quick; a file says its own).
    public static var rounds: UInt32 = 600_000
    static let pieceSize = 1 << 20

    public static let wrongPassword = "That password does not open this backup."

    /// Whether a file is one of these (by how it begins, whatever its name).
    public static func isLocked(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: magic.count)) == magic
    }

    /// Why a password won't do, in words; nil when it will.
    public static func passwordProblem(_ password: String, again: String? = nil) -> String? {
        if password.count < 8 { return "Use at least 8 characters. A few words in a row are easy to remember and hard to guess." }
        if let again, again != password { return "The two don't match." }
        return nil
    }

    static func key(_ password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        let pass = Array(password.precomposedStringWithCanonicalMapping.utf8)
        let status = salt.withUnsafeBytes { saltBytes in
            pass.withUnsafeBufferPointer { passBytes in
                passBytes.withMemoryRebound(to: CChar.self) { chars in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), chars.baseAddress, pass.count, saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
                }
            }
        }
        guard status == kCCSuccess else { throw FileProblem("The password could not be made into a key (error \(status)).") }
        return SymmetricKey(data: Data(out))
    }

    static func big(_ n: UInt32) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
    static func big(_ n: UInt64) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
    static func nonce(_ number: UInt64) throws -> AES.GCM.Nonce { try AES.GCM.Nonce(data: Data(count: 4) + big(number)) }

    /// Seals `plain` into `locked`. The sealed file is written beside its place and swapped in when complete.
    public static func lock(_ plain: URL, to locked: URL, password: String) throws {
        if password.isEmpty { throw FileProblem("No password was given for the backup.") }
        var salt = Data(count: 16)
        let made = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard made == errSecSuccess else { throw FileProblem("The Mac gave no random numbers to seal the backup with.") }
        let key = try key(password, salt: salt, rounds: rounds)
        let from = try FileHandle(forReadingFrom: plain)
        defer { try? from.close() }
        let temp = locked.deletingLastPathComponent().appendingPathComponent(".\(locked.lastPathComponent).tmp-\(ProcessInfo.processInfo.processIdentifier)-\(Int.random(in: 0..<1_000_000))")
        guard FileManager.default.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw FileProblem("The backup could not be written to \(locked.deletingLastPathComponent().path).")
        }
        do {
            let to = try FileHandle(forWritingTo: temp)
            defer { try? to.close() }
            try to.write(contentsOf: magic + salt + big(rounds))
            var number: UInt64 = 0
            var piece = try from.read(upToCount: pieceSize) ?? Data()
            while true {
                let next = try from.read(upToCount: pieceSize) ?? Data()
                let last: UInt8 = next.isEmpty ? 1 : 0
                let sealed = try AES.GCM.seal(piece, using: key, nonce: nonce(number), authenticating: big(number) + Data([last]))
                try to.write(contentsOf: big(UInt32(sealed.ciphertext.count)) + Data([last]) + sealed.ciphertext + sealed.tag)
                if last == 1 { break }
                piece = next
                number += 1
            }
            try to.synchronize()
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        if FileManager.default.fileExists(atPath: locked.path) { _ = try FileManager.default.replaceItemAt(locked, withItemAt: temp) }
        else { try FileManager.default.moveItem(at: temp, to: locked) }
    }

    /// Opens `locked` into `plain` (a file that is not there yet). A wrong password, a file that was cut short
    /// or changed: nothing is left behind and the reason is said.
    public static func unlock(_ locked: URL, to plain: URL, password: String) throws {
        let from = try FileHandle(forReadingFrom: locked)
        defer { try? from.close() }
        guard try from.read(upToCount: magic.count) == magic else { throw FileProblem("That file is not a backup with a password made by this app.") }
        guard let salt = try from.read(upToCount: 16), salt.count == 16, let r = try from.read(upToCount: 4), r.count == 4 else { throw FileProblem("That backup is cut short, so it can't be opened.") }
        let rounds = r.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard rounds >= 1, rounds <= 50_000_000 else { throw FileProblem("That backup is damaged, so it can't be opened.") }
        let key = try key(password, salt: salt, rounds: rounds)
        guard FileManager.default.createFile(atPath: plain.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw FileProblem("The opened backup could not be written to \(plain.deletingLastPathComponent().path).") }
        do {
            let to = try FileHandle(forWritingTo: plain)
            defer { try? to.close() }
            var number: UInt64 = 0
            while true {
                guard let head = try from.read(upToCount: 5), head.count == 5 else { throw FileProblem("That backup is cut short, so it can't be opened.") }
                let size = Int(head.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }), last = head[head.startIndex + 4]
                guard size <= pieceSize * 2, last <= 1 else { throw FileProblem("That backup is damaged, so it can't be opened.") }
                guard let body = try from.read(upToCount: size + 16), body.count == size + 16 else { throw FileProblem("That backup is cut short, so it can't be opened.") }
                let box = try AES.GCM.SealedBox(nonce: nonce(number), ciphertext: body.prefix(size), tag: body.suffix(16))
                let piece: Data
                do { piece = try AES.GCM.open(box, using: key, authenticating: big(number) + Data([last])) }
                catch { throw FileProblem(number == 0 ? wrongPassword : "That backup was changed or damaged after it was made, so it can't be opened.") }
                try to.write(contentsOf: piece)
                if last == 1 { break }
                number += 1
            }
            if let more = try from.read(upToCount: 1), !more.isEmpty { throw FileProblem("That backup has something after its end, so it is not trusted.") }
        } catch {
            try? FileManager.default.removeItem(at: plain)
            throw error
        }
    }
}

extension ResourceStore {
    /// A resource's backup with a password on it (`backup(to:)` when the password is nil or empty).
    public func backup(to file: URL, password: String?) throws {
        guard let password, !password.isEmpty else { return try backup(to: file) }
        let work = try Zip.scratch("sealing")
        defer { try? FileManager.default.removeItem(at: work.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let zip = work.appendingPathComponent("backup.zip")
        try backup(to: zip)
        try BackupLock.lock(zip, to: file, password: password)
    }
}

extension DataStore {
    /// A backup's name with or without a password on it: "…_backup_2026-12-26.zip" / "….mbmbackup".
    public static func backupName(_ zipName: String, locked: Bool) -> String {
        locked && zipName.hasSuffix(".zip") ? String(zipName.dropLast(3)) + BackupLock.fileExtension : zipName
    }

    /// The whole data folder's backup with a password on it (`backupEverything(to:)` when it is nil or empty).
    public func backupEverything(to file: URL, password: String?) throws {
        guard let password, !password.isEmpty else { return try backupEverything(to: file) }
        let data = root.resolvingSymlinksInPath().standardizedFileURL.path, target = file.resolvingSymlinksInPath().standardizedFileURL.path
        if target.hasPrefix(data + "/") { throw FileProblem("Save the backup somewhere other than inside your data folder: it is a copy of that folder, and a backup kept in the place it backs up is lost with it.") }
        let work = try Zip.scratch("sealing")
        defer { try? FileManager.default.removeItem(at: work.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let zip = work.appendingPathComponent("backup.zip")
        try backupEverything(to: zip)
        try BackupLock.lock(zip, to: file, password: password)
    }

    /// Opens a backup that has a password into a plain .zip (to unzip a whole data folder's backup, or to keep).
    public func unlockBackup(_ locked: URL, to zip: URL, password: String) throws {
        if FileManager.default.fileExists(atPath: zip.path) { try FileManager.default.removeItem(at: zip) }
        try BackupLock.unlock(locked, to: zip, password: password)
    }

    /// Looks at a backup that may have a password on it (see `inspectBackup(_:)`).
    public func inspectBackup(_ file: URL, password: String?) throws -> BackupInfo {
        guard BackupLock.isLocked(file) else { return try inspectBackup(file) }
        guard let password, !password.isEmpty else { throw FileProblem(BackupLock.wrongPassword) }
        let work = try Zip.scratch("unsealing")
        defer { try? FileManager.default.removeItem(at: work.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let zip = work.appendingPathComponent("backup.zip")
        try BackupLock.unlock(file, to: zip, password: password)
        return try inspectBackup(zip)
    }
}
