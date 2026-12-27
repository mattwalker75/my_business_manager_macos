// The year's 1099-NEC forms as the file the IRS's own website (IRIS, "Upload CSV with Form Data") takes. The
// columns and their rules are the IRS's "1099-NEC Template Formatting Guidelines" for tax year 2025 (the
// newest the IRS had published in December 2026): 54 columns, A to BB.
//
// The file needs what the 1099 list alone does not have: each payee's tax number and address, and the payer's
// own. Those are kept in one private file of the resource (Financials/1099_details.json). A tax number is as
// private as a password: the file is never searched, never shown to the assistant, and left out of Export
// Everything unless Logins & Secrets are asked for too.
import Foundation

/// A payer or a payee, as the IRS's file wants them. United States addresses only.
public struct TaxParty: Equatable {
    /// a business (name type "B") or a person ("I")
    public var isBusiness = true
    /// "EIN", "SSN", "ITIN" or "ATIN"
    public var tinType = "EIN"
    /// the tax number as it was typed
    public var tin = ""
    public var businessName = ""
    public var businessName2 = ""
    public var first = ""
    public var middle = ""
    public var last = ""
    public var address1 = ""
    public var address2 = ""
    public var city = ""
    public var state = ""
    public var zip = ""
    /// the payer's telephone (the IRS may call about a form); a payee has none
    public var phone = ""

    public init() {}

    init(_ json: JSONValue?) {
        isBusiness = (json?["name_type"]?.string ?? "B") != "I"
        tinType = json?["tin_type"]?.string ?? "EIN"
        tin = json?["tin"]?.string ?? ""
        businessName = json?["business_name"]?.string ?? ""
        businessName2 = json?["business_name_2"]?.string ?? ""
        first = json?["first_name"]?.string ?? ""
        middle = json?["middle_name"]?.string ?? ""
        last = json?["last_name"]?.string ?? ""
        address1 = json?["address_1"]?.string ?? ""
        address2 = json?["address_2"]?.string ?? ""
        city = json?["city"]?.string ?? ""
        state = json?["state"]?.string ?? ""
        zip = json?["zip"]?.string ?? ""
        phone = json?["phone"]?.string ?? ""
    }

    var pairs: [(String, JSONValue)] {
        [("name_type", .string(isBusiness ? "B" : "I")), ("tin_type", .string(tinType)), ("tin", .string(tin)),
         ("business_name", .string(businessName)), ("business_name_2", .string(businessName2)),
         ("first_name", .string(first)), ("middle_name", .string(middle)), ("last_name", .string(last)),
         ("address_1", .string(address1)), ("address_2", .string(address2)), ("city", .string(city)), ("state", .string(state)), ("zip", .string(zip)),
         ("phone", .string(phone))]
    }

    /// Whether nothing was typed at all.
    public var isEmpty: Bool {
        [tin, businessName, businessName2, first, middle, last, address1, address2, city, state, zip, phone].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// The tax number with all but its last four digits covered, for showing: "•••-••-1234".
    public var coveredTIN: String {
        let digits = Ten99File.digits(tin)
        guard digits.count == 9 else { return digits.isEmpty ? "" : "not nine digits" }
        return (tinType == "EIN" ? "••-•••" : "•••-••-") + digits.suffix(4)
    }
}

/// One payee of a year with what the file needs for them.
public struct Ten99Recipient: Identifiable, Equatable {
    public var payee: Payee
    public var details: TaxParty
    /// what stands in the way of a line for them, in words; empty when the line can be written
    public var problems: [String]
    public var id: String { payee.counterparty }
    public var isReady: Bool { problems.isEmpty }
}

public enum Ten99File {
    /// The tax year whose column guide the file follows.
    public static let guideYear = 2025
    /// How many forms the IRS's website takes in one file.
    public static let mostForms = 100

