// Example notes and lists for development pictures (`MBM_SAMPLE=1` on a scratch MBM_HOME). Only ever written
// into a resource that has none, and never outside a development run.
import Foundation
import AppKit
import MyBusinessManagerCore

@MainActor
enum Sample {
    static func fill(_ files: ResourceStore) {
        if ((try? files.notes()) ?? []).isEmpty {
            let day: (Int, Int, Int) -> Date = { y, m, d in Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 14, minute: 14)) ?? Date() }
            let notes: [(String, [String], Date, String)] = [
                ("Marlow & Co feedback", ["clients"], day(2026, 10, 6), "They want the label bolder.\n"),
                ("Studio move: what to keep", ["ideas"], day(2026, 10, 21), "- The big table\n- Both monitors\n"),
                ("Insurance renewal questions", [], day(2026, 11, 3), "Ask Hartwell about the deductible.\n"),
                ("Website refresh notes", ["clients"], day(2026, 11, 17), "## Pages\n- Home\n- Work\n"),
                ("Q4 estimated tax worksheet", ["taxes"], day(2026, 11, 28), "Due **January 15**.\n"),
                ("Ideas for the spring mailer", ["ideas"], day(2026, 12, 9), "- Postcard\n- A small poster\n"),
                ("Pinecrest Dental kickoff", ["clients"], day(2026, 12, 14), "Kickoff went well.\n"),
                ("Call with the CPA", ["taxes"], day(2026, 12, 22), "> Bring the mileage log.\n"),
                ("Year-end checklist", ["taxes", "year-end"], day(2026, 12, 25), """
                ### Before December 31
                - Send the last two invoices (Marlow & Co, Pinecrest Dental)
                - Pay the Q4 estimated tax, due **January 15**
                   - Check the amount with the CPA first
                - Scan the December receipts into the Ledger
                - Renew the general liability policy with Hartwell

                ### Questions for the CPA
                - Can the new camera be written off this year, or spread over five?
                - Does the owner contribution from December 18 need any paperwork?
                - Who needs a 1099 now that the threshold has changed? See [the IRS page](https://www.irs.gov).

                ### Next year
                Raise the day rate in March. Look at moving the business account to a bank with better statements, since the current exports take too long to tidy up.

                ---
                > Keep `mileage.csv` up to date *every* week.
                """),
            ]
            for (title, tags, when, body) in notes { _ = try? files.createNote(title: title, body: body, tags: tags, now: when) }
        }
        if ((try? files.documents()) ?? []).isEmpty {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-sample-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
            try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            let formation = try? files.createFolder(.documents, name: "Formation", notes: "What the business was set up with")
            let contracts = try? files.createFolder(.documents, name: "Contracts")
            let thisYear = try? files.createFolder(.documents, name: "2026", parent: contracts?.id)
            func make(_ name: String, _ words: String, pdf: Bool = false) -> URL {
                let url = temp.appendingPathComponent(name)
                if pdf { try? PDFPages.data(NSAttributedString(string: words), footer: name).write(to: url) } else { try? Data(words.utf8).write(to: url) }
                return url
            }
            _ = try? files.addDocument(from: make("Operating Agreement 2026.pdf", "Operating Agreement of Harbor Lane Studio LLC\n\nThe members agree as follows.", pdf: true), category: "Operating_Agreement", folder: formation?.id, title: "Operating Agreement", tags: ["formation", "signed"])
            _ = try? files.addDocument(from: make("EIN Letter.pdf", "Employer Identification Number: 00-1234567", pdf: true), category: "EIN", folder: formation?.id, tags: ["formation"])
            _ = try? files.addDocument(from: make("Dockside Lease.txt", "Lease for the studio at Dockside Offices."), category: "Lease_and_Property", folder: thisYear?.id, title: "Studio lease", tags: ["lease"], notes: "Renews each December.")
            _ = try? files.addDocument(from: make("W9 Marlow.txt", "W-9 received from Marlow & Co."), category: "1099_and_W9", folder: thisYear?.id)
            _ = try? files.addDocument(from: make("Bank statement November.csv", "date,amount\n2026-11-02,3200.00\n"), category: "Bank_Statements")
        }
        if ((try? files.pictures()) ?? []).isEmpty {
            let brand = try? files.createFolder(.images, name: "Brand")
            let shoots = try? files.createFolder(.images, name: "Product shoots")
            let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let icon = repo.appendingPathComponent("icon/icon-1024.png")
            if FileManager.default.fileExists(atPath: icon.path) { _ = try? files.addPicture(from: icon, folder: brand?.id, title: "Logo, blue tile", tags: ["logo"]) }
            if let sky = AppModel.builtInWallpaper {
                _ = try? files.addPicture(from: sky, folder: shoots?.id, title: "Skyline at dawn", tags: ["wallpaper", "city"], notes: "The picture behind the window.")
                _ = try? files.addPicture(from: sky, title: "Office view")
            }
        }
        if ((try? files.minutes()) ?? []).isEmpty {
            let board = try? files.createFolder(.minutes, name: "Board meetings")
            var m = Minutes()
            m.meetingDate = "2026-12-10"
            m.subtitle = "Annual meeting"
            m.location = "Dockside Offices, room 2"
            m.startTime = "10:00 AM"
            m.adjournTime = "11:15 AM"
            m.quorumPresent = true
            m.attendees = ["Dana Whitfield", "Sam Okafor"]
            m.guests = ["Priya Raman (CPA)"]
            m.notes = "- Reviewed the year: income up, expenses flat\n   - Two new retainer clients\n- Agreed to raise the day rate in March\n- The lease renews in December"
            var v = Vote()
            v.motion = "Approve the 2027 budget as presented"
            v.movedBy = "Dana Whitfield"; v.secondedBy = "Sam Okafor"; v.inFavor = ["Dana Whitfield", "Sam Okafor"]; v.result = "passed"
            m.votes = [v]
            var a = ActionItem()
            a.description = "Send the budget to the CPA"; a.owner = "Dana Whitfield"; a.due = "2026-12-20"
            m.actionItems = [a]
            m.nextMeeting = "2027-03-10"
            m.recordedBy = "Sam Okafor"
            m.folderID = board?.id
            _ = try? files.saveMinutes(m)
            var q = Minutes()
            q.meetingDate = "2026-09-08"
            q.attendees = ["Dana Whitfield"]
            q.notes = "- Quarterly check-in"
            _ = try? files.saveMinutes(q)
        }
        if ((try? files.transactions()) ?? []).isEmpty {
            // two years of an ordinary small studio, so that every chart and comparison has something to show
            var rows: [(String, String, String?, String, Int, String?)] = []
            let clients = ["Pinecrest Dental", "Marlow & Co", "Saltwater Roasters", "North Pier Brewing"]
            let income: [Int: [Int]] = [2025: [4_100, 3_800, 5_200, 4_600, 5_900, 6_300, 5_100, 6_800, 5_400, 7_200, 6_100, 7_900],
                                        2026: [5_200, 6_100, 4_800, 7_400, 6_900, 8_200, 7_700, 9_100, 6_400, 8_800, 7_300, 0]]
            for year in [2025, 2026] {
                for month in 1...12 {
                    let day: (Int) -> String = { String(format: "%04d-%02d-%02d", year, month, $0) }
                    let name = Says.month(year, month).split(separator: " ").first.map(String.init) ?? ""
                    let earned = income[year]?[month - 1] ?? 0
                    if earned > 0 {
                        rows.append((day(6), "Income", month % 3 == 0 ? "Sales revenue" : "Service revenue", clients[(month + year) % clients.count], earned * 60, nil))
                        rows.append((day(19), "Income", "Service revenue", clients[(month + year + 2) % clients.count], earned * 40, nil))
                    }
                    rows.append((day(12), "Expense", "Rent & lease", "Dockside Offices", year == 2025 ? 135_000 : 140_000, "Studio rent, \(name)"))
                    rows.append((day(4), "Expense", "Software & subscriptions", "Figma", 4_500, "Team plan"))
                    rows.append((day(23), "Expense", "Utilities", "Coastal Fiber", 8_900, "Internet, \(name)"))
                    if month % 3 == 0 { rows.append((day(8), "Expense", "Insurance", "Hartwell Insurance", year == 2025 ? 38_500 : 41_200, "General liability")) }
                    if [2, 5, 8, 11].contains(month) { rows.append((day(15), "Expense", "Contract labor", "R. Alvarez Photography", year == 2025 ? 48_000 : 65_000, "Product shoot")) }
                    if month % 2 == 1 { rows.append((day(21), "Expense", "Meals", "Blue Door Cafe", 4_200 + month * 150, "Client lunch")) }
                    if [4, 9].contains(month) { rows.append((day(2), "Expense", "Advertising", "Harbor Weekly", 30_000, "Quarter-page ad")) }
                }
            }
            rows.append(("2026-06-17", "Expense", "Equipment", "Camera House", 240_000, "Camera body and lens"))
            rows.append(("2026-10-28", "Expense", nil, "Pier Hardware", 6_400, nil))
            rows.append(("2025-06-01", "Capital Contribution", nil, "Dana Whitfield", 1_500_000, "Opening money"))
            rows.append(("2026-12-18", "Capital Contribution", nil, "Dana Whitfield", 200_000, "Owner contribution"))
            let today = Clock.today()
            rows = rows.filter { $0.0 <= today }
            for (date, type, category, party, amount, notes) in rows { _ = try? files.addTransaction(date: date, type: type, counterparty: party, amount: amount, category: category, notes: notes) }
            if let first = try? files.transactions().first(where: { $0.counterparty == "Hartwell Insurance" }) {
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Hartwell receipt.txt")
                try? Data("Paid $412.00".utf8).write(to: temp)
                _ = try? files.addReceipt(to: first, from: temp)
            }
        }
        if ((try? files.invoices()) ?? []).isEmpty, files.resource.type != .personal {
            let line: (String, Double, Int) -> LineItemInput = { LineItemInput(description: $0, quantity: $1, unitPriceCents: $2) }
            if let a = try? files.createInvoice(number: "1036", customer: "Marlow & Co\n200 Commercial St, Portland ME", issueDate: "2026-11-10", dueDate: "2026-12-10", items: [line("Packaging design", 1, 475_000)], category: "Service revenue") {
                _ = try? files.setInvoiceStatus(id: a.id, to: "sent")
                _ = try? files.addPayment(invoiceID: a.id, date: "2026-12-10", amount: 475_000, method: "ACH")
            }
            if let b = try? files.createInvoice(number: "1040", customer: "Pinecrest Dental", issueDate: "2026-11-18", dueDate: "2026-12-18", items: [line("Brand guidelines", 1, 320_000)], category: "Service revenue") {
                _ = try? files.setInvoiceStatus(id: b.id, to: "sent")
                _ = try? files.addPayment(invoiceID: b.id, date: "2026-12-02", amount: 320_000, method: "check", notes: "Check 2208")
            }
            if let c = try? files.createInvoice(number: "1041", customer: "Saltwater Roasters", issueDate: "2026-11-20", dueDate: "2026-12-20", items: [line("Label set, three roasts", 3, 80_000)], notes: "Net 30") {
                _ = try? files.setInvoiceStatus(id: c.id, to: "sent")
                _ = try? files.addPayment(invoiceID: c.id, date: "2026-12-05", amount: 100_000, method: "card")
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Signed estimate.txt")
                try? Data("Signed".utf8).write(to: temp)
                _ = try? files.addAttachment(.invoice, id: c.id, from: temp)
            }
            if let d = try? files.createInvoice(number: "1042", customer: "Pinecrest Dental\nATTN: Dr. Lee\n12 Shore Road, Portland ME 04102", issueDate: "2026-12-15", dueDate: "2027-01-14",
                                                items: [line("Website refresh: design", 1, 240_000), line("Photography, half day", 1.5, 60_000)], tax: 18_150, notes: "Net 30. Thank you.") {
                _ = try? files.setInvoiceStatus(id: d.id, to: "sent")
            }
            _ = try? files.createInvoice(number: "1043", customer: "North Pier Brewing", issueDate: "2026-12-23", dueDate: "2027-01-30", amount: 185_000, notes: "Spring mailer")
            _ = try? files.createTemplate(.invoice, name: "Marlow & Co", amount: 150_000, frequency: .monthly, nextRun: "2027-01-01", numberPrefix: "RET-")
        }
        if ((try? files.bills()) ?? []).isEmpty {
            _ = try? files.createBill(vendor: "Hartwell Insurance", number: "HI-2027", receivedDate: "2026-12-01", dueDate: "2026-12-28", amount: 41_200, notes: "General liability, 2027", category: "Insurance")
            if let rent = try? files.createBill(vendor: "Dockside Offices", receivedDate: "2026-12-20", dueDate: "2027-01-01", amount: 140_000, notes: "Studio rent, January", category: "Rent & lease") { _ = try? files.setBillStatus(id: rent.id, to: "scheduled") }
            _ = try? files.createBill(vendor: "Coastal Fiber", number: "CF-88213", receivedDate: "2026-12-05", dueDate: "2026-12-20", amount: 8_900, notes: "Internet, December", category: "Utilities")
            if let print = try? files.createBill(vendor: "Blue Door Print", number: "4471", receivedDate: "2026-12-10", dueDate: "2026-12-24", amount: 18_000, notes: "Business cards", category: "Advertising") { _ = try? files.setBillStatus(id: print.id, to: "paid") }
            _ = try? files.createTemplate(.bill, name: "Dockside Offices", amount: 140_000, frequency: .monthly, nextRun: "2027-02-01")
            if let net = try? files.createTemplate(.bill, name: "Coastal Fiber", amount: 8_900, frequency: .monthly, nextRun: "2027-01-05", numberPrefix: "CF-") { _ = try? files.setTemplate(.bill, id: net.id, active: false) }
        }
        if ((try? files.budget(year: 2026)) ?? []).isEmpty {
            _ = try? files.setBudget(year: 2026, typeKey: "Income", category: nil, planned: 9_000_000)
            _ = try? files.setBudget(year: 2026, typeKey: "Expense", category: nil, planned: 3_200_000)
            _ = try? files.setBudget(year: 2026, typeKey: "Expense", category: "Rent & lease", planned: 1_680_000)
            _ = try? files.setBudget(year: 2026, typeKey: "Expense", category: "Contract labor", planned: 300_000)
            _ = try? files.setBudget(year: 2026, typeKey: "Expense", category: "Software & subscriptions", planned: 60_000)
            _ = try? files.setBudget(year: 2026, typeKey: "Expense", category: "Meals", planned: 25_000)
            _ = try? files.setBudget(year: 2025, typeKey: "Expense", category: "Insurance", planned: 160_000)
        }
        let type = files.resource.type
        if type == .business, let company = InfoRegistry.section("company", for: type), ((try? files.infoRecord(company)) ?? nil) == nil {
            _ = try? files.saveInfoRecord(company, ["legal_name": "Harbor Lane Studio, LLC", "dba": "Harbor Lane", "ein": "12-3456789", "duns": "08-146-6849", "entity_type": "LLC", "website_url": "harborlane.example"])
            let add: (String, [String: String]) -> Void = { name, values in
                if let section = InfoRegistry.section(name, for: type) { _ = try? files.saveInfoRow(section, id: nil, values) }
            }
            add("owners", ["name": "Dana Whitfield", "role": "Managing member", "ownership": "60%", "is_board_member": "true", "date_joined": "2024-06-01", "email": "dana@harborlane.example", "phone": "(207) 555-0142"])
            add("owners", ["name": "Alex Reyes", "role": "Member", "ownership": "40%", "is_board_member": "true", "date_joined": "2024-06-01"])
            add("owners", ["name": "Sam Ortiz", "role": "Advisor", "ownership": "0%"])
            add("phones", ["label": "Studio", "number": "(207) 555-0142", "is_primary": "true"])
            add("emails", ["label": "General", "email": "hello@harborlane.example", "is_primary": "true"])
            add("addresses", ["label": "Studio", "line1": "48 Harbor Lane", "line2": "Suite 3", "city": "Portland", "state": "ME", "postal_code": "04101", "is_primary": "true"])
            add("banking", ["institution": "First National", "account_type": "Checking", "account_label": "Operating", "website_url": "https://bank.example"])
            add("banking", ["institution": "First National", "account_type": "Savings", "account_label": "Tax reserve"])
            add("insurance", ["carrier": "Hartwell Insurance", "coverage_type": "General liability", "policy_number": "GL-20417", "renewal_date": "2027-01-15", "premium_cents": "412", "agent_name": "Pat Hartwell"])
            add("licenses", ["license_type": "City business license", "jurisdiction": "City of Portland", "license_number": "BL-88213", "expires_date": "2027-03-31", "renewal_cost_cents": "85"])
            add("domains", ["domain": "harborlane.example", "registrar": "Namecheap", "expiry_date": "2027-01-09"])
            add("mileage", ["trip_date": "2026-12-03", "purpose": "Client visit, Pinecrest Dental", "miles": "42", "deductible_rate_cents": "72.5"])
            add("assets", ["name": "Studio workstation", "purchase_date": "2025-03-14", "cost_cents": "3200", "depreciation_class": "5-year"])
            add("assets", ["name": "Standing desks (2)", "purchase_date": "2026-02-02", "cost_cents": "1800", "depreciation_class": "Furniture"])
            add("assets", ["name": "Camera body and lens", "purchase_date": "2026-09-20", "cost_cents": "2450"])
            add("recurring-expenses", ["label": "Design software", "amount_cents": "89", "frequency": "monthly", "next_due_date": "2027-01-05"])
            // (the first is written off by the IRS's five-year table; the others wait to be chosen on the Tax Tools page)
            if let first = (try? files.assetLines())?.first { try? files.setDepreciation(assetID: first.id, method: .macrs(5), businessUse: 100, disposedOn: nil) }
        }
        if ((try? files.contacts()) ?? []).isEmpty {
            let clients = try? files.createFolder(.contacts, name: "Clients")
            let cats = (try? files.categories(.contacts)) ?? []
            let people: [(String, String, String, String, String, Bool)] = [
                ("Dr. Morgan Lee", "Pinecrest Dental", "Customer", "(207) 555-0188", "morgan@pinecrest.example", true), ("Jamie Marlow", "Marlow & Co", "Customer", "(207) 555-0101", "jamie@marlow.example", true),
                ("Rosa Alvarez", "R. Alvarez Photography", "Contractor", "(207) 555-0170", "rosa@alvarez.example", false), ("Pat Hartwell", "Hartwell Insurance", "Service Provider", "(207) 555-0133", "pat@hartwell.example", false),
                ("Chris Dock", "Dockside Offices", "Vendor", "(207) 555-0119", "leasing@dockside.example", false), ("Taylor Brooks", "Brooks & Finch CPAs", "Service Provider", "(207) 555-0164", "taylor@brooksfinch.example", false),
            ]
            for (name, business, category, phone, email, client) in people {
                var c = Contact(name: name)
                c.businessName = business; c.phone = phone; c.email = email
                c.categoryID = cats.first { $0.name == category }?.id
                c.folderID = client ? clients?.id : nil
                _ = try? files.saveContact(c)
            }
        }
        if type == .business, ((try? files.catalog()) ?? []).isEmpty {
            for (kind, name, sku, price, status) in [("service", "Brand design", "BD-01", 240_000, "active"), ("service", "Website refresh", "WR-01", 480_000, "active"), ("service", "Photography, half day", "PH-05", 60_000, "active"),
                                                     ("product", "Printed style guide", "SG-10", 4_500, "active"), ("product", "Sticker pack", "ST-02", 800, "draft"), ("service", "Logo animation", "LA-01", 95_000, "discontinued")] {
                var item = CatalogItem(kind: kind, name: name)
                item.sku = sku; item.priceCents = price; item.status = status; item.createdDate = "2026-01-15"
                _ = try? files.saveCatalogItem(item)
            }
        }
        if ((try? files.bookmarks()) ?? []).isEmpty {
            _ = try? files.addBookmark(parent: nil, isFolder: false, title: "IRS: small business", url: "https://www.irs.gov/businesses", notes: "Forms and due dates")
            if let taxes = try? files.addBookmark(parent: nil, isFolder: true, title: "Taxes and filings") {
                _ = try? files.addBookmark(parent: taxes.id, isFolder: false, title: "Maine Revenue Services", url: "https://www.maine.gov/revenue")
                _ = try? files.addBookmark(parent: taxes.id, isFolder: false, title: "Annual report filing", url: "https://www.maine.gov/sos")
            }
            if let tools = try? files.addBookmark(parent: nil, isFolder: true, title: "Tools") {
                _ = try? files.addBookmark(parent: tools.id, isFolder: false, title: "Figma", url: "https://www.figma.com")
                _ = try? files.addBookmark(parent: tools.id, isFolder: false, title: "Bank sign-in", url: "https://bank.example")
            }
        }
        if ((try? files.logins()) ?? []).isEmpty {
            let banks = try? files.createFolder(.logins, name: "Banking")
            _ = try? files.saveLogin(id: nil, description: "First National\nbusiness checking", url: "https://bank.example", secret: "user: harborlane\npassword: example-only-1234\nPIN: 0000", folder: banks?.id)
            _ = try? files.saveLogin(id: nil, description: "Figma", url: "https://www.figma.com", secret: "user: hello@harborlane.example\npassword: example-only-5678", folder: nil)
            _ = try? files.saveLogin(id: nil, description: "Office Wi-Fi", url: nil, secret: "network: HarborLane\npassword: example-only-wifi", folder: nil)
        }
        if ((try? files.events()) ?? []).isEmpty {
            let day: (Int) -> String = { Clock.today(Calendar.current.date(byAdding: .day, value: $0, to: Clock.now()) ?? Clock.now()) }
            _ = try? files.saveEvent(id: nil, title: "Call with the CPA", date: day(4), time: "10:00", notes: "Bring the mileage log")
            _ = try? files.saveEvent(id: nil, title: "Studio closed", date: day(7))
            _ = try? files.saveEvent(id: nil, title: "Pinecrest kickoff", date: day(12), time: "14:30")
            if type == .business, let compliance = InfoRegistry.section("compliance", for: type), ((try? files.infoRows(compliance)) ?? []).isEmpty {
                _ = try? files.saveInfoRow(compliance, id: nil, ["title": "Q4 estimated tax payment", "kind": "tax_federal_estimated", "due_date": day(21), "recurrence": "quarterly"])
                _ = try? files.saveInfoRow(compliance, id: nil, ["title": "Annual report", "kind": "annual_report", "due_date": day(16), "recurrence": "annual"])
            }
        }
        if ((try? files.checklists()) ?? []).isEmpty {
            if let list = try? files.createChecklist(title: "Year-end close") {
                let a = try? files.addItem(toList: list.id, text: "Send the last invoices")
                if let a { try? files.updateItem(id: a.id, done: true) }
                let b = try? files.addItem(toList: list.id, text: "Pay the Q4 estimated tax")
                if let b {
                    let c = try? files.addItem(toList: list.id, text: "Check the amount with the CPA", parent: b.id)
                    if let c { try? files.updateItem(id: c.id, done: true) }
                    _ = try? files.addItem(toList: list.id, text: "Schedule the payment for January 10", parent: b.id)
                }
                _ = try? files.addItem(toList: list.id, text: "Scan the December receipts")
                _ = try? files.addItem(toList: list.id, text: "Back up the data folder")
            }
            if let list = try? files.createChecklist(title: "Studio move") {
                _ = try? files.addItem(toList: list.id, text: "Measure the new room")
                _ = try? files.addItem(toList: list.id, text: "Book the movers")
            }
            _ = try? files.createChecklist(title: "Ideas to try")
        }
    }
}
