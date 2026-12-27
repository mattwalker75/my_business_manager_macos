import XCTest
@testable import MyBusinessManagerCore

/// Where the files the assistant makes are put: the setting, which folders are closed to them, what is said
/// when the chosen folder is not there, and the words that name the place.
final class MadeFilesFolderTests: XCTestCase {
    func testTheFolderIsKeptInTheSettingsFileAndDownloadsIsAnEmptyPath() throws {
        var s = AppSettings(json: try JSON.parse(#"{"aiDocuments":{"path":"  /Volumes/Work/Made by the assistant ","later":7}}"#))
        XCTAssertEqual(s.ai.documentsPath, "/Volumes/Work/Made by the assistant")
        XCTAssertEqual(s.json["aiDocuments"]?["path"]?.string, "/Volumes/Work/Made by the assistant")
        XCTAssertEqual(s.json["aiDocuments"]?["later"]?.int, 7, "a key this version does not know stays")
        s.ai.documentsPath = ""
        XCTAssertEqual(AppSettings(json: s.json).ai.documentsPath, "")
        XCTAssertEqual(AppSettings(json: try JSON.parse("{}")).ai.documentsPath, "", "a settings file from before has no folder: Downloads")
        XCTAssertEqual(AppSettings(json: try JSON.parse("{}")).json["aiDocuments"]?["path"]?.string, "")
    }

    func testAnEmptyPathIsNoFolderAndAPlaceIsNamedInASentence() {
        XCTAssertNil(MadeDocument.folder(named: ""))
        XCTAssertNil(MadeDocument.folder(named: "   "))
        XCTAssertEqual(MadeDocument.folder(named: " /Volumes/Work/Made ")?.path, "/Volumes/Work/Made")
        XCTAssertEqual(MadeDocument.folder(named: "~/Made")?.path, NSHomeDirectory() + "/Made")
        XCTAssertEqual(MadeDocument.placeWords(URL(fileURLWithPath: "/Users/someone/Downloads", isDirectory: true)), "Downloads folder")
        XCTAssertEqual(MadeDocument.placeWords(URL(fileURLWithPath: "/Volumes/Work/Reports for Bob", isDirectory: true)), #"folder "Reports for Bob""#)
    }

    func testTheDataFolderAndTheVaultAreClosedAndAFolderThatHoldsThemIsNot() throws {
        let top = scratchFolder()
        defer { try? FileManager.default.removeItem(at: top) }
        let fm = FileManager.default
        let data = top.appendingPathComponent("data", isDirectory: true), vault = top.appendingPathComponent("vault", isDirectory: true)
        for folder in [data.appendingPathComponent("Acme_LLC/Documents"), vault.appendingPathComponent("Acme_LLC"), top.appendingPathComponent("data2"), top.appendingPathComponent("made")] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        func problem(_ folder: URL) -> String? { MadeDocument.folderProblem(folder, dataFolder: data, vault: vault) }
        // the data folder, however it is spelled, and everything in it
        for closed in [data, URL(fileURLWithPath: data.path + "/"), data.appendingPathComponent("Acme_LLC"), data.appendingPathComponent("Acme_LLC/Documents"), data.appendingPathComponent("not made yet")] {
            XCTAssertTrue(problem(closed)?.contains("is your data folder, or a folder inside it") ?? false, closed.path)
        }
        // the vault and everything in it: the assistant only ever reads there
        for closed in [vault, vault.appendingPathComponent("Acme_LLC")] {
            XCTAssertTrue(problem(closed)?.contains("is the AI Vault, or a folder inside it") ?? false, closed.path)
            XCTAssertTrue(problem(closed)?.contains("only reads the vault and never writes there") ?? false)
        }
        // a way round by a link is no way round
        let link = top.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: data.appendingPathComponent("Acme_LLC"))
        XCTAssertNotNil(problem(link))
        XCTAssertNotNil(problem(link.appendingPathComponent("Documents")))
        // any other folder may be it: one beside them, one whose name only starts like the data folder's, and
        // one that HOLDS them (a file is written at its top, never deeper)
        for open in [top.appendingPathComponent("made"), top.appendingPathComponent("data2"), top, top.deletingLastPathComponent()] {
            XCTAssertNil(problem(open), open.path)
        }
        XCTAssertNil(MadeDocument.folderProblem(data, dataFolder: nil, vault: nil), "with no data folder open there is nothing to be inside of")
        // every sentence says where it is put right
        XCTAssertTrue(problem(data)?.contains("Settings › AI assistant") ?? false)
        XCTAssertTrue(problem(vault)?.contains("Settings › AI assistant") ?? false)
    }

    func testAChosenFolderThatIsNotThereIsSaidAndNothingGoesElsewhere() throws {
        let top = scratchFolder()
        defer { try? FileManager.default.removeItem(at: top) }
        let fm = FileManager.default
        let data = top.appendingPathComponent("data", isDirectory: true), made = top.appendingPathComponent("Made by the assistant", isDirectory: true)
        try fm.createDirectory(at: data, withIntermediateDirectories: true)
        // Downloads is not asked about: it is made when it is missing
        XCTAssertNil(MadeDocument.Place(folder: top.appendingPathComponent("Downloads"), chosen: false).problem)
        XCTAssertNil(MadeDocument.Place(folder: top.appendingPathComponent("Downloads"), chosen: false).refusal)
        // a chosen folder that is not there (a disk that is not plugged in)
        var place = MadeDocument.Place(folder: made, chosen: true, dataFolder: data, vault: data.appendingPathComponent("AI_Vault"))
        XCTAssertEqual(place.problem, #"The folder chosen for the files the assistant makes, "Made by the assistant", is not there right now. If it is on a disk that is not plugged in, plug it in; or choose another folder in Settings › AI assistant."#)
        XCTAssertTrue(place.refusal?.hasPrefix("The file could not be made. ") ?? false)
        XCTAssertTrue(place.refusal?.hasSuffix(" Then ask again.") ?? false)
        XCTAssertFalse(fm.fileExists(atPath: made.path), "asking makes nothing")
        // a file of that name is not a folder
        try Data("x".utf8).write(to: made)
        XCTAssertTrue(place.problem?.contains("is not there right now") ?? false)
        try fm.removeItem(at: made)
        // there: fine
        try fm.createDirectory(at: made, withIntermediateDirectories: true)
        XCTAssertNil(place.problem)
        XCTAssertNil(place.refusal)
        // there, but closed to writing
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: made.path)
        XCTAssertTrue(place.problem?.contains("can't be written to") ?? false)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: made.path)
        // a settings file changed by hand to name the data folder, or the vault: refused when a file is asked for
        place.folder = data.appendingPathComponent("Acme_LLC")
        XCTAssertTrue(place.refusal?.contains("is your data folder, or a folder inside it") ?? false)
        place.folder = data.appendingPathComponent("AI_Vault/Acme_LLC")
        XCTAssertNotNil(place.refusal)
        place.dataFolder = nil
        XCTAssertTrue(place.refusal?.contains("is the AI Vault, or a folder inside it") ?? false)
    }

    func testTheToolAndTheInstructionsNameTheFolderTheFileWentTo() async throws {
        let b = try Bench()
        let folder = b.root.deletingLastPathComponent().appendingPathComponent(b.root.lastPathComponent + "-made/Reports for Bob", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let place = MadeDocument.Place(folder: folder, chosen: true, dataFolder: b.root, vault: b.store.vaultRoot())
        let t = AssistantTools(files: b.files, off: [], vault: b.store.vaultFolder(of: b.files.resource), makeDocument: { draft in
            if let refusal = place.refusal { throw FileProblem(refusal) }
            return try MadeDocument.save(Data(MadeDocument.plainText(draft.content).utf8), title: draft.title, ending: draft.ending, in: place.folder)
        })
        // the folder is not there: the model is told so, in words it can pass on, and nothing is made anywhere
        let refused = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Plan","format":"text","content":"Words."}"#))
        XCTAssertNil(refused["created"])
        XCTAssertTrue(JSON.compact(refused).contains("The file could not be made."), JSON.compact(refused))
        XCTAssertTrue(JSON.compact(refused).contains("is not there right now"))
        XCTAssertTrue(t.created.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        // there: the result names the folder, so the answer can say where the file is
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Plan","format":"text","content":"Words."}"#))
        XCTAssertEqual(made["created"]?.bool, true)
        XCTAssertEqual(made["folder"]?.string, "Reports for Bob")
        XCTAssertEqual(made["absolutePath"]?.string, folder.appendingPathComponent("Plan.txt").path)
        XCTAssertTrue(made["note"]?.string?.contains(#"saved in the user's folder "Reports for Bob""#) ?? false, made["note"]?.string ?? "")
        XCTAssertFalse(made["note"]?.string?.contains("Downloads") ?? true)
        // a name that is taken gets a number, in a chosen folder as in Downloads
        let again = try JSON.parse(await t.run("create_document", arguments: #"{"title":"Plan","format":"text","content":"Other words."}"#))
        XCTAssertEqual(again["file_name"]?.string, "Plan 2.txt")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Plan.txt"), encoding: .utf8), "Words.\n", "the first one is as it was")

        // the instructions and the help say the same place
        let chosen = AssistantWords.system(for: b.files, off: [], internet: false, vault: b.root, documents: true, documentsIn: MadeDocument.placeWords(folder), today: "2026-12-27")
        XCTAssertTrue(chosen.contains(#"it is saved in the user's folder "Reports for Bob")"#))
        XCTAssertTrue(chosen.contains(#"that it is in their folder "Reports for Bob" with a Preview button"#))
        XCTAssertFalse(chosen.contains("Downloads"))
        let usual = AssistantWords.system(for: b.files, off: [], internet: false, vault: b.root, documents: true, today: "2026-12-27")
        XCTAssertTrue(usual.contains("it is saved in the user's Downloads folder)"))
        XCTAssertTrue(AssistantWords.help(vault: "", documents: MadeDocument.placeWords(folder), for: b.files.resource).contains(#"The file goes into your folder "Reports for Bob""#))
        XCTAssertTrue(AssistantWords.help(vault: "", for: b.files.resource).contains("The file goes into your Downloads folder"))
        // (the tool's own description names no folder: it is the same whatever was chosen)
        XCTAssertTrue(AssistantTools.createDocument.description.contains("the result names it"))
    }

    func testSayingThatNoFileWasMadeIsNotAClaimThatSomethingWasDone() {
        // what the app itself says when the folder is not there, and how a model may pass it on
        let place = MadeDocument.Place(folder: URL(fileURLWithPath: "/Volumes/Not Plugged In/Made", isDirectory: true), chosen: true)
        for honest in [place.refusal ?? "", "I could not make the spreadsheet: " + (place.problem ?? ""),
                       "No file was made. The folder chosen for it is not there right now.", "No new document has been created, because the folder is missing.",
                       "No changes have been saved.", "No files were created.", "Sorry, no PDF was generated: the folder \"Made\" is not there."] {
            XCTAssertFalse(Assistant.claimsAction(honest), honest)
        }
        // "no" somewhere before a real claim does not hide it
        for claim in ["No problem, the file was created.", "No, the file was saved to your Downloads folder.", "No doubt it was saved.", "There were no errors and the spreadsheet has been created."] {
            XCTAssertTrue(Assistant.claimsAction(claim), claim)
        }
    }

    // MARK: the number a taken name gets

    func testANewFileCountsOnFromTheHighestNumberThatIsThere() throws {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fm = FileManager.default
        func put(_ names: String...) throws { for name in names { try Data("old".utf8).write(to: folder.appendingPathComponent(name)) } }
        func make(_ title: String, _ ending: String = "txt") throws -> String { try MadeDocument.save(Data("new".utf8), title: title, ending: ending, in: folder).lastPathComponent }

        // Matt's own example: file.txt and file 20.txt make file 21.txt, although 2 to 19 are free
        try put("file.txt", "file 20.txt")
        XCTAssertEqual(try make("file"), "file 21.txt")
        XCTAssertEqual(try make("file"), "file 22.txt")
        // one taken away in the middle is not filled in again: the highest number stays the newest
        try put("Report.txt", "Report 2.txt", "Report 3.txt")
        try fm.removeItem(at: folder.appendingPathComponent("Report 2.txt"))
        XCTAssertEqual(try make("Report"), "Report 4.txt")
        // also when the first one, the one without a number, is gone
        try fm.removeItem(at: folder.appendingPathComponent("Report.txt"))
        XCTAssertEqual(try make("Report"), "Report 5.txt")
        // a name nobody has yet gets no number
        XCTAssertEqual(try make("Agenda"), "Agenda.txt")
        XCTAssertEqual(try make("Agenda"), "Agenda 2.txt")
        // each kind of file counts for itself
        XCTAssertEqual(try make("Report", "pdf"), "Report.pdf")
        // capitals don't count
        try put("SUMMARY 5.TXT")
        XCTAssertEqual(try make("Summary"), "Summary 6.txt")
        // a year at the end of a title is part of the name, not a copy's number
        try put("Expenses 2026.xlsx")
        XCTAssertEqual(try make("Expenses", "xlsx"), "Expenses.xlsx")
        XCTAssertEqual(try make("Expenses 2026", "xlsx"), "Expenses 2026 2.xlsx")
        XCTAssertEqual(try make("Expenses 2026", "xlsx"), "Expenses 2026 3.xlsx")
        // names that only look alike are not counted
        try put("Plan 4 draft.txt", "Plan 4x.txt", "Planning 9.txt", "Plan  8.txt", "Plan 6.pdf", "Plan -3.txt")
        XCTAssertEqual(try make("Plan"), "Plan.txt")
        // past 999 it still finds a free name and replaces nothing
        try put("Notes 999.txt")
        XCTAssertEqual(try make("Notes"), "Notes 1000.txt")
        XCTAssertEqual(try make("Notes"), "Notes 1001.txt")
        // nothing that was there was touched
        for old in ["file.txt", "file 20.txt", "Report 3.txt", "SUMMARY 5.TXT", "Expenses 2026.xlsx", "Notes 999.txt"] {
            XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(old), encoding: .utf8), "old", old)
        }
    }

    func testTheNextNumberIsWorkedOutFromTheNamesAlone() {
        func next(_ stem: String, _ names: [String]) -> Int { MadeDocument.nextNumber(stem: stem, ending: "pdf", among: names) }
        XCTAssertEqual(next("Report", []), 1)
        XCTAssertEqual(next("Report", ["Report.pdf"]), 2)
        XCTAssertEqual(next("Report", ["Report 7.pdf"]), 8)
        XCTAssertEqual(next("Report", ["Report.pdf", "Report 2.pdf", "Report 19.pdf", "Report 3.pdf"]), 20)
        XCTAssertEqual(next("Report", ["report 007.PDF"]), 8)
        XCTAssertEqual(next("Report", ["Report 2026.pdf", "Report.txt", "Report 5.txt", "Reports 4.pdf", "Report 0.pdf"]), 1)
        XCTAssertEqual(next("Café", ["Cafe\u{301} 3.pdf"]), 4, "the same letters written the other way are the same name")
    }
}
