// Two kinds of settings. `AppSettings` travel with the data: they are settings.json in the data folder, in the
// shape the web version's config.json had (appearance, notifications, …). `AppPrefs` belong to this Mac: where the
// data folder is, and how the window was left.
import Foundation

public enum ThemeMode: String, CaseIterable, Identifiable {
    case light, dark, system
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .system: return "Match this Mac"
        }
    }
}

/// The AI assistant: whether it is on, which service answers (any that speaks the OpenAI chat format: OpenAI
/// itself, or a model running on this Mac), and what it may reach. The key is NOT here: it is in the Mac's Keychain.
public struct AISettings: Equatable {
    public static let defaultBaseURL = "https://api.openai.com/v1"
    public static let defaultModel = "gpt-4o-mini"
    public static let defaultEmbeddingsModel = "text-embedding-3-small"
    public static let defaultVaultFolder = "AI_Vault"

    public var enabled = false
    public var baseURL = AISettings.defaultBaseURL
    public var model = AISettings.defaultModel
    /// the model that turns text into numbers for "search by meaning"
    public var embeddingsModel = AISettings.defaultEmbeddingsModel
    /// true: a panel beside the page. false: a window of its own.
    public var beside = true
    /// whether the assistant may search and read the public internet
    public var internet = false
    /// The AI Vault: a full path, or "" for the folder "AI_Vault" inside the data folder.
    public var vaultPath = ""
    /// Where a file the assistant makes is put (a PDF, a text file, a spreadsheet): a full path, or "" for the
    /// Mac's Downloads folder.
    public var documentsPath = ""
    /// Whether the assistant may read back a file it made earlier in the same chat (to answer about it, or to
    /// make a changed one). Only its own files of that chat: never anything else in the folder.
    public var readsMadeFiles = true

    public init() {}
}

/// How often the whole data folder is backed up by itself.
public enum BackupEvery: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .daily: return "Every day"
        case .weekly: return "Every week"
        case .monthly: return "Every month"
        }
    }
    public var days: Int { self == .daily ? 1 : (self == .weekly ? 7 : 30) }
}

/// Backups the app makes by itself: off until switched on, into a folder the person chooses.
public struct BackupSettings: Equatable {
    public var enabled = false
    public var every: BackupEvery = .weekly
    /// the folder the backups go into (a full path): another disk, or a folder a cloud service keeps a copy of
    public var folder = ""
    /// how many of the app's own backups to keep there; older ones go to the Trash
    public var keep = 5
    /// every backup the app makes (by itself, Save a Backup, Save Everything) gets a password: it is saved as a
    /// sealed .mbmbackup file. The password itself is in the Mac's Keychain, never in this file.
    public var protect = false
    public init() {}
}

public struct AppSettings: Equatable {
    public static let defaultAccent = "#0A5BD3"
    public static let defaultOpacity = 0.68
    public static let builtInWallpaper = "app-Business_Management.png"
    public static let currentDataFormat = 1

    /// The layout of the data folder these settings were written for.
    public var dataFormat = AppSettings.currentDataFormat
    public var theme: ThemeMode = .light
    /// The colour of buttons, links and the highlighted menu item: "#RRGGBB".
    public var accentColor = AppSettings.defaultAccent
    /// The colour behind the window when there is no picture: "#RRGGBB", or "" for the app's own.
    public var backgroundColor = ""
    /// The picture behind the window: a file name inside the data folder's images folder. None = a plain colour.
    public var backgroundImage: String? = AppSettings.builtInWallpaper
    /// How solid the panels are, 0 (clear) … 1 (solid).
    public var surfaceOpacity = AppSettings.defaultOpacity
    /// How large everything is drawn: 1 is the size it was designed at (0.8 to 1.5).
    public var textScale = 1.0
    /// How many days ahead the reminders start showing a due date.
    public var leadDays = 30
    /// Due dates are also shown as the Mac's own notifications, even while the app is closed.
    public var macNotifications = false
    /// Due dates are also kept as a calendar file that Apple Calendar can subscribe to.
    public var calendarFile = false
    public var backup = BackupSettings()
    public var ai = AISettings()
    /// Everything the file held, so keys this version doesn't know are kept when the file is saved again.
    var file = JSONObject()

    public init() {}

