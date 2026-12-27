// Choose a resource: the first thing the window shows. The resources are grouped as Businesses, Projects and
// Personal. A card lights up under the mouse and a click opens it; a right-click offers Open, Open in a New Window
// and Delete. (Where the data lives is in Settings, not here: Matt, December 2026.)
import SwiftUI
import AppKit
import MyBusinessManagerCore

struct ChooseResourceView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer()
                Button { session.go(.settings) } label: { Label("Settings", systemImage: "slider.horizontal.3") }.buttonStyle(.app)
                Button { session.sheet = .addResource } label: { Label("Add Resource", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            .padding(.horizontal, 20).padding(.top, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 16) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: Z(68), height: Z(68)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Choose a resource").font(.system(size: Z(30), weight: .bold))
                            Text("Each business, project or personal workspace keeps its own notes, files and finances.")
                                .font(.system(size: Z(14))).foregroundStyle(p.muted)
                        }
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        if model.resources.allSatisfy({ $0.archivedAt != nil }) {
                            Text("You don't have any resources yet. Use Add Resource to make your first business, project or personal workspace.")
                                .foregroundStyle(p.muted)
                        }
                        ForEach(ResourceType.allCases) { type in
                            let items = model.resources(of: type)
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Image(systemName: type.symbol).font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                                    GroupLabel(type.plural)
                                }
                                if items.isEmpty {
                                    Text(type == .personal ? "No personal workspace yet." : "No \(type.plural.lowercased()) yet.").foregroundStyle(p.muted)
                                } else {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Z(250), maximum: Z(320)), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                                        ForEach(items) { ResourceCard(resource: $0) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glass()
                    NotShown()
                }
                .frame(maxWidth: Z(960))
                .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 30)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct ResourceCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.openWindow) private var openWindow
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var hovering = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button { session.open(resource) } label: {
            HStack(spacing: 12) {
                ResourceBadge(resource: resource, side: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(resource.name).font(.system(size: Z(15), weight: .bold)).lineLimit(1)
                    if model.missingFolders.contains(resource.id) {
                        Text("Its folder is not in the data folder").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.negative).lineLimit(1)
                    } else {
                        Text(resource.dirName).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.accentText)
                    .opacity(hovering ? 1 : 0)
            }
            .padding(14)
            .background(p.tile, in: shape)
            .background(shape.fill(p.accent.opacity(hovering ? (p.dark ? 0.35 : 0.16) : 0)))
            .overlay(shape.strokeBorder(hovering ? p.accent : p.panelEdge, lineWidth: hovering ? 2 : 1))
            .shadow(color: (hovering ? p.accent : Color.black).opacity(hovering ? 0.28 : 0.06), radius: hovering ? 10 : 5, y: hovering ? 4 : 2)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { over in withAnimation(.easeOut(duration: 0.12)) { hovering = over } }
        .contextMenu {
            Button("Open") { session.open(resource) }
            Button("Open in a New Window") { openWindow(id: MBMApp.windowID, value: resource.id) }
            Divider()
            Button("Delete…", role: .destructive) { session.sheet = .deleteResource(resource) }
        }
        .help("Click to open. Right-click for more.")
        .accessibilityLabel("Open \(resource.name)")
    }
}

/// The ground and edge of a sheet.
struct SheetBox<Content: View>: View {
    @Environment(\.palette) private var p
    let title: String
    var width: CGFloat = 440
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: Z(18), weight: .bold))
            content
        }
        .padding(22)
        .frame(width: Z(width))
        .background(p.sheet)
        .preferredColorScheme(p.dark ? .dark : .light)
        .background(SheetLook(dark: p.dark))
    }
}

/// Tells a sheet's own window which look it has. The Mac's own controls in a sheet (the menus for a folder or a
/// category) take their colours from the window, and on a dark Mac they drew white words on the app's light sheet.
private struct SheetLook: NSViewRepresentable {
    let dark: Bool
    func makeNSView(context: Context) -> NSView { Holder(dark: dark) }
    func updateNSView(_ view: NSView, context: Context) {
        (view as? Holder)?.dark = dark
        view.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }
    final class Holder: NSView {
        var dark: Bool
        init(dark: Bool) { self.dark = dark; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        }
    }
}

struct AddResourceSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State private var type: ResourceType = .business
    @State private var name = ""
    @State private var problem: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        SheetBox(title: "Add a new resource") {
            VStack(alignment: .leading, spacing: 5) {
                Text("Type").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                Picker("Type", selection: $type) {
                    ForEach([ResourceType.personal, .project, .business]) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Name").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                TextField(type.nameExample, text: $name).fieldBox().focused($nameFocused).onSubmit(create)
                Text("The name is also the name of its folder in your data folder.")
                    .font(.system(size: Z(12))).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let shown = cannot ?? problem {
                Label(shown, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Create", action: create).buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || cannot != nil)
            }
        }
        .onAppear { nameFocused = true }
    }

    /// Why the name being typed can't be used (another resource has it, …): said while typing.
    private var cannot: String? {
        name.trimmingCharacters(in: .whitespaces).isEmpty ? nil : model.nameProblem(name)
    }

    private func create() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, cannot == nil else { return }
        problem = session.addResource(name: name, type: type)
    }
}

/// Deleting a whole resource asks for its name to be typed.
struct DeleteResourceSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var typed = ""
    @FocusState private var focused: Bool
    private var matches: Bool { typed.trimmingCharacters(in: .whitespaces) == resource.name }

    var body: some View {
        SheetBox(title: "Delete \"\(resource.name)\"?") {
            Text("It is taken out of the list, and its folder — every note, document, picture and record of \"\(resource.name)\" — is moved to the Trash. Until you empty the Trash you can put the folder back.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Type the name to confirm: \(resource.name)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    .fixedSize(horizontal: false, vertical: true)
                TextField(resource.name, text: $typed).fieldBox().focused($focused).onSubmit { if matches { session.deleteResource(resource) } }
            }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button("Delete") { session.deleteResource(resource) }.buttonStyle(.appDanger).disabled(!matches)
            }
        }
        .onAppear { focused = true }
    }
}

/// Under the cards: what the list of resources holds that is not among them. An archived resource (only a data
/// folder that came from elsewhere has any) can be brought back; a line of the list the app can't read is said,
/// because its resource is otherwise simply missing, with its name still taken.
private struct NotShown: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        let archived = model.archived, unreadable = model.unreadableResources
        if !archived.isEmpty || unreadable > 0 {
            VStack(alignment: .leading, spacing: 10) {
                if !archived.isEmpty {
                    GroupLabel(archived.count == 1 ? "1 archived resource, not shown above" : "\(archived.count) archived resources, not shown above")
                    ForEach(archived) { resource in
                        HStack(spacing: 10) {
                            Image(systemName: resource.type.symbol).foregroundStyle(p.muted).frame(width: Z(20))
                            Text(resource.name).fontWeight(.semibold).lineLimit(1)
                            Text(resource.type.label).font(.system(size: Z(12))).foregroundStyle(p.muted)
                            Spacer(minLength: 8)
                            Button("Bring Back") { model.bringBack(resource) }.buttonStyle(.appCompact)
                                .help("Show \(resource.name) with the other resources again. Nothing it holds is changed.")
                        }
                    }
                }
                if unreadable > 0 {
                    Label(unreadable == 1
                          ? "One line of resources.json in your data folder can't be read, so its resource is not shown. The line and its folder are left exactly as they are."
                          : "\(unreadable) lines of resources.json in your data folder can't be read, so their resources are not shown. The lines and their folders are left exactly as they are.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass()
        }
    }
}