    /// The first line: the IRS's names for the 54 columns, A to BB.
    public static let header: [String] = [
        "Form Type", "Tax Year", "Payer TIN Type", "Payer Taxpayer ID Number", "Payer Name Type",
        "Payer Business or Entity Name Line 1", "Payer Business or Entity Name Line 2", "Payer First Name", "Payer Middle Name",
        "Payer Last Name (Surname)", "Payer Suffix", "Payer Country", "Payer Address Line 1", "Payer Address Line 2", "Payer City/Town",
        "Payer State/Province/Territory", "Payer ZIP/Postal Code", "Payer Phone Type", "Payer Phone",
        "Recipient TIN Type", "Recipient Taxpayer ID Number", "Recipient Name Type",
        "Recipient Business or Entity Name Line 1", "Recipient Business or Entity Name Line 2", "Recipient First Name", "Recipient Middle Name",
        "Recipient Last Name (Surname)", "Recipient Suffix", "Recipient Country", "Recipient Address Line 1", "Recipient Address Line 2",
        "Recipient City/Town", "Recipient State/Province/Territory", "Recipient ZIP/Postal Code",
        "Office Code", "Form Account Number", "2nd TIN Notice",
        "Box 1 - Nonemployee Compensation",
        "Box 2 - Payer made direct sales totaling $5,000 or more of consumer products to a recipient for resale",
        "Box 3 - Excess golden parachute payments", "Box 4 - Federal income tax withheld",
        "Combined Federal/State Filing (CF/SF)",
        "State 1", "State 1 - State Tax Withheld", "State 1 - State/Payer state number", "State 1 - State income",
        "State 1 - Local income tax withheld", "State 1 - Special Data Entries",
        "State 2", "State 2 - State Tax Withheld", "State 2 - State/Payer state number", "State 2 - State income",
        "State 2 - Local income tax withheld", "State 2 - Special Data Entries",
    ]

    /// The two-letter names the IRS takes for a United States address (states, the district, territories, military mail).
    public static let states: Set<String> = [
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "DC", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA", "MI", "MN", "MS",
        "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY",
        "AS", "GU", "MP", "PR", "VI", "FM", "MH", "PW", "AA", "AE", "AP",
    ]

    /// Words as a column takes them: plain letters (an accent is dropped, "é" becomes "e"), only the marks in
    /// `marks` beside letters, digits and spaces, and one space at a time.
    static func tidy(_ words: String, marks: String, digits: Bool = true) -> String {
        var plain = words.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).replacingOccurrences(of: "\u{2019}", with: "'")
        // letters that are not a plain letter with an accent on it, so that dropping accents leaves them as
        // they are: each became a space ("Søren" was written "S ren", "Łukasz" "ukasz"; second review, C17)
        for (letter, written) in Ten99File.otherLetters where plain.contains(letter) { plain = plain.replacingOccurrences(of: letter, with: written) }
        var out = ""
        for ch in plain {
            if ch.isASCII, ch.isLetter || (digits && ch.isNumber) || marks.contains(ch) { out.append(ch) }
            else if ch == "." || ch == "'" { continue }                                  // "St." is "St"; where no apostrophe is taken, "O'Brien" is "OBrien"
            else { out.append(" ") }
        }
        return out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
    static let otherLetters: [(String, String)] = [("ø", "o"), ("Ø", "O"), ("ł", "l"), ("Ł", "L"), ("đ", "d"), ("Đ", "D"), ("ð", "d"), ("Ð", "D"), ("þ", "th"), ("Þ", "Th"),
                                                    ("æ", "ae"), ("Æ", "AE"), ("œ", "oe"), ("Œ", "OE"), ("ß", "ss"), ("ı", "i"), ("ħ", "h"), ("Ħ", "H")]

    /// The digits of something typed, as the plain digits 0 to 9 (digits pasted in their wide form are the
    /// same digits; any other script's are not taken: the file is plain text for the IRS's website).
    static func digits(_ typed: String) -> String { String(wide(typed).filter { $0.isASCII && $0.isNumber }) }
    private static func wide(_ typed: String) -> String { typed.folding(options: .widthInsensitive, locale: Locale(identifier: "en_US_POSIX")) }
    /// Whether it is made of plain digits, spaces and hyphens only.
    static func isDigitsAndMarks(_ typed: String) -> Bool { wide(typed).allSatisfy { ($0.isASCII && $0.isNumber) || $0 == "-" || $0 == " " } }

