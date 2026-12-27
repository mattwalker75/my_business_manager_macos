// A spreadsheet the assistant makes as a file: rows of cells, written as an Excel workbook (.xlsx) or as CSV.
// Matt, December 27, 2026: "enable the ability to generate spreadsheet files (thinking Excel format for this)
// and also lets add CSV files".
//
// Both are built in memory and saved whole (MadeDocument.save), so nothing half-made is ever on the disk. An
// .xlsx is a zip of six small XML files; the zip is written here (`ZipBytes`) and not with the Mac's `ditto`,
// which the backups use: `ditto` works on a folder on the disk and adds the Mac's own extras to an archive,
// and Excel asks to "repair" a workbook that holds a part it does not know.
import Foundation

public enum Spreadsheet {
    /// What one cell holds. A number is a number in the file, so that a column can be added up; `dollars` says
    /// it was written with a $ and is shown with one.
    public enum Cell: Equatable {
        case empty
        case text(String)
        case number(Double, dollars: Bool = false)
    }

    public static let mostRows = 20_000
    public static let mostColumns = 200
    public static let mostCells = 400_000
    /// (Excel takes 32,767 characters in a cell)
    public static let mostCell = 30_000

    static let needRows = "rows is required for a spreadsheet: a list of rows, each row a list of cells, the first row the column headings. Example: [[\"Date\",\"Payee\",\"Amount\"],[\"2026-03-04\",\"Office Depot\",42.5]]"

    // MARK: what the assistant sent, as rows

    /// A cell from a value the assistant sent. A number stays a number; a text that is plainly an amount
    /// ("$1,234.50", "1,234.50", "(42.10)", "17") becomes one too, because a model often sends its figures as
    /// text and a column of texts can't be added up. Anything else is kept as text exactly as it came: a date,
    /// a ZIP code or an account number with zeros in front, a long run of digits.
    public static func cell(_ value: JSONValue) -> Cell {
        switch value {
        case .null: return .empty
        case .bool(let yes): return .text(yes ? "Yes" : "No")
        // (a whole number too long to be held exactly is a number of something, an account or a card: text)
        case .int(let n): return abs(Double(n)) < 1e15 ? .number(Double(n)) : .text(String(n))
        case .double(let d): return d.isFinite ? .number(d) : .empty
        case .string(let typed): return cell(typed)
        case .array, .object: return .text(String(JSON.compact(value).prefix(mostCell)))
        }
    }

    public static func cell(_ typed: String) -> Cell {
        if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if let amount = amount(typed) { return .number(amount.value, dollars: amount.dollars) }
        return .text(String(typed.prefix(mostCell)))
    }

