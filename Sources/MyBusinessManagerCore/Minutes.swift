// Meeting minutes. Each meeting is one file, Meeting_Minutes/YY_MM_DD[_subtitle][_2].json, holding everything
// about it exactly as the web version wrote it; the files are the list. Meeting_Minutes/folders.json holds the
// page's folders.
import Foundation

public struct Vote: Equatable {
    public var motion = ""
    public var movedBy = ""
    public var secondedBy = ""
    public var inFavor: [String] = []
    public var opposed: [String] = []
    public var abstained: [String] = []
    public var result = ""
    public init() {}
}

/// How one person voted on a motion.
public enum VoteSide: String, CaseIterable, Identifiable {
    case inFavor, opposed, abstained
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .inFavor: return "For"
        case .opposed: return "Against"
        case .abstained: return "Abstained"
        }
    }
}

/// The rules of a motion (Matt, December 2026): the one who moved it can't also second it; the mover and the
/// seconder are not listed under For, Against or Abstained; and a person is in one of those three at most.
extension Vote {
    public func names(_ side: VoteSide) -> [String] {
        switch side {
        case .inFavor: return inFavor
        case .opposed: return opposed
        case .abstained: return abstained
        }
    }
    private mutating func put(_ names: [String], _ side: VoteSide) {
        switch side {
        case .inFavor: inFavor = names
        case .opposed: opposed = names
        case .abstained: abstained = names
        }
    }

    /// Who is asked how they voted: everyone attending but the mover and the seconder (and anyone already
    /// recorded who has since left the list of attendees, so that they can be seen and taken out).
    public func voters(among attendees: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for name in attendees + inFavor + opposed + abstained where name != movedBy && name != secondedBy && !name.isEmpty {
            if seen.insert(name).inserted { out.append(name) }
        }
        return out
    }

    /// Who can be chosen as the mover (`forSeconder` false) or the seconder: everyone attending but the other one.
    public func candidates(among attendees: [String], forSeconder: Bool) -> [String] {
        let other = forSeconder ? movedBy : secondedBy, now = forSeconder ? secondedBy : movedBy
        var seen = Set<String>(), out: [String] = []
        for name in attendees + [now] where !name.isEmpty && name != other { if seen.insert(name).inserted { out.append(name) } }
        return out
    }

    public func side(of name: String) -> VoteSide? { VoteSide.allCases.first { names($0).contains(name) } }

    /// Records how one person voted; nil takes them out of all three.
    public mutating func set(_ name: String, to side: VoteSide?) {
        for s in VoteSide.allCases { put(names(s).filter { $0 != name }, s) }
        if let side, name != movedBy, name != secondedBy, !name.isEmpty { put(names(side) + [name], side) }
    }

    /// Everyone who may vote goes to one side (and so leaves the other two).
    public mutating func setEveryone(_ side: VoteSide, among attendees: [String]) {
        let all = voters(among: attendees)
        for s in VoteSide.allCases { put(s == side ? all : [], s) }
    }

    /// No one on this side.
    public mutating func clear(_ side: VoteSide) { put([], side) }

    public mutating func setMover(_ name: String) {
        movedBy = name
        if !name.isEmpty, secondedBy == name { secondedBy = "" }
        tidy()
    }
    public mutating func setSeconder(_ name: String) {
        secondedBy = name == movedBy ? "" : name
        tidy()
    }

    /// Makes the three lists follow the rules: no mover, no seconder, no one twice.
    public mutating func tidy() {
        if !movedBy.isEmpty, secondedBy == movedBy { secondedBy = "" }
        var seen: Set<String> = [movedBy, secondedBy, ""]
        for s in VoteSide.allCases { put(names(s).filter { seen.insert($0).inserted }, s) }
    }

    /// "For 3 · Against 1 · Abstained 0"
    public var tally: String { VoteSide.allCases.map { "\($0.label) \(names($0).count)" }.joined(separator: " · ") }
}

public struct ActionItem: Equatable {
    public var description = ""
    public var owner = ""
    /// YYYY-MM-DD, or nothing
    public var due = ""
    public init() {}
}

public struct Attendee: Equatable {
    public var name: String
    public var boardMember: Bool
    public var title: String?
    public init(name: String, boardMember: Bool, title: String?) { self.name = name; self.boardMember = boardMember; self.title = title }
}

