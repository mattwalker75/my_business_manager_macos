import XCTest
@testable import MyBusinessManagerCore

/// Notes that link to records and start from templates (UP12), and documents that say how long they are kept
/// (UP13). Version 1.1.0.
final class NotesAndDocsFeatureTests: XCTestCase {
    func testANoteLinksToARecordAndEveryNoteKnowsWhatLinksToIt() throws {
        let b = try Bench()
        let f = b.files
        var c = Contact()
        c.name = "Dana Whitfield"
        let dana = try f.saveContact(c)
        try f.addTransaction(date: "2026-12-12", type: "Expense", counterparty: "Dockside Offices", amount: 140_000)
        try f.saveEvent(id: nil, title: "Kickoff", date: "2026-12-29", time: "14:30")
        let plan = try f.createNote(title: "Plan", body: "words")
        // what Search finds is what a note can link to, and each has an address that leads back to it
        let contact = try XCTUnwrap(f.search("Dana").first { $0.page == .contacts })
        XCTAssertEqual(ResourceStore.address(of: contact), "mbm-nav:/contacts?focus=\(dana.id)")
        let txn = try XCTUnwrap(f.search("Dockside").first { $0.page == .ledger })
        let event = try XCTUnwrap(f.search("Kickoff").first { $0.page == .calendar })
        for hit in [contact, txn, event] {
            let link = try XCTUnwrap(AssistantLink(ResourceStore.address(of: hit)), ResourceStore.address(of: hit))
            XCTAssertEqual(link.page, hit.page)
            XCTAssertEqual(link.errand, hit.errand, "the link carries what the page is told, whatever it is")
        }
        XCTAssertFalse(ResourceStore.address(of: txn).contains("|"), "nothing in the address that a note's format would trip over")
        // the note's words hold the link as an ordinary Markdown link, and it reads back as one
        let body = "Call [Dana](\(ResourceStore.address(of: contact))) about [the rent](\(ResourceStore.address(of: txn))) before the [kickoff](\(ResourceStore.address(of: event))).\nSee also [the plan](\(AssistantLink.to(.notes, focus: plan.id))) and [the IRS](https://www.irs.gov)."
        let doc = NoteMarkup.read(body)
        XCTAssertEqual(doc[0].runs.filter { $0.link != nil }.map(\.text), ["Dana", "the rent", "kickoff"], "a link to a record was shown as raw brackets")
        XCTAssertEqual(NoteMarkup.write(doc), body)
        XCTAssertEqual(ResourceStore.recordLinks(in: body).count, 4, "the web address is not a record")
        let tasks = try f.createNote(title: "Tasks", body: body)
        // what it links to, as the records they are now
        XCTAssertEqual(f.recordsLinked(from: body).map(\.kind), ["Contact", "Transaction", "Calendar event", "Note"])
        XCTAssertEqual(f.recordsLinked(from: body).first?.title, "Dana Whitfield")
        XCTAssertEqual(f.recordsLinked(from: body).map(\.page), [.contacts, .ledger, .calendar, .notes])
        // what links here
        XCTAssertEqual(f.notesLinking(to: AssistantLink.to(.notes, focus: plan.id), except: plan.id), [NoteLink(noteID: tasks.id, title: "Tasks")])
        XCTAssertEqual(f.notesLinking(to: ResourceStore.address(of: contact)).map(\.title), ["Tasks"])
        XCTAssertEqual(f.notesLinking(to: AssistantLink.to(.notes, focus: tasks.id), except: tasks.id), [])
        // a link whose record is gone is left out, and the note is as it was
        try f.deleteContact(id: dana.id)
        XCTAssertEqual(f.recordsLinked(from: body).map(\.page), [.ledger, .calendar, .notes])
        XCTAssertEqual(f.body(of: tasks), body)
        // Logins never come up as something to link to
        try f.saveLogin(id: nil, description: "Dana's bank login", url: nil, secret: "hunter2", folder: nil)
        XCTAssertFalse(f.search("Dana").contains { $0.page == .logins })
        // a page turned off holds nothing to link to
        XCTAssertEqual(f.recordsLinked(from: body, off: [Page.ledger.rawValue]).map(\.page), [.calendar, .notes])
    }

