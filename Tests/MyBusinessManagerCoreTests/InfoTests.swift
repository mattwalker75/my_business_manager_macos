import XCTest
@testable import MyBusinessManagerCore

final class InfoTests: XCTestCase {
    func testEachKindOfResourceHasItsOwnSections() {
        let business = InfoRegistry.sections(for: .business), project = InfoRegistry.sections(for: .project), personal = InfoRegistry.sections(for: .personal)
        XCTAssertEqual(business.count, 26)
        XCTAssertEqual(project.count, 14)
        XCTAssertEqual(personal.count, 30)
        XCTAssertEqual(InfoRegistry.groups(for: .business).map(\.label), ["Business Information", "Contact Information", "Financial & Compliance", "People & Relationships", "Technology & Licensing", "Assets & Operations"])
        XCTAssertEqual(InfoRegistry.groups(for: .project).first?.label, "Project Information")
        XCTAssertEqual(InfoRegistry.groups(for: .project).first?.featureKey, "bigroup:Business Information", "Settings keeps the group's own key, not its name for this kind")
        XCTAssertEqual(InfoRegistry.section("company", for: .personal)?.label, "About Me")
        XCTAssertEqual(InfoRegistry.section("company", for: .personal)?.fields.map(\.column), ["legal_name", "ssn", "birthday", "place_of_birth", "motto"])
        XCTAssertNil(InfoRegistry.section("company", for: .business)?.field("ssn"))
        XCTAssertNil(InfoRegistry.section("milestones", for: .business))
        XCTAssertNotNil(InfoRegistry.section("milestones", for: .project))
        XCTAssertNotNil(InfoRegistry.section("pets", for: .personal))
        let owners = InfoRegistry.section("owners", for: .business)!
        XCTAssertEqual(owners.file, "BusinessInfo/owners.json")
        XCTAssertEqual(owners.pk, "owner_id")
        XCTAssertEqual(owners.summaryFields.map(\.column), ["name", "role", "is_board_member"])
        XCTAssertEqual(owners.order.first?.column, "is_board_member")
        XCTAssertTrue(owners.field("name")!.required)
        XCTAssertEqual(InfoRegistry.section("company", for: .business)!.field("entity_type")!.options.first, "LLC")
        // every section says where it is kept, and none is kept in the same file as another
        for sections in [business, project, personal] { XCTAssertEqual(Set(sections.map(\.file)).count, sections.count) }
    }

    func testARowIsCheckedAndKeptInTheWebVersionsShape() throws {
        let b = try Bench()
        let owners = InfoRegistry.section("owners", for: .business)!
        XCTAssertThrowsError(try b.files.saveInfoRow(owners, id: nil, ["name": "  "]), "a name is needed")
        XCTAssertThrowsError(try b.files.saveInfoRow(owners, id: nil, ["name": "Dana", "date_joined": "2026-02-31"]))
        XCTAssertFalse(b.exists("next_ids.json"), "nothing is counted for a row that was refused")
        let dana = try b.files.saveInfoRow(owners, id: nil, ["name": " Dana Whitfield ", "role": "Managing member", "is_board_member": "true", "date_joined": "2024-06-01", "notes": ""])
        try b.files.saveInfoRow(owners, id: nil, ["name": "Alex Reyes"])
        XCTAssertEqual(dana["owner_id"]?.int, 1)
        XCTAssertEqual(dana["name"]?.string, "Dana Whitfield")
        XCTAssertEqual(dana["is_board_member"]?.bool, true)
        XCTAssertEqual(dana["notes"], .null)
        XCTAssertEqual(try b.files.infoRows(owners).map { $0["name"]?.string }, ["Dana Whitfield", "Alex Reyes"], "board members first, then by name")
        XCTAssertEqual(b.files.ownerNames().sorted(), ["Alex Reyes", "Dana Whitfield"], "Meeting Minutes finds them")
        XCTAssertEqual(b.files.boardRoles()["Dana Whitfield"], "Managing member")
        // a change keeps what the form doesn't show
        var all = try b.files.rows(owners.file)
        all[0]["kept_by_hand"] = .string("yes")
        try b.files.write(all, to: owners.file)
        let changed = try b.files.saveInfoRow(owners, id: 1, ["name": "Dana W.", "is_board_member": "false"])
        XCTAssertEqual(changed["kept_by_hand"]?.string, "yes")
        XCTAssertEqual(changed["role"]?.string, "Managing member")
        XCTAssertEqual(InfoValue.shown(changed, owners.field("is_board_member")!), "No")
        try b.files.deleteInfoRow(owners, id: 1)
        XCTAssertEqual(try b.files.infoRows(owners).count, 1)
        XCTAssertEqual(try b.files.saveInfoRow(owners, id: nil, ["name": "New"])["owner_id"]?.int, 3, "a number is never used twice")
    }

