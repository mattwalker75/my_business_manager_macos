// The Info page: many small sections (company, owners, banking, insurance, licenses, vehicles, …), each a list of
// rows or one single record, kept as one JSON file per section under BusinessInfo/ with the web version's names
// and keys. Which sections a resource has, and what they are called, depends on its kind (business, project,
// personal). The sections and their fields are data (`InfoRegistry`), so every one is shown and saved by the same code.
import Foundation

public enum FieldKind: String {
    case string, text, date, int, real, cents, bool
}

public struct InfoField: Equatable, Identifiable {
    /// the web version's database column
    public var column: String
    public var label: String
    public var kind: FieldKind
    public var required: Bool
    /// the values to choose from, when it is a choice
    public var options: [String]
    /// what a new row starts with, as it would be typed
    public var defaultValue: String?
    /// other names people call it by ("EIN" for "EIN number"): the assistant is told they mean this field
    public var aliases: [String] = []
    public var id: String { column }

    /// The key in the file: money columns lose "_cents" there and are kept in dollars, as the web version wrote them.
    public var key: String { column.hasSuffix("_cents") ? String(column.dropLast(6)) : column }
    var inHundredths: Bool { column.hasSuffix("_cents") }
}

public struct InfoSection: Equatable, Identifiable {
    public var name: String
    public var isSingleton: Bool
    public var file: String
    public var pk: String
    public var label: String
    public var symbol: String
    /// the group's own key (what Settings › Features turns off) and its name for this kind of resource
    public var groupKey: String
    public var group: String
    public var fields: [InfoField]
    /// the columns shown in the list; empty = the first few
    public var listColumns: [String]
    /// what the list is sorted by: column, and whether downwards
    public var order: [(column: String, descending: Bool)]
    public var id: String { name }

    public static func == (a: InfoSection, b: InfoSection) -> Bool { a.name == b.name && a.label == b.label && a.fields == b.fields }

    public func field(_ column: String) -> InfoField? { fields.first { $0.column == column } }
    /// The fields a row is summed up by in the list.
    public var summaryFields: [InfoField] {
        let wanted = listColumns.compactMap { field($0) }
        return wanted.isEmpty ? Array(fields.filter { $0.kind != .text }.prefix(4)) : wanted
    }
}

public struct InfoGroup: Equatable, Identifiable {
    public var key: String
    public var label: String
    public var id: String { key }
    /// the key Settings › Features keeps for turning the whole group off
    public var featureKey: String { "bigroup:\(key)" }
}

public enum InfoRegistry {
    private static let parsed: [String: (groups: [InfoGroup], sections: [InfoSection])] = {
        var out: [String: (groups: [InfoGroup], sections: [InfoSection])] = [:]
        guard let types = (try? JSON.parse(InfoRegistryData.json))?["types"]?.object else { return out }
        for (type, value) in types.pairs {
            let groups = (value["groups"]?.array ?? []).compactMap { g -> InfoGroup? in
                guard let key = g["key"]?.string else { return nil }
                return InfoGroup(key: key, label: g["label"]?.string ?? key)
            }
            let labels = Dictionary(uniqueKeysWithValues: groups.map { ($0.key, $0.label) })
            let sections = (value["sections"]?.array ?? []).compactMap { s -> InfoSection? in
                guard let name = s["name"]?.string, let file = s["file"]?.string else { return nil }
                let fields = (s["fields"]?.array ?? []).compactMap { f -> InfoField? in
                    guard let column = f["column"]?.string, let kind = FieldKind(rawValue: f["kind"]?.string ?? "") else { return nil }
                    var start: String?
                    if let d = f["defaultValue"] { start = d.string ?? d.int.map(String.init) ?? d.double.map { String($0) } ?? d.bool.map { $0 ? "true" : "false" } }
                    return InfoField(column: column, label: f["label"]?.string ?? column, kind: kind, required: f["required"]?.bool ?? false,
                                     options: (f["options"]?.array ?? []).compactMap(\.string), defaultValue: start,
                                     aliases: (f["aliases"]?.array ?? []).compactMap(\.string))
                }
                var order: [(column: String, descending: Bool)] = (s["listOrderBy"]?.array ?? []).compactMap { o in
                    o["column"]?.string.map { (column: $0, descending: o["order"]?.string == "desc") }
                }
                if order.isEmpty, let by = s["orderBy"]?.string { order = [(column: by, descending: false)] }
                let key = s["groupKey"]?.string ?? ""
                return InfoSection(name: name, isSingleton: s["kind"]?.string == "singleton", file: file, pk: s["pk"]?.string ?? "id", label: s["label"]?.string ?? name,
                                   symbol: s["symbol"]?.string ?? "doc.text", groupKey: key, group: labels[key] ?? key, fields: fields,
                                   listColumns: (s["listColumns"]?.array ?? []).compactMap(\.string), order: order)
            }
            out[type] = (groups, sections)
        }
        return out
    }()

