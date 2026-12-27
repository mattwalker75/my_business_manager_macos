// Chats with the assistant, kept with the resource: AI/conversations.json lists them (the web version's file),
// and each one's messages are in AI/conversations/<number>.json (the web version kept those only in its database).
// Also here: the index for "search by meaning" (AI/embeddings.json).
import Foundation

public struct Conversation: Identifiable, Equatable {
    public var id: Int
    public var title: String
    public var createdAt: String
    public var updatedAt: String

    init?(_ row: JSONObject) {
        guard let id = row["conversation_id"]?.int else { return nil }
        self.id = id
        title = row["title"]?.string ?? "Untitled"
        createdAt = row["created_at"]?.string ?? ""
        updatedAt = row["updated_at"]?.string ?? createdAt
    }
}

extension ResourceStore {
    public static let conversationsFile = "AI/conversations.json"
    public static let newConversationTitle = "New conversation"
    static func messagesFile(_ id: Int) -> String { "AI/conversations/\(id).json" }

    /// A title from what was said: one line, 80 characters at most.
    static func chatTitle(_ text: String) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return flat.count > 80 ? String(flat.prefix(77)) + "…" : flat
    }

    /// Every saved chat, the one used last first.
    public func conversations() throws -> [Conversation] {
        try rows(ResourceStore.conversationsFile).compactMap { Conversation($0) }.sorted { $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.id > $1.id }
    }

    @discardableResult
    public func createConversation(title: String = "") throws -> Conversation {
        var rows = try self.rows(ResourceStore.conversationsFile)
        let stamp = Clock.stamp(), name = ResourceStore.chatTitle(title)
        let row = JSONObject([("conversation_id", .int(try newID("ai_conversations", among: rows, key: "conversation_id"))), ("business_id", .int(resource.id)),
                              ("title", .string(name.isEmpty ? ResourceStore.newConversationTitle : name)), ("created_at", .string(stamp)), ("updated_at", .string(stamp))])
        rows.append(row)
        try mustBeThere()
        try FileManager.default.createDirectory(at: url("AI"), withIntermediateDirectories: true)
        try write(rows, to: ResourceStore.conversationsFile)
        return Conversation(row)!
    }

    public func renameConversation(id: Int, to title: String) throws {
        var rows = try self.rows(ResourceStore.conversationsFile)
        guard let i = rows.firstIndex(where: { $0["conversation_id"]?.int == id }) else { throw FileProblem("That chat is no longer there.") }
        let name = ResourceStore.chatTitle(title)
        rows[i]["title"] = .string(name.isEmpty ? "Untitled" : name)
        rows[i]["updated_at"] = .string(Clock.stamp())
        try write(rows, to: ResourceStore.conversationsFile)
    }

    /// Takes a chat out of the list; its messages go to the Trash.
    public func deleteConversation(id: Int) throws {
        var rows = try self.rows(ResourceStore.conversationsFile)
        guard let i = rows.firstIndex(where: { $0["conversation_id"]?.int == id }) else { return }
        rows.remove(at: i)
        try write(rows, to: ResourceStore.conversationsFile)
        try trash(url(ResourceStore.messagesFile(id)))
    }

    /// What was said in a chat, in order.
    public func messages(ofConversation id: Int) throws -> [ChatTurn] {
        try rows(ResourceStore.messagesFile(id)).compactMap { row in
            guard let role = row["role"]?.string, role == "user" || role == "assistant", let content = row["content"]?.string else { return nil }
            return ChatTurn(role: role, content: content, tools: (row["tool_calls"]?.array ?? []).compactMap { ToolRecord($0) })
        }
    }

    /// Adds to a chat. A chat still named "New conversation" takes its name from the first thing the person said.
    public func append(_ turns: [ChatTurn], toConversation id: Int) throws {
        var list = try rows(ResourceStore.conversationsFile)
        guard let i = list.firstIndex(where: { $0["conversation_id"]?.int == id }) else { throw FileProblem("That chat is no longer there.") }
        if turns.isEmpty { return }
        var kept = try rows(ResourceStore.messagesFile(id))
        let stamp = Clock.stamp()
        for turn in turns {
            var row = JSONObject([("role", .string(turn.role)), ("content", .string(turn.content))])
            if !turn.tools.isEmpty { row["tool_calls"] = .array(turn.tools.map(\.json)) }
            row["created_at"] = .string(stamp)
            kept.append(row)
        }
        try mustBeThere()
        try FileManager.default.createDirectory(at: url("AI/conversations"), withIntermediateDirectories: true)
        try write(kept, to: ResourceStore.messagesFile(id))
        if list[i]["title"]?.string == ResourceStore.newConversationTitle, let first = turns.first(where: \.isUser) {
            let name = ResourceStore.chatTitle(first.content)
            if !name.isEmpty { list[i]["title"] = .string(name) }
        }
        list[i]["updated_at"] = .string(stamp)
        try write(list, to: ResourceStore.conversationsFile)
    }
}

