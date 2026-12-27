// The look ("Glass"): a picture fills the window, and the menu and every card are frosted panels floating over it.
// The frost is the same picture, blurred once and drawn behind each panel exactly where the panel sits, so it looks
// the same on every Mac and in both the light and the dark mode. Colours come from `Palette`; the accent, how solid
// the panels are and the picture come from Settings › Appearance.
import SwiftUI
import AppKit
import CoreImage
import MyBusinessManagerCore

extension Color {
    /// "#RRGGBB" → a colour; nil for anything else.
    init?(hex: String) {
        guard AppSettings.isHexColor(hex), let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: 1)
    }
    init(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) {
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: a)
    }
    /// "#RRGGBB" for this colour.
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
    /// This colour moved `amount` of the way (0…1) towards another.
    func mixed(with other: Color, _ amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .black, b = NSColor(other).usingColorSpace(.sRGB) ?? .black
        return Color(nsColor: a.blended(withFraction: amount, of: b) ?? a)
    }
}

/// Every colour the window uses, for the light look (Glass) or the dark one (Midnight).
/// The size of everything, as a share of the size it was designed at (Settings › Appearance › Text size). Every
/// text size and every fixed width and height in the views is written `Z(13)`, `Z(300)`: the number it was
/// designed with, scaled. Words and the boxes that hold them grow together, so nothing is cut off; the Mac draws
/// the larger letters itself, so they stay sharp. PDFs are paper and never scale.
///
/// A view reads the scale when it is drawn, so when the scale changes the whole window is drawn again
/// (`RootView` gives its content a new identity).
enum TextScale {
    static var value: CGFloat = 1
    static let choices: [Double] = [0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5]
}

/// A size as designed, at the text size chosen in Settings.
func Z(_ designed: CGFloat) -> CGFloat { designed * TextScale.value }

struct Palette {
    var dark = false
    var accent = Color(hex: AppSettings.defaultAccent)!
    /// how solid the panels are, 0…1
    var opacity = AppSettings.defaultOpacity

    var text: Color { dark ? Color(232, 238, 249) : Color(20, 33, 58) }
    var muted: Color { dark ? Color(169, 184, 211) : Color(63, 79, 104) }
    var rule: Color { dark ? Color.white.opacity(0.12) : Color(20, 33, 58, 0.14) }
    var panel: Color { dark ? Color(16, 25, 46, min(1, opacity + 0.06)) : Color.white.opacity(opacity) }
    var panelEdge: Color { dark ? Color.white.opacity(0.10) : Color.white.opacity(0.75) }
    /// the menu on the left: a little clearer than a card in the light look, a little darker in the dark one
    var menu: Color { dark ? Color(10, 17, 34, min(1, opacity + 0.04)) : Color.white.opacity(max(0, opacity - 0.10)) }
    /// a card inside a panel (a resource on Choose a resource)
    var tile: Color { dark ? Color.white.opacity(0.07) : Color.white.opacity(0.78) }
    var field: Color { dark ? Color.white.opacity(0.08) : Color.white.opacity(0.78) }
    var fieldEdge: Color { dark ? Color.white.opacity(0.16) : Color(20, 33, 58, 0.18) }
    var hover: Color { dark ? Color.white.opacity(0.07) : Color(20, 33, 58, 0.06) }
    var positive: Color { dark ? Color(111, 221, 166) : Color(15, 107, 69) }
    var negative: Color { dark ? Color(255, 155, 155) : Color(165, 34, 34) }
    var selection: Color { accent.opacity(dark ? 0.30 : 0.16) }
    var onSelection: Color { dark ? accent.mixed(with: .white, 0.70) : accent.mixed(with: .black, 0.18) }
    /// words and symbols drawn in the accent on a panel (links, a card's symbol)
    var accentText: Color { dark ? accent.mixed(with: .white, 0.45) : accent.mixed(with: .black, 0.12) }
    /// the income bars of a chart: the accent, lifted a little in the dark look so it stands off the panel
    var chartMain: Color { dark ? accent.mixed(with: .white, 0.28) : accent }
    var chartSecond: Color { dark ? Color(120, 136, 168) : Color(143, 163, 191) }
    /// what darkens the picture in the dark look
    var shade: Color { Color(7, 13, 28, 0.74) }
    /// behind everything when there is no picture
    var ground: Color { dark ? Color(10, 17, 32) : Color(201, 218, 238) }
    /// a sheet's ground (a sheet is its own small window, so it can't show the picture)
    var sheet: Color { dark ? Color(18, 27, 48) : Color(244, 247, 252) }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette() }