    static func business(_ name: String) -> String { tidy(name, marks: "-#()&'") }
    static func business2(_ name: String) -> String { tidy(name, marks: "-#()&'/%") }
    static func person(_ name: String) -> String { tidy(name, marks: "-", digits: false) }
    static func street(_ line: String) -> String { tidy(line.replacingOccurrences(of: "#", with: " "), marks: "-/") }
    static func town(_ name: String) -> String { tidy(name.replacingOccurrences(of: "-", with: " "), marks: "", digits: false) }

    /// A tax number as its kind is written: an EIN "12-3456789", the others "123-45-6789"; nil when it is not nine digits.
    public static func taxNumber(_ typed: String, type: String) -> String? {
        let d = digits(typed)
        guard d.count == 9, isDigitsAndMarks(typed) else { return nil }
        return type == "EIN" ? "\(d.prefix(2))-\(d.suffix(7))" : "\(d.prefix(3))-\(d.dropFirst(3).prefix(2))-\(d.suffix(4))"
    }

    /// What is missing or can't be written for a payer or a payee, in words; empty when their part of a line is complete.
    public static func problems(_ p: TaxParty, payer: Bool) -> [String] {
        var out: [String] = []
        let kinds = payer ? ["EIN", "SSN"] : ["EIN", "SSN", "ITIN", "ATIN"]
        if p.tin.trimmingCharacters(in: .whitespaces).isEmpty { out.append("no tax number") }
        else if !kinds.contains(p.tinType) || taxNumber(p.tin, type: p.tinType) == nil { out.append("the tax number is not nine digits") }
        if p.isBusiness {
            let name = business(p.businessName)
            if name.isEmpty { out.append("no business name") } else if name.count > 40 { out.append("the business name is over 40 characters") }
            if business2(p.businessName2).count > 40 { out.append("the second name line is over 40 characters") }
        } else {
            let first = person(p.first), last = person(p.last)
            if first.isEmpty || last.isEmpty { out.append("no first and last name") }
            if [first, last, person(p.middle)].contains(where: { $0.count > 20 }) { out.append("a name is over 20 characters") }
        }
        let line1 = street(p.address1)
        if line1.isEmpty { out.append("no street address") } else if line1.count > 35 { out.append("the street address is over 35 characters (put the rest on the second line)") }
        if street(p.address2).count > 35 { out.append("the second address line is over 35 characters") }
        let city = town(p.city)
        if city.isEmpty { out.append("no city") } else if city.count > 40 { out.append("the city is over 40 characters") }
        if !states.contains(p.state.trimmingCharacters(in: .whitespaces).uppercased()) { out.append(p.state.trimmingCharacters(in: .whitespaces).isEmpty ? "no state" : "the state is not a two-letter abbreviation") }
        let zip = digits(p.zip)
        if zip.isEmpty { out.append("no ZIP code") } else if ![5, 9].contains(zip.count) || !isDigitsAndMarks(p.zip) { out.append("the ZIP code is not 5 or 9 digits") }
        if payer {
            let phone = digits(p.phone)
            if !p.phone.trimmingCharacters(in: .whitespaces).isEmpty, phone.count != 10 { out.append("the telephone number is not ten digits") }
        }
        return out
    }

    /// The 17 cells of a payer (C to S) or the 15 of a payee (T to AH).
    static func cells(_ p: TaxParty, payer: Bool) -> [String] {
        var out = [p.tinType, taxNumber(p.tin, type: p.tinType) ?? "", p.isBusiness ? "B" : "I"]
        out += p.isBusiness ? [business(p.businessName), business2(p.businessName2), "", "", "", ""] : ["", "", person(p.first), person(p.middle), person(p.last), ""]
        out += ["US", street(p.address1), street(p.address2), town(p.city), p.state.trimmingCharacters(in: .whitespaces).uppercased(), digits(p.zip)]
        if payer {
            let phone = digits(p.phone)
            out += phone.count == 10 ? ["D", phone] : ["", ""]
        }
        return out
    }

    // MARK: the IRS's own template

    /// A column's name as it is compared: its letters and digits only, in small letters, so that a star after a
    /// required column's name, a space or a capital makes no difference ("Payer TIN Type*" is "payertintype").
    static func plainName(_ name: String) -> String { String(name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }) }

