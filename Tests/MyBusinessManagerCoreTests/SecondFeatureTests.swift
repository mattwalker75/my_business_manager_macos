import XCTest
@testable import MyBusinessManagerCore

/// The second set of enhancements of 1.1.0 (Matt's picks of December 26, 2026): 2027's tax figures and mileage
/// rates the person adds (UP6, UP8), the 1099 file for the IRS (UP7), a password on backups (UP15), and
/// bringing pictures in from a folder (NEW10).
final class TaxFiguresTests: XCTestCase {
    func testTheBracketsOf2027AreTheYearsOwn() {
        let f = TaxYearFigures.of(2027)
        XCTAssertTrue(f.complete)
        XCTAssertEqual(f.note, "")
        // at the edges of the first two brackets (Rev. Proc. 2026-35)
        XCTAssertEqual(f.incomeTax(on: 1_280_000, .single), 128_000)
        XCTAssertEqual(f.incomeTax(on: 5_202_500, .single), 128_000 + 470_700)
        XCTAssertEqual(f.incomeTax(on: 2_560_000, .joint), 256_000)
        XCTAssertEqual(f.incomeTax(on: 1_825_000, .headOfHousehold), 182_500)
        // above the last listed edge the rate is 37%
        XCTAssertEqual(f.incomeTax(on: 66_137_500 + 100_000, .single) - f.incomeTax(on: 66_137_500, .single), 37_000)
        // every status has six edges, each above the one before, and 2027's are above 2026's
        let last = TaxYearFigures.of(2026)
        for status in FilingStatus.allCases {
            let edges = (f.brackets[status] ?? []).map(\.upTo)
            XCTAssertEqual(edges.count, 6)
            XCTAssertEqual(edges, edges.sorted())
            XCTAssertTrue(zip(edges, (last.brackets[status] ?? []).map(\.upTo)).allSatisfy { $0 > $1 }, "\(status)")
        }
        // the tax each table gives at the top of its last listed bracket is the IRS's own figure (Rev. Proc.
        // 2026-35, section 3.01: "$197,360.00 plus 37% of the excess over $661,350" for a head of household)
        XCTAssertEqual(f.incomeTax(on: 66_135_000, .headOfHousehold), 19_736_000)
        XCTAssertEqual(f.incomeTax(on: 79_365_000, .joint), 21_329_050)
        XCTAssertEqual(f.incomeTax(on: 26_455_000, .headOfHousehold), 5_848_000)
        XCTAssertEqual(f.incomeTax(on: 6_965_000, .headOfHousehold), 799_300)
        // the least the business-income deduction is: $400 from $1,000 of profit in 2026, $415 from $1,030 in 2027
        XCTAssertEqual(TaxYearFigures.of(2026).qbiFloor.deduction, 40_000)
        XCTAssertEqual(f.qbiFloor.profit, 103_000)
        XCTAssertEqual(f.qbiFloor.deduction, 41_500)
        var joint = TaxWorksheetInputs(); joint.status = .joint; joint.otherIncomeCents = 10_000_000
        XCTAssertEqual(TaxWorksheet.work(year: 2027, profit: 110_000, inputs: joint).businessDeductionCents, 41_500)
        XCTAssertEqual(TaxWorksheet.work(year: 2026, profit: 110_000, inputs: joint).businessDeductionCents, 40_000)
        XCTAssertLessThan(TaxWorksheet.work(year: 2027, profit: 102_000, inputs: joint).businessDeductionCents, 41_500, "under $1,030 there is no least amount")
        // a year past the last one known still says so
        XCTAssertFalse(TaxYearFigures.of(2028).complete)
        XCTAssertTrue(TaxYearFigures.of(2028).note.contains("2027's"))
    }

