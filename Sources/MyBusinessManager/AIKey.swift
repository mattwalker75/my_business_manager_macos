// The AI key. It is kept in this Mac's Keychain and nowhere else: not in settings.json, not in the data folder,
// not in a backup. It is read only when the assistant is about to be used, and then remembered until the app quits.
//
// A development run (MBM_HOME set) keeps its key in a file inside that scratch folder instead, and a test run only
// in memory, so that neither ever touches the real Keychain.
import Foundation
import Security
import MyBusinessManagerCore

enum AIKey {
    static let service = "My Business Manager"
    static let account = "AI key"

    private static var remembered: String?
    private static let lock = NSLock()

    private static var scratchFile: URL? {
        let custom = ProcessInfo.processInfo.environment[Home.environmentKey] ?? ""
        return custom.isEmpty ? nil : Home.folder.appendingPathComponent("ai_key")
    }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Whether a key is saved. Looks without reading the key itself.
    static var exists: Bool {
        lock.lock(); defer { lock.unlock() }
        if let remembered { return !remembered.isEmpty }
        if Home.isTesting { return false }
        if let scratchFile { return FileManager.default.fileExists(atPath: scratchFile.path) }
        var q = query
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    /// The key; "" when none is saved (or the Mac was told not to let the app read it).
    static func read() -> String {
        lock.lock(); defer { lock.unlock() }
        if let remembered { return remembered }
        if Home.isTesting { return "" }
        if let scratchFile {
            remembered = ((try? String(contentsOf: scratchFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return remembered ?? ""
        }
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        remembered = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return remembered ?? ""
    }

    static func save(_ key: String) throws {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { throw FileProblem("Type or paste the key first.") }
        lock.lock(); defer { lock.unlock() }
        if Home.isTesting { remembered = clean; return }
        if let scratchFile {
            try AtomicFile.write(Data(clean.utf8), to: scratchFile, mode: 0o600)
            remembered = clean
            return
        }
        let data = Data(clean.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "My Business Manager: AI key"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw FileProblem("The key could not be saved in the Keychain: \((SecCopyErrorMessageString(status, nil) as String?) ?? "error \(status)")")
        }
        remembered = clean
    }

    static func remove() {
        lock.lock(); defer { lock.unlock() }
        remembered = nil
        if Home.isTesting { return }
        if let scratchFile { try? FileManager.default.removeItem(at: scratchFile); return }
        SecItemDelete(query as CFDictionary)
    }
}
