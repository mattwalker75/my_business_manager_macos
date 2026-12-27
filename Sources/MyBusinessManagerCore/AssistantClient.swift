// Talking to the AI service: any that speaks the OpenAI chat format (OpenAI itself, or a model running on this
// Mac behind LM Studio, Ollama and the like). One question is a loop: the model answers, or asks for tools; the
// tools are run here and their results sent back, at most eight rounds.
import Foundation

/// Something the service said no to, or could not be reached.
public struct AIProblem: Error, CustomStringConvertible, Equatable {
    public var message: String
    public var status: Int?
    public init(_ message: String, status: Int? = nil) { self.message = message; self.status = status }
    public var description: String { message }
}

public struct AIService {
    /// One request out, one answer back. Tests put their own here, so a test never reaches a real service.
    public typealias Transport = (URLRequest) async throws -> (Data, HTTPURLResponse)

    public var baseURL: String
    /// The key, from the Keychain. Empty for a model on this Mac that asks for none.
    public var key: String
    public var model: String
    public var embeddingsModel: String
    public var transport: Transport

    public init(settings: AISettings, key: String, transport: Transport? = nil) {
        baseURL = settings.baseURL
        self.key = key
        model = settings.model
        embeddingsModel = settings.embeddingsModel
        self.transport = transport ?? AIService.network
    }

