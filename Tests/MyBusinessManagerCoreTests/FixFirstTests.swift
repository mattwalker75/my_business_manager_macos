import XCTest
@testable import MyBusinessManagerCore

/// The "fix first" findings of the review of December 26, 2026 that live in the core (A8, D7, E3, E6, E7, E12),
/// fixed in version 1.1.0.
final class FixFirstTests: XCTestCase {
    func testAStoreWhoseFolderHasGoneWritesNothing() throws {
        let b = try Bench()
        let old = b.files                                      // as a form left open in another window holds it
        try old.saveLogin(id: nil, description: "Before", url: nil, secret: "one", folder: nil)
        try b.store.renameResource(id: old.resource.id, to: "Acme Holdings LLC")
        let was = b.root.appendingPathComponent("Acme_LLC")
        XCTAssertFalse(FileManager.default.fileExists(atPath: was.path))
        // every way of saving through the old store is refused, and the old folder is not made again
        XCTAssertThrowsError(try old.saveLogin(id: nil, description: "After", url: nil, secret: "hunter2", folder: nil)) { XCTAssertTrue("\($0)".contains("no longer where it was"), "\($0)") }
        XCTAssertThrowsError(try old.createNote(title: "Stranded", body: "words"))
        XCTAssertThrowsError(try old.addTransaction(date: "2026-12-26", type: "Expense", counterparty: "X", amount: 100))
        XCTAssertThrowsError(try old.createConversation())
        var minutes = Minutes()
        minutes.meetingDate = "2026-12-26"
        XCTAssertThrowsError(try old.saveMinutes(minutes))
        XCTAssertFalse(FileManager.default.fileExists(atPath: was.path), "the old folder was made again, with the secret in it")
        // the resource as it is now has what was saved before, and takes new things
        let now = ResourceStore(b.store, try XCTUnwrap(b.store.loadResources().first))
        XCTAssertEqual(try now.logins().map(\.title), ["Before"])
        XCTAssertNoThrow(try now.createNote(title: "Fine", body: "words"))
        // a deleted resource: the same
        try b.store.deleteResource(id: now.resource.id)
        XCTAssertThrowsError(try now.createNote(title: "After the delete", body: "words"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: now.folder.path))
    }

