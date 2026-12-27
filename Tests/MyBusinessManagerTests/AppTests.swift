import XCTest
import SwiftUI
import PDFKit
@testable import MyBusinessManager
@testable import MyBusinessManagerCore

@MainActor
final class AppModelTests: XCTestCase {
    private var folder: URL!
    private var trash: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-app-\(UUID().uuidString)", isDirectory: true)
        trash = folder.appendingPathComponent("trash")
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = { _, _, _ in true }
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: AppPrefs.file)
        Confirm.answer = nil
    }

    /// A window on a model, as the app ties them.
    private func window(on m: AppModel, opening id: Int? = nil) -> WindowSession {
        let s = WindowSession()
        s.attach(m, opening: id)
        return s
    }

    private func model(at name: String = "data") throws -> AppModel {
        let m = AppModel()
        try m.useDataFolder(folder.appendingPathComponent(name))
        let trash = self.trash!
        m.store?.moveToTrash = { url in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        }
        return m
    }

    func testTheFirstRunAsksForAFolderAndTheNextRunRemembersIt() throws {
        XCTAssertEqual(AppModel().stage, .welcome)
        let first = try model()
        XCTAssertEqual(first.stage, .ready)
        XCTAssertNil(window(on: first).active)
        XCTAssertEqual(AppPrefs.load().dataFolder, first.store?.root.path)
        let second = AppModel()
        XCTAssertEqual(second.stage, .ready)
        XCTAssertEqual(second.store?.root.path, first.store?.root.path)
    }

    func testARememberedFolderThatIsGoneIsNeverMadeAgain() throws {
        let first = try model()
        let root = first.store!.root
        _ = try first.addResource(name: "Acme LLC", type: .business)
        let away = folder.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: root, to: away)
        let second = AppModel()
        XCTAssertEqual(second.stage, .missing(root.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path), "an empty folder must not be started where the data used to be")
        try FileManager.default.moveItem(at: away, to: root)
        second.tryRememberedFolderAgain()
        XCTAssertEqual(second.stage, .ready)
        XCTAssertEqual(second.resources.map(\.name), ["Acme LLC"])
    }

    func testAddingOpensTheResourceOnItsDashboard() throws {
        let m = try model()
        let w = window(on: m)
        w.sheet = .addResource
        XCTAssertNil(w.addResource(name: "Lake House Build", type: .project))
        XCTAssertNil(w.sheet)
        XCTAssertEqual(w.active?.name, "Lake House Build")
        XCTAssertEqual(w.page, .dashboard)
        XCTAssertNotNil(w.addResource(name: "lake house build", type: .business), "the same name again is refused in words")
        XCTAssertEqual(m.resources.count, 1)
        XCTAssertFalse(m.dashboard(for: w.active).hasMoney)
    }

    func testDeletingAResourceSendsEveryWindowShowingItBackToChoosing() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        let home = try m.addResource(name: "Household", type: .personal)
        let one = window(on: m), two = window(on: m, opening: acme.id), three = window(on: m, opening: home.id)
        XCTAssertEqual(two.active?.name, "Acme LLC", "a window opened for a resource starts on it")
        one.open(acme)
        one.go(.notes)
        one.sheet = .deleteResource(acme)
        one.deleteResource(acme)
        XCTAssertNil(one.sheet)
        for w in [one, two, three] { w.settle(with: m.resources) } // what each window does when the list changes
        XCTAssertNil(one.active)
        XCTAssertEqual(one.page, .dashboard)
        XCTAssertNil(two.active)
        XCTAssertEqual(three.active?.name, "Household", "a window on another resource is left alone")
        XCTAssertEqual(m.resources.map(\.name), ["Household"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: trash.appendingPathComponent("Acme_LLC").path))
    }

    func testTwoWindowsKeepTheirOwnResourceAndPage() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        let home = try m.addResource(name: "Household", type: .personal)
        let one = window(on: m), two = window(on: m, opening: home.id)
        one.open(acme)
        one.go(.ledger)
        two.go(.contacts)
        XCTAssertEqual(one.active?.id, acme.id)
        XCTAssertEqual(one.page, .ledger)
        XCTAssertEqual(two.active?.id, home.id)
        XCTAssertEqual(two.page, .contacts)
        one.closeResource()
        XCTAssertNil(one.active)
        XCTAssertEqual(two.active?.id, home.id)
        XCTAssertNil(window(on: m, opening: 999).active, "a window for a resource that is gone starts on Choose a resource")
    }

    func testSettingsAreOnlyKeptAfterSaveIsConfirmed() throws {
        let m = try model()
        var draft = m.settings
        draft.theme = .dark
        draft.leadDays = 14
        m.preview = draft
        XCTAssertTrue(m.palette(systemIsDark: false).dark, "what is being tried out shows at once")
        Confirm.answer = { _, _, _ in false }
        XCTAssertFalse(m.saveSettings(draft))
        XCTAssertEqual(m.store?.loadSettings().theme, .light)
        Confirm.answer = { _, _, _ in true }
        XCTAssertTrue(m.saveSettings(draft))
        XCTAssertNil(m.preview)
        XCTAssertEqual(m.store?.loadSettings().theme, .dark)
        XCTAssertEqual(m.store?.loadSettings().leadDays, 14)
    }

    func testLeavingSettingsDropsWhatWasOnlyTriedOut() throws {
        let m = try model()
        let w = window(on: m)
        _ = w.addResource(name: "Acme LLC", type: .business)
        w.go(.settings)
        var draft = m.settings
        draft.accentColor = "#1B7449"
        m.preview = draft
        w.go(.dashboard)
        XCTAssertNil(m.preview)
        XCTAssertEqual(m.settings.accentColor, AppSettings.defaultAccent)
    }

    func testEverySettingIsKeptByTheNextRun() throws {
        let m = try model()
        var draft = m.settings
        draft.theme = .system
        draft.accentColor = "#6A3EA1"
        draft.surfaceOpacity = 0.9
        draft.backgroundImage = nil
        draft.backgroundColor = "#223344"
        draft.leadDays = 7
        XCTAssertTrue(m.saveSettings(draft))
        let again = AppModel()
        XCTAssertEqual(again.settings.theme, .system)
        XCTAssertEqual(again.settings.accentColor, "#6A3EA1")
        XCTAssertEqual(again.settings.surfaceOpacity, 0.9)
        XCTAssertNil(again.settings.backgroundImage)
        XCTAssertEqual(again.settings.backgroundColor, "#223344")
        XCTAssertEqual(again.settings.leadDays, 7)
        XCTAssertNil(again.wallpaperURL(for: again.settings))
        XCTAssertTrue(again.palette(systemIsDark: true).dark)
        XCTAssertFalse(again.palette(systemIsDark: false).dark)
    }

    func testAPageIsTurnedOffAtOnceWithoutAskingAndNothingInItIsTouched() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        let home = try m.addResource(name: "Household", type: .personal)
        let note = m.store!.folder(of: acme).appendingPathComponent("Notes/2026/12/x.md")
        try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: note)
        var asked = 0
        Confirm.answer = { _, _, _ in asked += 1; return false }
        XCTAssertTrue(m.setPage(.notes, on: false, for: acme))
        XCTAssertEqual(asked, 0, "a Features switch never asks")
        XCTAssertEqual(m.offPages(for: acme), ["notes"])
        XCTAssertEqual(m.offPages(for: home), [])
        XCTAssertFalse(Nav.pages(for: .business, disabled: m.offPages(for: acme)).contains(.notes))
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "kept", "the notes themselves are untouched")
        XCTAssertEqual(AppModel().offPages(for: acme), ["notes"], "the next run remembers it")
        XCTAssertTrue(m.setPage(.notes, on: true, for: acme))
        XCTAssertEqual(m.offPages(for: acme), [])
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "kept")
    }

    func testRenamingFollowsThroughToTheFolderAndEveryWindowOnThatResource() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        _ = try m.addResource(name: "Household", type: .personal)
        let w = window(on: m, opening: acme.id)
        w.go(.settings)
        XCTAssertEqual(m.nameProblem("household", renaming: acme), "There is already a resource named \"household\".")
        XCTAssertNil(m.nameProblem("Acme Holdings", renaming: acme))
        Confirm.answer = { _, _, _ in false }
        XCTAssertNil(m.renameResource(acme, to: "Acme Holdings"))
        XCTAssertEqual(m.resources.first?.name, "Acme LLC", "saying no changes nothing")
        var asked = 0
        Confirm.answer = { _, _, _ in asked += 1; return true }
        XCTAssertNotNil(m.renameResource(acme, to: "Household"), "a name another resource has is refused in words")
        XCTAssertEqual(asked, 0, "and nothing is asked about a name that can't be used")
        XCTAssertTrue(m.setPage(.ledger, on: false, for: acme))
        XCTAssertNil(m.renameResource(acme, to: "Acme Holdings"))
        w.settle(with: m.resources)
        XCTAssertEqual(w.active?.name, "Acme Holdings", "the window stays on the resource, under its new name")
        XCTAssertEqual(w.active?.dirName, "Acme_Holdings")
        XCTAssertEqual(w.page, .settings)
        XCTAssertTrue(FileManager.default.fileExists(atPath: m.store!.root.appendingPathComponent("Acme_Holdings/Notes").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: m.store!.root.appendingPathComponent("Acme_LLC").path))
        XCTAssertEqual(m.offPages(for: w.active), ["ledger"])
    }

    func testAMeetingBecomesAPDFThatHoldsItsWords() throws {
        var m = Minutes()
        m.meetingDate = "2026-12-10"
        m.subtitle = "Annual meeting"
        m.attendees = ["Dana Whitfield"]
        m.notes = "- Reviewed the year\n" + (1...120).map { "- Point number \($0) of a long meeting" }.joined(separator: "\n")
        var v = Vote(); v.motion = "Approve the 2027 budget"; v.result = "passed"
        m.votes = [v]
        let data = MinutesPDF.data(m, resourceName: "Acme LLC")
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(pdf.pageCount, 1, "long minutes run onto more pages")
        let words = pdf.string ?? ""
        XCTAssertTrue(words.contains("Acme LLC"))
        XCTAssertTrue(words.contains("Annual meeting"))
        XCTAssertTrue(words.contains("Approve the 2027 budget"))
        XCTAssertTrue(words.contains("Point number 120"))
        XCTAssertTrue(words.contains("Page 1 of \(pdf.pageCount)"))
    }

    func testTheDashboardListsWhatWasChangedLast() throws {
        let m = try model()
        let acme = try m.addResource(name: "Acme LLC", type: .business)
        let files = try XCTUnwrap(m.files(of: acme))
        try files.createNote(title: "Older note", now: Clock.now().addingTimeInterval(-86_400 * 3))
        try files.createNote(title: "Newest note")
        XCTAssertEqual(m.dashboard(for: acme).recent.map(\.title), ["Newest note", "Older note"])
        XCTAssertTrue(m.setPage(.notes, on: false, for: acme))
        XCTAssertEqual(m.dashboard(for: acme).recent.map(\.title), [], "a page that is off shows nothing on the Dashboard")
    }

    func testAPageWithUnsavedWordsCanRefuseToBeLeft() throws {
        let m = try model()
        let w = window(on: m)
        _ = w.addResource(name: "Acme LLC", type: .business)
        w.go(.notes)
        var asked = 0
        w.mayLeave = { asked += 1; return false }
        w.go(.ledger)
        XCTAssertEqual(w.page, .notes)
        w.closeResource()
        XCTAssertNotNil(w.active)
        XCTAssertEqual(asked, 2)
        w.mayLeave = { true }
        w.go(.ledger, errand: "new")
        XCTAssertEqual(w.page, .ledger)
        XCTAssertEqual(w.errand, "new")
        XCTAssertNil(w.mayLeave, "the next page starts with no such guard")
    }

    func testTheMenuStaysClosedForTheNextRun() throws {
        let m = try model()
        XCTAssertTrue(m.prefs.menuOpen)
        m.toggleMenu()
        XCTAssertFalse(AppPrefs.load().menuOpen)
        XCTAssertFalse(AppModel().prefs.menuOpen)
    }

    func testChangingToAnotherDataFolderLeavesTheFirstAlone() throws {
        let m = try model(at: "one")
        _ = try m.addResource(name: "Acme LLC", type: .business)
        let one = m.store!.root
        let before = m.storeID
        try m.useDataFolder(folder.appendingPathComponent("two"))
        XCTAssertEqual(m.resources, [])
        XCTAssertNotEqual(m.storeID, before, "the windows are told to go back to Choose a resource")
        XCTAssertEqual(try DataStore(root: one).loadResources().map(\.name), ["Acme LLC"])
        try m.useDataFolder(one)
        XCTAssertEqual(m.resources.map(\.name), ["Acme LLC"])
    }

    func testTheSkylineIsFoundAndCopiedIntoANewDataFolder() throws {
        XCTAssertNotNil(AppModel.builtInWallpaper)
        let m = try model()
        let copy = m.store!.imagesURL.appendingPathComponent(AppSettings.builtInWallpaper)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertEqual(m.wallpaperURL(for: m.settings)?.path, copy.path)
        var none = m.settings
        none.backgroundImage = nil
        XCTAssertNil(m.wallpaperURL(for: none))
    }

    func testMoneyAndColours() {
        XCTAssertEqual(Money.text(4_825_000), "$48,250")
        XCTAssertEqual(Money.text(185_000, cents: true), "$1,850.00")
        XCTAssertEqual(Money.text(-8_900, cents: true), "−$89.00")
        XCTAssertEqual(Color(hex: "#0A5BD3")?.hex, "#0A5BD3")
        XCTAssertNil(Color(hex: "blue"))
    }
}
