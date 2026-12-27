import XCTest
@testable import MyBusinessManagerCore

/// The Help button's words: every page has its own topic, for every kind of resource, written in plain words.
final class PageHelpTests: XCTestCase {
    private var every: [(Page, ResourceType, HelpTopic)] {
        ResourceType.allCases.flatMap { type in Page.allCases.map { ($0, type, PageHelp.topic(for: $0, type: type)) } }
    }

    func testEveryPageHasItsOwnHelpForEveryKindOfResource() {
        XCTAssertEqual(every.count, Page.allCases.count * 3)
        for (page, type, topic) in every {
            let name = "\(page.rawValue) (\(type.rawValue))"
            XCTAssertEqual(topic.title, page.label(for: type), name)
            XCTAssertGreaterThan(topic.intro.count, 40, name)
            XCTAssertGreaterThanOrEqual(topic.sections.count, 2, name)
            XCTAssertEqual(topic.sections.last?.heading, "Good to know", name)
            for section in topic.sections {
                XCTAssertFalse(section.heading.isEmpty, name)
                XCTAssertFalse(section.points.isEmpty, "\(name): \(section.heading)")
                for point in section.points {
                    XCTAssertTrue(point.hasSuffix(".") || point.hasSuffix(")"), "\(name): a point ends as a sentence: \(point)")
                    XCTAssertEqual(point.components(separatedBy: "**").count % 2, 1, "\(name): the bold marks are in pairs: \(point)")
                }
            }
            // short enough to read in one go: this is help for one page, not a manual
            XCTAssertLessThan(topic.words.count, 2400, name)
        }
        // no two pages share a topic
        XCTAssertEqual(Set(Page.allCases.map { PageHelp.topic(for: $0).intro }).count, Page.allCases.count)
    }

    func testTheWordsArePlainAndFitTheKindOfResource() {
        for (page, type, topic) in every {
            let name = "\(page.rawValue) (\(type.rawValue))", words = topic.words
            for jargon in ["JSON", "Markdown", "database", " API", "repository", "toolbar", "sidebar", "popover", "modal", "regex", "UTC", "Keychain item", "TODO"] {
                XCTAssertFalse(words.contains(jargon), "\(name) says \(jargon)")
            }
            XCTAssertFalse(words.contains("this personal's") || words.contains("this personal.") || words.contains("this personal,") || words.contains("this personal:"), "\(name): a personal workspace is called that")
            if type == .personal, [.dashboard, .ledger, .calendar, .businessInfo].contains(page) {
                XCTAssertFalse(words.lowercased().contains("invoice"), "\(name): a personal workspace has no invoices")
                XCTAssertFalse(words.contains("Logos"), name)
            }
        }
        XCTAssertTrue(PageHelp.topic(for: .businessInfo, type: .personal).words.contains("Résumés"))
        XCTAssertEqual(PageHelp.topic(for: .businessInfo, type: .project).title, "Project Info")
        XCTAssertTrue(PageHelp.topic(for: .notes, type: .personal).words.contains("this personal workspace's folder"))
    }

    func testWhatMustBeSaidIsSaid() {
        // the promises the app makes, where a person will look for them
        let logins = PageHelp.topic(for: .logins).words
        XCTAssertTrue(logins.contains("never found by Search") && logins.contains("never shown to the AI assistant"))
        XCTAssertTrue(logins.contains("plain text"), "it is not hidden that logins are kept as plain text")
        XCTAssertTrue(PageHelp.topic(for: .ledger).words.contains("never asks for or keeps your bank's user name or password"))
        XCTAssertTrue(PageHelp.topic(for: .backup).words.contains("never replaces anything"))
        XCTAssertTrue(PageHelp.topic(for: .reports).words.contains("not a tax return"))
        XCTAssertTrue(PageHelp.topic(for: .search).words.contains("Logins & Secrets are never searched"))
        XCTAssertTrue(PageHelp.topic(for: .settings).words.contains("kept only when you click **Save**"))
    }

