// The bank a resource's statements come from: a name and the address of the bank's own website, kept in
// Financials/banks.json (a list with one entry: a Ledger stands for one bank account). Nothing about signing in is ever kept: no user name, no password, no session.
import Foundation

public struct Bank: Identifiable, Equatable {
    public var id: Int
    public var name: String
    public var url: String
    /// when a statement was last brought in from it
    public var lastImportAt: String?
    public var createdAt: String

    init?(_ row: JSONObject) {
        guard let id = row["bank_id"]?.int else { return nil }
        self.id = id
        name = row["name"]?.string ?? ""
        url = row["website_url"]?.string ?? ""
        lastImportAt = row["last_import_at"]?.string
        createdAt = row["created_at"]?.string ?? ""
    }

    var row: JSONObject {
        JSONObject([("bank_id", .int(id)), ("name", .string(name)), ("website_url", .string(url)), ("last_import_at", .optional(lastImportAt)), ("created_at", .string(createdAt))])
    }
}

extension ResourceStore {
    public static let banksFile = "Financials/banks.json"

    /// The banks, by name.
    public func banks() throws -> [Bank] {
        try rows(ResourceStore.banksFile).compactMap { Bank($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Adds a bank (`id` nil) or changes one. The address has to be a web address; "https://" is put in front when
    /// it has none. `allowFiles` is for development runs only (a page on this Mac standing in for a bank).
    @discardableResult
    public func saveBank(id: Int?, name: String, url: String, allowFiles: Bool = false) throws -> Bank {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines), typed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { throw FileProblem("Give the bank a name.") }
        var address = Bookmarks.address(typed)
        if let a = address, !(a.lowercased().hasPrefix("https://") || a.lowercased().hasPrefix("http://")) { address = nil }
        if address == nil, allowFiles, typed.hasPrefix("file://") { address = typed }
        guard let address else { throw FileProblem("Type the address of the bank's website, like mybank.com.") }
        var all = try rows(ResourceStore.banksFile)
        if all.contains(where: { $0["name"]?.string?.lowercased() == n.lowercased() && $0["bank_id"]?.int != id }) { throw FileProblem("There is already a bank named \(n).") }
        if let id {
            guard let i = all.firstIndex(where: { $0["bank_id"]?.int == id }), var bank = Bank(all[i]) else { throw FileProblem("That bank is no longer there.") }
            bank.name = n
            bank.url = address
            all[i] = bank.row.over(all[i])
            try write(all, to: ResourceStore.banksFile)
            return bank
        }
        var bank = Bank(JSONObject([("bank_id", .int(try newID("banks", among: all, key: "bank_id")))]))!
        bank.name = n
        bank.url = address
        bank.createdAt = Clock.stamp()
        all.append(bank.row)
        try write(all, to: ResourceStore.banksFile)
        return bank
    }

    /// The one bank this resource's Ledger is kept against (the Ledger stands for one account); nil when none is set.
    public func bank() throws -> Bank? {
        try rows(ResourceStore.banksFile).compactMap { Bank($0) }.min { $0.id < $1.id }
    }

    /// Sets the bank, or changes the one that is set. There is only ever one.
    @discardableResult
    public func setBank(name: String, url: String, allowFiles: Bool = false) throws -> Bank {
        guard let now = try bank() else { return try saveBank(id: nil, name: name, url: url, allowFiles: allowFiles) }
        let saved = try saveBank(id: now.id, name: name, url: url, allowFiles: allowFiles)
        let all = try rows(ResourceStore.banksFile)
        if all.count > 1 { try write(all.filter { $0["bank_id"]?.int == now.id }, to: ResourceStore.banksFile) }
        return saved
    }

    /// Takes the bank away. Its transactions stay in the Ledger.
    public func removeBank() throws {
        guard FileManager.default.fileExists(atPath: url(ResourceStore.banksFile).path) else { return }
        try write([], to: ResourceStore.banksFile)
    }

    /// Takes a bank off the list. Its transactions stay in the Ledger.
    public func deleteBank(id: Int) throws {
        let all = try rows(ResourceStore.banksFile)
        guard all.contains(where: { $0["bank_id"]?.int == id }) else { return }
        try write(all.filter { $0["bank_id"]?.int != id }, to: ResourceStore.banksFile)
    }

    /// Notes that a statement from this bank was brought in just now.
    public func bankImported(id: Int) throws {
        var all = try rows(ResourceStore.banksFile)
        guard let i = all.firstIndex(where: { $0["bank_id"]?.int == id }) else { return }
        all[i]["last_import_at"] = .string(Clock.stamp())
        try write(all, to: ResourceStore.banksFile)
    }
}