    /// What a column of ANOTHER year's template may be called when it is one of the boxes the app fills: the
    /// form for 2026 calls box 1 "1a". Looked at only when no column has the name exactly.
    static let boxWords: [(header: String, words: [String])] = [
        ("Box 1 - Nonemployee Compensation", ["nonemployeecompensation"]),
        ("Box 2 - Payer made direct sales totaling $5,000 or more of consumer products to a recipient for resale", ["directsales"]),
        ("Box 3 - Excess golden parachute payments", ["goldenparachute"]),
        ("Box 4 - Federal income tax withheld", ["federalincometaxwithheld"]),
        ("2nd TIN Notice", ["2ndtinnotice", "secondtinnotice"]),
        ("Combined Federal/State Filing (CF/SF)", ["combinedfederalstatefiling"]),
    ]

    /// The names of the columns of a template the IRS gives out (the first line of its .csv), as they are in it.
    public static func templateColumns(_ data: Data) throws -> [String] {
        let text = ResourceStore.words(data)
        guard let first = Statement.lines(text).first(where: { line in line.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }) else {
            throw FileProblem("That file is empty. Choose the 1099-NEC template you downloaded from the IRS's website, saved as a .csv file.")
        }
        let columns = first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let known = Set(header.map(plainName))
        let recognised = columns.filter { known.contains(plainName($0)) }.count
        if recognised < 20 {
            throw FileProblem("That does not look like the IRS's template for Form 1099-NEC: only \(recognised) of its \(columns.count) columns have names the form has. Choose the .csv template for 1099-NEC from the IRS's website (IRIS).")
        }
        return columns
    }

    /// How a template's columns sit beside what the app fills in.
    public struct TemplateFit: Equatable {
        /// the template's columns, as they are named in it
        public var columns: [String]
        /// for each column of the template: which of the app's own columns fills it; nil for one the app has nothing for
        public var source: [Int?]
        /// columns of the template the app leaves empty because it has nothing for them (a new box of a later year)
        public var extra: [String] { zip(columns, source).filter { $0.1 == nil }.map(\.0) }
        /// columns the app fills that the template does not have
        public var missing: [String]
        /// exactly the columns the app was built with, in the same order
        public var isTheSame: Bool { missing.isEmpty && extra.isEmpty && source.compactMap { $0 } == Array(header.indices) }
    }

    public static func fit(_ columns: [String]) -> TemplateFit {
        let own = header.map(plainName)
        var used = Set<Int>()
        var source: [Int?] = columns.map { column in
            guard let i = own.firstIndex(of: plainName(column)), !used.contains(i) else { return nil }
            used.insert(i)
            return i
        }
        // a box under another year's name
        for (at, column) in columns.enumerated() where source[at] == nil {
            let plain = plainName(column)
            guard let box = boxWords.first(where: { entry in entry.words.contains { plain.contains($0) } }), let i = header.firstIndex(of: box.header), !used.contains(i) else { continue }
            source[at] = i
            used.insert(i)
        }
        return TemplateFit(columns: columns, source: source, missing: header.indices.filter { !used.contains($0) }.map { header[$0] })
    }