    public init(json: JSONValue) {
        guard let object = json.object else { return }
        file = object
        dataFormat = json["dataFormat"]?.int ?? AppSettings.currentDataFormat
        let appearance = json["appearance"]
        if let t = appearance?["theme"]?.string, let mode = ThemeMode(rawValue: t) { theme = mode }
        if let a = appearance?["accentColor"]?.string, AppSettings.isHexColor(a) { accentColor = a.uppercased() }
        let app = appearance?["app"]
        if let c = app?["backgroundColor"]?.string, c.isEmpty || AppSettings.isHexColor(c) { backgroundColor = c.uppercased() }
        if let app, app.object != nil {
            // a file that names no picture means "no picture"; a file with no appearance at all keeps the skyline
            if let name = app["backgroundImage"]?.string, AppSettings.isPlainFileName(name) { backgroundImage = name } else { backgroundImage = nil }
        }
        if let o = app?["surfaceOpacity"]?.double { surfaceOpacity = min(1, max(0, o)) }
        if let t = appearance?["textScale"]?.double { textScale = min(1.5, max(0.8, t)) }
        if let d = json["notifications"]?["leadDays"]?.int { leadDays = min(3650, max(0, d)) }
        macNotifications = json["notifications"]?["mac"]?.bool ?? false
        calendarFile = json["notifications"]?["calendarFile"]?.bool ?? false
        let b = json["backup"]
        backup.enabled = b?["enabled"]?.bool ?? false
        if let every = BackupEvery(rawValue: b?["every"]?.string ?? "") { backup.every = every }
        backup.folder = b?["folder"]?.string?.trimmingCharacters(in: .whitespaces) ?? ""
        if let keep = b?["keep"]?.int { backup.keep = min(365, max(1, keep)) }
        backup.protect = b?["protect"]?.bool ?? false
        // the web version's three blocks: ai, aiVault, aiWeb (its ai.provider.apiKey is never read or written here)
        if let on = json["ai"]?["enabled"]?.bool { ai.enabled = on }
        let provider = json["ai"]?["provider"]
        if let u = provider?["baseUrl"]?.string, !u.trimmingCharacters(in: .whitespaces).isEmpty { ai.baseURL = u.trimmingCharacters(in: .whitespaces) }
        if let m = provider?["model"]?.string, !m.trimmingCharacters(in: .whitespaces).isEmpty { ai.model = m.trimmingCharacters(in: .whitespaces) }
        if let m = provider?["embeddingsModel"]?.string, !m.trimmingCharacters(in: .whitespaces).isEmpty { ai.embeddingsModel = m.trimmingCharacters(in: .whitespaces) }
        // (the web version's "dialog", a box over the page, is the Mac app's own window)
        if let layout = json["ai"]?["chatLayout"]?.string { ai.beside = layout != "dialog" && layout != "window" }
        if let path = json["aiVault"]?["path"]?.string { ai.vaultPath = path.trimmingCharacters(in: .whitespaces) }
        if let path = json["aiDocuments"]?["path"]?.string { ai.documentsPath = path.trimmingCharacters(in: .whitespaces) }
        if let on = json["aiDocuments"]?["readBack"]?.bool { ai.readsMadeFiles = on }
        if let on = json["aiWeb"]?["enabled"]?.bool { ai.internet = on }
    }