private struct WindowSizeKey: EnvironmentKey { static let defaultValue = CGSize(width: 1280, height: 860) }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
    /// the size of the main window's content: the picture is laid out against it
    var windowSize: CGSize {
        get { self[WindowSizeKey.self] }
        set { self[WindowSizeKey.self] = newValue }
    }
}

enum WindowSpace { static let name = "mbm.window" }

/// The picture behind the window and its blurred copy, and the colour used when there is no picture.
@MainActor
final class Look: ObservableObject {
    @Published private(set) var wallpaper: NSImage?
    @Published private(set) var blurred: NSImage?
    @Published var groundColor: Color?
    private var shownPath: String?

    /// Shows the picture at `url` (nil = no picture). Reading and blurring happen once per picture.
    func show(_ url: URL?) {
        let path = url?.path
        guard path != shownPath else { return }
        shownPath = path
        guard let url, let image = NSImage(contentsOf: url), image.isValid, image.size.width > 0 else {
            wallpaper = nil; blurred = nil
            return
        }
        wallpaper = image
        blurred = Look.blur(image)
    }

    static func blur(_ image: NSImage) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // blurred small and stretched back: the same frost for far less work
        let scale = min(1, 640.0 / CGFloat(max(cg.width, 1)))
        let small = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = small.extent
        let frosted = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 11)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35])
            .cropped(to: extent)
        guard let out = CIContext().createCGImage(frosted, from: extent) else { return nil }
        return NSImage(cgImage: out, size: NSSize(width: extent.width, height: extent.height))
    }
}

/// The picture (or its blurred copy), filling `size` the way the window shows it, darkened in the dark look.
struct Backdrop: View {
    @EnvironmentObject private var look: Look
    @Environment(\.palette) private var p
    let size: CGSize
    var blurred = false
    var body: some View {
        ZStack {
            look.groundColor ?? p.ground
            if let image = blurred ? look.blurred : look.wallpaper {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height).clipped()
                if p.dark { p.shade }
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// A frosted panel: the blurred picture exactly where the panel is, a wash of the panel colour, a hairline edge.
struct Glass: ViewModifier {
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    var radius: CGFloat = 18
    var menu = false
    var shadow = true
    /// for a panel that lies over a page (the assistant): more of the panel colour, so the words stay easy to read
    var solid = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named(WindowSpace.name))
                    Backdrop(size: windowSize, blurred: true)
                        .offset(x: -frame.minX, y: -frame.minY)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        .clipped()
                        .overlay(menu ? p.menu : p.panel)
                        .overlay(solid ? p.sheet.opacity(0.62) : Color.clear)
                }
                .clipShape(shape)
                .shadow(color: .black.opacity(shadow ? (p.dark ? 0.30 : 0.12) : 0), radius: 15, y: 8)
                // The frost is a whole-window picture cut down to the panel. Cutting it down only changes what is
                // DRAWN: without this line the unseen rest of each panel's picture lay over the panels before it
                // and swallowed every click meant for them (Settings and the Dashboard were dead, December 2026).
                .allowsHitTesting(false)
            }
            .overlay(shape.strokeBorder(p.panelEdge, lineWidth: 1).allowsHitTesting(false))
    }
}

extension View {
    func glass(radius: CGFloat = 18, menu: Bool = false, shadow: Bool = true, solid: Bool = false) -> some View {
        modifier(Glass(radius: radius, menu: menu, shadow: shadow, solid: solid))
    }
    /// A card: padding and the frosted panel.
    func card(padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .topLeading).glass()
    }
    /// The box round a text field.
    func fieldBox() -> some View { modifier(FieldBox()) }
}

private struct FieldBox: ViewModifier {
    @Environment(\.palette) private var p
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
    }
}

