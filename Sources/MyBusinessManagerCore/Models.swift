// The things the app is about: a resource (a business, a project or a personal workspace) and the pages of the
// window, with the menu each kind of resource gets.
import Foundation

public enum ResourceType: String, CaseIterable, Identifiable {
    case business, project, personal
    public var id: String { rawValue }

    /// "Business", "Project", "Personal"
    public var label: String {
        switch self {
        case .business: return "Business"
        case .project: return "Project"
        case .personal: return "Personal"
        }
    }
    /// The word for one of them inside a sentence: "this business", "this project", "this personal workspace".
    public var noun: String { self == .personal ? "personal workspace" : rawValue }
    /// The heading over a list of them.
    public var plural: String {
        switch self {
        case .business: return "Businesses"
        case .project: return "Projects"
        case .personal: return "Personal"
        }
    }
    /// What the Info page is called for this kind.
    public var infoLabel: String { "\(label) Info" }
    /// An example for the name box of Add Resource.
    public var nameExample: String {
        switch self {
        case .business: return "Acme LLC"
        case .project: return "Website rebuild"
        case .personal: return "Household"
        }
    }
    public var symbol: String {
        switch self {
        case .business: return "building.2"
        case .project: return "list.clipboard"
        case .personal: return "person"
        }
    }
}

/// One line of resources.json. The keys are the ones the web version's database used.
public struct Resource: Identifiable, Equatable {
    public var id: Int
    public var name: String
    public var type: ResourceType
    /// The resource's folder in the data folder: the name with spaces as underscores. Renamed with the resource.
    public var dirName: String
    public var slug: String
    public var createdAt: String
    public var archivedAt: String?

    public init(id: Int, name: String, type: ResourceType, dirName: String, slug: String, createdAt: String, archivedAt: String? = nil) {
        self.id = id; self.name = name; self.type = type; self.dirName = dirName; self.slug = slug
        self.createdAt = createdAt; self.archivedAt = archivedAt
    }

    init?(json: JSONValue) {
        guard let id = json["business_id"]?.int, let name = json["name"]?.string, let dir = json["dir_name"]?.string else { return nil }
        // a folder name is one plain name: an empty one would be the data folder itself, and deleting that
        // "resource" would move everything to the Trash
        guard !dir.isEmpty, !dir.hasPrefix("."), !dir.contains("/"), !dir.contains("\\") else { return nil }
        self.id = id
        self.name = name
        self.dirName = dir
        self.type = ResourceType(rawValue: json["type"]?.string ?? "") ?? .business
        self.slug = json["slug"]?.string ?? Naming.slug(name, fallback: "resource")
        self.createdAt = json["created_at"]?.string ?? ""
        self.archivedAt = json["archived_at"]?.string
    }

    var json: JSONValue {
        .object([
            ("business_id", .int(id)), ("name", .string(name)), ("slug", .string(slug)), ("dir_name", .string(dirName)),
            ("type", .string(type.rawValue)), ("created_at", .string(createdAt)), ("archived_at", .optional(archivedAt)),
        ])
    }

    /// Two letters for the coloured square: "Harbor Lane Studio LLC" → "HL".
    public var initials: String {
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        if letters.count == 2 { return letters.joined() }
        return String(name.filter { $0.isLetter || $0.isNumber }.prefix(2)).uppercased()
    }
}

