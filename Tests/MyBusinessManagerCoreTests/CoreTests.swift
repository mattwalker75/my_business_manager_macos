import XCTest
@testable import MyBusinessManagerCore

/// A fresh folder for one test, removed afterwards.
func scratchFolder(_ name: String = "t") -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-core-\(UUID().uuidString)-\(name)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A store whose deleted folders go to a folder beside it, never to the real Trash.
func scratchStore(_ root: URL) throws -> (DataStore, URL) {
    let store = try DataStore.open(root)
    let trash = root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-trash", isDirectory: true)
    store.moveToTrash = { url in
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
    }
    return (store, trash)
}

final class JsonTests: XCTestCase {
    func testKeysKeepTheirOrderAndTheFileIsLaidOutLikeTheWebVersion() throws {
        let text = "{\n  \"zebra\": 1,\n  \"apple\": [\n    true,\n    null\n  ],\n  \"empty\": [],\n  \"none\": {},\n  \"amount\": 12.34\n}\n"
        let value = try JSON.parse(text)
        XCTAssertEqual(value.object?.keys, ["zebra", "apple", "empty", "none", "amount"])
        XCTAssertEqual(JSON.text(value), text)
    }

    func testTextSurvivesQuotesAccentsAndOtherScripts() throws {
        let words = "He said \"hi\"\n\tCafé Río — 日本語 \\ / 😀"
        let back = try JSON.parse(JSON.text(.object([("t", .string(words))])))
        XCTAssertEqual(back["t"]?.string, words)
        XCTAssertEqual(try JSON.parse("\"\\u00e9\\ud83d\\ude00\"").string, "é😀")
    }

    func testWholeNumbersHaveNoPointAndMoneyKeepsItsCents() {
        XCTAssertEqual(JSON.text(.double(12)), "12\n")
        XCTAssertEqual(JSON.text(.double(12.5)), "12.5\n")
        XCTAssertEqual(JSON.text(.double(0.68)), "0.68\n")
        XCTAssertEqual(JSON.text(.double(.nan)), "null\n")
    }

    func testADamagedFileSaysWhichLine() {
        XCTAssertThrowsError(try JSON.parse("[\n  1,\n  oops\n]")) { error in
            XCTAssertTrue("\(error)".contains("Line 3"), "\(error)")
        }
        XCTAssertThrowsError(try JSON.parse("{\"a\": 1} extra"))
    }
}

final class NamingTests: XCTestCase {
    func testOnlySpacesChangeInAName() throws {
        XCTAssertEqual(try Naming.fileOrFolderName("  My Logo.png "), "My_Logo.png")
        XCTAssertEqual(try Naming.fileOrFolderName("Smith & Jones, LLC"), "Smith_&_Jones,_LLC")
        XCTAssertThrowsError(try Naming.fileOrFolderName("a/b"))
        XCTAssertThrowsError(try Naming.fileOrFolderName(".."))
        XCTAssertThrowsError(try Naming.fileOrFolderName("   "))
    }

    func testSlug() {
        XCTAssertEqual(Naming.slug("Acme Test LLC", fallback: "resource"), "acme-test-llc")
        XCTAssertEqual(Naming.slug("Café Río!", fallback: "resource"), "cafe-rio")
        XCTAssertTrue(Naming.slug("日本語", fallback: "resource").hasPrefix("resource-"))
    }

    func testATakenNameGetsANumberBeforeItsEnding() throws {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(try Naming.freeName(in: folder, for: "Receipt.pdf"), "Receipt.pdf")
        try Data().write(to: folder.appendingPathComponent("Receipt.pdf"))
        XCTAssertEqual(try Naming.freeName(in: folder, for: "Receipt.pdf"), "Receipt_1.pdf")
        try Data().write(to: folder.appendingPathComponent("Receipt_1.pdf"))
        XCTAssertEqual(try Naming.freeName(in: folder, for: "Receipt.pdf"), "Receipt_2.pdf")
        try Data().write(to: folder.appendingPathComponent("archive.tar.gz"))
        XCTAssertEqual(try Naming.freeName(in: folder, for: "archive.tar.gz"), "archive.tar_1.gz")
    }