    /// The groups of the Info page for a kind of resource, in their order.
    public static func groups(for type: ResourceType) -> [InfoGroup] { parsed[type.rawValue]?.groups ?? [] }
    /// Every section a kind of resource has, in the order they are shown inside their groups.
    public static func sections(for type: ResourceType) -> [InfoSection] { parsed[type.rawValue]?.sections ?? [] }
    public static func section(_ name: String, for type: ResourceType) -> InfoSection? { sections(for: type).first { $0.name == name } }
}

/// What a row holds for a field, said for a person and for a form.
public enum InfoValue {
    /// As it is typed in a form: "" for nothing, "true" / "false", dollars for money.
    public static func typed(_ row: JSONObject?, _ field: InfoField) -> String {
        guard let value = row?[field.key] ?? row?[field.column], !value.isNull else { return "" }
        switch field.kind {
        case .bool: return (value.bool ?? ((value.int ?? 0) != 0)) ? "true" : "false"
        case .cents: return value.double.map { Cents.plain(($0 * 100).nearestWhole) } ?? ""
        case .int: return value.int.map(String.init) ?? ""
        case .real:
            guard var d = value.double else { return "" }
            if field.inHundredths { d = (d * 1_000_000).rounded() / 10_000 }
            return d == d.rounded() && abs(d) < 1e12 ? String(Int(d)) : String(d)
        case .string, .text, .date: return value.string ?? value.int.map(String.init) ?? ""
        }
    }

    /// As it is shown: "Yes" / "No", "$1,234.56", "—" for nothing.
    public static func shown(_ row: JSONObject?, _ field: InfoField) -> String {
        let t = typed(row, field)
        if t.isEmpty { return field.kind == .bool ? "No" : "—" }
        switch field.kind {
        case .bool: return t == "true" ? "Yes" : "No"
        case .cents:
            guard let cents = Cents.parse(t) else { return t }
            let a = abs(cents), whole = String(a / 100)
            var grouped = ""
            for (i, c) in whole.reversed().enumerated() { if i > 0, i % 3 == 0 { grouped.append(",") }; grouped.append(c) }
            return (cents < 0 ? "−$" : "$") + String(grouped.reversed()) + "." + String(format: "%02d", a % 100)
        default: return t
        }
    }

    /// What was typed, as the value to keep: nothing for an empty box; an error names the field.
    static func kept(_ typed: String, _ field: InfoField) throws -> JSONValue {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if field.kind == .bool { return .bool(t == "true") }
        if t.isEmpty { return .null }
        switch field.kind {
        case .string, .text: return .string(t)
        case .date:
            let day = String(t.prefix(10))
            if !Clock.isRealDay(day) { throw FileProblem("\(field.label): \"\(t)\" isn't a real date.") }
            return .string(day)
        case .int:
            guard let n = Int(t.replacingOccurrences(of: ",", with: "")) else { throw FileProblem("\(field.label): type a whole number.") }
            return .int(n)
        case .cents:
            guard let cents = Cents.parse(t) else { throw FileProblem("\(field.label): type an amount, like 45 or 1,234.56.") }
            return Cents.json(cents)
        case .real:
            guard var d = Double(t.replacingOccurrences(of: ",", with: "")), d.isFinite else { throw FileProblem("\(field.label): type a number.") }
            if field.inHundredths { d = (d * 10_000).rounded() / 1_000_000 }
            return d == d.rounded() && abs(d) < 1e12 ? .int(Int(d)) : .double(d)
        case .bool: return .bool(t == "true")
        }
    }
}