    func testASettingsFileThatCannotBeReadIsKeptBesideTheNewOne() throws {
        let b = try Bench()
        XCTAssertNil(b.store.settingsProblem(), "no file yet is not a problem")
        var settings = b.store.loadSettings()
        settings.ai.model = "my-model"
        try b.store.saveSettings(settings)
        XCTAssertNil(b.store.settingsProblem())
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.root.appendingPathComponent(DataStore.damagedSettings).path), "a good file leaves no copy")
        // cut off half way through being written by something else
        let damaged = #"{"ai": {"enabled": true, "provider": {"baseUrl": "http://localhost:1234/v1", "model": "my-mod"#
        try Data(damaged.utf8).write(to: b.root.appendingPathComponent("settings.json"))
        XCTAssertNotNil(b.store.settingsProblem())
        XCTAssertEqual(b.store.loadSettings().ai.model, AppSettings().ai.model, "the app's own settings are shown")
        try b.store.saveSettings(b.store.loadSettings())
        XCTAssertEqual(try String(contentsOf: b.root.appendingPathComponent(DataStore.damagedSettings), encoding: .utf8), damaged, "what it held was lost for good at the next Save")
        XCTAssertNil(b.store.settingsProblem())
        for notSettings in ["[1, 2]", "\"words\"", "12"] {
            try Data(notSettings.utf8).write(to: b.root.appendingPathComponent("settings.json"))
            XCTAssertNotNil(b.store.settingsProblem(), notSettings)
        }
    }

    func testSavingOldMinutesKeepsWhoHeldWhichOfficeAndWhichActionItemsAreDone() throws {
        let b = try Bench()
        let f = b.files
        let owners = try XCTUnwrap(InfoRegistry.section("owners", for: .business))
        let dana = try f.saveInfoRow(owners, id: nil, ["name": "Dana Whitfield", "is_board_member": "true", "role": "President"])
        var m = Minutes()
        m.meetingDate = "2026-03-10"
        m.subtitle = "Board"
        m.attendees = ["Dana Whitfield", "A Guest Member"]
        var first = ActionItem(); first.description = "Send the budget"; first.owner = "Dana"; first.due = "2026-12-20"
        var second = ActionItem(); second.description = "Renew the policy"; second.owner = "Sam"; second.due = "2026-12-20"
        var third = ActionItem(); third.description = "Book the room"; third.owner = "Sam"; third.due = "2026-12-22"
        m.actionItems = [first, second, third]
        var saved = try f.saveMinutes(m)
        XCTAssertEqual(saved.attendeeDetails.first?.title, "President")
        // the Info page changes later
        _ = try f.saveInfoRow(owners, id: dana[owners.pk]?.int, ["name": "Dana Whitfield", "is_board_member": "true", "role": "Treasurer"])
        saved.notes += "\na typing slip put right"
        saved.attendees.append("Sam Ortiz")
        let again = try f.saveMinutes(saved)
        XCTAssertEqual(again.attendeeDetails.first { $0.name == "Dana Whitfield" }?.title, "President", "any save of old minutes rewrote everyone's office from today's")
        XCTAssertNotNil(again.attendeeDetails.first { $0.name == "Sam Ortiz" }, "a name added now is looked up as of today")

        // the first action item is completed, then taken out of the minutes: the second is still to do
        func open() -> [String] { f.reminders(to: "2030-01-01", today: "2026-12-01").filter { $0.kind == "action_item" }.map(\.title) }
        XCTAssertEqual(open(), ["Send the budget", "Renew the policy", "Book the room"])
        try f.completeReminder(try XCTUnwrap(f.reminders(to: "2030-01-01", today: "2026-12-01").first { $0.title == "Send the budget" }))
        XCTAssertEqual(open(), ["Renew the policy", "Book the room"])
        var without = again
        without.actionItems.removeFirst()
        let third2 = try f.saveMinutes(without)
        XCTAssertEqual(open(), ["Renew the policy", "Book the room"], "deleting the done one made the next one 'done' and hid it")
        // one that is done stays done when the list is put in another order
        try f.completeReminder(try XCTUnwrap(f.reminders(to: "2030-01-01", today: "2026-12-01").first { $0.title == "Book the room" }))
        var turned = third2
        turned.actionItems.reverse()
        _ = try f.saveMinutes(turned)
        XCTAssertEqual(open(), ["Renew the policy"])
        // moving an action item's date from the Dashboard keeps the rest as it was
        try f.rescheduleReminder(try XCTUnwrap(f.reminders(to: "2030-01-01", today: "2026-12-01").first), to: "2026-12-28")
        XCTAssertEqual(try f.minutes().first?.attendeeDetails.first { $0.name == "Dana Whitfield" }?.title, "President")
        XCTAssertEqual(ResourceStore.places(of: [first, second, third], in: [second, third]), [1: 0, 2: 1])
        XCTAssertEqual(ResourceStore.places(of: [first, first], in: [first, first]), [0: 0, 1: 1], "two alike keep their order")
    }

    func testAPropertysCurrentValueStaysItsLatestEntry() throws {
        let b = try Bench()
        let f = b.files
        let properties = try XCTUnwrap(InfoRegistry.section("properties", for: .business) ?? InfoRegistry.section("properties", for: .personal))
        let home = ResourceStore(b.store, try b.store.createResource(name: "Household", type: .personal))
        let files = InfoRegistry.section("properties", for: .business) != nil ? f : home
        let opened = try files.saveInfoRow(properties, id: nil, ["address": "400 Harbor Lane", "current_value_cents": "400000"])
        let id = try XCTUnwrap(opened[properties.pk]?.int)
        try files.addPropertyValue(id, asOf: "2026-12-01", cents: 45_500_000, notes: nil)
        XCTAssertEqual(Cents.from(try files.infoRows(properties).first?["current_value"]), 45_500_000)
        // the form that was opened before the value was added is saved with the old figure in it
        var typed: [String: String] = [:]
        for field in properties.fields { typed[field.column] = InfoValue.typed(opened, field) }
        typed["notes"] = "a note added in the form"
        let after = try files.saveInfoRow(properties, id: id, typed)
        XCTAssertEqual(Cents.from(after["current_value"]), 45_500_000, "the figure just entered was silently undone")
        XCTAssertEqual(Cents.from(try files.infoRows(properties).first?["current_value"]), 45_500_000)
        // a property with no history keeps what is typed
        let plain = try files.saveInfoRow(properties, id: nil, ["address": "12 Elm St", "current_value_cents": "250000"])
        var change: [String: String] = [:]
        for field in properties.fields { change[field.column] = InfoValue.typed(plain, field) }
        change["current_value_cents"] = "260000"
        XCTAssertEqual(Cents.from(try files.saveInfoRow(properties, id: plain[properties.pk]?.int, change)["current_value"]), 26_000_000)
    }

    func testABackupIsSwappedInWholeAndNeverMadeInsideWhatItBacksUp() throws {
        let b = try Bench()
        try b.files.createNote(title: "Kept", body: "words")
        let out = b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-backups", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: out) }
        // last week's good backup, and a new one that fails (the folder to pack is not there): the old one is still there
        let zip = out.appendingPathComponent("backup.zip")
        try Data("last week's good backup".utf8).write(to: zip)
        XCTAssertThrowsError(try Zip.pack(b.root.appendingPathComponent("not there"), to: zip))
        XCTAssertEqual(try String(contentsOf: zip, encoding: .utf8), "last week's good backup", "it was deleted before the new one was made")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), ["backup.zip"], "nothing half-made is left beside it")
        // one that works takes its place
        try b.store.backupEverything(to: zip)
        XCTAssertTrue(Zip.names(of: zip).contains { $0.hasSuffix("Acme_LLC/Notes/notes.json") })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), ["backup.zip"])
        // not into the data folder itself
        XCTAssertThrowsError(try b.store.backupEverything(to: b.root.appendingPathComponent("everything.zip"))) { XCTAssertTrue("\($0)".contains("somewhere other than inside your data folder"), "\($0)") }
        XCTAssertThrowsError(try b.store.backupEverything(to: b.files.folder.appendingPathComponent("Documents/everything.zip")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.root.appendingPathComponent("everything.zip").path))
        // a backup that names a folder that can't be one is not followed out of its own folder
        let resourceZip = out.appendingPathComponent("resource.zip")
        try b.files.backup(to: resourceZip)
        let info = try b.store.inspectBackup(resourceZip)
        XCTAssertEqual(info.dirName, "Acme_LLC")
        b.store.discard(info)
        XCTAssertFalse(FileManager.default.fileExists(atPath: info.unpacked.path), "looked at and not restored: nothing is left unpacked")
        let work = out.appendingPathComponent("made-by-hand/backup", isDirectory: true)
        try FileManager.default.createDirectory(at: work.appendingPathComponent("files"), withIntermediateDirectories: true)
        try Data(#"{"kind":"resource_backup","resource":{"name":"X","type":"business","dir_name":".."}}"#.utf8).write(to: work.appendingPathComponent("MANIFEST.json"))
        let bad = out.appendingPathComponent("bad.zip")
        try Zip.pack(work, to: bad)
        XCTAssertThrowsError(try b.store.inspectBackup(bad)) { XCTAssertTrue("\($0)".contains("can't be one"), "\($0)") }
        try? FileManager.default.removeItem(at: out.appendingPathComponent("made-by-hand"))
    }
}