    func testAMileageRateThePersonAddsIsUsedForItsDays() throws {
        let b = try Bench()
        // the app's own: two rates in 2026, and none named for 2027
        XCTAssertEqual(MileageRates.rate(on: "2026-03-01")?.cents, 72.5)
        XCTAssertEqual(MileageRates.rate(on: "2026-09-01")?.cents, 76)
        let unknown = MileageRates.rate(on: "2027-02-01")
        XCTAssertEqual(unknown?.cents, 76)
        XCTAssertEqual(unknown?.known, false)
        XCTAssertEqual(b.store.ownMileageRates(), [])
        // what can't be a rate is refused
        XCTAssertThrowsError(try b.store.addOwnMileageRate(from: "2027-01-01", to: "2026-12-31", cents: 78))
        XCTAssertThrowsError(try b.store.addOwnMileageRate(from: "2027-01-01", to: "2027-12-31", cents: 0))
        XCTAssertThrowsError(try b.store.addOwnMileageRate(from: "not a day", to: "2027-12-31", cents: 78))
        try b.store.addOwnMileageRate(from: "2027-01-01", to: "2027-12-31", cents: 78.5)
        XCTAssertThrowsError(try b.store.addOwnMileageRate(from: "2027-06-01", to: "2027-08-31", cents: 80), "two of the person's own may not overlap")
        let own = b.store.ownMileageRates()
        XCTAssertEqual(own, [OwnMileageRate(from: "2027-01-01", to: "2027-12-31", cents: 78.5)])
        let named = MileageRates.rate(on: "2027-02-01", own: own)
        XCTAssertEqual(named?.cents, 78.5)
        XCTAssertEqual(named?.known, true)
        // after the last day anyone named a rate for: the latest of all, marked as not known
        let later = MileageRates.rate(on: "2028-02-01", own: own)
        XCTAssertEqual(later?.cents, 78.5)
        XCTAssertEqual(later?.known, false)
        // the person's own goes before the app's for the same days
        XCTAssertEqual(MileageRates.rate(on: "2026-03-01", own: [OwnMileageRate(from: "2026-01-01", to: "2026-12-31", cents: 70)])?.cents, 70)
        // a trip saved with no rate typed takes it
        let mileage = try XCTUnwrap(InfoRegistry.section("mileage", for: .business))
        let row = try b.files.saveInfoRow(mileage, id: nil, ["trip_date": "2027-03-04", "purpose": "Client visit", "miles": "10"])
        XCTAssertEqual(row["deductible_rate"]?.double, 0.785)
        // kept in one private file at the top of the data folder, beside whatever else it holds
        let file = b.root.appendingPathComponent(DataStore.taxFiguresFile)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) ?? 0, 0o600)
        try b.store.removeOwnMileageRate(from: "2027-01-01", to: "2027-12-31")
        XCTAssertEqual(b.store.ownMileageRates(), [])
    }
}

final class Ten99FileTests: XCTestCase {
    private func party(_ name: String, tin: String = "12-3456789") -> TaxParty {
        var p = TaxParty()
        p.businessName = name; p.tin = tin
        p.address1 = "48 Harbor Lane"; p.city = "Portland"; p.state = "me"; p.zip = "04101"
        return p
    }

    func testTheColumnsAreTheIRSsFiftyFour() {
        XCTAssertEqual(Ten99File.header.count, 54)
        XCTAssertEqual(Ten99File.header.first, "Form Type")
        XCTAssertEqual(Ten99File.header[3], "Payer Taxpayer ID Number")             // D
        XCTAssertEqual(Ten99File.header[20], "Recipient Taxpayer ID Number")         // U
        XCTAssertEqual(Ten99File.header[37], "Box 1 - Nonemployee Compensation")     // AL
        XCTAssertEqual(Ten99File.header.last, "State 2 - Special Data Entries")      // BB
        XCTAssertEqual(Set(Ten99File.header).count, 54)
    }