    /// A text that is plainly an amount, as a number. Not one: a number with zeros in front (a ZIP code), a run
    /// of more than nine digits with nothing else (a phone or an account number), a percentage, a date.
    static func amount(_ typed: String) -> (value: Double, dollars: Bool)? {
        var t = typed.trimmingCharacters(in: .whitespaces)
        var negative = false, dollars = false
        if t.hasPrefix("("), t.hasSuffix(")") { negative = true; t = String(t.dropFirst().dropLast()) }
        if t.hasPrefix("-") || t.hasPrefix("−") { negative = true; t = String(t.dropFirst()) }
        if t.hasPrefix("$") { dollars = true; t = String(t.dropFirst()) }
        if dollars, t.hasPrefix("-") || t.hasPrefix("−") { negative = true; t = String(t.dropFirst()) }
        guard t.range(of: #"^([0-9]{1,3}(,[0-9]{3})+|[0-9]+)(\.[0-9]+)?$"#, options: .regularExpression) != nil else { return nil }
        let whole = t.split(separator: ".", omittingEmptySubsequences: false).first.map(String.init) ?? t
        if !dollars {
            if whole.count > 1, whole.hasPrefix("0") { return nil }
            if !t.contains("."), !t.contains(","), whole.count > 9 { return nil }
        }
        guard let value = Double(t.replacingOccurrences(of: ",", with: "")), value.isFinite, value < 1e15 else { return nil }
        return (negative ? -value : value, dollars)
    }

    /// The rows of a spreadsheet from what the assistant sent as `rows`: a list of rows (each a list of cells),
    /// or a list of records (each an object; their keys become the headings). Sent as text, it is read as JSON.
    /// With no rows at all, the first table of `content` is taken, for a model that wrote a Markdown table
    /// as it does for a PDF. The first row is the headings and is kept as words.
    public static func rows(_ sent: JSONValue?, orTableIn content: String? = nil) throws -> [[Cell]] {
        var sent = sent
        if let text = sent?.string, let read = try? JSON.parse(text) { sent = read }
        var rows: [[Cell]] = []
        if let list = sent?.array, !list.isEmpty {
            let records = list.compactMap { item -> JSONObject? in if case .object(let record) = item { return record }; return nil }
            if records.count == list.count {
                var keys: [String] = [], seen = Set<String>()
                for record in records { for key in record.keys where seen.insert(key).inserted { keys.append(key) } }
                rows.append(keys.map { .text($0) })
                for record in records { rows.append(keys.map { record[$0].map(cell) ?? .empty }) }
            } else {
                for (at, row) in list.enumerated() {
                    guard let cells = row.array else { throw FileProblem(needRows) }
                    rows.append(at == 0 ? cells.map(heading) : cells.map(cell))
                }
            }
        } else if let content, let table = table(in: content) {
            rows = table
        }
        while let last = rows.last, last.allSatisfy({ $0 == .empty }) { rows.removeLast() }
        let columns = rows.map(\.count).max() ?? 0
        guard !rows.isEmpty, columns > 0 else { throw FileProblem(needRows) }
        if rows.count > mostRows { throw FileProblem("The spreadsheet has too many rows to make in one piece (\(rows.count); \(mostRows) at most).") }
        if columns > mostColumns { throw FileProblem("The spreadsheet has too many columns (\(columns); \(mostColumns) at most).") }
        if rows.count * columns > mostCells { throw FileProblem("The spreadsheet is too large to make in one piece (\(rows.count) rows of \(columns) columns).") }
        return rows.map { $0 + Array(repeating: .empty, count: columns - $0.count) }
    }

    /// A heading is words, whatever was sent for it ("2026" over a column of that year's figures).
    private static func heading(_ value: JSONValue) -> Cell {
        switch cell(value) {
        case .number(let n, _): return .text(value.string ?? plain(n))
        case let other: return other
        }
    }

    /// The first table of a Markdown text, as rows.
    static func table(in markdown: String) -> [[Cell]]? {
        for block in Markdown.blocks(markdown, rich: true) {
            guard case .table(let header, let rows) = block else { continue }
            func words(_ runs: [MarkdownRun]) -> String { runs.map(\.text).joined().trimmingCharacters(in: .whitespaces) }
            return [header.map { words($0).isEmpty ? .empty : .text(words($0)) }] + rows.map { $0.map { cell(words($0)) } }
        }
        return nil
    }

    // MARK: how a column's numbers are shown

    enum Look { case plain, cents, dollars }

    /// One look per column, so that a column of money lines up: with a $ when any of its figures came with
    /// one, with two decimals when any has cents (and none has more than cents), plain otherwise (a year, a
    /// count, an invoice number, a rate with three decimals).
    static func looks(_ rows: [[Cell]]) -> [Look] {
        let columns = rows.map(\.count).max() ?? 0
        return (0..<columns).map { column in
            var dollars = false, cents = false, finer = false
            for row in rows.dropFirst() where column < row.count {
                guard case .number(let n, let withSign) = row[column] else { continue }
                if withSign { dollars = true }
                if n != n.rounded() { cents = true }
                if !inCents(n) { finer = true }
            }
            return dollars ? .dollars : (cents && !finer ? .cents : .plain)
        }
    }

    private static func inCents(_ n: Double) -> Bool { abs(n * 100 - (n * 100).rounded()) < 1e-6 }

    /// A number as plain digits: no thousands marks, no "e+20" for anything a person would write out.
    static func plain(_ n: Double) -> String {
        if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
        return "\(n)"
    }

    // MARK: CSV

    /// The rows as a .csv file. A figure is written as plain digits ("1234.50", no $ and no commas), which is
    /// what a spreadsheet takes for a number; a text that starts like a formula is written so that it is not
    /// run (`CSV.field`).
    public static func csv(_ rows: [[Cell]]) -> Data {
        let looks = looks(rows)
        let lines = rows.map { row in
            row.enumerated().map { at, cell -> String in
                switch cell {
                case .empty: return ""
                case .text(let words): return words
                case .number(let n, _): return looks[at] != .plain && inCents(n) ? String(format: "%.2f", n) : plain(n)
                }
            }
        }
        return CSV.data(header: lines.first ?? [], rows: Array(lines.dropFirst()))
    }

    // MARK: Excel

    /// The rows as an Excel workbook with one sheet: the first row bold and kept in view while scrolling,
    /// figures as numbers, each column as wide as what it holds.
    public static func xlsx(_ rows: [[Cell]], sheet: String, at moment: Date = Clock.now()) -> Data {
        ZipBytes.archive([
            ("[Content_Types].xml", types),
            ("_rels/.rels", relations),
            ("xl/workbook.xml", workbook(sheetName(sheet))),
            ("xl/_rels/workbook.xml.rels", workbookRelations),
            ("xl/styles.xml", styles),
            ("xl/worksheets/sheet1.xml", worksheet(rows)),
        ].map { ($0.0, Data($0.1.utf8)) }, at: moment)
    }

    /// A sheet's name as Excel allows it: 31 characters, none of [ ] : * ? / \ and no ' at either end.
    static func sheetName(_ title: String) -> String {
        var name = String(title.map { "[]:*?/\\".contains($0) || $0.isNewline ? " " : $0 })
        name = name.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "' "))
        name = String(name.prefix(31)).trimmingCharacters(in: CharacterSet(charactersIn: "' "))
        return name.isEmpty ? "Sheet1" : name
    }

    /// The letters of a column: A, B … Z, AA, AB …
    static func column(_ index: Int) -> String {
        var n = index, letters = ""
        repeat {
            letters = String(UnicodeScalar(UInt8(65 + n % 26))) + letters
            n = n / 26 - 1
        } while n >= 0
        return letters
    }

    /// Words as they stand inside XML: the three marks written out, and nothing XML does not allow (a zero
    /// byte, an escape character) left in.
    static func xml(_ words: String) -> String {
        var out = ""
        out.reserveCapacity(words.utf8.count)
        for scalar in words.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\t", "\n", "\r": out.unicodeScalars.append(scalar)
            default:
                if scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF { continue }
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    private static let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let package = "http://schemas.openxmlformats.org/package/2006"

    private static var types: String {
        head + "<Types xmlns=\"\(package)/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>"
            + "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
            + "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>"
            + "</Types>"
    }

    private static var relations: String {
        head + "<Relationships xmlns=\"\(package)/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/>"
            + "</Relationships>"
    }

    private static func workbook(_ sheet: String) -> String {
        head + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(office)\">"
            + "<sheets><sheet name=\"\(xml(sheet))\" sheetId=\"1\" r:id=\"rId1\"/></sheets>"
            + "</workbook>"
    }

    private static var workbookRelations: String {
        head + "<Relationships xmlns=\"\(package)/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet1.xml\"/>"
            + "<Relationship Id=\"rId2\" Type=\"\(office)/styles\" Target=\"styles.xml\"/>"
            + "</Relationships>"
    }

    /// The four looks a cell can have: 0 plain, 1 a heading (bold), 2 two decimals, 3 dollars.
    private static var styles: String {
        head + "<styleSheet xmlns=\"\(main)\">"
            + "<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"&quot;$&quot;#,##0.00\"/></numFmts>"
            + "<fonts count=\"2\"><font><sz val=\"12\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"12\"/><name val=\"Calibri\"/></font></fonts>"
            + "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
            + "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"
            + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
            + "<cellXfs count=\"4\">"
            + "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>"
            + "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/>"
            + "<xf numFmtId=\"4\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>"
            + "<xf numFmtId=\"164\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>"
            + "</cellXfs>"
            + "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>"
            + "</styleSheet>"
    }

    private static func worksheet(_ rows: [[Cell]]) -> String {
        let looks = looks(rows)
        // each column as wide as the longest thing in it, within reason
        var widths = Array(repeating: 0, count: looks.count)
        for row in rows {
            for (at, cell) in row.enumerated() where at < widths.count {
                switch cell {
                case .empty: break
                case .text(let words): widths[at] = max(widths[at], words.split(whereSeparator: \.isNewline).map(\.count).max() ?? 0)
                case .number(let n, _): widths[at] = max(widths[at], plain(n.rounded()).count + (looks[at] == .plain ? 2 : 7))
                }
            }
        }
        var out = head + "<worksheet xmlns=\"\(main)\">"
        if rows.count > 1 {
            out += "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>"
        }
        if !widths.isEmpty {
            out += "<cols>"
            for (at, width) in widths.enumerated() { out += "<col min=\"\(at + 1)\" max=\"\(at + 1)\" width=\"\(min(60, max(8, width + 3)))\" customWidth=\"1\"/>" }
            out += "</cols>"
        }
        out += "<sheetData>"
        for (r, row) in rows.enumerated() {
            out += "<row r=\"\(r + 1)\">"
            for (c, cell) in row.enumerated() {
                let place = "\(column(c))\(r + 1)"
                switch cell {
                case .empty: continue
                case .text(let words):
                    out += "<c r=\"\(place)\"\(r == 0 ? " s=\"1\"" : "") t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(words))</t></is></c>"
                case .number(let n, _):
                    let style = c < looks.count ? (looks[c] == .dollars ? 3 : looks[c] == .cents ? 2 : 0) : 0
                    out += "<c r=\"\(place)\"\(style == 0 ? "" : " s=\"\(style)\"")><v>\(plain(n))</v></c>"
                }
            }
            out += "</row>"
        }
        return out + "</sheetData></worksheet>"
    }
}