/// The three kinds of button: the main one of a place (filled with the accent), an ordinary one, and one that
/// removes something (red words).
struct AppButtonStyle: ButtonStyle {
    enum Kind { case primary, plain, danger }
    var kind: Kind = .plain
    var compact = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, kind: kind, compact: compact) }

    private struct Face: View {
        @Environment(\.palette) private var p
        @Environment(\.isEnabled) private var enabled
        let configuration: Configuration
        let kind: Kind
        let compact: Bool
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(.system(size: Z(13), weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, compact ? 10 : 12).padding(.vertical, compact ? 5 : 7)
                .foregroundStyle(kind == .primary ? Color.white : (kind == .danger ? p.negative : p.text))
                .background(kind == .primary ? AnyShapeStyle(p.accent) : AnyShapeStyle(p.field), in: shape)
                .overlay(shape.strokeBorder(kind == .primary ? Color.clear : (kind == .danger ? p.negative.opacity(0.35) : p.fieldEdge)))
                .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
                .contentShape(shape)
        }
    }
}

extension ButtonStyle where Self == AppButtonStyle {
    static var app: AppButtonStyle { AppButtonStyle() }
    static var appPrimary: AppButtonStyle { AppButtonStyle(kind: .primary) }
    static var appDanger: AppButtonStyle { AppButtonStyle(kind: .danger) }
    static var appCompact: AppButtonStyle { AppButtonStyle(compact: true) }
}

/// A small button that is only a symbol (edit, delete, …), with the words it stands for as its help and its name.
struct IconButton: View {
    @Environment(\.palette) private var p
    let symbol: String
    let label: String
    var danger = false
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: Z(13), weight: .medium))
                .frame(width: Z(28), height: Z(28))
                .foregroundStyle(danger ? p.negative : p.muted)
                .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The coloured square with a resource's two letters.
struct ResourceBadge: View {
    let resource: Resource
    var side: CGFloat = 30
    var body: some View {
        RoundedRectangle(cornerRadius: Z(side) * 0.27, style: .continuous)
            .fill(ResourceBadge.color(for: resource.type))
            .frame(width: Z(side), height: Z(side))
            .overlay(Text(resource.initials).font(.system(size: Z(side) * 0.4, weight: .bold)).foregroundStyle(.white))
            .accessibilityHidden(true)
    }
    static func color(for type: ResourceType) -> Color {
        switch type {
        case .business: return Color(29, 95, 207)
        case .project: return Color(106, 62, 161)
        case .personal: return Color(27, 116, 73)
        }
    }
}

/// The small heading over a group ("WORKSPACE", "BUSINESSES").
struct GroupLabel: View {
    @Environment(\.palette) private var p
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: Z(11), weight: .semibold)).tracking(0.6).foregroundStyle(p.muted)
    }
}

/// The top of a page: its name, a line under it, and the page's own buttons on the right.
struct PageHeader<Trailing: View>: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let title: String
    var subtitle: String = ""
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: Z(22), weight: .bold)).lineLimit(1)
                if !subtitle.isEmpty { Text(subtitle).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1) }
            }
            Spacer(minLength: 12)
            // the buttons keep their words; in a narrow window it is the line under the title that is cut short
            HStack(spacing: 10) {
                if session.active != nil { SearchButton() }
                trailing
                // always the last thing at the top right, beside a page's own buttons
                HelpButton()
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
        // with the menu closed the window's three buttons sit over the page: leave them room
        .padding(.leading, model.prefs.menuOpen ? 6 : 78)
        .padding(.trailing, 24).padding(.top, 14).padding(.bottom, 12)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String = "") { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

/// The Help button at the top right of every page: how to use that page, and only that page (Matt, December 26,
/// 2026: the app does a lot, and help for one page at a time keeps it from being overwhelming).
struct HelpButton: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var hovering = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let name = session.page.label(for: session.active?.type ?? .business)
        Button { session.sheet = .help(session.page) } label: {
            Image(systemName: "questionmark").font(.system(size: Z(13), weight: .bold))
                .foregroundStyle(hovering ? p.accentText : p.muted)
                .frame(width: Z(31), height: Z(31))
                .background(p.field, in: shape)
                .overlay(shape.strokeBorder(p.fieldEdge))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("How to use \(name)")
        .accessibilityLabel("Help for \(name)")
    }
}