    func testWordsAndNumbersAreWrittenAsTheIRSTakesThem() {
        XCTAssertEqual(Ten99File.business("Café  Zoë, Inc."), "Cafe Zoe Inc")
        XCTAssertEqual(Ten99File.business("O’Neil & Sons (East) #2"), "O'Neil & Sons (East) #2", "a business's name may have an apostrophe; a person's may not")
        XCTAssertEqual(Ten99File.person("Mary-Jo O’Brien 3rd"), "Mary-Jo OBrien rd")
        XCTAssertEqual(Ten99File.street("120 N. Main St., Apt #4/B"), "120 N Main St Apt 4/B")
        XCTAssertEqual(Ten99File.town("Winston-Salem"), "Winston Salem")
        XCTAssertEqual(Ten99File.taxNumber("123456789", type: "EIN"), "12-3456789")
        XCTAssertEqual(Ten99File.taxNumber("123-45-6789", type: "SSN"), "123-45-6789")
        XCTAssertEqual(Ten99File.taxNumber("12 3456789", type: "ITIN"), "123-45-6789")
        XCTAssertNil(Ten99File.taxNumber("12345678", type: "EIN"))
        XCTAssertNil(Ten99File.taxNumber("12345678X", type: "EIN"))
        XCTAssertEqual(party("A", tin: "123456789").coveredTIN, "••-•••6789")
    }

    func testWhatIsMissingIsSaid() {
        XCTAssertEqual(Ten99File.problems(party("Northside Design LLC"), payer: false), [])
        var p = party("")
        XCTAssertTrue(Ten99File.problems(p, payer: false).contains("no business name"))
        p = party("Northside Design LLC", tin: "")
        XCTAssertEqual(Ten99File.problems(p, payer: false), ["no tax number"])
        p = party("Northside Design LLC"); p.state = "Maine"
        XCTAssertEqual(Ten99File.problems(p, payer: false), ["the state is not a two-letter abbreviation"])
        p = party("Northside Design LLC"); p.zip = "0410"
        XCTAssertEqual(Ten99File.problems(p, payer: false), ["the ZIP code is not 5 or 9 digits"])
        p = party("Northside Design LLC"); p.address1 = String(repeating: "Long Road ", count: 5)
        XCTAssertTrue(Ten99File.problems(p, payer: false).first?.contains("over 35 characters") ?? false)
        // a person needs a first and a last name; an ITIN is a payee's kind only
        p = party(""); p.isBusiness = false; p.tinType = "ITIN"; p.first = "Rosa"
        XCTAssertEqual(Ten99File.problems(p, payer: false), ["no first and last name"])
        p.last = "Alvarez"
        XCTAssertEqual(Ten99File.problems(p, payer: false), [])
        XCTAssertEqual(Ten99File.problems(p, payer: true), ["the tax number is not nine digits"], "a payer has an EIN or an SSN")
        p = party("Acme LLC"); p.phone = "555-0142"
        XCTAssertEqual(Ten99File.problems(p, payer: true), ["the telephone number is not ten digits"])
    }

