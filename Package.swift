// swift-tools-version:5.10
// My Business Manager — one place for a small business's notes, documents, ledger and records, kept as plain
// folders and readable files. `swift build` builds the core and the app; BUILD_APP.sh wraps the app into
// "My Business Manager.app".
import PackageDescription

let package = Package(
    name: "MyBusinessManager",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MyBusinessManagerCore", targets: ["MyBusinessManagerCore"]),
        .executable(name: "MyBusinessManager", targets: ["MyBusinessManager"]),
    ],
    targets: [
        // The data folder on disk (resources, their folders and files), the file formats, settings. No UI —
        // testable on its own.
        .target(name: "MyBusinessManagerCore", path: "Sources/MyBusinessManagerCore"),
        // The SwiftUI / AppKit app (the window, the pages, Settings). It drives the core.
        .executableTarget(name: "MyBusinessManager", dependencies: ["MyBusinessManagerCore"], path: "Sources/MyBusinessManager"),
        .testTarget(name: "MyBusinessManagerCoreTests", dependencies: ["MyBusinessManagerCore"], path: "Tests/MyBusinessManagerCoreTests"),
        .testTarget(name: "MyBusinessManagerTests", dependencies: ["MyBusinessManager", "MyBusinessManagerCore"], path: "Tests/MyBusinessManagerTests"),
    ],
    swiftLanguageVersions: [.v5]
)