// MARK: search by meaning

/// The index for search by meaning: everything Search can find, cut into pieces, each with the numbers the AI
/// service gave for it. Built when the person asks (Settings), never by itself: building sends the resource's
/// words to the AI service.
public struct MeaningIndex: Equatable {
    public struct Piece: Equatable {
        public var kind: String
        public var ref: String
        public var title: String
        public var content: String
        public var vector: [Float]
    }
    public var model: String
    public var builtAt: String
    public var pieces: [Piece]

    public static let file = "AI/embeddings.json"
    public static let pieceSize = 1_500
    static let batch = 64

    /// Cuts a text into pieces of about `size` characters, at a space when one is near.
    public static func pieces(of text: String, size: Int = pieceSize) -> [String] {
        let chars = Array(text)
        var out: [String] = [], i = 0
        while i < chars.count {
            var end = min(i + size, chars.count)
            if end < chars.count, let space = chars[i..<end].lastIndex(of: " "), space > i + size * 6 / 10 { end = space }
            let piece = String(chars[i..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { out.append(piece) }
            i = end
        }
        return out
    }

    /// How alike two lists of numbers are: 1 the same direction, 0 nothing in common.
    public static func alike(_ a: [Float], _ b: [Float]) -> Float {
        let n = min(a.count, b.count)
        var dot: Float = 0, na: Float = 0, nb: Float = 0
        for i in 0..<n { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
        return na == 0 || nb == 0 ? 0 : dot / (na.squareRoot() * nb.squareRoot())
    }

    static func packed(_ vector: [Float]) -> String { vector.withUnsafeBufferPointer { Data(buffer: $0) }.base64EncodedString() }
    static func unpacked(_ text: String) -> [Float] {
        guard let data = Data(base64Encoded: text), data.count % MemoryLayout<Float>.size == 0 else { return [] }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}

extension ResourceStore {
    /// The index as saved; nil when none was built.
    public func meaningIndex() -> MeaningIndex? {
        guard let bytes = try? Data(contentsOf: url(MeaningIndex.file)), let json = try? JSON.parse(bytes), let model = json["model"]?.string else { return nil }
        let pieces = (json["pieces"]?.array ?? []).compactMap { p -> MeaningIndex.Piece? in
            guard let content = p["content"]?.string, let packed = p["vector"]?.string else { return nil }
            let vector = MeaningIndex.unpacked(packed)
            return vector.isEmpty ? nil : MeaningIndex.Piece(kind: p["kind"]?.string ?? "", ref: p["ref"]?.string ?? "", title: p["title"]?.string ?? "", content: content, vector: vector)
        }
        return MeaningIndex(model: model, builtAt: json["built_at"]?.string ?? "", pieces: pieces)
    }

    /// Builds the index again from everything Search can find (so never Logins & Secrets, and nothing of a page
    /// that is switched off) and saves it. The words are sent to the AI service to be turned into numbers.
    @discardableResult
    public func buildMeaningIndex(service: AIService, off: Set<String>, documentText: ((URL) -> String?)? = nil, progress: ((Int, Int) -> Void)? = nil) async throws -> MeaningIndex {
        var todo: [(kind: String, ref: String, title: String, content: String)] = []
        for entry in searchEntries(off: off, documentText: documentText) {
            let text = (entry.title + "\n" + entry.body).trimmingCharacters(in: .whitespacesAndNewlines)
            for piece in MeaningIndex.pieces(of: text) { todo.append((entry.kind, entry.id, entry.title, piece)) }
        }
        var pieces: [MeaningIndex.Piece] = []
        var at = 0
        while at < todo.count {
            try Task.checkCancellation()
            let batch = Array(todo[at..<min(at + MeaningIndex.batch, todo.count)])
            let vectors = try await service.embed(batch.map(\.content))
            for (item, vector) in zip(batch, vectors) { pieces.append(.init(kind: item.kind, ref: item.ref, title: item.title, content: item.content, vector: vector)) }
            at += batch.count
            progress?(at, todo.count)
        }
        let index = MeaningIndex(model: service.embeddingsModel, builtAt: Clock.stamp(), pieces: pieces)
        let json = JSONValue.object([
            ("model", .string(index.model)), ("built_at", .string(index.builtAt)),
            ("pieces", .array(pieces.map { .object([("kind", .string($0.kind)), ("ref", .string($0.ref)), ("title", .string($0.title)), ("content", .string($0.content)), ("vector", .string(MeaningIndex.packed($0.vector)))]) })),
        ])
        try mustBeThere()
        try FileManager.default.createDirectory(at: url("AI"), withIntermediateDirectories: true)
        try put(JSON.data(json), to: url(MeaningIndex.file), mode: 0o600)
        return index
    }

    /// Removes the index (its file goes to the Trash).
    public func removeMeaningIndex() throws { try trash(url(MeaningIndex.file)) }
}