    func testTheFileHasOneLineForEachPayeeInTheIRSsColumns() throws {
        let b = try Bench()
        let f = b.files
        try f.addTransaction(date: "2026-03-02", type: "Expense", counterparty: "R. Alvarez Photography", amount: 150_000, category: "Contract labor")
        try f.addTransaction(date: "2026-09-02", type: "Expense", counterparty: "R. Alvarez Photography", amount: 90_000, category: "Contract labor")
        try f.addTransaction(date: "2026-05-01", type: "Expense", counterparty: "Corner Cafe", amount: 4_000, category: "Meals")
        // your own details start from the Info page: the company, the main address, the main telephone
        _ = try f.saveInfoRecord(InfoRegistry.section("company", for: .business)!, ["legal_name": "Acme, LLC", "ein": "98-7654321"])
        _ = try f.saveInfoRow(InfoRegistry.section("addresses", for: .business)!, id: nil, ["label": "Old", "line1": "1 Old Road", "city": "Bath", "state": "ME", "postal_code": "04530"])
        _ = try f.saveInfoRow(InfoRegistry.section("addresses", for: .business)!, id: nil, ["label": "Studio", "line1": "48 Harbor Lane", "line2": "Suite 3", "city": "Portland", "state": "ME", "postal_code": "04101", "is_primary": "true"])
        _ = try f.saveInfoRow(InfoRegistry.section("phones", for: .business)!, id: nil, ["label": "Studio", "number": "(207) 555-0142", "is_primary": "true"])
        let payer = try f.ten99Payer()
        XCTAssertEqual(payer.businessName, "Acme, LLC")
        XCTAssertEqual(payer.tin, "98-7654321")
        XCTAssertEqual(payer.address1, "48 Harbor Lane")
        XCTAssertEqual(payer.zip, "04101")
        XCTAssertEqual(Ten99File.problems(payer, payer: true), [])
        // nobody has details yet: nothing can be written, and that is said
        var all = try f.ten99Recipients(year: 2026)
        XCTAssertEqual(all.map(\.payee.counterparty), ["R. Alvarez Photography", "Corner Cafe"])
        XCTAssertEqual(all[0].problems, ["no tax number or address yet"])
        XCTAssertThrowsError(try Ten99File.csv(year: 2026, payer: payer, recipients: [all[0]]))
        XCTAssertThrowsError(try Ten99File.csv(year: 2026, payer: payer, recipients: []))
        // a person's details, found again whatever the capitals of the name
        var who = TaxParty()
        who.isBusiness = false; who.tinType = "SSN"; who.tin = "987-65-4320"; who.first = "Rosa"; who.last = "Álvarez"
        who.address1 = "9 Pier St."; who.city = "South Portland"; who.state = "ME"; who.zip = "04106-1234"
        try f.setTen99Details(who, for: "r. alvarez photography")
        XCTAssertEqual(try f.ten99Details(for: "R. ALVAREZ   Photography").tin, "987-65-4320")
        all = try f.ten99Recipients(year: 2026)
        XCTAssertTrue(all[0].isReady)
        let text = String(decoding: try Ten99File.csv(year: 2026, payer: payer, recipients: [all[0]]), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("Form Type,Tax Year,"), "nothing stands before the first column's name")
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 2)
        // (no cell of this line holds a comma, so the line can be cut at its commas)
        let cells = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(cells.count, 54)
        XCTAssertEqual(Array(cells[0..<6]), ["1099-NEC", "2026", "EIN", "98-7654321", "B", "Acme LLC"])
        XCTAssertEqual(Array(cells[11..<19]), ["US", "48 Harbor Lane", "Suite 3", "Portland", "ME", "04101", "D", "2075550142"])
        XCTAssertEqual(Array(cells[19..<22]), ["SSN", "987-65-4320", "I"])
        XCTAssertEqual(Array(cells[24..<27]), ["Rosa", "", "Alvarez"])
        XCTAssertEqual(Array(cells[28..<34]), ["US", "9 Pier St", "", "South Portland", "ME", "041061234"])
        XCTAssertEqual(Array(cells[36..<39]), ["N", "2400.00", "N"])
        XCTAssertTrue(cells[39...].allSatisfy { $0.isEmpty })
        // your own details, once saved, are what is used (the Info page is no longer asked)
        var mine = payer
        mine.businessName = "Acme Holdings LLC"
        try f.setTen99Payer(mine)
        XCTAssertEqual(try f.ten99Payer().businessName, "Acme Holdings LLC")
        XCTAssertEqual(f.ten99FileName(year: 2026), "Acme_LLC_1099-NEC_2026_for_IRS.csv")
    }

    func testTaxNumbersAreAsPrivateAsLogins() throws {
        let b = try Bench()
        let f = b.files
        try f.addTransaction(date: "2026-03-02", type: "Expense", counterparty: "Northside Design LLC", amount: 300_000, category: "Contract labor")
        try f.setTen99Details(party("Northside Design LLC", tin: "55-1239876"), for: "Northside Design LLC")
        let file = f.url(ResourceStore.ten99DetailsFile)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) ?? 0, 0o600)
        XCTAssertTrue(ResourceStore.privateFiles.contains(ResourceStore.ten99DetailsFile))
        // Search never finds one, by its digits or by the address kept with it
        XCTAssertEqual(f.search("55-1239876").count, 0)
        XCTAssertEqual(f.search("1239876").count, 0)
        // Export Everything leaves the file out unless Logins & Secrets are asked for too
        let out = scratchFolder("export")
        defer { try? FileManager.default.removeItem(at: out) }
        let plain = out.appendingPathComponent("plain.zip"), full = out.appendingPathComponent("full.zip")
        try b.store.exportEverything(to: plain)
        XCTAssertFalse(Zip.names(of: plain).contains { $0.contains("1099_details") })
        try b.store.exportEverything(to: full, includeLogins: true)
        XCTAssertTrue(Zip.names(of: full).contains { $0.hasSuffix("Tables/Financials_1099_details.csv") })
        // the vault never hands it over, wherever the vault's folder is
        let vault = Vault(folder: f.folder.appendingPathComponent("Financials"))
        XCTAssertThrowsError(try vault.resolve("1099_details.json"))
        // and it never gets into the history
        XCTAssertTrue(History.skips(ResourceStore.ten99DetailsFile))
    }
}