extension ResourceStore {
    /// The rows of a list section, in the section's order.
    public func infoRows(_ section: InfoSection) throws -> [JSONObject] {
        let all = try rows(section.file)
        func text(_ row: JSONObject, _ column: String) -> String {
            let v = row[column] ?? section.field(column).flatMap { row[$0.key] }
            if let b = v?.bool { return b ? "1" : "0" }
            if let n = v?.double { return String(format: "%020.4f", n + 1e12) }
            return (v?.string ?? "").lowercased()
        }
        return all.sorted { a, b in
            for o in section.order {
                let x = text(a, o.column), y = text(b, o.column)
                if x != y { return o.descending ? x > y : x < y }
            }
            return (a[section.pk]?.int ?? 0) < (b[section.pk]?.int ?? 0)
        }
    }

    /// The one record of a single section (the company, the registered agent); nil when nothing is saved yet.
    public func infoRecord(_ section: InfoSection) throws -> JSONObject? {
        let at = url(section.file)
        guard FileManager.default.fileExists(atPath: at.path) else { return nil }
        guard let bytes = try? Data(contentsOf: at) else { throw FileProblem("\(section.file) of \"\(resource.name)\" can't be read.") }
        let json: JSONValue
        do { json = try JSON.parse(bytes) } catch { throw FileProblem("\(section.file) of \"\(resource.name)\" is damaged, so it was left as it is. \(error)") }
        return json.object ?? json.array?.first?.object
    }

    /// The values typed into a section's form, checked and put into a row. Keys the app doesn't show are kept.
    private func filled(_ row: JSONObject, _ section: InfoSection, with typed: [String: String]) throws -> JSONObject {
        var out = row
        for field in section.fields {
            guard let text = typed[field.column] else {
                if out[field.key] == nil { out[field.key] = field.kind == .bool ? .bool(false) : .null }
                continue
            }
            let value = try InfoValue.kept(text, field)
            if field.required, value.isNull { throw FileProblem("\(field.label) is needed.") }
            out[field.key] = value
        }
        for field in section.fields where field.required && (out[field.key]?.isNull ?? true) { throw FileProblem("\(field.label) is needed.") }
        return out
    }

    /// Saves the one record of a single section.
    @discardableResult
    public func saveInfoRecord(_ section: InfoSection, _ typed: [String: String]) throws -> JSONObject {
        let row = try filled(try infoRecord(section) ?? JSONObject(), section, with: typed)
        try put(JSON.data(.object(row)), to: url(section.file), mode: 0o600)
        return row
    }