/// A page of the window. The raw value is the page's key in files and links (the web version's route).
public enum Page: String, CaseIterable, Identifiable {
    case dashboard
    case notes, meetingMinutes = "meeting-minutes", documents, images, lists
    case ledger, invoices, bills, budget, reports, forecast, checkup, taxTools = "tax-tools"
    case businessInfo = "business-info", productsServices = "products-services", contacts, bookmarks, logins
    case calendar, search, history, backup
    case settings
    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .notes: return "note.text"
        case .meetingMinutes: return "list.clipboard"
        case .documents: return "folder"
        case .images: return "photo"
        case .lists: return "checklist"
        case .ledger: return "book.closed"
        case .invoices: return "doc.text"
        case .bills: return "doc.plaintext"
        case .budget: return "chart.pie"
        case .reports: return "chart.bar"
        case .forecast: return "chart.line.uptrend.xyaxis"
        case .checkup: return "checkmark.seal"
        case .taxTools: return "percent"
        case .history: return "clock.arrow.circlepath"
        case .businessInfo: return "building.2"
        case .productsServices: return "shippingbox"
        case .contacts: return "person.2"
        case .bookmarks: return "bookmark"
        case .logins: return "key"
        case .calendar: return "calendar"
        case .search: return "magnifyingglass"
        case .backup: return "arrow.down.to.line"
        case .settings: return "slider.horizontal.3"
        }
    }

    /// The page's name, which for the Info page depends on the kind of resource.
    public func label(for type: ResourceType?) -> String {
        switch self {
        case .dashboard: return "Dashboard"
        case .notes: return "Notes"
        case .meetingMinutes: return "Meeting Minutes"
        case .documents: return "Documents"
        case .images: return "Images"
        case .lists: return "Lists"
        case .ledger: return "Ledger"
        case .invoices: return "Invoices"
        case .bills: return "Bills"
        case .budget: return "Budget"
        case .reports: return "Reports"
        case .forecast: return "Forecast"
        case .checkup: return "Check-up"
        case .taxTools: return "Tax Tools"
        case .history: return "History"
        case .businessInfo: return (type ?? .business).infoLabel
        case .productsServices: return "Products / Services"
        case .contacts: return "Contacts"
        case .bookmarks: return "Bookmarks"
        case .logins: return "Logins & Secrets"
        case .calendar: return "Calendar"
        case .search: return "Search"
        case .backup: return "Backup"
        case .settings: return "Settings"
        }
    }

    /// Other words a person might type to find the page (for ⌘K).
    public var keywords: String {
        switch self {
        case .meetingMinutes: return "minutes board votes motions"
        case .images: return "photos gallery pictures"
        case .lists: return "todo checklist tasks"
        case .ledger: return "transactions money"
        case .invoices: return "AR receivable"
        case .bills: return "AP payable"
        case .reports: return "profit loss charts"
        case .forecast: return "cash flow 30 60 90 days ahead balance"
        case .checkup: return "month end year end close books health checklist tax paperwork"
        case .taxTools: return "depreciation assets home office sales tax"
        case .history: return "versions earlier recently deleted put back restore"
        case .businessInfo: return "company ein owners banking info"
        case .logins: return "passwords secrets credentials login pin"
        case .productsServices: return "catalog pricing"
        case .contacts: return "people"
        case .calendar: return "due dates month planning"
        case .backup: return "export restore cpa"
        case .settings: return "theme appearance data folder"
        default: return ""
        }
    }
}

public struct NavGroup: Identifiable, Equatable {
    public let label: String
    public let pages: [Page]
    public var id: String { label }
}

public enum Nav {
    /// The menu of a resource, in the web version's order. A project has no Products / Services (the web version
    /// also left Reports out of a project's menu, because its Budget row showed the same page; here they are two); a
    /// personal workspace has no Meeting Minutes, Invoices, Tax Tools or Products / Services. Forecast, Check-up,
    /// Tax Tools and History are the Mac app's own (the web version had none of them). `disabled` holds the page keys
    /// turned off in Settings › Features; a group left with nothing is dropped.
    public static func groups(for type: ResourceType, disabled: Set<String> = []) -> [NavGroup] {
        let hidden: Set<Page>
        switch type {
        case .business: hidden = []
        case .project: hidden = [.productsServices]
        case .personal: hidden = [.meetingMinutes, .invoices, .productsServices, .taxTools]
        }
        let all: [(String, [Page])] = [
            ("Workspace", [.notes, .meetingMinutes, .documents, .images, .lists]),
            ("Finances", [.ledger, .invoices, .bills, .budget, .reports, .forecast, .checkup, .taxTools]),
            (type.label, [.businessInfo, .productsServices, .contacts, .bookmarks, .logins]),
            ("Tools", [.calendar, .search, .history, .backup]),
        ]
        return all.compactMap { label, pages in
            let shown = pages.filter { !hidden.contains($0) && !disabled.contains($0.rawValue) }
            return shown.isEmpty ? nil : NavGroup(label: label, pages: shown)
        }
    }

    /// Every page a resource of this kind can open, Dashboard first and Settings last.
    public static func pages(for type: ResourceType, disabled: Set<String> = []) -> [Page] {
        [.dashboard] + groups(for: type, disabled: disabled).flatMap(\.pages) + [.settings]
    }
}