    func testMoneyDatesNumbersAndChoices() throws {
        let b = try Bench()
        let loans = InfoRegistry.section("loans", for: .business)!
        let money = try XCTUnwrap(loans.fields.first { $0.kind == .cents })
        let first = try XCTUnwrap(loans.fields.first { $0.required })
        let row = try b.files.saveInfoRow(loans, id: nil, [first.column: "First National", money.column: "12,500.50"])
        XCTAssertEqual(row[money.key]?.double, 12500.5, "dollars in the file, under the name without _cents")
        XCTAssertFalse(money.key.hasSuffix("_cents"))
        XCTAssertEqual(InfoValue.typed(row, money), "12500.50")
        XCTAssertEqual(InfoValue.shown(row, money), "$12,500.50")
        XCTAssertThrowsError(try b.files.saveInfoRow(loans, id: nil, [first.column: "X", money.column: "lots"]))
        // the mileage rate is typed in cents a mile and kept in dollars a mile, as the web version's file had it
        let mileage = InfoRegistry.section("mileage", for: .business)!
        let rate = mileage.field("deductible_rate_cents")!
        XCTAssertEqual(rate.defaultValue, "72.5")
        let trip = try b.files.saveInfoRow(mileage, id: nil, ["trip_date": "2026-03-02", "miles": "100", "deductible_rate_cents": "72.5"])
        XCTAssertEqual(trip["deductible_rate"]?.double, 0.725)
        XCTAssertEqual(InfoValue.typed(trip, rate), "72.5")
        XCTAssertEqual(b.files.trips().first?.rateCents ?? 0, 72.5, accuracy: 0.0001)
        XCTAssertEqual(Reports.taxSummary([], year: 2026, trips: b.files.trips()).mileageDeductionCents, 7_250)
    }

    func testTheOneRecordOfASingleSection() throws {
        let b = try Bench()
        let company = InfoRegistry.section("company", for: .business)!
        XCTAssertNil(try b.files.infoRecord(company))
        XCTAssertNil(b.files.infoCounts([company])["company"])
        try b.files.saveInfoRecord(company, ["legal_name": "Acme, LLC", "ein": "12-3456789", "entity_type": "LLC"])
        try b.files.saveInfoRecord(company, ["dba": "Acme"])
        let record = try XCTUnwrap(try b.files.infoRecord(company))
        XCTAssertEqual(record["legal_name"]?.string, "Acme, LLC")
        XCTAssertEqual(record["dba"]?.string, "Acme")
        XCTAssertEqual(b.files.infoCounts([company])["company"], 1)
        XCTAssertEqual(b.files.letterhead().name, "Acme, LLC", "an invoice's PDF takes its sender from here")
        XCTAssertTrue(b.files.letterhead().lines.contains("EIN: 12-3456789"))
        // the web version wrote "null" for a company with nothing in it
        try AtomicFile.write(Data("null\n".utf8), to: b.files.url(company.file))
        XCTAssertNil(try b.files.infoRecord(company))
    }

    func testAPropertysValueIsItsLatestEntry() throws {
        let b = try Bench("Me")
        let properties = InfoRegistry.section("properties", for: .personal)!
        let first = try XCTUnwrap(properties.fields.first { $0.required } ?? properties.fields.first)
        let home = try b.files.saveInfoRow(properties, id: nil, [first.column: "12 Shore Road"])
        let id = try XCTUnwrap(home["property_id"]?.int)
        try b.files.addPropertyValue(id, asOf: "2025-01-01", cents: 40_000_000, notes: "Purchase")
        try b.files.addPropertyValue(id, asOf: "2026-06-01", cents: 45_500_000, notes: nil)
        XCTAssertThrowsError(try b.files.addPropertyValue(id, asOf: "June", cents: 1, notes: nil))
        XCTAssertEqual(try b.files.propertyValues(id).map { $0["as_of_date"]?.string }, ["2026-06-01", "2025-01-01"])
        XCTAssertEqual(try b.files.rows(properties.file)[0]["current_value"]?.double, 455_000)
        try b.files.deletePropertyValue(id, valueID: 2)
        XCTAssertEqual(try b.files.rows(properties.file)[0]["current_value"]?.double, 400_000)
        try b.files.deleteInfoRow(properties, id: id)
        XCTAssertEqual(try b.files.rows("BusinessInfo/property_values.json").count, 0)
    }