    /// A long answer from a model on this Mac can take minutes.
    static let network: Transport = { request in
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 900
        config.httpCookieStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIProblem("The AI service gave no answer.") }
        return (data, http)
    }

    /// Whether the address is this Mac itself (a model running here): then the key may be left empty.
    public static func isLocal(_ baseURL: String) -> Bool {
        guard let host = URL(string: baseURL.trimmingCharacters(in: .whitespaces))?.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" || host.hasSuffix(".local")
    }

    /// The site of a service's address, in small letters ("api.openai.com"); "" when it is not an address.
    public static func host(of baseURL: String) -> String { URL(string: baseURL.trimmingCharacters(in: .whitespaces))?.host?.lowercased() ?? "" }

    /// Whether a saved key may be sent to an address: only to the site it was saved for, only over https,
    /// and never to a model on this Mac or the home network (which needs none). One key is kept, and it was
    /// sent with every request to whatever address stood in Settings: typing another service's address and
    /// pressing Try It handed that service the key, and a machine at home got it unencrypted.
    public static func mayHaveKey(_ baseURL: String, savedFor host: String) -> Bool {
        let address = baseURL.trimmingCharacters(in: .whitespaces)
        guard !isLocal(address), URL(string: address)?.scheme?.lowercased() == "https" else { return false }
        let own = self.host(of: address)
        return !own.isEmpty && own == host.lowercased()
    }

    /// What is missing before anything can be asked; nil when it is all there.
    public static func problem(with settings: AISettings, hasKey: Bool) -> String? {
        let address = settings.baseURL.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
            return "The AI service's address in Settings is not a web address."
        }
        if settings.model.trimmingCharacters(in: .whitespaces).isEmpty { return "No model is named in Settings." }
        if !hasKey, !isLocal(address) { return "No AI key is saved yet. Add it in Settings." }
        return nil
    }

    private func request(_ path: String, body: JSONValue?) throws -> URLRequest {
        var base = baseURL.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + path) else { throw AIProblem("The AI service's address in Settings is not a web address.") }
        var request = URLRequest(url: url)
        request.httpMethod = body == nil ? "GET" : "POST"
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(JSON.compact(body).utf8)
        }
        return request
    }

    /// Words with the key taken out of them: the whole key, and any long piece of its end or its beginning.
    static func without(_ key: String, in words: String) -> String {
        guard key.count >= 8 else { return key.isEmpty ? words : words.replacingOccurrences(of: key, with: "(the key)") }
        var out = words.replacingOccurrences(of: key, with: "(the key)")
        for length in stride(from: key.count - 1, through: 8, by: -1) {
            out = out.replacingOccurrences(of: String(key.suffix(length)), with: "(part of the key)").replacingOccurrences(of: String(key.prefix(length)), with: "(part of the key)")
        }
        return out
    }

    private func send(_ path: String, body: JSONValue?) async throws -> JSONValue {
        let request = try request(path, body: body)
        let (data, response): (Data, HTTPURLResponse)
        do { (data, response) = try await transport(request) } catch let problem as AIProblem { throw problem } catch is CancellationError { throw CancellationError() } catch {
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw AIProblem("The AI service at \(request.url?.host ?? baseURL) could not be reached: \(error.localizedDescription)")
        }
        let json = try? JSON.parse(data)
        guard (200..<300).contains(response.statusCode) else {
            // the service's own words when it gave any; never the key
            var said = json?["error"]?["message"]?.string ?? json?["error"]?.string ?? json?["message"]?.string ?? String(decoding: data.prefix(300), as: UTF8.self)
            // (a service or a gateway in front of it may repeat the key it was sent: it is taken out, whole or in part)
            said = AIService.without(key, in: said)
            let lead: String
            switch response.statusCode {
            case 401, 403: lead = "The AI service did not accept the key"
            case 404: lead = "The AI service did not find that (is the address or the model's name right?)"
            case 429: lead = "The AI service says too many requests, or the account is out of credit"
            default: lead = "The AI service answered with an error"
            }
            throw AIProblem("\(lead) (\(response.statusCode)). \(said.trimmingCharacters(in: .whitespacesAndNewlines))", status: response.statusCode)
        }
        guard let json else { throw AIProblem("The AI service's answer could not be read.") }
        return json
    }

    /// One round: the messages so far, and the tools the model may ask for. Gives back the model's message.
    public func chat(_ messages: [JSONValue], tools: [JSONValue] = []) async throws -> JSONValue {
        var body = JSONObject([("model", .string(model)), ("messages", .array(messages))])
        if !tools.isEmpty { body["tools"] = .array(tools) }
        let json = try await send("/chat/completions", body: .object(body))
        guard let message = json["choices"]?.array?.first?["message"], message.object != nil else { throw AIProblem("The AI service gave no answer.") }
        return message
    }

    /// The names of the models the service offers, for the list in Settings. None when it will not say.
    public func models() async throws -> [String] {
        let json = try await send("/models", body: nil)
        return (json["data"]?.array ?? []).compactMap { $0["id"]?.string }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Texts turned into numbers, for search by meaning.
    public func embed(_ texts: [String]) async throws -> [[Float]] {
        let json = try await send("/embeddings", body: .object([("model", .string(embeddingsModel)), ("input", .array(texts.map { .string($0) }))]))
        let rows = (json["data"]?.array ?? []).sorted { ($0["index"]?.int ?? 0) < ($1["index"]?.int ?? 0) }
        let vectors = rows.map { ($0["embedding"]?.array ?? []).compactMap { $0.double.map { Float($0) } } }
        guard vectors.count == texts.count, vectors.allSatisfy({ !$0.isEmpty }) else { throw AIProblem("The AI service did not give numbers for every text (is \"\(embeddingsModel)\" an embeddings model?).") }
        return vectors
    }
}

public struct AssistantReply: Equatable {
    public var text: String
    public var tools: [ToolRecord] = []
    public var proposed: [ProposedAction] = []
    /// The service would not take tools, so the answer was given without looking anything up.
    public var toolsUnavailable = false
    /// The documents made (each one checked to be on the disk).
    public var created: [URL] = []
    /// The answer says something was created, saved, added or staged, but no tool that does that succeeded:
    /// nothing happened, whatever the words say. The chat says so under the answer.
    public var unbacked = false
    /// …and what it claims is a file, while a change WAS prepared in the same answer (the note under the answer
    /// then speaks of the document only)
    public var unbackedFile = false
}

public enum Assistant {
    public static let mostRounds = 8
    /// The most of one tool's result that is sent back to the model, and the most that is kept in the chat.
    public static let mostResult = 24_000
    public static let mostKept = 2_000

