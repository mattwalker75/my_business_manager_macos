// Keeping the assistant in view (version 1.1.0): what it may look at is chosen page by page for each resource,
// and everything it was asked, looked at and proposed is written into a log that stays.
import Foundation

/// One line of the assistant's log.
public struct AssistantLogEntry: Identifiable, Equatable {
    public var id: Int
    /// world time, as every stamp in the files
    public var at: String
    /// "asked" (a question and what was done for it), "applied" (a suggested change the person approved),
    /// "dismissed" (one they turned down)
    public var what: String
    /// the question, or the change
    public var words: String
    /// the tools it used, by name, in order
    public var tools: [String]
    /// the changes it suggested, each in a line
    public var proposed: [String]
    /// the app held the answer against what was done and found a claim with nothing behind it
    public var unbacked: Bool

    init?(_ row: JSONObject) {
        guard let id = row["log_id"]?.int, let what = row["what"]?.string else { return nil }
        self.id = id
        self.what = what
        at = row["at"]?.string ?? ""
        words = row["words"]?.string ?? ""
        tools = (row["tools"]?.array ?? []).compactMap(\.string)
        proposed = (row["proposed"]?.array ?? []).compactMap(\.string)
        unbacked = row["unbacked"]?.bool ?? false
    }
}

extension ResourceStore {
    public static let assistantAccessFile = "AI/assistant_access.json"
    public static let assistantLogFile = "AI/assistant_log.json"
    /// the log keeps this many lines; the oldest go when it is full
    static let mostLogLines = 5_000

    /// The pages the assistant may NOT look at in this resource (their names as in `Page`). A page listed here
    /// is to the assistant as if it were turned off: it gets no tool for it, and Search leaves its words out of
    /// what the assistant is given. The page itself is as it was for the person.
    public func assistantHidden() -> Set<String> {
        guard let bytes = try? Data(contentsOf: url(ResourceStore.assistantAccessFile)), let hidden = (try? JSON.parse(bytes))?["hidden"]?.array else { return [] }
        return Set(hidden.compactMap(\.string))
    }

    public func setAssistantMayLook(at page: Page, _ allowed: Bool) throws {
        var hidden = assistantHidden()
        if allowed { hidden.remove(page.rawValue) } else { hidden.insert(page.rawValue) }
        try put(JSON.data(.object([("hidden", .array(hidden.sorted().map { .string($0) }))])), to: url(ResourceStore.assistantAccessFile), mode: 0o600)
    }

    /// The assistant's log, the latest first.
    public func assistantLog() throws -> [AssistantLogEntry] {
        try rows(ResourceStore.assistantLogFile).compactMap { AssistantLogEntry($0) }.sorted { $0.id > $1.id }
    }

    /// Writes a line into the log. A log that can't be written never stops the chat.
    public func logAssistant(_ what: String, _ words: String, tools: [String] = [], proposed: [String] = [], unbacked: Bool = false) {
        guard var all = try? rows(ResourceStore.assistantLogFile) else { return }
        let id = (all.compactMap { $0["log_id"]?.int }.max() ?? 0) + 1
        var row = JSONObject([("log_id", .int(id)), ("at", .string(Clock.stamp())), ("what", .string(what)), ("words", .string(String(words.prefix(2_000))))])
        if !tools.isEmpty { row["tools"] = .array(tools.map { .string($0) }) }
        if !proposed.isEmpty { row["proposed"] = .array(proposed.map { .string(String($0.prefix(500))) }) }
        if unbacked { row["unbacked"] = .bool(true) }
        all.append(row)
        if all.count > ResourceStore.mostLogLines { all.removeFirst(all.count - ResourceStore.mostLogLines) }
        // (the log is the app's own account: it is not a step of Undo, which would take the account of a question away)
        data.journal.unrecorded { try? write(all, to: ResourceStore.assistantLogFile) }
    }
}