    /// The file: the IRS's first line, then one line for each payee given. Refuses when the payer's own part is
    /// not complete, when a payee's is not, when nobody is given, and beyond the number of forms a file takes.
    /// With `template` (the columns of a template the IRS gave out, `templateColumns`), the file has THAT
    /// first line and its columns in that order: what the app has goes under the column of the same name, and
    /// a column it has nothing for is left empty. Refused when the template lacks a column that would hold
    /// something here (a tax number, a name, an amount): a file that silently left it out would be wrong.
    public static func csv(year: Int, payer: TaxParty, recipients: [Ten99Recipient], template: [String]? = nil) throws -> Data {
        let payerProblems = problems(payer, payer: true)
        if !payerProblems.isEmpty { throw FileProblem("Your own details are not complete: \(payerProblems.joined(separator: ", ")).") }
        if recipients.isEmpty { throw FileProblem("Tick at least one payee to make a form for.") }
        if let bad = recipients.first(where: { !$0.isReady }) { throw FileProblem("\(bad.payee.counterparty) can't be written yet: \(bad.problems.joined(separator: ", ")).") }
        if recipients.count > mostForms { throw FileProblem("The IRS's website takes \(mostForms) forms in one file, and \(recipients.count) are ticked. Make the file in parts.") }
        let own = cells(payer, payer: true)
        var rows: [[String]] = recipients.map { r in
            var row = ["1099-NEC", String(year)] + own + cells(r.details, payer: false)
            row += ["", "", "N", Cents.plain(r.payee.totalCents), "N", "", ""]            // office, account, 2nd notice, boxes 1 to 4
            row += Array(repeating: "", count: 13)                                         // combined filing, and the two states
            return row
        }
        var first = header
        if let template {
            let fit = fit(template)
            // a column the template does not have is only a loss when something would have stood in it
            let lost = header.indices.filter { i in fit.missing.contains(header[i]) && rows.contains { !$0[i].isEmpty && $0[i] != "N" } }.map { header[$0] }
            if !lost.isEmpty { throw FileProblem("The template has no column for: \(lost.joined(separator: "; ")). The file was not made, because it would leave that out. Check that the template is the one for Form 1099-NEC.") }
            rows = rows.map { row in fit.source.map { $0.map { row[$0] } ?? "" } }
            first = template
        }
        // plain text as a spreadsheet program saves it for upload: no mark at the start of the file, lines ending the way Excel ends them
        let text = CSV.text(header: first, rows: rows).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        return Data(text.utf8)
    }
}

extension ResourceStore {
    public static let ten99DetailsFile = "Financials/1099_details.json"

    /// The files that hold what is as private as a password: never searched, never read by the assistant, never
    /// copied into the history, and left out of Export Everything unless asked for.
    public static let privateFiles: Set<String> = [loginsFile, "login_folders.json", ten99DetailsFile]

    /// The same files by their bare names, in small letters: for a reader that meets a file without knowing
    /// which folder it is looking from.
    public static let privateNames: Set<String> = Set(privateFiles.map { (($0 as NSString).lastPathComponent).lowercased() })

    /// Whether a file, by its name alone, holds what is as private as a password: the three files themselves
    /// (however their capitals are spelled: the Mac's disk does not tell capitals apart), the same things as
    /// Export Everything writes them when Logins are asked for, and the 1099 file made for the IRS. For every
    /// reader that meets a file somewhere other than in a resource's folder: the AI Vault (an unzipped export
    /// dropped there has exactly the vault's layout) and a document's words (the IRS file kept in Documents).
    public static func isPrivateName(_ fileName: String) -> Bool {
        let name = fileName.lowercased().replacingOccurrences(of: " ", with: "_")
        if privateNames.contains(name) { return true }
        if ["login_data.csv", "login_folders.csv", "financials_1099_details.csv", "1099_details.csv"].contains(name) { return true }
        return name.contains("1099-nec") && name.contains("for_irs")
    }

    static func payeeKey(_ name: String) -> String { Reports.payeeKey(name) }

    private func ten99Details() throws -> JSONObject {
        let at = url(ResourceStore.ten99DetailsFile)
        guard FileManager.default.fileExists(atPath: at.path) else { return JSONObject() }
        guard let bytes = try? Data(contentsOf: at), let object = (try? JSON.parse(bytes))?.object else {
            throw FileProblem("\(ResourceStore.ten99DetailsFile) of \"\(resource.name)\" can't be read, so it was left as it is.")
        }
        return object
    }