final class BackupLockTests: XCTestCase {
    override func setUp() { BackupLock.rounds = 1_000 }
    override func tearDown() { BackupLock.rounds = 600_000 }

    func testASealedFileOpensOnlyWithItsPassword() throws {
        let dir = scratchFolder("lock")
        defer { try? FileManager.default.removeItem(at: dir) }
        // three and a bit pieces, so that the pieces and their order are tried
        var bytes = Data(count: 3 * (1 << 20) + 12_345)
        bytes.withUnsafeMutableBytes { raw in for i in stride(from: 0, to: raw.count, by: 4097) { raw[i] = UInt8(truncatingIfNeeded: i) } }
        let plain = dir.appendingPathComponent("plain.zip"), sealed = dir.appendingPathComponent("sealed.mbmbackup"), opened = dir.appendingPathComponent("opened.zip")
        try bytes.write(to: plain)
        XCTAssertFalse(BackupLock.isLocked(plain))
        try BackupLock.lock(plain, to: sealed, password: "correct horse battery")
        XCTAssertTrue(BackupLock.isLocked(sealed))
        let onDisk = try Data(contentsOf: sealed)
        XCTAssertGreaterThan(onDisk.count, bytes.count)
        XCTAssertNil(onDisk.range(of: bytes.prefix(64)), "what is written is not the plain bytes")
        try BackupLock.unlock(sealed, to: opened, password: "correct horse battery")
        XCTAssertEqual(try Data(contentsOf: opened), bytes)
        try FileManager.default.removeItem(at: opened)
        // a wrong password: said in words, and nothing is left behind
        XCTAssertThrowsError(try BackupLock.unlock(sealed, to: opened, password: "correct horse batterY")) { XCTAssertEqual("\($0)", BackupLock.wrongPassword) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: opened.path))
        // the same words typed with an accent made of two characters open it too (é as e + ´)
        try BackupLock.lock(plain, to: sealed, password: "caf\u{00E9} au lait")
        try BackupLock.unlock(sealed, to: opened, password: "cafe\u{0301} au lait")
        try FileManager.default.removeItem(at: opened)
        // cut short, or one byte changed in the middle: refused, nothing left
        let whole = try Data(contentsOf: sealed)
        try whole.prefix(whole.count - 100).write(to: sealed)
        XCTAssertThrowsError(try BackupLock.unlock(sealed, to: opened, password: "café au lait")) { XCTAssertTrue("\($0)".contains("cut short"), "\($0)") }
        var changed = whole
        changed[changed.count / 2] ^= 0x01
        try changed.write(to: sealed)
        XCTAssertThrowsError(try BackupLock.unlock(sealed, to: opened, password: "café au lait")) { XCTAssertTrue("\($0)".contains("changed or damaged"), "\($0)") }
        // a piece dropped from the end (the last one says it is the last): refused
        try (whole + Data([0])).write(to: sealed)
        XCTAssertThrowsError(try BackupLock.unlock(sealed, to: opened, password: "café au lait"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: opened.path))
        // an empty file seals and opens too; no password at all is refused
        try Data().write(to: plain)
        try BackupLock.lock(plain, to: sealed, password: "eight chars")
        try BackupLock.unlock(sealed, to: opened, password: "eight chars")
        XCTAssertEqual(try Data(contentsOf: opened), Data())
        XCTAssertThrowsError(try BackupLock.lock(plain, to: sealed, password: ""))
        XCTAssertNotNil(BackupLock.passwordProblem("short"))
        XCTAssertNotNil(BackupLock.passwordProblem("long enough", again: "long enougH"))
        XCTAssertNil(BackupLock.passwordProblem("long enough", again: "long enough"))
        XCTAssertFalse(BackupLock.isLocked(dir.appendingPathComponent("not there")))
    }

    func testABackupWithAPasswordIsRestoredWithItAndNeverWithout() throws {
        let b = try Bench()
        try b.files.createNote(title: "Kept", body: "the words of the note")
        _ = try b.files.saveLogin(id: nil, description: "Bank sign-in", url: nil, secret: "hunter2-SECRET-VALUE", folder: nil)
        let out = scratchFolder("sealed")
        defer { try? FileManager.default.removeItem(at: out) }
        XCTAssertEqual(DataStore.backupName("Acme_LLC_backup_2026-12-26.zip", locked: true), "Acme_LLC_backup_2026-12-26.mbmbackup")
        XCTAssertEqual(DataStore.backupName("Acme_LLC_backup_2026-12-26.zip", locked: false), "Acme_LLC_backup_2026-12-26.zip")
        let sealed = out.appendingPathComponent(DataStore.backupName(b.files.backupName(), locked: true))
        try b.files.backup(to: sealed, password: "correct horse battery")
        XCTAssertTrue(BackupLock.isLocked(sealed))
        let bytes = try Data(contentsOf: sealed)
        XCTAssertNil(bytes.range(of: Data("hunter2".utf8)), "a login's secret is not readable in the sealed file")
        XCTAssertNil(bytes.range(of: Data("MANIFEST".utf8)))
        XCTAssertEqual(Zip.names(of: sealed), [], "it is not a zip any more")
        // looked at with the password; never without, and never with another
        XCTAssertThrowsError(try b.store.inspectBackup(sealed, password: nil)) { XCTAssertEqual("\($0)", BackupLock.wrongPassword) }
        XCTAssertThrowsError(try b.store.inspectBackup(sealed, password: "not the password")) { XCTAssertEqual("\($0)", BackupLock.wrongPassword) }
        let info = try b.store.inspectBackup(sealed, password: "correct horse battery")
        XCTAssertEqual(info.resourceName, "Acme LLC")
        let restored = try b.store.restore(info, as: "Acme back")
        XCTAssertEqual(try ResourceStore(b.store, restored).notes().map(\.title), ["Kept"])
        // a plain backup is still looked at as before, whatever password is offered
        let plain = out.appendingPathComponent(b.files.backupName())
        try b.files.backup(to: plain, password: nil)
        XCTAssertFalse(BackupLock.isLocked(plain))
        b.store.discard(try b.store.inspectBackup(plain, password: "anything"))
        // opened into a plain zip to keep
        let opened = out.appendingPathComponent("opened.zip")
        try b.store.unlockBackup(sealed, to: opened, password: "correct horse battery")
        XCTAssertTrue(Zip.names(of: opened).contains { $0.hasSuffix("MANIFEST.json") })
    }

    func testScheduledBackupsAreSealedWhenAskedAndNeverMadeOpenByMistake() throws {
        let b = try Bench()
        try b.files.createNote(title: "Kept", body: "words")
        let out = scratchFolder("scheduled")
        defer { try? FileManager.default.removeItem(at: out) }
        var settings = BackupSettings()
        settings.enabled = true; settings.folder = out.path; settings.keep = 2; settings.protect = true
        // set to have a password, and none saved: nothing is made
        XCTAssertThrowsError(try b.store.runScheduledBackup(settings, password: nil, today: "2026-12-01")) { XCTAssertEqual("\($0)", DataStore.noBackupPassword) }
        XCTAssertThrowsError(try b.store.runScheduledBackup(settings, password: "", today: "2026-12-01"))
        XCTAssertEqual((try FileManager.default.contentsOfDirectory(atPath: out.path)).count, 0)
        let first = try b.store.runScheduledBackup(settings, password: "correct horse battery", today: "2026-12-01")
        XCTAssertEqual(first.pathExtension, BackupLock.fileExtension)
        XCTAssertTrue(BackupLock.isLocked(first))
        // a sealed one counts as the app's own: it makes the next one not due, and is trimmed like the others
        XCTAssertEqual(b.store.keptBackups(in: out).map(\.day), ["2026-12-01"])
        settings.every = .weekly
        XCTAssertFalse(b.store.backupIsDue(settings, today: "2026-12-03"))
        settings.protect = false
        try b.store.runScheduledBackup(settings, today: "2026-12-02")
        try b.store.runScheduledBackup(settings, today: "2026-12-03")
        XCTAssertEqual(b.store.keptBackups(in: out).map { $0.url.lastPathComponent.suffix(14) }.map(String.init), ["2026-12-03.zip", "2026-12-02.zip"])
        XCTAssertTrue(b.inTrash(first.lastPathComponent))
        // the switch travels in settings.json; the password never does
        var app = AppSettings()
        app.backup = settings
        app.backup.protect = true
        let written = String(decoding: JSON.data(app.json), as: UTF8.self)
        XCTAssertTrue(AppSettings(json: try JSON.parse(written)).backup.protect)
        XCTAssertFalse(written.lowercased().contains("password"))
        XCTAssertFalse(AppSettings().backup.protect, "off until it is switched on")
    }
}