    /// Whether what the service said means "this model takes no tools". Small models on one's own Mac often say so.
    public static func refusesTools(_ problem: AIProblem) -> Bool {
        let m = problem.message.lowercased()
        let aboutTools = m.contains("tool") || m.contains("function")
        let unsupported = ["not support", "doesn't support", "unsupported", "does not support", "not implemented", "invalid", "unknown", "unrecognized"].contains { m.contains($0) }
            || [400, 404, 422, 501].contains(problem.status ?? 0)
        return aboutTools && unsupported
    }

    /// Whether an answer says the assistant did something (made a file, saved, added, recorded or staged something).
    /// A list of phrases, not understanding: what it finds is checked against what the tools did, never trusted.
    public static func claimsAction(_ text: String) -> Bool {
        let done = "created|generated|made|saved|staged|exported|recorded|updated|deleted|removed|sent|marked|prepared|added(?! up)"
        let patterns = [
            #"\bi(?:['’]ve| have)? (?:just |now |already |successfully |gone ahead and )?(?:"# + done + #")\b"#,
            #"(?<!nothing )(?<!not )(?<!never )(?<!n't )(?<!n’t )\b(?:has|have|was|were) (?:been |now )?(?:successfully )?(?:created|generated|made|saved|staged|exported|recorded|added|marked|checked off|updated|deleted|sent)\b(?! (?:paid |as paid |unpaid )?(?:on|in|by|at|for|to) (?:\d|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|the customer|the vendor|you\b))"#,
            #"\b(?:is|are) (?:now )?(?:saved|staged|created|ready)\b(?: (?:in|to) (?:your |the )?downloads)?"#,
            #"\b(?:saved|available|waiting|ready|is|it's|it is) (?:it )?(?:in|to) (?:your |the )?downloads\b"#,
            #"\bsuccessfully (?:created|generated|made|saved|staged|exported|added|recorded|updated)\b"#,
        ]
        // ("No file was made", "no changes have been saved": saying that nothing happened is no claim. Only
        // with one of these words after "no": "no doubt it was saved" still is one.)
        let nothing = #"\bno (?:new |such )?(?:file|document|pdf|spreadsheet|workbook|report|export|change|record|transaction|note)s? (?:was|were|has been|have been)\b"#
        let said = text.replacingOccurrences(of: nothing, with: "nothing was", options: [.regularExpression, .caseInsensitive])
        return patterns.contains { said.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// Whether the claim is about a FILE (a PDF, a document, a spreadsheet, Downloads): only a document really
    /// made backs that.
    static func claimsFile(_ text: String) -> Bool {
        let made = #"(?:created|generated|made|saved|exported|ready|available|waiting)"#, file = #"(?:pdf|text file|\.txt|document|downloads|file|spreadsheet|workbook|excel|\.xlsx|csv)"#
        return text.range(of: "\\b" + made + "\\b[^.!?\\n]{0,80}\\b" + file, options: [.regularExpression, .caseInsensitive]) != nil
            || text.range(of: "\\b" + file + "\\b[^.!?\\n]{0,60}\\b(?:has been|is|was|is now) (?:successfully )?" + made + "\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether a tool's result says it really did its work (a file made, a change staged).
    static func succeeded(_ record: ToolRecord) -> Bool {
        (record.name == "create_document" && record.result.contains(#""created":true"#)) || (record.name.hasPrefix("propose_") && record.result.contains(#""staged":true"#))
    }

    /// Whether what an answer claims is borne out by what its tools did. A claim about a file needs a document
    /// that was made (a suggestion that was staged does not back "your PDF is in Downloads"); any other claim
    /// needs a document made or a change staged.
    static func backed(_ text: String, by tools: [ToolRecord]) -> Bool {
        let madeFile = tools.contains { $0.name == "create_document" && succeeded($0) }
        if claimsFile(text) { return madeFile }
        return tools.contains(where: succeeded)
    }

    static let check = "[CHECK BY THE APP] Your last message says something was created, saved, added or staged, but in this turn no tool that does that succeeded, so NOTHING happened. If the user asked for it, call the right tool now (`create_document` for a file, a `propose_…` tool for a change to their records) and then report only what its result confirms. If no such thing was asked for, or the tool is not available, answer again without saying it was done."

    /// Answers the last thing the person said. `history` is the chat so far (only what was said, not the tools'
    /// results of earlier answers). `step` is told each tool as it is called, to show what is going on.
    public static func reply(service: AIService, system: String, history: [ChatTurn], tools: AssistantTools?, step: ((String) -> Void)? = nil) async throws -> AssistantReply {
        var messages: [JSONValue] = [.object([("role", .string("system")), ("content", .string(system))])]
        for turn in history where !turn.content.isEmpty { messages.append(.object([("role", .string(turn.isUser ? "user" : "assistant")), ("content", .string(turn.content))])) }
        let offered = tools?.definitions.map(\.json) ?? []
        var withTools = !offered.isEmpty
        var reply = AssistantReply(text: "")
        var round = 0
        var checked = false
        while round < mostRounds {
            try Task.checkCancellation()
            let message: JSONValue
            do { message = try await service.chat(messages, tools: withTools ? offered : []) } catch let problem as AIProblem {
                if withTools, refusesTools(problem) { withTools = false; reply.toolsUnavailable = true; continue }
                throw problem
            }
            round += 1
            let calls = withTools ? (message["tool_calls"]?.array ?? []).filter { $0["function"]?["name"]?.string != nil } : []
            if calls.isEmpty {
                reply.text = (message["content"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                // what it says it did is held against what the tools really did: said once to the model so that
                // it does the work or takes the words back, and told to the person if the words still stand
                // (asked only where the assistant COULD have done something: with no tool that makes a file or stages
                // a change, as in AI Assist, words like "I've added Bob" are the person's own notes being quoted)
                let canAct = withTools && (tools?.definitions.contains { $0.write } ?? false)
                if canAct, claimsAction(reply.text), !backed(reply.text, by: reply.tools) {
                    reply.unbackedFile = claimsFile(reply.text) && reply.tools.contains(where: succeeded)
                    if withTools, !checked, round < mostRounds {
                        checked = true
                        messages.append(.object([("role", .string("assistant")), ("content", .string(reply.text))]))
                        messages.append(.object([("role", .string("user")), ("content", .string(check))]))
                        continue
                    }
                    reply.unbacked = true
                }
                reply.created = tools?.created ?? []
                reply.proposed = tools?.proposed ?? []
                if reply.text.isEmpty, reply.proposed.isEmpty, reply.created.isEmpty { throw AIProblem("The AI service gave an empty answer.") }
                // (a document was made and nothing was said about it: the chat still shows its card)
                if reply.text.isEmpty, let made = reply.created.last { reply.text = "**\(made.lastPathComponent)** is in your \(MadeDocument.placeWords(made.deletingLastPathComponent()))." }
                return reply
            }
            // the model's own message goes back as it came, so that each result can be matched to its call
            var kept = JSONObject([("role", .string("assistant")), ("content", message["content"] ?? .null), ("tool_calls", .array(calls))])
            if kept["content"]?.isNull == true { kept["content"] = .string("") }
            messages.append(.object(kept))
            for call in calls {
                try Task.checkCancellation()
                let name = call["function"]?["name"]?.string ?? "", written = call["function"]?["arguments"]?.string ?? "{}"
                step?(name)
                var result = await tools?.run(name, arguments: written) ?? #"{"error":"no tools"}"#
                if result.count > mostResult { result = String(result.prefix(mostResult)) + "…[truncated]" }
                reply.tools.append(ToolRecord(name: name, arguments: written, result: result.count > mostKept ? String(result.prefix(mostKept)) + "…[truncated]" : result))
                messages.append(.object([("role", .string("tool")), ("tool_call_id", .string(call["id"]?.string ?? "")), ("content", .string(result))]))
            }
        }
        throw AIProblem("The assistant looked things up \(mostRounds) times in a row without reaching an answer. Try asking in a simpler way.")
    }

    /// AI Polish: one request, no tools; the tidied text comes back.
    public static func polish(service: AIService, _ notes: String) async throws -> String {
        let message = try await service.chat([
            .object([("role", .string("system")), ("content", .string(AssistantWords.polish))]),
            .object([("role", .string("user")), ("content", .string(notes))]),
        ])
        let text = (message["content"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { throw AIProblem("The AI service gave an empty answer.") }
        return text
    }
}