    /// Your own details for the forms. Until they were saved once they start from the Info page: the business's
    /// legal name, tax number, address and telephone (a business), nothing otherwise.
    public func ten99Payer() throws -> TaxParty {
        if let saved = try ten99Details()["payer"], saved.object != nil { return TaxParty(saved) }
        var p = TaxParty()
        func record(_ name: String) -> JSONObject? { InfoRegistry.section(name, for: resource.type).flatMap { try? infoRecord($0) } }
        func list(_ name: String) -> [JSONObject] { InfoRegistry.section(name, for: resource.type).flatMap { try? rows($0.file) } ?? [] }
        func text(_ row: JSONObject?, _ key: String) -> String { row?[key]?.string?.trimmingCharacters(in: .whitespaces) ?? "" }
        func isPrimary(_ row: JSONObject) -> Bool { row["is_primary"]?.bool ?? ((row["is_primary"]?.int ?? 0) != 0) }
        let company = record("company")
        p.businessName = [text(company, "legal_name"), text(company, "dba"), resource.name].first { !$0.isEmpty } ?? ""
        p.tin = text(company, "ein")
        let addresses = list("addresses")
        if let home = addresses.first(where: isPrimary) ?? addresses.first {
            p.address1 = text(home, "line1"); p.address2 = text(home, "line2")
            p.city = text(home, "city"); p.state = text(home, "state"); p.zip = text(home, "postal_code")
        }
        let phones = list("phones")
        if let phone = phones.first(where: isPrimary) ?? phones.first { p.phone = [text(phone, "number"), text(phone, "phone")].first { !$0.isEmpty } ?? "" }
        return p
    }

    public func setTen99Payer(_ payer: TaxParty) throws {
        var all = try ten99Details()
        all["payer"] = .object(JSONObject(payer.pairs).over(all["payer"]?.object ?? JSONObject()))
        try put(JSON.data(.object(all)), to: url(ResourceStore.ten99DetailsFile), mode: 0o600)
    }

    /// What is kept for a payee, found by their name whatever its capitals and spaces; empty when nothing is.
    public func ten99Details(for payee: String) throws -> TaxParty {
        guard let saved = try ten99Details()["payees"]?.object?[ResourceStore.payeeKey(payee)], saved.object != nil else {
            var p = TaxParty()
            p.businessName = payee
            return p
        }
        return TaxParty(saved)
    }

    public func setTen99Details(_ details: TaxParty, for payee: String) throws {
        let key = ResourceStore.payeeKey(payee)
        if key.isEmpty { throw FileProblem("That payee has no name.") }
        var all = try ten99Details()
        var payees = all["payees"]?.object ?? JSONObject()
        payees[key] = .object(JSONObject([("name", .string(payee))] + details.pairs).over(payees[key]?.object ?? JSONObject()))
        all["payees"] = .object(payees)
        try put(JSON.data(.object(all)), to: url(ResourceStore.ten99DetailsFile), mode: 0o600)
    }

    /// The year's payees with what the IRS's file needs for each and what is still missing. Those at or above
    /// the year's line come first, as the 1099 list has them.
    public func ten99Recipients(year: Int) throws -> [Ten99Recipient] {
        let saved = try ten99Details()["payees"]?.object
        return try ten99(year: year).payees.map { payee in
            var details = TaxParty()
            var kept = false
            if let row = saved?[ResourceStore.payeeKey(payee.counterparty)], row.object != nil { details = TaxParty(row); kept = true } else { details.businessName = payee.counterparty }
            return Ten99Recipient(payee: payee, details: details, problems: kept ? Ten99File.problems(details, payer: false) : ["no tax number or address yet"])
        }
    }

    /// The columns of the IRS's template the person chose for a year's forms; nil when none was chosen (the
    /// app's own, for `Ten99File.guideYear`'s forms, are then used).
    public func ten99Template(year: Int) throws -> [String]? {
        let kept = try ten99Details()["templates"]?.object?[String(year)]?.array?.compactMap(\.string)
        return (kept ?? []).isEmpty ? nil : kept
    }

    /// Keeps the columns of a template for a year's forms, or (nil) goes back to the app's own.
    public func setTen99Template(year: Int, columns: [String]?) throws {
        var all = try ten99Details()
        var templates = all["templates"]?.object ?? JSONObject()
        templates[String(year)] = columns.map { .array($0.map { .string($0) }) } ?? .null
        all["templates"] = .object(templates)
        try put(JSON.data(.object(all)), to: url(ResourceStore.ten99DetailsFile), mode: 0o600)
    }

    public func ten99FileName(year: Int) -> String { "\(resource.dirName)_1099-NEC_\(year)_for_IRS.csv" }
}