    /// The pictures of the help: every one named is in Help/pictures, every file there is used, each stands
    /// after a section its page's help really has, and its caption is a sentence.
    func testThePicturesOfTheHelpAreAllThereAndAllUsed() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Help/pictures")
        let there = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") })
        var named: [String] = []
        for page in Page.allCases {
            let pictures = PageHelp.pictures(for: page)
            let topic = PageHelp.topic(for: page, type: .business)
            for picture in pictures {
                named.append(picture.file)
                XCTAssertTrue(there.contains(picture.file), "\(page.rawValue): Help/pictures/\(picture.file) is missing (make it with tools/help_pictures/make.sh)")
                XCTAssertTrue(picture.after.isEmpty || topic.sections.contains { $0.heading == picture.after }, "\(page.rawValue): no section \"\(picture.after)\" for \(picture.file)")
                XCTAssertGreaterThan(picture.caption.count, 40, picture.file)
                XCTAssertTrue(picture.caption.hasSuffix("."), picture.file)
                XCTAssertFalse(picture.file.contains("/"), picture.file)
                // a picture is a view of the app, not a page of the manual: small enough to travel inside it
                let size = (try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(picture.file).path)[.size] as? Int) ?? 0
                XCTAssertLessThan(size, 600_000, "\(picture.file) is \(size) bytes")
            }
            // the blocks hold every word and every picture, each picture once
            for type in ResourceType.allCases {
                let blocks = PageHelp.topic(for: page, type: type).blocks(with: pictures)
                XCTAssertEqual(blocks.filter { if case .picture = $0 { return true } else { return false } }.count, pictures.count, "\(page.rawValue) (\(type.rawValue))")
                XCTAssertEqual(blocks.filter { if case .words = $0 { return true } else { return false } }.count, PageHelp.topic(for: page, type: type).sections.count + 1)
            }
        }
        XCTAssertEqual(Set(named).count, named.count, "a picture is used once")
        XCTAssertEqual(there.subtracting(named), [], "pictures nobody shows: delete them, or give them a place in PageHelp.table")
        XCTAssertGreaterThanOrEqual(named.count, 12)
        // none of Settings (it names the data folder) and none of Logins & Secrets
        XCTAssertTrue(PageHelp.pictures(for: .settings).isEmpty)
        XCTAssertTrue(PageHelp.pictures(for: .logins).isEmpty)
        // the guide in Docs shows them too
        XCTAssertTrue(PageHelp.guide().contains("](../Help/pictures/ledger.jpg)"))
    }

    /// Docs/Pages.md is the same words as the Help button's. `MBM_WRITE_DOCS=1 swift test --filter PageHelpTests`
    /// writes it again after the help changed.
    func testThePagesGuideInDocsIsTheHelpButtonsWords() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Docs/Pages.md")
        let guide = PageHelp.guide()
        if ProcessInfo.processInfo.environment["MBM_WRITE_DOCS"] == "1" { try Data(guide.utf8).write(to: file) }
        let kept = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(kept, guide, "Docs/Pages.md is out of step with PageHelp.swift: run MBM_WRITE_DOCS=1 swift test --filter PageHelpTests")
        for page in Page.allCases { XCTAssertTrue(guide.contains("\n## \(page.label(for: .business))\n"), page.rawValue) }
        XCTAssertEqual(PageHelp.anchor("Logins & Secrets"), "logins--secrets")
        XCTAssertEqual(PageHelp.anchor("Products / Services"), "products--services")
    }

    func testTheTopicReadsAsHeadingsAndPoints() {
        let topic = PageHelp.topic(for: .lists)
        let blocks = Markdown.blocks(topic.markdown, rich: false)
        var headings = 0, points = 0
        for block in blocks {
            if case .heading(let level, _) = block { headings += 1; XCTAssertEqual(level, 3) }
            if case .bullet = block { points += 1 }
        }
        XCTAssertEqual(headings, topic.sections.count)
        XCTAssertEqual(points, topic.sections.map(\.points.count).reduce(0, +))
    }
}
