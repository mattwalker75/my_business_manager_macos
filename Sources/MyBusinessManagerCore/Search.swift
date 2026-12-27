// Search: one box over everything a resource holds, read from its files each time (there is no index to keep in
// step). Logins & Secrets are never searched, on purpose: secrets stay out of it, as in the web version.
import Foundation

public struct SearchHit: Identifiable, Equatable {
    public var id: String
    /// "Note", "Document", "Transaction" …
    public var kind: String
    public var page: Page
    public var title: String
    /// the words around what was found
    public var snippet: String
    /// what to tell the page so that it shows the thing found (a section of the Info page, a transaction)
    public var errand: String?
}

/// One thing that can be found: its title and all its words.
public struct SearchEntry: Identifiable, Equatable {
    public var id: String
    public var kind: String
    public var page: Page
    public var title: String
    public var body: String
    public var errand: String?
}

public enum Search {
    /// The words of a question, lowercased; nothing shorter than two letters.
    public static func words(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init).filter { $0.count >= 2 }
    }

    /// The text around the first word found, about `width` characters, on one line.
    public static func snippet(_ text: String, for words: [String], width: Int = 150) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        let lower = flat.lowercased()
        guard let word = words.first(where: { lower.contains($0) }), let found = lower.range(of: word) else { return String(flat.prefix(width)) }
        let at = lower.distance(from: lower.startIndex, to: found.lowerBound)
        var start = max(0, at - width / 3)
        // begin at the start of a word, not in the middle of one
        if start > 0, let space = flat[flat.index(flat.startIndex, offsetBy: start)..<flat.index(flat.startIndex, offsetBy: at)].firstIndex(of: " ") {
            start = flat.distance(from: flat.startIndex, to: space) + 1
        }
        let end = min(flat.count, start + width)
        let from = flat.index(flat.startIndex, offsetBy: start), to = flat.index(flat.startIndex, offsetBy: end)
        return (start > 0 ? "…" : "") + flat[from..<to].trimmingCharacters(in: .whitespaces) + (end < flat.count ? "…" : "")
    }
}

extension ResourceStore {
    /// Everything that holds every word of the question, those with it in their title first. `off` holds the pages
    /// and Info groups turned off for the resource: what they hold is not searched. `documentText` gives the words
    /// inside a document's file when they can be read (the app reads PDFs and Word files; plain text is read here).
    public func search(_ query: String, off: Set<String> = [], limit: Int = 200, documentText: ((URL) -> String?)? = nil) -> [SearchHit] {
        let words = Search.words(query)
        guard !words.isEmpty else { return [] }
        var strong: [SearchHit] = [], weak: [SearchHit] = []
        for e in searchEntries(off: off, documentText: documentText) {
            let t = e.title.lowercased(), all = t + "\n" + e.body.lowercased()
            guard words.allSatisfy({ all.contains($0) }) else { continue }
            let inTitle = words.allSatisfy { t.contains($0) }
            let hit = SearchHit(id: e.id, kind: e.kind, page: e.page, title: e.title.isEmpty ? "(untitled)" : e.title, snippet: Search.snippet(e.body.isEmpty ? e.title : e.body, for: words), errand: e.errand)
            if inTitle { strong.append(hit) } else { weak.append(hit) }
        }
        return Array((strong + weak).prefix(limit))
    }