    func testLogosAndResumes() throws {
        let b = try Bench()
        let a = try b.files.addInfoFile(.logos, from: b.file("Main Logo.png"), label: " Colour ")
        let second = try b.files.addInfoFile(.logos, from: b.file("Mark.png"))
        XCTAssertEqual(a.filePath, "BusinessInfo/Logos/1/Main_Logo.png")
        XCTAssertTrue(b.exists(a.filePath))
        XCTAssertTrue(a.isPrimary, "the first one is the logo")
        XCTAssertFalse(second.isPrimary)
        try b.files.updateInfoFile(.logos, id: second.id, label: "Mark", primary: true)
        XCTAssertEqual(try b.files.infoFiles(.logos).map(\.isPrimary), [true, false])
        XCTAssertEqual(try b.files.infoFiles(.logos).first?.id, second.id, "only one is the main one, and it comes first")
        try b.files.deleteInfoFile(.logos, id: a.id)
        XCTAssertTrue(b.inTrash("1"))
        let cv = try b.files.addInfoFile(.resumes, from: b.file("CV 2026.pdf"), label: "Current")
        XCTAssertEqual(cv.filePath, "BusinessInfo/Resumes/1/CV_2026.pdf")
        XCTAssertNil(try b.files.rows("BusinessInfo/resumes.json")[0]["is_primary"])
    }
}

final class DirectoryTests: XCTestCase {
    func testContactsWithFoldersCategoriesAndAPhoto() throws {
        let b = try Bench()
        XCTAssertEqual(try b.files.categories(.contacts).map(\.name).prefix(2), ["Customer", "Vendor"])
        let folder = try b.files.createFolder(.contacts, name: "Clients")
        let vendor = try XCTUnwrap(try b.files.categories(.contacts).first { $0.name == "Vendor" })
        XCTAssertThrowsError(try b.files.saveContact(Contact(name: " ")))
        var c = Contact(name: " Dana Lee ")
        c.businessName = "Pinecrest Dental"; c.email = "dana@example.com"; c.phone = ""; c.folderID = folder.id; c.categoryID = vendor.id
        let saved = try b.files.saveContact(c)
        try b.files.saveContact(Contact(name: "Aaron"))
        XCTAssertEqual(saved.name, "Dana Lee")
        XCTAssertNil(saved.phone)
        XCTAssertEqual(saved.initials, "DL")
        XCTAssertEqual(try b.files.contacts().map(\.name), ["Aaron", "Dana Lee"])
        let row = try XCTUnwrap(try b.files.rows("Contacts/contacts.json").first { $0["contact_id"]?.int == saved.id })
        XCTAssertEqual(row["folder_name"]?.string, "Clients")
        XCTAssertEqual(row["category_name"]?.string, "Vendor")
        // a photo has to be a picture; the old one goes to the Trash when it is replaced
        XCTAssertThrowsError(try b.files.setContactPhoto(id: saved.id, from: b.file("not a picture.png", "words")))
        try b.files.moveContacts([saved.id], to: nil)
        XCTAssertNil(try b.files.contacts().last?.folderID)
        XCTAssertTrue(String(decoding: b.files.contactsCSV(try b.files.contacts()), as: UTF8.self).contains("Dana Lee,Pinecrest Dental,Vendor,,,dana@example.com"))
        try b.files.deleteContact(id: saved.id)
        XCTAssertEqual(try b.files.contacts().count, 1)
    }