public struct Minutes: Identifiable, Equatable {
    public var id: Int = 0
    public var subtitle = ""
    /// YYYY-MM-DD
    public var meetingDate = ""
    public var location = ""
    /// "10:00 AM", or nothing
    public var startTime = ""
    public var adjournTime = ""
    /// yes, no, or not said
    public var quorumPresent: Bool?
    public var attendees: [String] = []
    public var attendeeDetails: [Attendee] = []
    public var guests: [String] = []
    public var notes = ""
    public var votes: [Vote] = []
    public var actionItems: [ActionItem] = []
    /// YYYY-MM-DD, or nothing
    public var nextMeeting = ""
    public var recordedBy = ""
    public var folderID: Int?
    /// inside the resource's folder: "Meeting_Minutes/26_08_25_Board_sync.json"
    public var filePath = ""
    public var createdAt = ""
    public var updatedAt = ""

    public init() {}

    init?(_ json: JSONValue, path: String) {
        guard let id = json["minutesId"]?.int, let date = json["meetingDate"]?.string else { return nil }
        self.id = id
        meetingDate = String(date.prefix(10))
        filePath = path
        subtitle = json["subtitle"]?.string ?? ""
        location = json["location"]?.string ?? ""
        startTime = json["startTime"]?.string ?? ""
        adjournTime = json["adjournTime"]?.string ?? ""
        quorumPresent = json["quorumPresent"]?.bool
        attendees = (json["attendees"]?.array ?? []).compactMap(\.string)
        attendeeDetails = (json["attendeeDetails"]?.array ?? []).compactMap { a in
            guard let name = a["name"]?.string, !name.isEmpty else { return nil }
            return Attendee(name: name, boardMember: a["boardMember"]?.bool ?? false, title: a["title"]?.string)
        }
        guests = (json["guests"]?.array ?? []).compactMap(\.string)
        notes = json["notesMd"]?.string ?? ""
        votes = (json["votes"]?.array ?? []).map { v in
            var vote = Vote()
            vote.motion = v["motion"]?.string ?? ""
            vote.movedBy = v["movedBy"]?.string ?? ""
            vote.secondedBy = v["secondedBy"]?.string ?? ""
            vote.inFavor = (v["inFavor"]?.array ?? []).compactMap(\.string)
            vote.opposed = (v["opposed"]?.array ?? []).compactMap(\.string)
            vote.abstained = (v["abstained"]?.array ?? []).compactMap(\.string)
            vote.result = v["result"]?.string ?? ""
            return vote
        }
        actionItems = (json["actionItems"]?.array ?? []).map { a in
            var item = ActionItem()
            item.description = a["description"]?.string ?? ""
            item.owner = a["owner"]?.string ?? ""
            item.due = a["due"]?.string ?? ""
            return item
        }
        nextMeeting = json["nextMeeting"]?.string ?? ""
        recordedBy = json["recordedBy"]?.string ?? ""
        folderID = json["folderId"]?.int
        createdAt = json["createdAt"]?.string ?? ""
        updatedAt = json["updatedAt"]?.string ?? createdAt
    }

    private static func text(_ s: String) -> JSONValue {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? .null : .string(t)
    }
    private static func names(_ list: [String]) -> JSONValue { .array(list.map { .string($0) }) }

    var json: JSONValue {
        .object([
            ("minutesId", .int(id)), ("subtitle", Minutes.text(subtitle)), ("meetingDate", .string(meetingDate)), ("location", Minutes.text(location)),
            ("startTime", Minutes.text(startTime)), ("adjournTime", Minutes.text(adjournTime)), ("quorumPresent", quorumPresent.map { .bool($0) } ?? .null),
            ("attendees", Minutes.names(attendees)),
            ("attendeeDetails", .array(attendeeDetails.map { .object([("name", .string($0.name)), ("boardMember", .bool($0.boardMember)), ("title", .optional($0.title))]) })),
            ("guests", Minutes.names(guests)), ("notesMd", notes.isEmpty ? .null : .string(notes)),
            ("votes", .array(votes.map { .object([("motion", .string($0.motion)), ("movedBy", Minutes.text($0.movedBy)), ("secondedBy", Minutes.text($0.secondedBy)),
                                                  ("inFavor", Minutes.names($0.inFavor)), ("opposed", Minutes.names($0.opposed)), ("abstained", Minutes.names($0.abstained)),
                                                  ("result", Minutes.text($0.result))]) })),
            ("actionItems", .array(actionItems.map { .object([("description", .string($0.description)), ("owner", Minutes.text($0.owner)), ("due", Minutes.text($0.due))]) })),
            ("nextMeeting", Minutes.text(nextMeeting)), ("recordedBy", Minutes.text(recordedBy)), ("folderId", folderID.map { .int($0) } ?? .null),
            ("filePath", .string(filePath)), ("createdAt", .string(createdAt)), ("updatedAt", .string(updatedAt)),
        ])
    }