    /// Everything of the resource that can be found, as a title and its words: what Search looks through, and what
    /// "search by meaning" is built from. Logins & Secrets are never part of it.
    public func searchEntries(off: Set<String> = [], documentText: ((URL) -> String?)? = nil) -> [SearchEntry] {
        var out: [SearchEntry] = []
        func consider(_ id: String, _ kind: String, _ page: Page, title: String, body: String, errand: String? = nil) {
            out.append(SearchEntry(id: id, kind: kind, page: page, title: title, body: body, errand: errand))
        }
        func on(_ page: Page) -> Bool { !off.contains(page.rawValue) }
        let type = resource.type

        if on(.notes) { for n in (try? notes(takingIn: false)) ?? [] { consider("note-\(n.id)", "Note", .notes, title: n.title, body: body(of: n) + "\n" + n.tags.joined(separator: " "), errand: "focus|\(n.id)") } }
        if on(.meetingMinutes), type != .personal {
            for m in (try? minutes()) ?? [] {
                let body = [m.notes, m.location, m.attendees.joined(separator: ", "), m.guests.joined(separator: ", "), m.votes.map(\.motion).joined(separator: "\n"),
                            m.actionItems.map { "\($0.description) \($0.owner)" }.joined(separator: "\n")].joined(separator: "\n")
                consider("minutes-\(m.id)", "Meeting minutes", .meetingMinutes, title: "Minutes \(m.meetingDate)" + (m.subtitle.isEmpty ? "" : " · \(m.subtitle)"), body: body, errand: "focus|\(m.id)")
            }
        }
        if on(.documents) {
            for d in (try? documents()) ?? [] {
                let file = url(d.filePath)
                var inside = ""
                let ending = file.pathExtension.lowercased()
                // (the 1099 file for the IRS, or an export of Logins, kept as a document: found by its title, never by what it holds)
                if ResourceStore.isPrivateName(d.originalFilename) || ResourceStore.isPrivateName(file.lastPathComponent) { inside = "" }
                else if FileWords.plainEndings.contains(ending), d.byteSize < 2_000_000 { inside = FileWords.read(file) ?? "" }
                else if d.byteSize < 30_000_000 { inside = FileWords.read(file, with: documentText) ?? "" }
                consider("doc-\(d.id)", "Document", .documents, title: d.title, body: [d.notes ?? "", d.category, d.originalFilename, d.tags.joined(separator: " "), inside].joined(separator: "\n"), errand: "focus|\(d.id)")
            }
        }
        // (a picture's own words, a photographed receipt say, when the app has read them: `documentText`)
        if on(.images) { for p in (try? pictures()) ?? [] { consider("image-\(p.id)", "Image", .images, title: p.title, body: [p.notes ?? "", p.originalFilename, p.tags.joined(separator: " "), documentText?(url(p.filePath)) ?? ""].joined(separator: "\n"), errand: "focus|\(p.id)") } }
        if on(.lists) {
            for l in (try? checklists()) ?? [] {
                consider("list-\(l.id)", "List", .lists, title: l.title, body: ((try? items(ofList: l.id)) ?? []).map(\.text).joined(separator: "\n"))
            }
        }
        if on(.ledger) {
            for t in (try? transactions()) ?? [] {
                consider("txn-\(t.id)", "Transaction", .ledger, title: "\(t.counterparty) · \(InfoValue.money(t.amountCents))",
                         body: [t.date, t.type, t.category ?? "", t.notes ?? "", t.bankDescription ?? "", Cents.plain(abs(t.amountCents))].filter { !$0.isEmpty }.joined(separator: " · "),
                         errand: "find|\(t.counterparty)")
            }
        }
        if on(.invoices), type != .personal {
            for i in (try? invoices()) ?? [] {
                consider("invoice-\(i.id)", "Invoice", .invoices, title: "Invoice \(i.number) · \(i.customerLine)", body: [i.customerName, i.status, i.notes ?? "", InfoValue.money(i.totalCents)].joined(separator: "\n"))
            }
        }
        if on(.bills) {
            for b in (try? bills()) ?? [] {
                consider("bill-\(b.id)", "Bill", .bills, title: (b.number.map { "Bill \($0) · " } ?? "Bill · ") + b.vendorName, body: [b.status, b.notes ?? "", b.category ?? "", InfoValue.money(b.amountCents)].joined(separator: "\n"))
            }
        }
        if on(.contacts) {
            for c in (try? contacts()) ?? [] {
                consider("contact-\(c.id)", "Contact", .contacts, title: c.name, body: [c.businessName, c.phone, c.email, c.address, c.websiteURL, c.socialURL, c.notes].compactMap { $0 }.joined(separator: "\n"), errand: "focus|\(c.id)")
            }
        }
        if on(.productsServices), type == .business {
            for item in (try? catalog()) ?? [] {
                consider("item-\(item.id)", item.kind == "service" ? "Service" : "Product", .productsServices, title: item.name, body: [item.sku, item.description, item.notes, item.productURL].compactMap { $0 }.joined(separator: "\n"))
            }
        }
        if on(.bookmarks) {
            for b in Bookmarks.flat((try? bookmarks()) ?? []) where !b.isFolder {
                consider("bookmark-\(b.id)", "Bookmark", .bookmarks, title: b.title, body: [b.url ?? "", b.notes ?? ""].joined(separator: "\n"))
            }
        }
        if on(.calendar) {
            for e in (try? events()) ?? [] { consider("event-\(e.id)", "Calendar event", .calendar, title: e.title, body: [e.date, e.time.map(TimeOfDay.shown) ?? "", e.notes ?? ""].joined(separator: " · "), errand: "day|\(e.date)") }
        }
        if on(.businessInfo) {
            for section in InfoRegistry.sections(for: type) where !off.contains("bigroup:\(section.groupKey)") {
                let rows: [JSONObject] = section.isSingleton ? (((try? infoRecord(section)) ?? nil).map { [$0] } ?? []) : ((try? self.rows(section.file)) ?? [])
                for (i, row) in rows.enumerated() {
                    let values = section.fields.compactMap { f -> String? in
                        let v = InfoValue.shown(row, f)
                        return v == "—" || f.kind == .bool ? nil : "\(f.label): \(v)"
                    }
                    let title = section.isSingleton ? section.label : (section.fields.first.map { InfoValue.shown(row, $0) } ?? section.label)
                    consider("info-\(section.name)-\(row[section.pk]?.int ?? i)", section.label, .businessInfo, title: title, body: values.joined(separator: "\n"), errand: "section|\(section.name)")
                }
            }
        }
        return out
    }
}