final class InboxTests: XCTestCase {
    func testTheInboxListsPicturesAndScansTheNewestFirst() throws {
        let b = try Bench()
        let inbox = scratchFolder("inbox")
        defer { try? FileManager.default.removeItem(at: inbox) }
        func put(_ name: String, age: TimeInterval) throws {
            let url = inbox.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Clock.now().addingTimeInterval(-age)], ofItemAtPath: url.path)
        }
        try put("IMG_0001.HEIC", age: 300)
        try put("scan.pdf", age: 100)
        try put("receipt.JPG", age: 200)
        try put("notes.txt", age: 50)
        try put(".hidden.png", age: 10)
        try put(".photo.png.tmp-12-34", age: 10)
        try FileManager.default.createDirectory(at: inbox.appendingPathComponent("inside.png"), withIntermediateDirectories: true)
        XCTAssertEqual(Inbox.files(in: inbox, picturesOnly: false).map(\.name), ["scan.pdf", "receipt.JPG", "IMG_0001.HEIC"])
        XCTAssertEqual(Inbox.files(in: inbox, picturesOnly: true).map(\.name), ["receipt.JPG", "IMG_0001.HEIC"])
        XCTAssertEqual(Inbox.files(in: inbox, picturesOnly: false).map(\.isPicture), [false, true, true])
        XCTAssertEqual(Inbox.files(in: inbox.appendingPathComponent("not there"), picturesOnly: false), [])
        // never the data folder or anything inside it; a folder that is not there says so
        XCTAssertNil(Inbox.problem(with: inbox, dataFolder: b.root))
        XCTAssertNotNil(Inbox.problem(with: b.root, dataFolder: b.root))
        XCTAssertNotNil(Inbox.problem(with: b.files.folder.appendingPathComponent("Images"), dataFolder: b.root))
        XCTAssertTrue(Inbox.problem(with: inbox.appendingPathComponent("gone"), dataFolder: b.root)?.contains("not there") ?? false)
        // the folder is remembered on this Mac only
        var prefs = AppPrefs()
        prefs.inboxFolder = inbox.path
        try prefs.save()
        XCTAssertEqual(AppPrefs.load().inboxFolder, inbox.path)
        prefs.inboxFolder = nil
        try prefs.save()
        XCTAssertNil(AppPrefs.load().inboxFolder)
        // something that arrives with no name gets one that sorts by when it came
        XCTAssertEqual(Inbox.name("Pasted", ending: "png", at: Date(timeIntervalSince1970: 0)).hasPrefix("Pasted 19"), true)
        XCTAssertTrue(Inbox.name("Pasted", ending: "png").hasSuffix(".png"))
    }
}