    /// "August 25, 2026" for the meeting's day.
    public var dayInWords: String {
        let parts = meetingDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return meetingDate }
        let months = DateFormatter().monthSymbols ?? []
        return months.count == 12 ? "\(months[parts[1] - 1]) \(parts[2]), \(parts[0])" : meetingDate
    }
    /// What the meeting is called in lists: its day, and its subtitle when it has one.
    public var heading: String { subtitle.trimmingCharacters(in: .whitespaces).isEmpty ? dayInWords : "\(dayInWords) — \(subtitle)" }
}

extension ResourceStore {
    static let minutesFolder = "Meeting_Minutes"

    /// Every meeting, the latest first. A file that can't be read is left out (and left alone).
    public func minutes() throws -> [Minutes] {
        let top = url(ResourceStore.minutesFolder)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: top.path)) ?? []).filter { $0.hasSuffix(".json") && $0 != "folders.json" && !$0.hasPrefix(".") }
        var out: [Minutes] = []
        for name in names {
            guard let bytes = try? Data(contentsOf: top.appendingPathComponent(name)), let json = try? JSON.parse(bytes),
                  let m = Minutes(json, path: "\(ResourceStore.minutesFolder)/\(name)") else { continue }
            out.append(m)
        }
        return out.sorted { $0.meetingDate != $1.meetingDate ? $0.meetingDate > $1.meetingDate : $0.id > $1.id }
    }

    /// "Board sync!" → "Board_sync": what a subtitle becomes in a file name.
    static func fileWords(_ s: String) -> String {
        var out = ""
        var lastUnderscore = false
        for scalar in s.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            let ok = (scalar.value < 128 && (CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-"))
            if ok { out.unicodeScalars.append(scalar); lastUnderscore = false } else if !lastUnderscore { out += "_"; lastUnderscore = true }
        }
        while out.hasPrefix("_") { out.removeFirst() }
        while out.hasSuffix("_") { out.removeLast() }
        return String(out.prefix(60))
    }

    private func freeMinutesName(date: String, subtitle: String, keeping current: String?) -> String {
        let parts = date.split(separator: "-").map(String.init)
        var base = "\(parts[0].suffix(2))_\(parts[1])_\(parts[2])"
        let words = ResourceStore.fileWords(subtitle)
        if !words.isEmpty { base += "_\(words)" }
        let top = url(ResourceStore.minutesFolder)
        var candidate = "\(base).json", n = 1
        while candidate != current, FileManager.default.fileExists(atPath: top.appendingPathComponent(candidate).path), n < 1000 {
            n += 1
            candidate = "\(base)_\(n).json"
        }
        return candidate
    }

    /// The people marked as board members on the Info page, with their roles (BusinessInfo/owners.json).
    public func boardRoles() -> [String: String?] {
        var out: [String: String?] = [:]
        for row in (try? rows("BusinessInfo/owners.json")) ?? [] {
            let board = row["is_board_member"]?.bool ?? ((row["is_board_member"]?.int ?? 0) != 0)
            guard board, let name = row["name"]?.string?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
            let role = row["role"]?.string?.trimmingCharacters(in: .whitespaces)
            out[name] = (role?.isEmpty == false) ? role : nil
        }
        return out
    }

    /// Everyone on the Info page's owners list, for choosing who was there.
    public func ownerNames() -> [String] {
        ((try? rows("BusinessInfo/owners.json")) ?? []).compactMap { $0["name"]?.string?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Checks and tidies what was typed: real dates, no empty names, no motion or action item without words.
    private func tidied(_ input: Minutes) throws -> Minutes {
        var m = input
        m.meetingDate = String(m.meetingDate.trimmingCharacters(in: .whitespaces).prefix(10))
        if m.meetingDate.isEmpty { throw FileProblem("Give the meeting a date.") }
        if !Clock.isRealDay(m.meetingDate) { throw FileProblem("\"\(input.meetingDate)\" isn't a real date.") }
        m.nextMeeting = m.nextMeeting.trimmingCharacters(in: .whitespaces)
        if !m.nextMeeting.isEmpty, !Clock.isRealDay(m.nextMeeting) { throw FileProblem("The next meeting date \"\(m.nextMeeting)\" isn't a real date.") }
        m.attendees = m.attendees.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        m.guests = m.guests.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        m.votes = m.votes.filter { !$0.motion.trimmingCharacters(in: .whitespaces).isEmpty }
        m.actionItems = m.actionItems.filter { !$0.description.trimmingCharacters(in: .whitespaces).isEmpty }
        for i in m.actionItems.indices {
            m.actionItems[i].due = m.actionItems[i].due.trimmingCharacters(in: .whitespaces)
            if !m.actionItems[i].due.isEmpty, !Clock.isRealDay(m.actionItems[i].due) { throw FileProblem("The due date \"\(m.actionItems[i].due)\" isn't a real date.") }
        }
        if let folder = m.folderID, !(try folders(.minutes)).contains(where: { $0.id == folder }) { throw FileProblem("That folder is no longer there.") }
        let board = boardRoles()
        m.attendeeDetails = m.attendees.map { name in
            if let role = board[name] { return Attendee(name: name, boardMember: true, title: role) }
            return Attendee(name: name, boardMember: false, title: nil)
        }
        return m
    }

    /// Saves a meeting: a new one when its number is 0, else the one with that number. When the day or the subtitle
    /// changes, its file is renamed to match.
    @discardableResult
    public func saveMinutes(_ input: Minutes) throws -> Minutes {
        try mustBeThere()
        var m = try tidied(input)
        let all = try minutes()
        let stamp = Clock.stamp()
        var oldPath: String?
        var keepsItsFile = false
        var moved: [Int: Int]?                                // where each action item of the saved minutes is now
        if m.id == 0 {
            // (the files are the list, so the highest number in them counts too)
            m.id = try newID("meeting_minutes", among: all.map { JSONObject([("minutes_id", .int($0.id))]) }, key: "minutes_id")
            m.createdAt = stamp
        } else {
            // (by its file first: two files can carry one number when one was copied in the Finder, and the
            // one that was opened is the one to save)
            guard let before = all.first(where: { $0.id == m.id && $0.filePath == m.filePath }) ?? all.first(where: { $0.id == m.id })
            else { throw FileProblem("Those minutes are no longer there.") }
            // Who held which office is as it was at the meeting: someone who was already attending keeps what
            // the minutes say of them; only a name added now is looked up on the Info page as it is today.
            // (Any save of old minutes, a typing slip put right, rewrote everyone's office from today's.)
            let asRecorded = Dictionary(before.attendeeDetails.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
            m.attendeeDetails = m.attendeeDetails.map { asRecorded[$0.name] ?? $0 }
            moved = ResourceStore.places(of: before.actionItems, in: m.actionItems)
            m.createdAt = before.createdAt
            oldPath = before.filePath
            keepsItsFile = before.meetingDate == m.meetingDate
                && before.subtitle.trimmingCharacters(in: .whitespaces) == m.subtitle.trimmingCharacters(in: .whitespaces)
        }
        m.updatedAt = stamp
        if keepsItsFile, let oldPath {
            m.filePath = oldPath
        } else {
            let name = freeMinutesName(date: m.meetingDate, subtitle: m.subtitle, keeping: oldPath.map { ($0 as NSString).lastPathComponent })
            m.filePath = "\(ResourceStore.minutesFolder)/\(name)"
        }
        try put(JSON.data(m.json), to: url(m.filePath), mode: 0o600)
        if let oldPath, oldPath != m.filePath { removeFile(url(oldPath)) }
        if let moved { try? rekeyActionItems(ofMinutes: m.id, moved) }
        return m
    }

    /// Where each action item of a meeting as it was saved is in the list as it is now: the same task and owner,
    /// in order (the due date may have been moved). One that was taken out is not in the answer.
    static func places(of before: [ActionItem], in now: [ActionItem]) -> [Int: Int] {
        var out: [Int: Int] = [:], taken = Set<Int>()
        for (old, item) in before.enumerated() {
            if let new = now.indices.first(where: { !taken.contains($0) && now[$0].description == item.description && now[$0].owner == item.owner }) {
                out[old] = new
                taken.insert(new)
            }
        }
        return out
    }

    /// An action item that was marked complete is remembered by its place in the meeting's list. When the list
    /// changes (one is taken out, they are put in another order), what was remembered follows each item to its
    /// new place, and goes with one that was taken out. Left as it was, deleting the first of two items made
    /// the second one "done", and hid it from the Dashboard and the Calendar.
    private func rekeyActionItems(ofMinutes id: Int, _ moved: [Int: Int]) throws {
        let all = try rows(ResourceStore.completionsFile)
        var changed = false
        let kept: [JSONObject] = all.compactMap { row in
            guard row["source_kind"]?.string == "action_item", let source = row["source_id"]?.string else { return row }
            let parts = source.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, parts[0] == id else { return row }
            guard let now = moved[parts[1]] else { changed = true; return nil }
            if now == parts[1] { return row }
            changed = true
            var out = row
            out["source_id"] = .string("\(id):\(now)")
            return out
        }
        if changed { try write(kept, to: ResourceStore.completionsFile) }
    }

    /// Takes a meeting away: its file goes to the Trash. `path` says which file when it is known (two files
    /// can carry one number: `repairMinutesNumbers`).
    public func deleteMinutes(id: Int, path: String? = nil) throws {
        let all = try minutes()
        guard let m = all.first(where: { $0.id == id && $0.filePath == path }) ?? (path == nil ? all.first(where: { $0.id == id }) : nil) else {
            if path != nil { throw FileProblem("Those minutes are no longer there.") }
            return
        }
        try trash(url(m.filePath))
    }

    /// Two meeting files with the same number (one was copied in the Finder, or came back from a backup beside
    /// the one that was there): the page shows both, but everything that finds a meeting by its number found
    /// only the first, so Save wrote over the wrong file and Delete took the wrong one. The one made first keeps
    /// the number (what is remembered about its action items goes by it); every other one gets a number of its
    /// own, written into its file and nothing else in it changed. Gives back the files that were renumbered.
    @discardableResult
    public func repairMinutesNumbers() throws -> [String] {
        let all = try minutes()
        let shared = Dictionary(grouping: all, by: \.id).filter { $0.value.count > 1 }
        if shared.isEmpty { return [] }
        try mustBeThere()
        var known = all.map(\.id)
        var renumbered: [String] = []
        for id in shared.keys.sorted() {
            // the first made keeps it; made at the same moment (a plain copy), the shorter file name is the original
            let group = shared[id]!.sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                let a = ($0.filePath as NSString).lastPathComponent, b = ($1.filePath as NSString).lastPathComponent
                return a.count != b.count ? a.count < b.count : a < b
            }
            for copy in group.dropFirst() {
                let at = url(copy.filePath)
                guard let bytes = try? Data(contentsOf: at), var object = (try? JSON.parse(bytes))?.object else { continue }
                let fresh = try newID("meeting_minutes", among: known.map { JSONObject([("minutes_id", .int($0))]) }, key: "minutes_id")
                known.append(fresh)
                object["minutesId"] = .int(fresh)
                try put(JSON.data(.object(object)), to: at, mode: 0o600)
                renumbered.append((copy.filePath as NSString).lastPathComponent)
            }
        }
        return renumbered
    }

    /// The name a meeting's PDF is saved under: Harbor_Lane_Studio_LLC_Meeting_Minutes_2026_08_25_Board_sync.pdf
    public func minutesPDFName(_ m: Minutes) -> String {
        let words = ResourceStore.fileWords(m.subtitle)
        return "\(ResourceStore.fileWords(resource.name))_Meeting_Minutes_\(m.meetingDate.replacingOccurrences(of: "-", with: "_"))\(words.isEmpty ? "" : "_\(words)").pdf"
    }
}