/// A zip archive written in memory: what an .xlsx is. Each file is squeezed when that makes it smaller.
enum ZipBytes {
    static func archive(_ files: [(name: String, data: Data)], at moment: Date = Clock.now()) -> Data {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: moment)
        let year = min(2107, max(1980, parts.year ?? 1980))
        let day = UInt16((year - 1980) << 9 | (parts.month ?? 1) << 5 | (parts.day ?? 1))
        let time = UInt16((parts.hour ?? 0) << 11 | (parts.minute ?? 0) << 5 | (parts.second ?? 0) / 2)
        var out = Data(), directory = Data()
        for file in files {
            let name = Data(file.name.utf8), sum = crc32(file.data)
            var body = file.data, method: UInt16 = 0
            // (the Mac's "zlib" here is the bare squeezed stream, which is what a zip holds)
            if let squeezed = try? (file.data as NSData).compressed(using: .zlib) as Data, squeezed.count < file.data.count {
                body = squeezed
                method = 8
            }
            let offset = UInt32(out.count)
            func fields(_ into: inout Data) {
                into.add(UInt16(20)); into.add(UInt16(0)); into.add(method); into.add(time); into.add(day)
                into.add(sum); into.add(UInt32(body.count)); into.add(UInt32(file.data.count)); into.add(UInt16(name.count)); into.add(UInt16(0))
            }
            out.add(UInt32(0x0403_4B50))
            fields(&out)
            out.append(name)
            out.append(body)
            directory.add(UInt32(0x0201_4B50)); directory.add(UInt16(20))
            fields(&directory)
            directory.add(UInt16(0)); directory.add(UInt16(0)); directory.add(UInt16(0)); directory.add(UInt32(0)); directory.add(offset)
            directory.append(name)
        }
        let start = UInt32(out.count)
        out.append(directory)
        out.add(UInt32(0x0605_4B50)); out.add(UInt16(0)); out.add(UInt16(0)); out.add(UInt16(files.count)); out.add(UInt16(files.count))
        out.add(UInt32(directory.count)); out.add(start); out.add(UInt16(0))
        return out
    }

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    /// The check sum a zip keeps for each file.
    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func add(_ value: UInt16) { append(UInt8(value & 0xFF)); append(UInt8(value >> 8)) }
    mutating func add(_ value: UInt32) { for shift in stride(from: 0, to: 32, by: 8) { append(UInt8((value >> UInt32(shift)) & 0xFF)) } }
}