    func testDays() {
        XCTAssertTrue(Clock.isRealDay("2026-02-28"))
        XCTAssertFalse(Clock.isRealDay("2026-02-30"))
        XCTAssertFalse(Clock.isRealDay("26-2-3"))
        XCTAssertEqual(Clock.stamp(Date(timeIntervalSince1970: 0)), "1970-01-01 00:00:00")
    }
}

final class DataStoreTests: XCTestCase {
    func testANewDataFolderHasItsListSettingsGuideAndPictures() throws {
        let root = scratchFolder().appendingPathComponent("My Business Data")
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        XCTAssertEqual(DataStore.kind(of: root), .missing)
        let (store, _) = try scratchStore(root)
        XCTAssertEqual(DataStore.kind(of: root), .dataStore)
        for name in ["resources.json", "settings.json", "README.txt", "images"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path), name)
        }
        XCTAssertEqual(try String(contentsOf: store.resourcesURL, encoding: .utf8), "[]\n")
        XCTAssertEqual(try store.loadResources(), [])
        XCTAssertEqual(store.loadSettings().leadDays, 30)
    }

    func testAResourceGetsItsLineItsFoldersAndItsGuide() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try scratchStore(root)
        let made = try store.createResource(name: "  Acme Test LLC ", type: .business)
        XCTAssertEqual(made.id, 1)
        XCTAssertEqual(made.name, "Acme Test LLC")
        XCTAssertEqual(made.dirName, "Acme_Test_LLC")
        XCTAssertEqual(made.slug, "acme-test-llc")
        let top = store.folder(of: made)
        for sub in DataStore.resourceFolders + ["README.txt"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: top.appendingPathComponent(sub).path), sub)
        }
        let mode = try FileManager.default.attributesOfItem(atPath: top.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
        // the file uses the web version's column names, in a steady order
        let line = try JSON.parse(Data(contentsOf: store.resourcesURL)).array?.first
        XCTAssertEqual(line?.object?.keys, ["business_id", "name", "slug", "dir_name", "type", "created_at", "archived_at"])
        let second = try store.createResource(name: "Household", type: .personal)
        XCTAssertEqual(second.id, 2)
        XCTAssertEqual(try store.loadResources().map(\.type), [.business, .personal])
    }

    func testNamesThatCannotBeUsed() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try scratchStore(root)
        try store.createResource(name: "Acme LLC", type: .business)
        for bad in ["", "   ", "acme llc", "Images", "README.txt", "resources.json", "a/b", ".hidden"] {
            XCTAssertThrowsError(try store.createResource(name: bad, type: .project), bad)
        }
        // a folder that is already there but not in the list is never taken over
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Old_Stuff"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.createResource(name: "Old Stuff", type: .project))
        XCTAssertEqual(try store.loadResources().count, 1)
    }

    func testDeletingMovesTheFolderToTheTrashAndNothingElse() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, trash) = try scratchStore(root)
        defer { try? FileManager.default.removeItem(at: trash) }
        let keep = try store.createResource(name: "Keep Me", type: .business)
        let gone = try store.createResource(name: "Remove Me", type: .project)
        try Data("note".utf8).write(to: store.folder(of: gone).appendingPathComponent("Notes/x.md"))
        try store.deleteResource(id: gone.id)
        XCTAssertEqual(try store.loadResources().map(\.name), ["Keep Me"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(of: gone).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trash.appendingPathComponent("Remove_Me/Notes/x.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.folder(of: keep).path))
        // a new one never takes the number of the one before it in the list
        XCTAssertEqual(try store.createResource(name: "Another", type: .personal).id, 2)
    }

    func testFoldersThatAreNotADataFolderAreRefused() throws {
        let other = scratchFolder()
        defer { try? FileManager.default.removeItem(at: other) }
        XCTAssertEqual(DataStore.kind(of: other), .empty)
        try Data("x".utf8).write(to: other.appendingPathComponent("holiday.jpg"))
        XCTAssertEqual(DataStore.kind(of: other), .other)
        XCTAssertNotNil(DataStore.problem(with: other))
        XCTAssertThrowsError(try DataStore.open(other))
        let web = scratchFolder()
        defer { try? FileManager.default.removeItem(at: web) }
        try Data("my_business_manager — data store\n".utf8).write(to: web.appendingPathComponent("README.txt"))
        XCTAssertEqual(DataStore.kind(of: web), .webVersion)
        XCTAssertTrue(DataStore.problem(with: web)?.contains("import") ?? false)
    }

    func testSettingsKeepWhatThisVersionDoesNotKnow() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try scratchStore(root)
        let text = "{\n  \"dataFormat\": 1,\n  \"appearance\": {\n    \"theme\": \"dark\",\n    \"accentColor\": \"#1b7449\",\n    \"app\": {\n      \"backgroundColor\": \"\",\n      \"backgroundImage\": null,\n      \"surfaceOpacity\": 0.9\n    },\n    \"later\": true\n  },\n  \"notifications\": {\n    \"leadDays\": 45\n  },\n  \"ai\": {\n    \"enabled\": true\n  }\n}\n"
        try Data(text.utf8).write(to: store.settingsURL)
        var s = store.loadSettings()
        XCTAssertEqual(s.theme, .dark)
        XCTAssertEqual(s.accentColor, "#1B7449")
        XCTAssertNil(s.backgroundImage)
        XCTAssertEqual(s.surfaceOpacity, 0.9)
        XCTAssertEqual(s.leadDays, 45)
        s.leadDays = 10
        try store.saveSettings(s)
        let back = try JSON.parse(Data(contentsOf: store.settingsURL))
        XCTAssertEqual(back["ai"]?["enabled"]?.bool, true)
        XCTAssertEqual(back["appearance"]?["later"]?.bool, true)
        XCTAssertEqual(back["notifications"]?["leadDays"]?.int, 10)
    }

    func testSettingsOutOfRangeAreBroughtBack() {
        let s = AppSettings(json: try! JSON.parse("{\"appearance\":{\"theme\":\"purple\",\"accentColor\":\"red\",\"app\":{\"backgroundImage\":\"../../etc/passwd\",\"surfaceOpacity\":7}},\"notifications\":{\"leadDays\":99999}}"))
        XCTAssertEqual(s.theme, .light)
        XCTAssertEqual(s.accentColor, AppSettings.defaultAccent)
        XCTAssertNil(s.backgroundImage)
        XCTAssertEqual(s.surfaceOpacity, 1)
        XCTAssertEqual(s.leadDays, 3650)
    }

    func testTheMenuOfEachKindOfResource() {
        let business = Nav.groups(for: .business)
        XCTAssertEqual(business.map(\.label), ["Workspace", "Finances", "Business", "Tools"])
        XCTAssertEqual(business[0].pages, [.notes, .meetingMinutes, .documents, .images, .lists])
        let project = Nav.groups(for: .project).flatMap(\.pages)
        XCTAssertTrue(project.contains(.reports), "Budget and Reports are two pages here, so a project has both")
        XCTAssertFalse(project.contains(.productsServices))
        XCTAssertTrue(project.contains(.meetingMinutes))
        let personal = Nav.groups(for: .personal)
        XCTAssertEqual(personal[2].label, "Personal")
        XCTAssertFalse(personal.flatMap(\.pages).contains(.invoices))
        XCTAssertFalse(personal.flatMap(\.pages).contains(.meetingMinutes))
        XCTAssertEqual(Page.businessInfo.label(for: .personal), "Personal Info")
        XCTAssertEqual(Nav.groups(for: .business, disabled: ["calendar", "search", "history", "backup"]).map(\.label), ["Workspace", "Finances", "Business"])
    }

    func testTurningAPageOffIsKeptInTheResourcesOwnFile() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try scratchStore(root)
        let acme = try store.createResource(name: "Acme LLC", type: .business)
        let other = try store.createResource(name: "Household", type: .personal)
        XCTAssertEqual(store.disabledFeatures(of: acme), [])
        try store.setFeature("notes", enabled: false, for: acme)
        try store.setFeature("ledger", enabled: false, for: acme)
        try store.setFeature("ledger", enabled: true, for: acme)
        XCTAssertEqual(store.disabledFeatures(of: acme), ["notes"])
        XCTAssertEqual(store.disabledFeatures(of: other), [], "one resource's choice is not another's")
        let file = store.folder(of: acme).appendingPathComponent("feature_visibility.json")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "[\n  {\n    \"feature_key\": \"ledger\",\n    \"enabled\": true\n  },\n  {\n    \"feature_key\": \"notes\",\n    \"enabled\": false\n  }\n]\n")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(Nav.groups(for: .business, disabled: store.disabledFeatures(of: acme))[0].pages, [.meetingMinutes, .documents, .images, .lists])
        // the web version's database wrote 1 and 0
        try Data("[{\"feature_key\":\"bills\",\"enabled\":0},{\"feature_key\":\"notes\",\"enabled\":1}]".utf8).write(to: file)
        XCTAssertEqual(store.disabledFeatures(of: acme), ["bills"])
        // a file that can't be read is left alone, not written over
        try Data("not json".utf8).write(to: file)
        XCTAssertThrowsError(try store.setFeature("notes", enabled: false, for: acme))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "not json")
    }

    func testRenamingRenamesTheFolderTooAndKeepsEverythingInIt() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try scratchStore(root)
        let acme = try store.createResource(name: "Acme LLC", type: .business)
        try store.createResource(name: "Household", type: .personal)
        try Data("a note".utf8).write(to: store.folder(of: acme).appendingPathComponent("Notes/x.md"))
        try store.setFeature("notes", enabled: false, for: acme)
        try store.renameResource(id: acme.id, to: "  Acme Holdings LLC ")
        let after = try XCTUnwrap(try store.loadResources().first { $0.id == acme.id })
        XCTAssertEqual(after.name, "Acme Holdings LLC")
        XCTAssertEqual(after.dirName, "Acme_Holdings_LLC")
        XCTAssertEqual(after.slug, "acme-holdings-llc")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Acme_LLC").path))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Acme_Holdings_LLC/Notes/x.md"), encoding: .utf8), "a note")
        XCTAssertEqual(store.disabledFeatures(of: after), ["notes"], "its own settings come along")
        // the guide inside names the resource: it follows, unless the person wrote in it
        let guide = store.folder(of: after).appendingPathComponent("README.txt")
        XCTAssertTrue(try String(contentsOf: guide, encoding: .utf8).hasPrefix("Acme Holdings LLC\n"))
        try Data("my own words".utf8).write(to: guide)
        try store.renameResource(id: acme.id, to: "Acme Group")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Acme_Group/README.txt"), encoding: .utf8), "my own words")
        // only the capitals change: still one folder, now spelled the new way
        try store.renameResource(id: acme.id, to: "ACME Group")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.lowercased() == "acme_group" }, ["ACME_Group"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("ACME_Group/Notes/x.md").path))
    }

    func testANameThatCannotBeUsedIsSaidBeforeAnythingChanges() throws {
        let root = scratchFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try scratchStore(root)
        let acme = try store.createResource(name: "Acme LLC", type: .business)
        try store.createResource(name: "Household", type: .personal)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Old_Stuff"), withIntermediateDirectories: true)
        XCTAssertEqual(store.nameProblem("household", for: acme.id), "There is already a resource named \"household\".")
        XCTAssertEqual(store.nameProblem("Household"), "There is already a resource named \"Household\".")
        XCTAssertNotNil(store.nameProblem("Old Stuff", for: acme.id), "a folder that is not in the list is never taken over")
        XCTAssertNotNil(store.nameProblem("images", for: acme.id))
        XCTAssertNotNil(store.nameProblem("a/b", for: acme.id))
        XCTAssertNotNil(store.nameProblem("   ", for: acme.id))
        XCTAssertNil(store.nameProblem("Acme LLC", for: acme.id), "its own name is not a clash")
        XCTAssertNil(store.nameProblem("ACME llc", for: acme.id), "nor is its own name in other capitals")
        XCTAssertNil(store.nameProblem("Acme Holdings", for: acme.id))
        XCTAssertNotNil(store.nameProblem("Acme LLC"), "but a NEW resource can't take it")
        for bad in ["household", "Old Stuff", "images", "  "] { XCTAssertThrowsError(try store.renameResource(id: acme.id, to: bad), bad) }
        XCTAssertEqual(try store.loadResources().first?.dirName, "Acme_LLC")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Acme_LLC").path))
    }

    func testInitials() {
        XCTAssertEqual(Resource(id: 1, name: "Harbor Lane Studio LLC", type: .business, dirName: "x", slug: "x", createdAt: "").initials, "HL")
        XCTAssertEqual(Resource(id: 1, name: "Household", type: .personal, dirName: "x", slug: "x", createdAt: "").initials, "HO")
    }
}