/// One page's help, in a sheet over the window.
struct HelpSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let page: Page
    var body: some View {
        let topic = PageHelp.topic(for: page, type: session.active?.type ?? .business)
        // (only the pictures that are really there: a build without its Help folder shows the words alone)
        let pictures = PageHelp.pictures(for: page).filter { HelpPictures.url($0.file) != nil }
        // with pictures the sheet is wider, so that what a picture shows can be read
        SheetBox(title: "How to use \(topic.title)", width: pictures.isEmpty ? 600 : 780) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(topic.blocks(with: pictures).enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .words(let words): MarkdownView(text: words, size: 13.5).frame(maxWidth: .infinity, alignment: .leading)
                        case .picture(let picture): HelpPictureView(picture: picture)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 14).padding(.bottom, 6)
            }
            .frame(height: min(Z(pictures.isEmpty ? 470 : 560), RootView.screen.height - 220))
            HStack {
                Text("This is the help for this page only. Every page has its own.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                Spacer()
                Button("Done") { session.sheet = nil }.buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .onExitCommand { session.sheet = nil }
    }
}

/// Where the help's pictures are: inside the app (Contents/Resources/Help/pictures, put there by BUILD_APP.sh),
/// or, for a development run of the bare program, the repository's own Help/pictures above it.
enum HelpPictures {
    static let folder: URL? = {
        var places: [URL] = []
        if let inside = Bundle.main.resourceURL { places.append(inside.appendingPathComponent("Help/pictures", isDirectory: true)) }
        var up = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<6 {
            guard let here = up else { break }
            places.append(here.appendingPathComponent("Help/pictures", isDirectory: true))
            up = here.path == "/" ? nil : here.deletingLastPathComponent()
        }
        return places.first { FileManager.default.fileExists(atPath: $0.path) }
    }()

    /// A picture's file, when it is there (a name with a folder in it is never looked for).
    static func url(_ file: String) -> URL? {
        guard let folder, !file.contains("/"), !file.hasPrefix(".") else { return nil }
        let at = folder.appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: at.path) ? at : nil
    }
}

/// One picture in a page's help: the picture at the width of the sheet (never larger than it was made), its
/// caption under it, and a click to open it at its full size.
struct HelpPictureView: View {
    @Environment(\.palette) private var p
    let picture: HelpPicture
    var body: some View {
        if let url = HelpPictures.url(picture.file), let image = NSImage(contentsOf: url) {
            // (a picture is made at two pixels a point)
            let natural = CGFloat(image.representations.first?.pixelsWide ?? Int(image.size.width * 2)) / 2
            VStack(alignment: .leading, spacing: 5) {
                Button { NSWorkspace.shared.open(url) } label: {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(maxWidth: Z(natural))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.rule))
                }
                .buttonStyle(.plain)
                .help("Click to open the picture at its full size")
                .accessibilityLabel(picture.caption)
                Text(picture.caption).font(.system(size: Z(12))).italic().foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        }
    }
}

/// The search box at the top of a page: it opens the ⌘K list.
struct SearchButton: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    var body: some View {
        // in a narrow window it is only the glass (⌘K is in its hint and in the Go menu), so a page's own buttons
        // keep their words now that the Help button stands beside them
        let small = windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010)
        Button { session.paletteOpen = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: Z(12), weight: .medium))
                if !small {
                    Text("Search")
                    Spacer(minLength: 8)
                }
                if !small { Text("⌘K").font(.system(size: Z(12), weight: .medium)) }
            }
            .foregroundStyle(p.muted)
            .padding(.horizontal, small ? 0 : 12).frame(width: small ? Z(35) : Z(200), height: Z(31))
            .background(p.field.opacity(0.9), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(p.rule))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Jump to a page (⌘K)")
    }
}

extension Money {
    /// "+$2,000.00" for money in, "−$89.00" for money out.
    static func signed(_ cents: Int) -> String { (cents > 0 ? "+" : "") + text(cents, cents: true) }
}

enum Money {
    /// 4825000 → "$48,250"; with cents: 185000 → "$1,850.00". A minus sign in front for money out.
    static func text(_ cents: Int, cents showCents: Bool = false) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.decimalSeparator = "."
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = showCents ? 2 : 0
        f.maximumFractionDigits = showCents ? 2 : 0
        let amount = Double(abs(cents)) / 100
        let body = f.string(from: NSNumber(value: showCents ? amount : amount.rounded())) ?? "0"
        return (cents < 0 ? "−$" : "$") + body
    }
}
