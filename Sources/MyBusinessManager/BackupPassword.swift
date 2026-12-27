// The password for backups (Settings › Backups by themselves). Like the AI key it is kept in this Mac's Keychain
// and nowhere else: not in settings.json, not in the data folder, not in a backup. A development run (MBM_HOME
// set) keeps it in a file inside that scratch folder, and a test run only in memory, so that neither touches
// the real Keychain.
import SwiftUI
import Security
import MyBusinessManagerCore

enum BackupPassword {
    static let service = "My Business Manager"
    static let account = "Backup password"

    private static var remembered: String?
    private static let lock = NSLock()

    private static var scratchFile: URL? {
        let custom = ProcessInfo.processInfo.environment[Home.environmentKey] ?? ""
        return custom.isEmpty ? nil : Home.folder.appendingPathComponent("backup_password")
    }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Whether a password is saved. Looks without reading it.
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

    /// The password; "" when none is saved (or the Mac was told not to let the app read it). Kept exactly as typed.
    static func read() -> String {
        lock.lock(); defer { lock.unlock() }
        if let remembered { return remembered }
        if Home.isTesting { return "" }
        if let scratchFile {
            remembered = (try? String(contentsOf: scratchFile, encoding: .utf8)) ?? ""
            return remembered ?? ""
        }
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        remembered = String(decoding: data, as: UTF8.self)
        return remembered ?? ""
    }

    static func save(_ password: String) throws {
        if let problem = BackupLock.passwordProblem(password) { throw FileProblem(problem) }
        lock.lock(); defer { lock.unlock() }
        if Home.isTesting { remembered = password; return }
        if let scratchFile {
            try AtomicFile.write(Data(password.utf8), to: scratchFile, mode: 0o600)
            remembered = password
            return
        }
        let data = Data(password.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "My Business Manager: backup password"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw FileProblem("The password could not be saved in the Keychain: \((SecCopyErrorMessageString(status, nil) as String?) ?? "error \(status)")")
        }
        remembered = password
    }

    static func remove() {
        lock.lock(); defer { lock.unlock() }
        remembered = nil
        if Home.isTesting { return }
        if let scratchFile { try? FileManager.default.removeItem(at: scratchFile); return }
        SecItemDelete(query as CFDictionary)
    }
}

/// Setting the password for backups: typed twice, with what it means said plainly.
struct BackupPasswordSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    /// whether backups are sealed from the moment this password is saved (the switch is on, or goes on with it)
    var sealsNow = true
    /// called once a password is saved
    var saved: () -> Void = {}
    @State private var first = ""
    @State private var second = ""
    @State private var problem: String?
    private let replacing = BackupPassword.exists

    var body: some View {
        SheetBox(title: replacing ? "Change the password for backups" : "Set a password for backups", width: 520) {
            Text((sealsNow ? "Every backup the app makes from now on is sealed with this password." : "Backups are sealed with this password once \"Put a password on backups\" is switched on in Settings; until then they stay plain .zip files.") + " It is kept in this Mac's Keychain so that scheduled backups can run by themselves.")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Label("Without the password a sealed backup can't be opened by anyone, the app included. There is no way to get it back. Write it down and keep it somewhere safe that is not this Mac.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            Labeled("Password (at least 8 characters)") { SecureField("", text: $first).fieldBox() }
            Labeled("Once more") { SecureField("", text: $second).fieldBox() }
            if replacing {
                Text("Backups made before keep the password they were made with: keep a note of the old one for as long as you keep those.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Save the Password") { save() }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(first.isEmpty || second.isEmpty)
            }
        }
    }

    private func save() {
        if let wrong = BackupLock.passwordProblem(first, again: second) { problem = wrong; return }
        guard Confirm.ask("Save this password?", message: "Have you written it down? Without it a sealed backup can never be opened.", button: "Save the Password") else { return }
        do {
            try BackupPassword.save(first)
            session.sheet = nil
            model.say("The password for backups was saved in this Mac's Keychain")
            saved()
        } catch { problem = "\(error)" }
    }
}

/// Asking for the password of a backup that is being opened.
struct BackupUnlockSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let fileName: String
    /// the password typed → what went wrong, or nil when it opened (the sheet then closes)
    let open: (String) -> String?
    @State private var password = ""
    @State private var problem: String?

    var body: some View {
        SheetBox(title: "This backup has a password", width: 480) {
            Text("\(fileName) was sealed with a password\(BackupPassword.exists ? ", and the one saved on this Mac does not open it (it may have been made with an earlier one)" : "").")
                .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            Labeled("Its password") { SecureField("", text: $password).fieldBox() }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Open") { problem = open(password) }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction).disabled(password.isEmpty)
            }
        }
    }
}