    /// Adds a row to a list section (`id` nil) or changes one.
    @discardableResult
    public func saveInfoRow(_ section: InfoSection, id: Int?, _ typed: [String: String]) throws -> JSONObject {
        var typed = typed
        // A trip with no rate typed gets the IRS's rate for its day (2026 has two, so a rate typed from memory
        // is easily the wrong one). A rate that was typed is always kept.
        if section.name == "mileage", (typed["deductible_rate_cents"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
           let day = typed["trip_date"], let rate = MileageRates.rate(on: day, own: data.ownMileageRates()) {
            typed["deductible_rate_cents"] = rate.cents == rate.cents.rounded() ? String(Int(rate.cents)) : String(rate.cents)
        }
        var all = try rows(section.file)
        if let id {
            guard let i = all.firstIndex(where: { $0[section.pk]?.int == id }) else { throw FileProblem("That entry is no longer there.") }
            all[i] = try filled(all[i], section, with: typed)
            try write(all, to: section.file)
            // A property that has a history of values has its current value from there, whatever the form held
            // (a form opened before a value was added wrote the old figure back over the new one).
            if section.name == "properties", !(try propertyValues(id)).isEmpty {
                try syncPropertyValue(id)
                return try rows(section.file).first { $0[section.pk]?.int == id } ?? all[i]
            }
            return all[i]
        }
        // checked before a number is taken for it
        _ = try filled(JSONObject(), section, with: typed)
        let row = try filled(JSONObject([(section.pk, .int(try newID("info_\(section.name)", among: all, key: section.pk)))]), section, with: typed)
        all.append(row)
        try write(all, to: section.file)
        return row
    }

    public func deleteInfoRow(_ section: InfoSection, id: Int) throws {
        let all = try rows(section.file)
        guard all.contains(where: { $0[section.pk]?.int == id }) else { return }
        try write(all.filter { $0[section.pk]?.int != id }, to: section.file)
        if section.name == "properties" {
            let values = try rows(ResourceStore.propertyValuesFile)
            if values.contains(where: { $0["property_id"]?.int == id }) { try write(values.filter { $0["property_id"]?.int != id }, to: ResourceStore.propertyValuesFile) }
        }
    }

    /// How many rows each list section holds (a single section counts 1 when it has anything).
    public func infoCounts(_ sections: [InfoSection]) -> [String: Int] {
        var out: [String: Int] = [:]
        for s in sections {
            if s.isSingleton {
                let has = ((try? infoRecord(s)) ?? nil)?.pairs.contains { !$0.1.isNull && $0.1 != .bool(false) && $0.1 != .string("") } ?? false
                if has { out[s.name] = 1 }
            } else if let n = try? rows(s.file).count, n > 0 { out[s.name] = n }
        }
        return out
    }

    // MARK: what a property was worth, over time

    static let propertyValuesFile = "BusinessInfo/property_values.json"

    /// A property's values, the latest first: value_id, property_id, as_of_date, value (dollars), notes.
    public func propertyValues(_ propertyID: Int) throws -> [JSONObject] {
        try rows(ResourceStore.propertyValuesFile).filter { $0["property_id"]?.int == propertyID }.sorted {
            let a = $0["as_of_date"]?.string ?? "", b = $1["as_of_date"]?.string ?? ""
            return a != b ? a > b : ($0["value_id"]?.int ?? 0) > ($1["value_id"]?.int ?? 0)
        }
    }

    /// The property's "current value" is always its latest entry here.
    private func syncPropertyValue(_ propertyID: Int) throws {
        var properties = try rows("BusinessInfo/properties.json")
        guard let i = properties.firstIndex(where: { $0["property_id"]?.int == propertyID }) else { return }
        properties[i]["current_value"] = try propertyValues(propertyID).first?["value"] ?? .null
        try write(properties, to: "BusinessInfo/properties.json")
    }

    public func addPropertyValue(_ propertyID: Int, asOf: String, cents: Int, notes: String?) throws {
        let day = String(asOf.trimmingCharacters(in: .whitespaces).prefix(10))
        if !Clock.isRealDay(day) { throw FileProblem("\"\(asOf)\" isn't a real date.") }
        guard try rows("BusinessInfo/properties.json").contains(where: { $0["property_id"]?.int == propertyID }) else { throw FileProblem("That property is no longer there.") }
        var all = try rows(ResourceStore.propertyValuesFile)
        all.append(JSONObject([("value_id", .int(try newID("property_values", among: all, key: "value_id"))), ("property_id", .int(propertyID)), ("as_of_date", .string(day)),
                               ("value", Cents.json(cents)), ("notes", .optional(tidy(notes)))]))
        try write(all, to: ResourceStore.propertyValuesFile)
        try syncPropertyValue(propertyID)
    }

    public func deletePropertyValue(_ propertyID: Int, valueID: Int) throws {
        let all = try rows(ResourceStore.propertyValuesFile)
        try write(all.filter { !($0["value_id"]?.int == valueID && $0["property_id"]?.int == propertyID) }, to: ResourceStore.propertyValuesFile)
        try syncPropertyValue(propertyID)
    }
}

// MARK: files of the Info page: logos, résumés

/// A file kept on the Info page: a logo or picture, or a résumé.
public struct InfoFile: Identifiable, Equatable {
    public var id: Int
    public var filePath: String
    public var originalFilename: String
    public var label: String?
    /// logos only: the one that is "the" logo
    public var isPrimary: Bool
    public var createdAt: String
}

public struct InfoFileKind: Equatable {
    public let file: String
    public let folder: String
    public let idKey: String
    public let table: String
    public let hasPrimary: Bool
    public static let logos = InfoFileKind(file: "BusinessInfo/logos.json", folder: "BusinessInfo/Logos", idKey: "logo_id", table: "business_logos", hasPrimary: true)
    public static let resumes = InfoFileKind(file: "BusinessInfo/resumes.json", folder: "BusinessInfo/Resumes", idKey: "resume_id", table: "business_resumes", hasPrimary: false)
}

extension ResourceStore {
    private func infoFile(_ row: JSONObject, _ kind: InfoFileKind) -> InfoFile? {
        guard let id = row[kind.idKey]?.int, let path = row["file_path"]?.string else { return nil }
        return InfoFile(id: id, filePath: path, originalFilename: row["original_filename"]?.string ?? (path as NSString).lastPathComponent, label: row["label"]?.string,
                        isPrimary: row["is_primary"]?.bool ?? ((row["is_primary"]?.int ?? 0) != 0), createdAt: row["created_at"]?.string ?? "")
    }

    /// The files of one kind: the main logo first, then in the order they were added.
    public func infoFiles(_ kind: InfoFileKind) throws -> [InfoFile] {
        try rows(kind.file).compactMap { infoFile($0, kind) }.sorted { $0.isPrimary != $1.isPrimary ? $0.isPrimary : $0.id < $1.id }
    }

    /// Copies a file in under BusinessInfo/Logos/<number>/ or Resumes/<number>/, with its own name.
    @discardableResult
    public func addInfoFile(_ kind: InfoFileKind, from source: URL, label: String? = nil) throws -> InfoFile {
        var all = try rows(kind.file)
        let id = try newID(kind.table, among: all, key: kind.idKey)
        let folder = url("\(kind.folder)/\(id)")
        let copy = try copyIn(source, to: folder)
        var pairs: [(String, JSONValue)] = [(kind.idKey, .int(id)), ("file_path", .string("\(kind.folder)/\(id)/\(copy.name)")), ("original_filename", .string(copy.name)),
                                            ("mime_type", .null), ("label", .optional(tidy(label)))]
        if kind.hasPrimary { pairs.append(("is_primary", .bool(all.isEmpty))) }
        pairs.append(("created_at", .string(Clock.stamp())))
        let row = JSONObject(pairs)
        all.append(row)
        try write(all, to: kind.file)
        return infoFile(row, kind)!
    }

    /// Changes a file's label; `primary` true makes it the one main logo.
    public func updateInfoFile(_ kind: InfoFileKind, id: Int, label: String?, primary: Bool? = nil) throws {
        var all = try rows(kind.file)
        guard let i = all.firstIndex(where: { $0[kind.idKey]?.int == id }) else { throw FileProblem("That file is no longer there.") }
        all[i]["label"] = .optional(tidy(label))
        if kind.hasPrimary, let primary {
            if primary { for j in all.indices { all[j]["is_primary"] = .bool(j == i) } } else { all[i]["is_primary"] = .bool(false) }
        }
        try write(all, to: kind.file)
    }

    /// Removes a file; it goes to the Trash.
    public func deleteInfoFile(_ kind: InfoFileKind, id: Int) throws {
        let all = try rows(kind.file)
        guard all.contains(where: { $0[kind.idKey]?.int == id }) else { return }
        try discard(folder: url("\(kind.folder)/\(id)"))
        try write(all.filter { $0[kind.idKey]?.int != id }, to: kind.file)
    }
}