    public var json: JSONValue {
        var root = file
        root["dataFormat"] = .int(dataFormat)
        var appearance = root["appearance"]?.object ?? JSONObject()
        appearance["theme"] = .string(theme.rawValue)
        appearance["accentColor"] = .string(accentColor)
        appearance["textScale"] = .double((textScale * 100).rounded() / 100)
        var app = appearance["app"]?.object ?? JSONObject()
        app["backgroundColor"] = .string(backgroundColor)
        app["backgroundImage"] = .optional(backgroundImage)
        app["surfaceOpacity"] = .double((surfaceOpacity * 100).rounded() / 100)
        appearance["app"] = .object(app)
        root["appearance"] = .object(appearance)
        var notifications = root["notifications"]?.object ?? JSONObject()
        notifications["leadDays"] = .int(leadDays)
        notifications["mac"] = .bool(macNotifications)
        notifications["calendarFile"] = .bool(calendarFile)
        root["notifications"] = .object(notifications)
        var backupBlock = root["backup"]?.object ?? JSONObject()
        backupBlock["enabled"] = .bool(backup.enabled)
        backupBlock["every"] = .string(backup.every.rawValue)
        backupBlock["folder"] = .string(backup.folder)
        backupBlock["keep"] = .int(backup.keep)
        backupBlock["protect"] = .bool(backup.protect)
        root["backup"] = .object(backupBlock)
        var aiBlock = root["ai"]?.object ?? JSONObject()
        aiBlock["enabled"] = .bool(ai.enabled)
        var provider = JSONObject()
        for (key, value) in aiBlock["provider"]?.object?.pairs ?? [] where key != "apiKey" { provider[key] = value }   // a key is never kept in this file
        provider["baseUrl"] = .string(ai.baseURL)
        provider["model"] = .string(ai.model)
        provider["embeddingsModel"] = .string(ai.embeddingsModel)
        aiBlock["provider"] = .object(provider)
        aiBlock["chatLayout"] = .string(ai.beside ? "drawer" : "window")
        root["ai"] = .object(aiBlock)
        var vault = root["aiVault"]?.object ?? JSONObject()
        vault["path"] = .string(ai.vaultPath)
        root["aiVault"] = .object(vault)
        var made = root["aiDocuments"]?.object ?? JSONObject()
        made["path"] = .string(ai.documentsPath)
        made["readBack"] = .bool(ai.readsMadeFiles)
        root["aiDocuments"] = .object(made)
        var web = root["aiWeb"]?.object ?? JSONObject()
        web["enabled"] = .bool(ai.internet)
        web["provider"] = .string("duckduckgo")
        root["aiWeb"] = .object(web)
        return .object(root)
    }

    public static func == (a: AppSettings, b: AppSettings) -> Bool { a.json == b.json }

    public static func isHexColor(_ s: String) -> Bool {
        let chars = Array(s)
        return chars.count == 7 && chars[0] == "#" && chars.dropFirst().allSatisfy { $0.isHexDigit }
    }
    /// A bare file name: nothing that could point outside the images folder.
    public static func isPlainFileName(_ s: String) -> Bool {
        !s.isEmpty && s != "." && s != ".." && !s.contains("/") && !s.contains("\\") && !s.hasPrefix(".")
    }
}

/// Where this Mac keeps what belongs to the app and not to the data.
public enum Home {
    public static let environmentKey = "MBM_HOME"
    public static var isTesting: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil
    }
    private static let testFolder: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mbm-tests-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// `$MBM_HOME` when set, a temporary folder inside a test run, otherwise
    /// ~/Library/Application Support/My Business Manager.
    public static var folder: URL {
        if let custom = ProcessInfo.processInfo.environment[environmentKey], !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        if isTesting { return testFolder }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("My Business Manager", isDirectory: true)
    }

    /// The data folder the app proposes the first time: "My Business Data" in the home folder (beside the app's
    /// own folder in a development or test run, so those never touch the real one).
    public static var proposedDataFolder: URL {
        let custom = ProcessInfo.processInfo.environment[environmentKey] ?? ""
        if !custom.isEmpty || isTesting { return folder.appendingPathComponent("My Business Data", isDirectory: true) }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("My Business Data", isDirectory: true)
    }
}

public struct AppPrefs: Equatable {
    /// The data folder's full path; none until the person has chosen one.
    public var dataFolder: String?
    /// Whether the menu on the left is showing.
    public var menuOpen = true
    /// The folder pictures and scans arrive in on this Mac (Images and Documents, "From the Inbox Folder"); none until chosen.
    public var inboxFolder: String?
    /// The site the saved AI key was saved for ("api.openai.com"). The key is sent there and nowhere else.
    public var aiKeyHost: String?

    public init() {}

    public static var file: URL { Home.folder.appendingPathComponent("app.json") }

    public static func load() -> AppPrefs {
        var prefs = AppPrefs()
        guard let data = try? Data(contentsOf: file), let json = try? JSON.parse(data) else { return prefs }
        if let path = json["dataFolder"]?.string, !path.isEmpty { prefs.dataFolder = path }
        if let open = json["menuOpen"]?.bool { prefs.menuOpen = open }
        if let path = json["inboxFolder"]?.string, !path.isEmpty { prefs.inboxFolder = path }
        if let host = json["aiKeyHost"]?.string, !host.isEmpty { prefs.aiKeyHost = host }
        return prefs
    }

    public func save() throws {
        let json = JSONValue.object([("dataFolder", .optional(dataFolder)), ("menuOpen", .bool(menuOpen)), ("inboxFolder", .optional(inboxFolder)), ("aiKeyHost", .optional(aiKeyHost))])
        try AtomicFile.write(JSON.data(json), to: AppPrefs.file)
    }
}