    func testTheCatalog() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.saveCatalogItem(CatalogItem(name: "")))
        var item = CatalogItem(kind: "service", name: "Brand design")
        item.priceCents = 240_000; item.sku = "BD-1"; item.createdDate = "2026-01-15"
        let saved = try b.files.saveCatalogItem(item)
        var bad = saved; bad.status = "gone"
        XCTAssertThrowsError(try b.files.saveCatalogItem(bad))
        var free = CatalogItem(name: "Sticker"); free.priceCents = nil
        try b.files.saveCatalogItem(free)
        let row = try XCTUnwrap(try b.files.rows("Products_Services/products_services.json").first)
        XCTAssertEqual(Array(row.keys.prefix(10)), ["item_id", "kind", "name", "sku", "price", "description", "product_url", "status", "created_date", "notes"])
        XCTAssertEqual(row["price"]?.int, 2400)
        try b.files.addCatalogFile(saved.id, from: b.file("spec sheet.pdf"))
        XCTAssertEqual(b.files.catalogFiles(saved.id).map(\.name), ["spec_sheet.pdf"])
        XCTAssertEqual(b.files.catalogFileCounts([saved.id, 9]), [saved.id: 1])
        XCTAssertTrue(String(decoding: b.files.catalogCSV(try b.files.catalog()), as: UTF8.self).contains("service,Brand design,BD-1,2400.00,active,2026-01-15,,,\nproduct,Sticker,,,active,,,,\n"))
        try b.files.deleteCatalogItem(id: saved.id)
        XCTAssertTrue(b.inTrash(String(saved.id)))
        XCTAssertEqual(try b.files.catalog().map(\.name), ["Sticker"])
    }

    func testBookmarksAreATree() throws {
        let b = try Bench()
        XCTAssertThrowsError(try b.files.addBookmark(parent: nil, isFolder: false, title: "IRS", url: "not an address at all"))
        XCTAssertThrowsError(try b.files.addBookmark(parent: nil, isFolder: false, title: " ", url: "irs.gov"))
        let irs = try b.files.addBookmark(parent: nil, isFolder: false, title: "IRS", url: "irs.gov", notes: " forms ")
        let taxes = try b.files.addBookmark(parent: nil, isFolder: true, title: "Taxes")
        let state = try b.files.addBookmark(parent: taxes.id, isFolder: false, title: "State", url: "https://www.maine.gov/revenue")
        let inner = try b.files.addBookmark(parent: taxes.id, isFolder: true, title: "Old")
        XCTAssertEqual(irs.url, "https://irs.gov")
        XCTAssertEqual(Bookmarks.host(state.url), "maine.gov")
        var tree = try b.files.bookmarks()
        XCTAssertEqual(tree.map(\.title), ["IRS", "Taxes"])
        XCTAssertEqual(tree[1].children.map(\.title), ["State", "Old"])
        XCTAssertEqual(tree[1].entryCount, 1)
        // the file is the tree itself, as the web version wrote it
        let file = try JSON.parse(Data(contentsOf: b.files.url("Bookmarks/bookmarks.json")))
        XCTAssertEqual(file.array?.first?.object?.keys, ["id", "parentId", "kind", "title", "url", "notes", "sortOrder", "children"])
        XCTAssertEqual(file.array?.last?["children"]?.array?.first?["parentId"]?.int, taxes.id)
        try b.files.moveBookmark(id: taxes.id, by: -1)
        XCTAssertEqual(try b.files.bookmarks().map(\.title), ["Taxes", "IRS"])
        try b.files.moveBookmark(id: taxes.id, by: -1)
        XCTAssertEqual(try b.files.bookmarks().map(\.title), ["Taxes", "IRS"], "the first can't go higher")
        // into a folder, and never a folder into itself
        try b.files.updateBookmark(id: irs.id, title: "IRS forms", url: "irs.gov/forms", notes: nil, parent: .some(taxes.id))
        XCTAssertThrowsError(try b.files.updateBookmark(id: taxes.id, title: "Taxes", url: nil, notes: nil, parent: .some(inner.id)))
        tree = try b.files.bookmarks()
        XCTAssertEqual(tree[0].children.map(\.title), ["State", "Old", "IRS forms"])
        XCTAssertEqual(Bookmarks.folders(tree).map { "\($0.depth) \($0.node.title)" }, ["0 Taxes", "1 Old"])
        try b.files.deleteBookmark(id: taxes.id)
        XCTAssertEqual(try b.files.bookmarks().count, 0, "a folder goes with everything in it")
        XCTAssertEqual(try b.files.addBookmark(parent: nil, isFolder: true, title: "New").id, inner.id + 1)
    }

    func testLoginsKeepTheirSecretExactlyAndTheFileIsPrivate() throws {
        let b = try Bench()
        let banks = try b.files.createFolder(.logins, name: "Banks")
        XCTAssertThrowsError(try b.files.saveLogin(id: nil, description: " ", url: nil, secret: "x", folder: nil))
        let login = try b.files.saveLogin(id: nil, description: "First National\nbusiness checking", url: " https://bank.example ", secret: "user: dana\n  pass: p@ss word \n", folder: banks.id)
        XCTAssertEqual(login.title, "First National")
        XCTAssertEqual(login.secret, "user: dana\n  pass: p@ss word \n", "kept exactly as typed")
        XCTAssertEqual(login.url, "https://bank.example")
        let row = try b.files.rows("login_data.json")[0]
        XCTAssertEqual(row["folder_name"]?.string, "Banks")
        let mode = try FileManager.default.attributesOfItem(atPath: b.files.url("login_data.json").path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        let changed = try b.files.saveLogin(id: login.id, description: "First National", url: nil, secret: "  ", folder: nil)
        XCTAssertNil(changed.secret)
        XCTAssertEqual(changed.createdAt, login.createdAt)
        try b.files.moveLogins([login.id], to: banks.id)
        XCTAssertEqual(try b.files.logins().first?.folderID, banks.id)
        try b.files.deleteLogin(id: login.id)
        XCTAssertEqual(try b.files.logins().count, 0)
    }
}
