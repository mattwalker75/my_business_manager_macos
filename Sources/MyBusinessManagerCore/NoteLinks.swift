// Notes that know about the records beside them (version 1.1.0): a note can link to another note or to any
// record Search can find (an invoice, a contact, a document, a meeting, a transaction…), every note shows which
// notes link to it, and a new note can start from a template.
import Foundation

/// A note that links to something.
public struct NoteLink: Equatable, Identifiable {
    public var noteID: Int
    public var title: String
    public var id: Int { noteID }
}

/// Words a new note can start with.
public struct NoteTemplate: Equatable, Identifiable {
    public var name: String
    public var body: String
    /// one of the app's own (it can't be deleted)
    public var builtIn: Bool
    public var id: String { (builtIn ? "app:" : "own:") + name }
}

extension ResourceStore {
    /// The address a note's link to a record holds: where a click leads (the page, and what to tell it),
    /// and WHICH record it is. Where a click leads names one thing only for the pages that open a thing by
    /// its number ("focus|12"). For the others every invoice was `mbm-nav:/invoices`, every entry of an Info
    /// section the same address, every transaction of one counterparty too: the strip under a note then named
    /// the first record with that address, not the one chosen, and two links to two invoices were one
    /// (second review, D2). So the record's own name in Search ("invoice-12", "info-vendors-3") rides along
    /// as `id=`; the app's navigation does not read it.
    public static func address(of hit: SearchHit) -> String {
        let base = AssistantLink.to(hit.page, errand: hit.errand)
        if (hit.errand ?? "").hasPrefix("focus|") { return base }
        let safe = hit.id.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))) ?? ""
        return safe.isEmpty ? base : base + (base.contains("?") ? "&" : "?") + "id=" + safe
    }

    /// The record a link names with `id=`, when it does (a link made before that was added does not).
    static func recordID(in link: String) -> String? {
        guard let query = link.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2, kv[0] == "id", let id = kv[1].removingPercentEncoding, !id.isEmpty { return id }
        }
        return nil
    }

    /// The in-app addresses a note's words link to.
    public static func recordLinks(in body: String) -> [String] {
        var out: [String] = []
        for para in NoteMarkup.read(body) { for run in para.runs { if let link = run.link, AssistantLink(link) != nil, !out.contains(link) { out.append(link) } } }
        return out
    }

    /// The notes whose words link to `address` (a record's, or another note's), by title. `except` leaves a note
    /// out (the note itself).
    public func notesLinking(to address: String, except: Int? = nil) -> [NoteLink] {
        let wanted = address.lowercased()
        var out: [NoteLink] = []
        for note in (try? notes(takingIn: false)) ?? [] where note.id != except {
            let words = body(of: note)
            // (a quick look before the note is read properly: most notes link to nothing)
            guard words.lowercased().contains(wanted) else { continue }
            if ResourceStore.recordLinks(in: words).contains(where: { $0.lowercased() == wanted }) { out.append(NoteLink(noteID: note.id, title: note.title)) }
        }
        return out.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// What a note links to, as the records they are now: each with the words to show for it. A link whose
    /// record is gone is left out.
    public func recordsLinked(from body: String, off: Set<String> = []) -> [SearchHit] {
        let links = ResourceStore.recordLinks(in: body)
        if links.isEmpty { return [] }
        let all = searchEntries(off: off)
        return links.compactMap { link in
            // by the record's own name when the link carries it; an older link by where it leads (the first
            // record with that address, which is all such a link can say)
            let named = ResourceStore.recordID(in: link)
            guard let entry = named.map({ id in all.first { $0.id == id } }) ?? all.first(where: { AssistantLink.to($0.page, errand: $0.errand).lowercased() == link.lowercased() }) else { return nil }
            return SearchHit(id: entry.id, kind: entry.kind, page: entry.page, title: entry.title.isEmpty ? "(untitled)" : entry.title, snippet: "", errand: entry.errand)
        }
    }

    // MARK: templates

    public static let templatesFolder = "Note_Templates"

    static let builtInTemplates: [NoteTemplate] = [
        NoteTemplate(name: "Meeting", body: "## Who was there\n- \n\n## What was discussed\n- \n\n## Decided\n- \n\n## To do\n1. \n", builtIn: true),
        NoteTemplate(name: "Call log", body: "**Who:** \n**When:** \n**About:** \n\n## What was said\n- \n\n## Follow up\n1. \n", builtIn: true),
        NoteTemplate(name: "Decision", body: "## The question\n\n\n## The choices\n1. \n2. \n\n## Decided\n\n\n## Why\n\n", builtIn: true),
    ]

    /// The templates a new note can start from: the app's own, then yours (plain .md files in Note_Templates).
    public func noteTemplates() -> [NoteTemplate] {
        let folder = url(ResourceStore.templatesFolder)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.lowercased().hasSuffix(".md") && !$0.hasPrefix(".") }
        let own = names.compactMap { name -> NoteTemplate? in
            guard let words = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) else { return nil }
            return NoteTemplate(name: (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " "), body: words, builtIn: false)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return ResourceStore.builtInTemplates + own
    }

    /// The file of one of your own templates, found by the name it is shown under (a file put there by hand
    /// may have a space in its name, and capitals of its own); nil when there is none.
    func noteTemplateFile(named name: String) -> URL? {
        let folder = url(ResourceStore.templatesFolder)
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: " ").lowercased()
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.lowercased().hasSuffix(".md") && !$0.hasPrefix(".") }
        return names.sorted().first { ($0 as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ").lowercased() == wanted }.map { folder.appendingPathComponent($0) }
    }

    /// Whether one of your own templates has this name already.
    public func hasNoteTemplate(named name: String) -> Bool { noteTemplateFile(named: name) != nil }

    /// Keeps a note's words as a template of your own. One with the same name is only replaced when
    /// `replacing` says so: the sheet asks first (it was written over without a word; second review, D6).
    public func saveNoteTemplate(name: String, body: String, replacing: Bool = false) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw FileProblem("Give the template a name.") }
        // (a file whose name starts with a dot is hidden: it was saved and then never listed)
        if name.hasPrefix(".") { throw FileProblem("A template's name can't start with a dot.") }
        if ResourceStore.builtInTemplates.contains(where: { $0.name.lowercased() == name.lowercased() }) { throw FileProblem("\"\(name)\" is one of the app's own templates. Choose another name.") }
        let file = try Naming.fileOrFolderName(name) + ".md"
        if let there = noteTemplateFile(named: name) {
            if !replacing { throw FileProblem("There is a template named \"\(name)\" already.") }
            try put(Data(body.utf8), to: there)
            return
        }
        try put(Data(body.utf8), to: url("\(ResourceStore.templatesFolder)/\(file)"))
    }

    public func deleteNoteTemplate(name: String) throws {
        guard let file = noteTemplateFile(named: name) else { throw FileProblem("The template \"\(name)\" is no longer there.") }
        try trash(file)
    }
}
