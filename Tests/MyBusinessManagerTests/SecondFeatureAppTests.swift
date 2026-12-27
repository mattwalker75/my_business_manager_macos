import XCTest
import SwiftUI
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

/// The second set of enhancements of 1.1.0, as far as they live in the window: the four new pages in the menu,
/// the password for backups, and bringing a picture in from the clipboard.
@MainActor
final class SecondFeatureAppTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-second-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = { _, _, _ in true }
        BackupPassword.remove()
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = nil
        AppModel.historyInTests = false
        BackupPassword.remove()
        BackupLock.rounds = 600_000
    }
    private func ready() throws -> (AppModel, Resource, ResourceStore) {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent("data"))
        let made = try m.addResource(name: "Acme LLC", type: .business)
        return (m, made, try XCTUnwrap(m.files(of: made)))
    }

    func testTheNewPagesAreInTheMenuAndCanBeSwitchedOff() throws {
        let business = Nav.groups(for: .business)
        XCTAssertEqual(business.first { $0.label == "Finances" }?.pages, [.ledger, .invoices, .bills, .budget, .reports, .forecast, .checkup, .taxTools])
        XCTAssertEqual(business.first { $0.label == "Tools" }?.pages, [.calendar, .search, .history, .backup])
        XCTAssertFalse(Nav.pages(for: .personal).contains(.taxTools), "a personal workspace has no equipment to write off and charges no sales tax")
        XCTAssertTrue(Nav.pages(for: .personal).contains(.checkup))
        XCTAssertTrue(Nav.pages(for: .project).contains(.taxTools))
        // each is switched off like any other page (Matt: "optionally enable / disable")
        for page in [Page.forecast, .checkup, .taxTools, .history] {
            XCTAssertFalse(Nav.pages(for: .business, disabled: [page.rawValue]).contains(page), page.rawValue)
            XCTAssertFalse(page.keywords.isEmpty)
            XCTAssertFalse(page.symbol.isEmpty)
            XCTAssertNotNil(NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil), "\(page.symbol) is not a symbol this Mac has")
        }
        let (m, made, _) = try ready()
        try XCTUnwrap(m.store).setFeature(Page.checkup.rawValue, enabled: false, for: made)
        m.reload()
        XCTAssertTrue(m.offPages(for: made).contains("checkup"))
        // the assistant is told where they are, and that it can't read them
        let guide = AssistantWords.navigationGuide(for: made, off: [])
        for link in ["mbm-nav:/forecast", "mbm-nav:/checkup", "mbm-nav:/tax-tools", "mbm-nav:/history"] { XCTAssertTrue(guide.contains(link), link) }
        XCTAssertFalse(AssistantWords.navigationGuide(for: made, off: ["checkup"]).contains("mbm-nav:/checkup"))
        // a page's sheet has its own name, as every page's has
        XCTAssertEqual(Set(Page.allCases.map { Sheet.help($0).id }).count, Page.allCases.count)
    }

    /// Second review, C6: the switch was only a tried setting while its password was saved at once.
    func testThePasswordSwitchIsSavedTheMomentItIsFlipped() throws {
        let (m, _, _) = try ready()
        // something else is being tried on the Settings page meanwhile
        var tried = m.settings
        tried.backup.keep = 9
        m.preview = tried
        XCTAssertTrue(m.setBackupProtect(true))
        XCTAssertTrue(m.settings.backup.protect)
        XCTAssertTrue(try XCTUnwrap(m.store).loadSettings().backup.protect, "it is in settings.json, not only on the page")
        XCTAssertNotEqual(try XCTUnwrap(m.store).loadSettings().backup.keep, 9, "what is only being tried is not saved with it")
        XCTAssertEqual(m.preview?.backup.keep, 9, "and stays tried")
        XCTAssertEqual(m.preview?.backup.protect, true)
        // leaving Settings without Save: the switch stays on (it went back to off, and the backups stayed open)
        m.dropPreview()
        XCTAssertNil(m.preview)
        XCTAssertTrue(m.settings.backup.protect)
        // with nothing else tried there is nothing left "not saved yet"
        XCTAssertTrue(m.setBackupProtect(false))
        XCTAssertNil(m.preview)
        XCTAssertFalse(try XCTUnwrap(m.store).loadSettings().backup.protect)
    }

    /// Second review, E23: the first of two windows to leave Settings took the tried settings from the other.
    func testTriedSettingsStayWhileAnotherWindowIsStillOnSettings() throws {
        let (m, _, _) = try ready()
        let one = WindowSession(), two = WindowSession()
        one.attach(m, opening: nil); two.attach(m, opening: nil)
        one.go(.settings); two.go(.settings)
        var tried = m.settings
        tried.backup.keep = 9
        m.preview = tried
        one.go(.dashboard)
        XCTAssertEqual(m.preview?.backup.keep, 9, "window two is still on Settings and shows them as not saved yet")
        two.go(.dashboard)
        XCTAssertNil(m.preview, "the last window to leave puts them away")
        // a window that was closed while on Settings never holds them
        one.go(.settings); two.go(.settings)
        m.preview = tried
        two.closing()
        XCTAssertEqual(m.preview?.backup.keep, 9)
        one.go(.dashboard)
        XCTAssertNil(m.preview)
    }

    func testHistoryIsKeptWithTheResourceAndOnlyWhenAsked() throws {
        let (m, _, files) = try ready()
        XCTAssertEqual(m.store?.history.isOn, false, "a test that is not about history keeps none")
        try files.createNote(title: "Plan", body: "one")
        try files.updateNote(id: try XCTUnwrap(try files.notes().first).id, title: "Plan", body: "two", tags: [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.historyHome.path), "and makes no folder for it")
        AppModel.historyInTests = true
        let again = AppModel()
        try again.useDataFolder(folder.appendingPathComponent("data2"))
        let made = try again.addResource(name: "Acme LLC", type: .business)
        let kept = try XCTUnwrap(again.files(of: made))
        XCTAssertEqual(again.store?.history.isOn, true)
        try kept.createNote(title: "Plan", body: "one")
        try kept.updateNote(id: try XCTUnwrap(try kept.notes().first).id, title: "Plan", body: "two", tags: [])
        XCTAssertEqual(kept.earlierVersions().count, 1)
        XCTAssertTrue(kept.historyHome.path.hasPrefix(kept.folder.path + "/"), "in the resource's own folder, so it is in its backups")
    }

    func testThePasswordForBackupsIsRememberedAndSealsWhatIsMade() throws {
        BackupLock.rounds = 1_000
        let (m, _, files) = try ready()
        XCTAssertFalse(BackupPassword.exists)
        XCTAssertEqual(BackupPassword.read(), "")
        XCTAssertThrowsError(try BackupPassword.save("short"))
        // kept exactly as typed: a space at the end is part of it
        try BackupPassword.save("correct horse battery ")
        XCTAssertTrue(BackupPassword.exists)
        XCTAssertEqual(BackupPassword.read(), "correct horse battery ")
        // what Save a Backup does with the switch on: sealed with the saved one, and opened with it
        try files.createNote(title: "Kept", body: "words")
        let sealed = folder.appendingPathComponent(DataStore.backupName(files.backupName(), locked: true))
        try files.backup(to: sealed, password: BackupPassword.read())
        XCTAssertTrue(BackupLock.isLocked(sealed))
        XCTAssertThrowsError(try XCTUnwrap(m.store).inspectBackup(sealed, password: "correct horse battery"), "without its last space it is another password")
        XCTAssertEqual(try XCTUnwrap(m.store).inspectBackup(sealed, password: BackupPassword.read()).resourceName, "Acme LLC")
        // nothing of it is in settings.json, whatever the switch says
        var settings = m.settings
        settings.backup.protect = true
        m.saveSettings(settings)
        let written = try String(contentsOf: try XCTUnwrap(m.store).settingsURL, encoding: .utf8)
        XCTAssertTrue(written.contains("\"protect\": true"))
        XCTAssertFalse(written.contains("correct horse"))
        BackupPassword.remove()
        XCTAssertFalse(BackupPassword.exists)
    }

    func testAPictureOnTheClipboardBecomesAFileToAdd() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("mbm-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally(); BringInWork.clear() }
        board.clearContents()
        XCTAssertFalse(Clipboard.hasSomething(picturesOnly: true, board))
        XCTAssertEqual(Clipboard.files(picturesOnly: true, board), [])
        // a picture copied as a picture (a screenshot): written to a temporary file with a name of its own
        let image = NSImage(size: NSSize(width: 40, height: 30))
        image.lockFocus(); NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 40, height: 30).fill(); image.unlockFocus()
        board.clearContents()
        board.writeObjects([image])
        XCTAssertTrue(Clipboard.hasSomething(picturesOnly: true, board))
        let got = Clipboard.files(picturesOnly: true, board)
        XCTAssertEqual(got.count, 1)
        XCTAssertTrue(got[0].lastPathComponent.hasPrefix("Pasted ") && got[0].pathExtension == "png", got[0].lastPathComponent)
        XCTAssertTrue(ResourceStore.isReadablePicture(got[0]))
        XCTAssertTrue(got[0].path.hasPrefix(BringInWork.folder.path))
        // and it goes into the library like a chosen file
        let (_, _, files) = try ready()
        let added = try files.addPicture(from: got[0])
        XCTAssertEqual(added.originalFilename, got[0].lastPathComponent)
        // files copied in the Finder are taken as they are, and only the kinds the page takes
        let pdf = folder.appendingPathComponent("scan.pdf"), text = folder.appendingPathComponent("notes.txt"), photo = folder.appendingPathComponent("photo.jpg")
        for url in [pdf, text, photo] { try Data("x".utf8).write(to: url) }
        board.clearContents()
        board.writeObjects([pdf as NSURL, text as NSURL, photo as NSURL])
        XCTAssertEqual(Clipboard.files(picturesOnly: true, board).map(\.lastPathComponent), ["photo.jpg"])
        XCTAssertEqual(Clipboard.files(picturesOnly: false, board).map(\.lastPathComponent), ["scan.pdf", "photo.jpg"])
        board.clearContents()
        board.writeObjects([text as NSURL])
        XCTAssertFalse(Clipboard.hasSomething(picturesOnly: false, board))
    }

    func testDaysAndFiguresAreSaidPlainly() {
        XCTAssertEqual(Says.plainDay("2026-12-01"), "Dec 1, 2026")
        XCTAssertEqual(Says.shortDay("2027-01-05"), "Jan 5")
        XCTAssertEqual(Says.plainDay("not a day"), "not a day")
        XCTAssertNotNil(Says.date("2026-12-01"))
        // the home-office form shows what was saved and reads back the same
        var inputs = HomeOfficeInputs()
        inputs.officeSqFt = 150; inputs.homeSqFt = 1_500.5; inputs.months = 9; inputs.rentCents = 2_400_000; inputs.utilitiesCents = 12_345
        let typed = TaxToolsPage.text(of: inputs)
        XCTAssertEqual(typed["office"], "150")
        XCTAssertEqual(typed["rent"], "24000.00")
        XCTAssertEqual(typed["insurance"], "")
        XCTAssertEqual(typed["months"], "9")
        // a kept entry's fields are shown in words
        XCTAssertEqual(HistoryLookSheet.label("due_date"), "Due date")
        XCTAssertEqual(HistoryLookSheet.words(.bool(true)), "Yes")
        XCTAssertEqual(HistoryLookSheet.words(.null), "—")
        XCTAssertEqual(HistoryLookSheet.words(.string("")), "—")
        XCTAssertEqual(HistoryLookSheet.words(.int(12)), "12")
        XCTAssertEqual(HistoryLookSheet.words(.double(48.2), key: "amount"), "$48.20")
        XCTAssertEqual(HistoryLookSheet.words(.int(-12), key: "amount"), "−$12.00")
        XCTAssertEqual(HistoryLookSheet.words(.int(12), key: "list_id"), "12")
        XCTAssertFalse(HistoryLookSheet.words(.string("2026-12-27 01:32:20"), key: "updated_at").contains("2026-12-27 01:32"), "a stamp is said in this Mac's own hours")
        XCTAssertEqual(Ten99FileSheet.kindWords("EIN"), "EIN (a business's number)")
    }

    func testTheSavedKeyIsOnlyEverSentToItsOwnService() throws {
        let (m, _, _) = try ready()
        defer { AIKey.remove() }
        var settings = m.settings
        settings.ai.enabled = true
        settings.ai.baseURL = "https://api.openai.com/v1"
        m.saveSettings(settings)
        XCTAssertTrue(m.saveAIKey("sk-test-0123456789", for: "https://api.openai.com/v1"))
        XCTAssertEqual(m.prefs.aiKeyHost, "api.openai.com")
        XCTAssertEqual(m.aiKey(for: "https://api.openai.com/v1"), "sk-test-0123456789")
        XCTAssertNil(m.aiKeyProblem(for: "https://api.openai.com/v1"))
        // another service typed into the box (Try It, or saved without a key of its own): the key stays here
        XCTAssertEqual(m.aiKey(for: "https://api.other.example/v1"), "")
        XCTAssertTrue(m.aiKeyProblem(for: "https://api.other.example/v1")?.contains("belongs to api.openai.com") ?? false)
        // a model at home needs none and gets none; the same service over plain http gets none either
        XCTAssertEqual(m.aiKey(for: "http://studio.local:11434/v1"), "")
        XCTAssertNil(m.aiKeyProblem(for: "http://studio.local:11434/v1"))
        XCTAssertEqual(m.aiKey(for: "http://api.openai.com/v1"), "")
        XCTAssertTrue(m.aiKeyProblem(for: "http://api.openai.com/v1")?.contains("https") ?? false)
        // with another address saved, the assistant says whose key it is instead of sending it
        settings.ai.baseURL = "https://api.other.example/v1"
        m.saveSettings(settings)
        XCTAssertThrowsError(try m.aiService()) { XCTAssertTrue("\($0)".contains("belongs to api.openai.com"), "\($0)") }
        // a key kept from before this was written down belongs to the service in the saved settings
        m.prefs.aiKeyHost = nil
        XCTAssertEqual(m.aiKeyHost(), "api.other.example")
        XCTAssertEqual(m.prefs.aiKeyHost, "api.other.example")
        XCTAssertNoThrow(try m.aiService())
    }

    func testACopiedSecretComesOffTheClipboardWhenTheAppQuits() {
        let board = NSPasteboard(name: NSPasteboard.Name("mbm-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        SecretClipboard.copy("hunter2-SECRET-VALUE", to: board, keptFor: 600)
        XCTAssertEqual(board.string(forType: .string), "hunter2-SECRET-VALUE")
        SecretClipboard.clearNow()                                            // (what quitting does)
        XCTAssertNil(board.string(forType: .string))
        // something the person copied afterwards is not the app's to clear
        SecretClipboard.copy("another-SECRET", to: board, keptFor: 600)
        board.clearContents()
        board.setString("my own words", forType: .string)
        SecretClipboard.clearNow()
        XCTAssertEqual(board.string(forType: .string), "my own words")
    }
}