    func testANewNoteCanStartFromATemplate() throws {
        let b = try Bench()
        let f = b.files
        XCTAssertEqual(f.noteTemplates().map(\.name), ["Meeting", "Call log", "Decision"])
        XCTAssertTrue(f.noteTemplates().allSatisfy(\.builtIn))
        // each of the app's own reads and writes back unchanged (it is what the editor would save)
        for template in f.noteTemplates() {
            let once = NoteMarkup.write(NoteMarkup.read(template.body))
            XCTAssertEqual(NoteMarkup.write(NoteMarkup.read(once)), once, template.name)
        }
        try f.saveNoteTemplate(name: "Weekly review", body: "## Wins\n- \n\n## Next week\n1. \n")
        try f.saveNoteTemplate(name: "Client call", body: "**Client:** \n")
        XCTAssertEqual(f.noteTemplates().map(\.name), ["Meeting", "Call log", "Decision", "Client call", "Weekly review"])
        XCTAssertTrue(b.exists("Note_Templates/Weekly_review.md"))
        // (one with the same name is replaced only when that is said: the sheet asks first; second review, D6)
        XCTAssertThrowsError(try f.saveNoteTemplate(name: "Weekly review", body: "## Changed\n"))
        try f.saveNoteTemplate(name: "Weekly review", body: "## Changed\n", replacing: true)
        XCTAssertEqual(f.noteTemplates().first { $0.name == "Weekly review" }?.body, "## Changed\n", "one with the same name is replaced")
        XCTAssertThrowsError(try f.saveNoteTemplate(name: " ", body: "x"))
        XCTAssertThrowsError(try f.saveNoteTemplate(name: "meeting", body: "x"), "the app's own can't be written over")
        // a note made from one starts with its words; a template is never taken in as a note
        let made = try f.createNote(title: "Monday", body: try XCTUnwrap(f.noteTemplates().first { $0.name == "Client call" }).body)
        XCTAssertEqual(f.body(of: made), "**Client:** \n")
        XCTAssertEqual(try f.notes().map(\.title), ["Monday"])
        try f.deleteNoteTemplate(name: "Client call")
        XCTAssertEqual(f.noteTemplates().count, 4)
        XCTAssertFalse(b.exists("Note_Templates/Client_call.md"))
    }

    func testADocumentSaysHowLongItIsKeptAndWhatIsPastItsDayIsListed() throws {
        XCTAssertEqual(Retention.suggested(category: "Tax_Returns", added: "2026-04-10"), "2033-12-31", "seven years after its year")
        XCTAssertEqual(Retention.suggested(category: "Bank_Statements", added: "2026-12-26"), "2033-12-31")
        XCTAssertEqual(Retention.suggested(category: "Operating_Agreement", added: "2026-04-10"), Retention.forever)
        XCTAssertEqual(Retention.suggested(category: "Meeting_Minutes", added: "2026-04-10"), Retention.forever)
        XCTAssertNil(Retention.suggested(category: "Contracts", added: "2026-04-10"), "kept while it is in force: the app does not guess")
        XCTAssertNil(Retention.suggested(category: "General", added: "2026-04-10"))
        XCTAssertEqual(Retention.words("2033-12-31"), "Keep until 2033-12-31")
        XCTAssertEqual(Retention.words(Retention.forever), "Keep forever")
        XCTAssertEqual(Retention.words(nil), "")
        let b = try Bench()
        let f = b.files
        let year = try XCTUnwrap(Int(Clock.today().prefix(4)))
        let taxes = try f.addDocument(from: b.file("return.pdf"), category: "Tax_Returns")
        let agreement = try f.addDocument(from: b.file("agreement.pdf"), category: "Operating_Agreement")
        let general = try f.addDocument(from: b.file("misc.txt"), category: "General")
        XCTAssertEqual(try f.documents().first { $0.id == taxes.id }?.keepUntil, "\(year + 7)-12-31", "the usual rule is offered from the start")
        XCTAssertEqual(try f.documents().first { $0.id == agreement.id }?.keepUntil, Retention.forever)
        XCTAssertNil(try f.documents().first { $0.id == general.id }?.keepUntil)
        XCTAssertEqual(try f.documentsPastKeeping(), [])
        // set by hand; an old day puts it on the list, "forever" and nothing never do
        try f.setKeepUntil(documentID: general.id, "2020-12-31")
        try f.setKeepUntil(documentID: taxes.id, "2019-12-31")
        XCTAssertThrowsError(try f.setKeepUntil(documentID: general.id, "2020-02-30"))
        XCTAssertThrowsError(try f.setKeepUntil(documentID: 999, "2020-12-31"))
        XCTAssertEqual(try f.documentsPastKeeping(today: "2026-12-26").map(\.id), [taxes.id, general.id], "the longest past first")
        XCTAssertEqual(try f.documentsPastKeeping(today: "2020-06-01").map(\.id), [taxes.id])
        // changing the rest of a document leaves its day alone
        try f.updateDocument(id: general.id, title: "Misc", notes: "", category: "General", folder: nil, tags: [])
        XCTAssertEqual(try f.documents().first { $0.id == general.id }?.keepUntil, "2020-12-31")
        try f.setKeepUntil(documentID: general.id, "")
        XCTAssertNil(try f.documents().first { $0.id == general.id }?.keepUntil)
        // the usual rule for the ones that say nothing: only where there is one
        var rows = try f.rows(ResourceStore.documentsFile)
        for i in rows.indices { rows[i]["keep_until"] = nil }
        try f.write(rows, to: ResourceStore.documentsFile)
        XCTAssertEqual(try f.suggestKeepUntil(), 2)
        XCTAssertEqual(try f.suggestKeepUntil(), 0)
        XCTAssertNil(try f.documents().first { $0.id == general.id }?.keepUntil)
        // nothing is ever deleted by the list itself
        XCTAssertEqual(try f.documents().count, 3)
    }
}
