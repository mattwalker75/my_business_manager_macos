// Contacts, Products / Services, Bookmarks, and Logins & Secrets.
import SwiftUI
import AppKit
import QuickLook
import MyBusinessManagerCore

/// A small box to find things by what is typed.
struct FindBox: View {
    @Environment(\.palette) private var p
    @Binding var text: String
    var prompt = "Find"
    var width: CGFloat = 190
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: Z(11), weight: .medium)).foregroundStyle(p.muted)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty { IconButton(symbol: "xmark.circle.fill", label: "Clear what was typed") { text = "" } }
        }
        .padding(.horizontal, 9).frame(width: Z(width), height: Z(30))
        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
    }
    /// Every word typed is somewhere in the text.
    static func matches(_ typed: String, _ text: String) -> Bool {
        let words = typed.lowercased().split(separator: " ")
        return words.isEmpty || words.allSatisfy { text.lowercased().contains($0) }
    }
}

/// Opens a web or mail address in the Mac's own browser or mail app.
@MainActor
func openAddress(_ text: String?) {
    guard let address = Bookmarks.address(text), let url = URL(string: address) else { return }
    NSWorkspace.shared.open(url)
}

// MARK: Contacts

struct ContactsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @State private var all: [Contact] = []
    @State private var folders: [Folder] = []
    @State private var categories: [MyBusinessManagerCore.Category] = []
    @State private var folder: Int?
    @State private var category: Int?
    @State private var find = ""

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }
    private var shown: [Contact] {
        let family = folder.map { FolderTree.family(of: $0, in: folders) }
        return all.filter { c in
            (family == nil || (c.folderID.map { family!.contains($0) } ?? false)) && (category == nil || c.categoryID == category)
                && FindBox.matches(find, [c.name, c.businessName ?? "", c.phone ?? "", c.email ?? "", c.address ?? "", c.notes ?? ""].joined(separator: "\n"))
        }
    }

    var body: some View {
        let list = shown
        VStack(spacing: 0) {
            PageHeader(title: "Contacts", subtitle: "People and companies you deal with") {
                Button { exportCSV(list) } label: { Label("Export CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(list.isEmpty)
                Button { edit(nil) } label: { Label("New contact", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 14) {
                FolderPane(allLabel: "All contacts", allCount: all.count, folders: folders, counts: Dictionary(grouping: all.compactMap(\.folderID), by: { $0 }).mapValues(\.count), selection: $folder,
                           newFolder: { parent in folderSheet(nil, parent: parent) }, edit: { folderSheet($0, parent: $0.parentID) }, delete: deleteFolder,
                           takes: ("contact", resource.id), dropped: { ids, to in change { try $0.moveContacts(ids, to: to) } })
                    .frame(width: compact ? Z(220) : Z(250))
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        FindBox(text: $find, prompt: "Find a name, a phone, an email…", width: 260)
                        ChoiceMenu(choices: [(value: Int?.none, label: "Every category", depth: 0)] + categories.filter { $0.enabled || $0.id == category }.map { (value: Int?.some($0.id), label: $0.name, depth: 0) },
                                   selection: $category).frame(width: Z(180))
                        Spacer()
                        Text("\(list.count) shown").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                    .padding(.horizontal, 10).padding(.bottom, 8)
                    if all.isEmpty {
                        EmptyHint(symbol: Page.contacts.symbol, title: "No contacts yet", detail: "Use New contact to add the first one.")
                    } else if list.isEmpty {
                        EmptyHint(symbol: "magnifyingglass", title: "Nothing matches", detail: "No contact fits what is chosen above.")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(list) { c in
                                    ContactRow(contact: c, photo: files?.contactPhoto(c), category: categories.first { $0.id == c.categoryID }?.name, compact: compact,
                                               open: { edit(c) }, delete: { delete(c) })
                                        .draggable(DragTag.text("contact", resource: resource.id, id: c.id))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .glass()
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear { reload(); follow(session.errand) }
        .onChange(of: session.errand) { _, errand in follow(errand) }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
    }

    /// A link from the assistant or Search names one thing here ("focus|12"): show it.
    private func follow(_ errand: String?) {
        guard let errand, errand.hasPrefix("focus|"), let id = Int(errand.dropFirst(6)) else { return }
        session.errand = nil
        guard let contact = all.first(where: { $0.id == id }) else { return }
        // its folder is opened and the list narrowed to it
        folder = contact.folderID
        category = nil
        find = contact.name
    }

    private func reload() {
        guard let files else { return }
        do {
            all = try files.contacts()
            folders = try files.folders(.contacts)
            categories = try files.categories(.contacts)
            if let f = folder, !folders.contains(where: { $0.id == f }) { folder = nil }
        } catch { model.say("\(error)", isError: true) }
    }
    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files) } catch { model.say("\(error)", isError: true) }
        reload()
        model.saved(in: resource)
    }

    private func exportCSV(_ list: [Contact]) {
        guard let files else { return }
        if Files.save(files.contactsCSV(list), as: "contacts.csv") { model.say("The contacts shown were saved") }
    }

    private func edit(_ contact: Contact?) {
        guard let files else { return }
        var start = contact ?? Contact()
        if contact == nil { start.folderID = folder }
        session.sheet = .panel(Panel(ContactSheet(contact: start, isNew: contact == nil, photo: contact.flatMap { files.contactPhoto($0) }, folders: folders,
                                                  categories: categories.filter { $0.enabled || $0.id == contact?.categoryID }) { changed, newPhoto, removePhoto in
            do {
                if contact != nil, !Confirm.ask("Save changes?", message: "Save the changes to \(changed.name.trimmingCharacters(in: .whitespaces))?") { return "" }
                try files.saveContact(changed, photo: newPhoto, removePhoto: removePhoto)
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        } delete: { if let contact { delete(contact) } }))
    }

    private func delete(_ c: Contact) {
        guard Confirm.ask("Delete contact?", message: "\"\(c.name)\" is removed. Its photo is moved to the Trash.", button: "Delete", danger: true) else { return }
        session.sheet = nil
        change { try $0.deleteContact(id: c.id) }
    }

    private func folderSheet(_ f: Folder?, parent: Int?) {
        guard let files else { return }
        session.sheet = .panel(Panel(FolderSheet(heading: f == nil ? "New folder" : "Folder", folder: f) { name, notes in
            do {
                if let f {
                    guard Confirm.ask("Save changes?", message: "Save changes to folder \"\(name.trimmingCharacters(in: .whitespaces))\"?") else { return "" }
                    try files.updateFolder(.contacts, id: f.id, name: name, notes: notes)
                } else { folder = try files.createFolder(.contacts, name: name, parent: parent, notes: notes).id }
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func deleteFolder(_ f: Folder) {
        guard Confirm.ask("Delete folder?", message: "Delete folder \"\(f.name)\"? It must be empty: no folders or contacts in it.", button: "Delete", danger: true) else { return }
        change { try $0.deleteFolder(.contacts, id: f.id, holdsThings: all.contains { $0.folderID == f.id }) }
    }
}

/// A round picture of a contact, or its two letters.
struct ContactFace: View {
    @Environment(\.palette) private var p
    let contact: Contact
    let photo: URL?
    var side: CGFloat = 34
    var body: some View {
        ZStack {
            Circle().fill(p.accent.opacity(p.dark ? 0.35 : 0.16))
            if let photo, let image = NSImage(contentsOf: photo) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Text(contact.initials).font(.system(size: Z(side) * 0.36, weight: .bold)).foregroundStyle(p.accentText)
            }
        }
        .frame(width: Z(side), height: Z(side)).clipShape(Circle())
    }
}

private struct ContactRow: View {
    @Environment(\.palette) private var p
    let contact: Contact
    let photo: URL?
    let category: String?
    let compact: Bool
    let open: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 10) {
            ContactFace(contact: contact, photo: photo)
            VStack(alignment: .leading, spacing: 1) {
                Text(contact.name).fontWeight(.semibold).lineLimit(1)
                Text([contact.businessName ?? "", compact ? (contact.phone ?? "") : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let category { Chip(text: category).frame(width: Z(124), alignment: .leading) } else { Text("").frame(width: Z(124)) }
            if !compact { Text(contact.phone ?? "").monospacedDigit().lineLimit(1).frame(width: Z(124), alignment: .leading) }
            Text(contact.email ?? "").foregroundStyle(p.accentText).lineLimit(1).truncationMode(.middle).frame(width: compact ? Z(150) : Z(210), alignment: .leading)
            HStack(spacing: 2) {
                if let email = contact.email { IconButton(symbol: "envelope", label: "Write to \(contact.name)") { openAddress("mailto:\(email)") } }
                IconButton(symbol: "pencil", label: "Edit \(contact.name)", action: open)
                IconButton(symbol: "trash", label: "Delete \(contact.name)", danger: true, action: delete)
            }
            .frame(width: Z(92), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .contextMenu {
            Button("Open…", action: open)
            if let phone = contact.phone { Button("Copy the Phone Number") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(phone, forType: .string) } }
            if let email = contact.email { Button("Copy the Email Address") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(email, forType: .string) } }
            Divider()
            Button("Delete…", role: .destructive, action: delete)
        }
    }
}

struct ContactSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State var contact: Contact
    let isNew: Bool
    let photo: URL?
    let folders: [Folder]
    let categories: [MyBusinessManagerCore.Category]
    /// the contact, a new photo to give it, whether its photo is taken away → what went wrong ("" = stay)
    let save: (Contact, URL?, Bool) -> String?
    let delete: () -> Void
    @State private var newPhoto: URL?
    @State private var removePhoto = false
    @State private var problem: String?
    @FocusState private var focused: Bool

    private func text(_ path: WritableKeyPath<Contact, String?>) -> Binding<String> {
        Binding(get: { contact[keyPath: path] ?? "" }, set: { contact[keyPath: path] = $0 })
    }

    var body: some View {
        SheetBox(title: isNew ? "New contact" : contact.name, width: 600) {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 6) {
                    ContactFace(contact: contact, photo: removePhoto ? nil : (newPhoto ?? photo), side: 76)
                    Button("Photo…") { if let picked = Files.choose(pictures: true, many: false).first { newPhoto = picked; removePhoto = false } }.buttonStyle(.appCompact)
                    if (photo != nil || newPhoto != nil), !removePhoto { Button("Remove") { newPhoto = nil; removePhoto = true }.buttonStyle(.appCompact) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Labeled("Name") { TextField("Name", text: $contact.name).fieldBox().focused($focused) }
                    Labeled("Business (optional)") { TextField("", text: text(\.businessName)).fieldBox() }
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Category") { ChoiceMenu(choices: [(value: Int?.none, label: "No category", depth: 0)] + categories.map { (value: Int?.some($0.id), label: $0.name, depth: 0) }, selection: $contact.categoryID) }
                Labeled("Folder") { FolderPicker(folders: folders, selection: $contact.folderID) }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Phone") { TextField("", text: text(\.phone)).fieldBox() }
                Labeled("Email") { TextField("", text: text(\.email)).fieldBox() }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Website") { TextField("", text: text(\.websiteURL)).fieldBox() }
                Labeled("Social media") { TextField("", text: text(\.socialURL)).fieldBox() }
            }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Address") { NotesBox(text: text(\.address), height: 50) }
                Labeled("Notes") { NotesBox(text: text(\.notes), height: 50) }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if !isNew {
                    Button { delete() } label: { Label("Delete…", systemImage: "trash") }.buttonStyle(.appDanger)
                    if contact.websiteURL?.isEmpty == false { Button("Open Website") { openAddress(contact.websiteURL) }.buttonStyle(.app) }
                }
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    problem = save(contact, newPhoto, removePhoto)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).disabled(contact.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { focused = isNew }
    }
}

// MARK: Products / Services

struct CatalogPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @State private var all: [CatalogItem] = []
    @State private var fileCounts: [Int: Int] = [:]
    @State private var kind: String?
    @State private var status: String?
    @State private var find = ""

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }
    private var shown: [CatalogItem] {
        all.filter { (kind == nil || $0.kind == kind) && (status == nil || $0.status == status) && FindBox.matches(find, [$0.name, $0.sku ?? "", $0.description ?? "", $0.notes ?? ""].joined(separator: "\n")) }
    }

    var body: some View {
        let list = shown
        VStack(spacing: 0) {
            PageHeader(title: "Products / Services", subtitle: "What you sell, and for how much") {
                Button { exportCSV(list) } label: { Label("Export CSV", systemImage: "arrow.down.to.line") }.buttonStyle(.app).disabled(list.isEmpty)
                Button { edit(nil) } label: { Label("New item", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Switcher(choices: [(String?.none, "All"), (String?.some("product"), "Products"), (String?.some("service"), "Services")], choice: $kind)
                    ChoiceMenu(choices: [(value: String?.none, label: "Every state", depth: 0)] + CatalogItem.statuses.map { (value: String?.some($0), label: $0.prefix(1).uppercased() + $0.dropFirst(), depth: 0) },
                               selection: $status).frame(width: Z(160))
                    FindBox(text: $find, prompt: "Find a name or a SKU…", width: 230)
                    Spacer()
                    Text("\(list.count) shown").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                .padding(.horizontal, 10).padding(.bottom, 10)
                HStack(spacing: 10) {
                    Text("KIND").frame(width: Z(76), alignment: .leading)
                    Text("NAME").frame(maxWidth: .infinity, alignment: .leading)
                    Text("SKU").frame(width: Z(96), alignment: .leading)
                    Text("PRICE").frame(width: Z(100), alignment: .trailing)
                    Text("STATE").frame(width: Z(104), alignment: .leading)
                    Text("").frame(width: Z(96))
                }
                .font(.system(size: Z(11), weight: .semibold)).tracking(0.5).foregroundStyle(p.muted).padding(.horizontal, 10).padding(.vertical, 6)
                if all.isEmpty {
                    EmptyHint(symbol: Page.productsServices.symbol, title: "Nothing in the catalog yet", detail: "Use New item to add the first product or service.")
                } else if list.isEmpty {
                    EmptyHint(symbol: "magnifyingglass", title: "Nothing matches", detail: "No item fits what is chosen above.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { item in
                                CatalogRow(item: item, files: fileCounts[item.id] ?? 0, open: { edit(item) }, showFiles: { filesSheet(item) }, delete: { delete(item) })
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .glass()
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear { reload() }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
    }

    private func reload() {
        guard let files else { return }
        do {
            all = try files.catalog()
            fileCounts = files.catalogFileCounts(all.map(\.id))
        } catch { model.say("\(error)", isError: true) }
    }
    private func changed() { reload(); model.saved(in: resource) }

    private func exportCSV(_ list: [CatalogItem]) {
        guard let files else { return }
        if Files.save(files.catalogCSV(list), as: "products-services.csv") { model.say("The items shown were saved") }
    }

    private func edit(_ item: CatalogItem?) {
        guard let files else { return }
        session.sheet = .panel(Panel(CatalogSheet(item: item ?? CatalogItem(kind: kind ?? "product"), isNew: item == nil) { changedItem, price in
            var toSave = changedItem
            if price.trimmingCharacters(in: .whitespaces).isEmpty { toSave.priceCents = nil } else {
                guard let cents = Cents.parse(price), cents >= 0 else { return "Type the price as a number, like 45 or 1,234.56, or leave it empty." }
                toSave.priceCents = cents
            }
            do {
                if item != nil, !Confirm.ask("Save changes?", message: "Save the changes to \(toSave.name.trimmingCharacters(in: .whitespaces))?") { return "" }
                try files.saveCatalogItem(toSave)
                changed()
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func filesSheet(_ item: CatalogItem) {
        guard let files else { return }
        session.sheet = .panel(Panel(ReceiptsSheet(heading: "Files", detail: item.name, list: { files.catalogFiles(item.id) },
                                                   add: { urls in for u in urls { try files.addCatalogFile(item.id, from: u) } }, remove: { try files.deleteReceipt($0) }, changed: changed)))
    }

    private func delete(_ item: CatalogItem) {
        guard let files else { return }
        guard Confirm.ask("Delete this item?", message: "\"\(item.name)\" is removed from the catalog. Its files are moved to the Trash.", button: "Delete", danger: true) else { return }
        do { try files.deleteCatalogItem(id: item.id) } catch { model.say("\(error)", isError: true) }
        changed()
    }
}

private struct CatalogRow: View {
    @Environment(\.palette) private var p
    let item: CatalogItem
    let files: Int
    let open: () -> Void
    let showFiles: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    var body: some View {
        let service = item.kind == "service"
        HStack(spacing: 10) {
            Chip(text: service ? "Service" : "Product", fill: service ? (p.dark ? Color(110, 170, 255, 0.20) : Color(222, 234, 255)) : nil, ink: service ? (p.dark ? Color(185, 214, 255) : Color(11, 74, 174)) : nil)
                .frame(width: Z(76), alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).fontWeight(.semibold).lineLimit(1)
                if let d = item.description, !d.isEmpty { Text(Invoice.oneLine(d)).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.sku ?? "—").frame(width: Z(96), alignment: .leading).lineLimit(1)
            Text(item.priceCents.map { Money.text($0, cents: true) } ?? "—").fontWeight(.semibold).monospacedDigit().frame(width: Z(100), alignment: .trailing)
            StateChip(status: item.status).frame(width: Z(104), alignment: .leading).opacity(item.status == "active" ? 1 : 0.9)
            HStack(spacing: 2) {
                Button(action: showFiles) {
                    HStack(spacing: 2) {
                        Image(systemName: "paperclip").font(.system(size: Z(13), weight: .medium))
                        if files > 0 { Text("\(files)").font(.system(size: Z(12))) }
                    }
                    .foregroundStyle(p.muted).opacity(files > 0 ? 1 : 0.55).frame(minWidth: Z(30), minHeight: Z(28)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(files > 0 ? "Files (\(files))" : "Add a file").accessibilityLabel("Files of \(item.name)")
                IconButton(symbol: "pencil", label: "Edit \(item.name)", action: open)
                IconButton(symbol: "trash", label: "Delete \(item.name)", danger: true, action: delete)
            }
            .frame(width: Z(96), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: open)
        .contextMenu {
            Button("Edit…", action: open)
            Button("Files…", action: showFiles)
            if item.productURL?.isEmpty == false { Button("Open Its Web Page") { openAddress(item.productURL) } }
            Divider()
            Button("Delete…", role: .destructive, action: delete)
        }
    }
}

struct CatalogSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @State var item: CatalogItem
    let isNew: Bool
    /// the item, and its price as typed → what went wrong ("" = stay)
    let save: (CatalogItem, String) -> String?
    @State private var price = ""
    @State private var created = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    private func text(_ path: WritableKeyPath<CatalogItem, String?>) -> Binding<String> {
        Binding(get: { item[keyPath: path] ?? "" }, set: { item[keyPath: path] = $0 })
    }

    var body: some View {
        SheetBox(title: isNew ? "New item" : item.name, width: 560) {
            HStack(alignment: .top, spacing: 12) {
                Labeled("Kind") { Switcher(choices: [("product", "Product"), ("service", "Service")], choice: $item.kind) }
                Labeled("State") { ChoiceMenu(choices: CatalogItem.statuses.map { (value: $0, label: $0.prefix(1).uppercased() + $0.dropFirst(), depth: 0) }, selection: $item.status) }.frame(width: Z(170))
                Spacer(minLength: 0)
            }
            Labeled("Name") { TextField("Name", text: $item.name).fieldBox().focused($focused) }
            HStack(alignment: .top, spacing: 12) {
                Labeled("SKU or code (optional)") { TextField("", text: text(\.sku)).fieldBox() }
                Labeled("Price ($, optional)") { TextField("0.00", text: $price).fieldBox().multilineTextAlignment(.trailing) }.frame(width: Z(140))
                Labeled("Offered since") { DayField(day: $created, optional: true) }
            }
            Labeled("Its web page (optional)") { TextField("example.com/product", text: text(\.productURL)).fieldBox() }
            Labeled("Description") { NotesBox(text: text(\.description), height: 56) }
            Labeled("Notes (for yourself)") { NotesBox(text: text(\.notes), height: 44) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    var out = item
                    out.createdDate = created.isEmpty ? nil : created
                    problem = save(out, price)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            price = item.priceCents.map { Cents.plain($0) } ?? ""
            created = item.createdDate ?? (isNew ? Clock.today() : "")
            focused = isNew
        }
    }
}

// MARK: Bookmarks

struct BookmarksPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @State private var tree: [BookmarkNode] = []
    /// the folders that are folded shut
    @State private var shut: Set<Int> = []
    @State private var find = ""

    private var files: ResourceStore? { model.files(of: resource) }

    /// The rows to draw: the whole tree with folders open or shut, or a flat list of what matches the Find box.
    private var rows: [(node: BookmarkNode, depth: Int, first: Bool, last: Bool)] {
        if !find.trimmingCharacters(in: .whitespaces).isEmpty {
            return Bookmarks.flat(tree).filter { !$0.isFolder && FindBox.matches(find, [$0.title, $0.url ?? "", $0.notes ?? ""].joined(separator: "\n")) }.map { (node: $0, depth: 0, first: true, last: true) }
        }
        var out: [(node: BookmarkNode, depth: Int, first: Bool, last: Bool)] = []
        func add(_ nodes: [BookmarkNode], _ depth: Int) {
            for (i, n) in nodes.enumerated() {
                out.append((node: n, depth: depth, first: i == 0, last: i == nodes.count - 1))
                if n.isFolder, !shut.contains(n.id) { add(n.children, depth + 1) }
            }
        }
        add(tree, 0)
        return out
    }

    var body: some View {
        let list = rows
        let count = Bookmarks.flat(tree).filter { !$0.isFolder }.count
        VStack(spacing: 0) {
            PageHeader(title: "Bookmarks", subtitle: "Web pages you come back to") {
                Button { edit(nil, folder: true, parent: nil) } label: { Label("New folder", systemImage: "folder.badge.plus") }.buttonStyle(.app)
                Button { edit(nil, folder: false, parent: nil) } label: { Label("New bookmark", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    FindBox(text: $find, prompt: "Find a title or an address…", width: 280)
                    Spacer()
                    Text("\(count) bookmark\(count == 1 ? "" : "s")").font(.system(size: Z(12))).foregroundStyle(p.muted)
                }
                .padding(.horizontal, 10).padding(.bottom, 8)
                if tree.isEmpty {
                    EmptyHint(symbol: Page.bookmarks.symbol, title: "No bookmarks yet", detail: "Use New bookmark to keep a web page here, and New folder to sort them.")
                } else if list.isEmpty {
                    EmptyHint(symbol: "magnifyingglass", title: "Nothing matches", detail: "No bookmark has \"\(find)\" in it.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list, id: \.node.id) { row in
                                BookmarkRow(node: row.node, depth: row.depth, shut: shut.contains(row.node.id), canUp: !row.first, canDown: !row.last, searching: !find.isEmpty,
                                            toggle: { if shut.contains(row.node.id) { shut.remove(row.node.id) } else { shut.insert(row.node.id) } },
                                            open: { openAddress(row.node.url) }, addInside: { edit(nil, folder: false, parent: row.node.id) },
                                            move: { step in change { try $0.moveBookmark(id: row.node.id, by: step) } },
                                            edit: { edit(row.node, folder: row.node.isFolder, parent: row.node.parentID) }, delete: { delete(row.node) })
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .glass()
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear { reload() }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
    }

    private func reload() {
        guard let files else { return }
        do { tree = try files.bookmarks() } catch { model.say("\(error)", isError: true) }
    }
    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files) } catch { model.say("\(error)", isError: true) }
        reload()
        model.saved(in: resource)
    }

    private func edit(_ node: BookmarkNode?, folder: Bool, parent: Int?) {
        guard let files else { return }
        // a folder can't be put into itself or into a folder inside it
        let own = node.map { Set([$0.id] + Bookmarks.flat($0.children).map(\.id)) } ?? []
        let places = Bookmarks.folders(tree).filter { !own.contains($0.node.id) }
        session.sheet = .panel(Panel(BookmarkSheet(node: node, isFolder: folder, parent: parent, places: places) { title, url, notes, to in
            do {
                if let node {
                    guard Confirm.ask("Save changes?", message: "Save changes to \"\(title.trimmingCharacters(in: .whitespaces))\"?") else { return "" }
                    try files.updateBookmark(id: node.id, title: title, url: url, notes: notes, parent: .some(to))
                } else {
                    try files.addBookmark(parent: to, isFolder: folder, title: title, url: url, notes: notes)
                    if let to { shut.remove(to) }
                }
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func delete(_ node: BookmarkNode) {
        if node.isFolder, !node.children.isEmpty {
            session.sheet = .ask(Ask(title: "Delete the folder and everything in it?", message: "\"\(node.title)\" and every bookmark and folder inside it are deleted. The History page keeps how the bookmarks were before, to restore.", button: "Delete", danger: true, mustType: "delete") { _ in
                change { try $0.deleteBookmark(id: node.id) }
                return nil
            })
            return
        }
        guard Confirm.ask(node.isFolder ? "Delete folder?" : "Delete bookmark?", message: "Delete \"\(node.title)\"?", button: "Delete", danger: true) else { return }
        change { try $0.deleteBookmark(id: node.id) }
    }
}

private struct BookmarkRow: View {
    @Environment(\.palette) private var p
    let node: BookmarkNode
    let depth: Int
    let shut: Bool
    let canUp: Bool
    let canDown: Bool
    let searching: Bool
    let toggle: () -> Void
    let open: () -> Void
    let addInside: () -> Void
    let move: (Int) -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 8) {
            if node.isFolder {
                Button(action: toggle) {
                    HStack(spacing: 8) {
                        Image(systemName: shut ? "chevron.right" : "chevron.down").font(.system(size: Z(10), weight: .bold)).foregroundStyle(p.muted).frame(width: Z(12))
                        Image(systemName: shut ? "folder" : "folder.fill").foregroundStyle(p.accentText).frame(width: Z(20))
                        Text(node.title).fontWeight(.semibold).lineLimit(1)
                        Text("\(node.entryCount)").font(.system(size: Z(12))).foregroundStyle(p.muted)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(node.title), folder, \(shut ? "shut" : "open")")
            } else {
                Button(action: open) {
                    HStack(spacing: 8) {
                        Color.clear.frame(width: Z(12), height: 1)
                        Image(systemName: "globe").foregroundStyle(p.muted).frame(width: Z(20))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(node.title).lineLimit(1).foregroundStyle(p.text)
                            Text([Bookmarks.host(node.url), node.notes ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Open \(node.url ?? "") in the browser")
            }
            HStack(spacing: 2) {
                if node.isFolder { IconButton(symbol: "plus", label: "New bookmark in \(node.title)", action: addInside) }
                if !searching {
                    IconButton(symbol: "arrow.up", label: "Move \(node.title) up") { move(-1) }.disabled(!canUp).opacity(canUp ? 1 : 0.3)
                    IconButton(symbol: "arrow.down", label: "Move \(node.title) down") { move(1) }.disabled(!canDown).opacity(canDown ? 1 : 0.3)
                }
                IconButton(symbol: "pencil", label: "Edit \(node.title)", action: edit)
                IconButton(symbol: "trash", label: "Delete \(node.title)", danger: true, action: delete)
            }
        }
        .padding(.leading, 10 + CGFloat(depth) * 22).padding(.trailing, 10).padding(.vertical, 6)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .onHover { hovering = $0 }
        .contextMenu {
            if !node.isFolder {
                Button("Open in the Browser", action: open)
                Button("Copy the Address") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(node.url ?? "", forType: .string) }
            } else { Button("New Bookmark Here…", action: addInside) }
            Button("Edit…", action: edit)
            Divider()
            Button("Delete…", role: .destructive, action: delete)
        }
    }
}

struct BookmarkSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let node: BookmarkNode?
    let isFolder: Bool
    let parent: Int?
    let places: [(node: BookmarkNode, depth: Int)]
    /// title, address, notes, the folder it is in → what went wrong ("" = stay)
    let save: (String, String, String, Int?) -> String?
    @State private var title = ""
    @State private var url = ""
    @State private var notes = ""
    @State private var place: Int?
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        SheetBox(title: node == nil ? (isFolder ? "New folder" : "New bookmark") : (isFolder ? "Folder" : "Bookmark"), width: 500) {
            Labeled(isFolder ? "Name" : "Title") { TextField("", text: $title).fieldBox().focused($focused) }
            if !isFolder { Labeled("Web address") { TextField("example.com", text: $url).fieldBox() } }
            Labeled("In") { ChoiceMenu(choices: [(value: Int?.none, label: "The top, in no folder", depth: 0)] + places.map { (value: Int?.some($0.node.id), label: $0.node.title, depth: $0.depth + 1) }, selection: $place) }
            Labeled("Notes (optional)") { NotesBox(text: $notes, height: 50) }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(node == nil ? "Add" : "Save") {
                    problem = save(title, url, notes, place)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || (!isFolder && url.trimmingCharacters(in: .whitespaces).isEmpty))
            }
        }
        .onAppear {
            title = node?.title ?? ""; url = node?.url ?? ""; notes = node?.notes ?? ""; place = parent
            focused = true
        }
    }
}

// MARK: Logins & Secrets

struct LoginsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    @Environment(\.windowSize) private var windowSize
    let resource: Resource
    @State private var all: [Login] = []
    @State private var folders: [Folder] = []
    @State private var folder: Int?
    @State private var find = ""

    private var files: ResourceStore? { model.files(of: resource) }
    private var compact: Bool { windowSize.width - Z(model.prefs.menuOpen ? 264 : 18) < Z(1010) }
    /// Found by what it is for and its address, never by the secret itself.
    private var shown: [Login] {
        let family = folder.map { FolderTree.family(of: $0, in: folders) }
        return all.filter { l in (family == nil || (l.folderID.map { family!.contains($0) } ?? false)) && FindBox.matches(find, l.description + "\n" + (l.url ?? "")) }
    }

    var body: some View {
        let list = shown
        VStack(spacing: 0) {
            PageHeader(title: "Logins & Secrets", subtitle: "Kept as plain text in this resource's folder, readable only by your Mac account") {
                Button { edit(nil) } label: { Label("New login", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 14) {
                FolderPane(allLabel: "All logins", allCount: all.count, folders: folders, counts: Dictionary(grouping: all.compactMap(\.folderID), by: { $0 }).mapValues(\.count), selection: $folder,
                           newFolder: { parent in folderSheet(nil, parent: parent) }, edit: { folderSheet($0, parent: $0.parentID) }, delete: deleteFolder,
                           takes: ("login", resource.id), dropped: { ids, to in change { try $0.moveLogins(ids, to: to) } })
                    .frame(width: compact ? Z(220) : Z(250))
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        FindBox(text: $find, prompt: "Find by what it is for…", width: 260)
                        Spacer()
                        Text("\(list.count) shown").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    }
                    .padding(.horizontal, 10).padding(.bottom, 8)
                    if all.isEmpty {
                        EmptyHint(symbol: Page.logins.symbol, title: "No logins yet", detail: "Use New login to keep a sign-in, a PIN or recovery codes here.")
                    } else if list.isEmpty {
                        EmptyHint(symbol: "magnifyingglass", title: "Nothing matches", detail: "No login fits what is chosen.")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(list) { login in
                                    LoginRow(login: login, folderPath: folder == nil ? FolderTree.path(of: login.folderID, in: folders) : "", open: { edit(login) },
                                             copy: { copySecret(login) }, delete: { delete(login) })
                                        .draggable(DragTag.text("login", resource: resource.id, id: login.id))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .glass()
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear { reload() }
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
    }

    private func reload() {
        guard let files else { return }
        do {
            all = try files.logins()
            folders = try files.folders(.logins)
            if let f = folder, !folders.contains(where: { $0.id == f }) { folder = nil }
        } catch { model.say("\(error)", isError: true) }
    }
    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do { try work(files) } catch { model.say("\(error)", isError: true) }
        reload()
        model.saved(in: resource)
    }

    private func copySecret(_ login: Login) {
        SecretClipboard.copy(login.secret ?? "")
        model.say("The secret of \"\(login.title)\" was copied. It is taken off the clipboard again in \(Int(SecretClipboard.keptFor)) seconds.")
    }

    private func edit(_ login: Login?) {
        guard let files else { return }
        session.sheet = .panel(Panel(LoginSheet(login: login, folder: login?.folderID ?? folder, folders: folders) { description, url, secret, to in
            do {
                if login != nil, !Confirm.ask("Save changes?", message: "Save the changes to this login?") { return "" }
                try files.saveLogin(id: login?.id, description: description, url: url, secret: secret, folder: to)
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        } delete: { if let login { delete(login) } }))
    }

    private func delete(_ login: Login) {
        session.sheet = .ask(Ask(title: "Delete this login?", message: "\"\(login.title)\" and its secret are deleted for good. This can't be undone.", button: "Delete", danger: true, mustType: "delete") { _ in
            change { try $0.deleteLogin(id: login.id) }
            return nil
        })
    }

    private func folderSheet(_ f: Folder?, parent: Int?) {
        guard let files else { return }
        session.sheet = .panel(Panel(FolderSheet(heading: f == nil ? "New folder" : "Folder", folder: f) { name, notes in
            do {
                if let f {
                    guard Confirm.ask("Save folder?", message: "Save the changes to the folder \"\(name.trimmingCharacters(in: .whitespaces))\"?") else { return "" }
                    try files.updateFolder(.logins, id: f.id, name: name, notes: notes)
                } else { folder = try files.createFolder(.logins, name: name, parent: parent, notes: notes).id }
                reload()
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        }))
    }

    private func deleteFolder(_ f: Folder) {
        guard Confirm.ask("Delete folder?", message: "Delete folder \"\(f.name)\"? It must be empty: no folders or logins in it.", button: "Delete", danger: true) else { return }
        change { try $0.deleteFolder(.logins, id: f.id, holdsThings: all.contains { $0.folderID == f.id }) }
    }
}

private struct LoginRow: View {
    @Environment(\.palette) private var p
    let login: Login
    let folderPath: String
    let open: () -> Void
    let copy: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill").font(.system(size: Z(13))).foregroundStyle(p.accentText).frame(width: Z(30), height: Z(30))
                .background(p.accent.opacity(p.dark ? 0.30 : 0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(login.title).fontWeight(.semibold).lineLimit(1)
                Text([Bookmarks.host(login.url), folderPath].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: Z(12))).foregroundStyle(p.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(login.secret == nil ? "No secret" : "••••••••").font(.system(size: Z(12), design: .monospaced)).foregroundStyle(p.muted).frame(width: Z(90), alignment: .leading)
            Text(Says.day(login.updatedAt)).font(.system(size: Z(12))).foregroundStyle(p.muted).frame(width: Z(84), alignment: .leading)
            HStack(spacing: 2) {
                if login.url != nil { IconButton(symbol: "arrow.up.right.square", label: "Open its page in the browser") { openAddress(login.url) } }
                if login.secret != nil { IconButton(symbol: "doc.on.doc", label: "Copy the secret of \(login.title)", action: copy) }
                IconButton(symbol: "pencil", label: "Open \(login.title)", action: open)
                IconButton(symbol: "trash", label: "Delete \(login.title)", danger: true, action: delete)
            }
            .frame(width: Z(124), alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .top) { Rectangle().fill(p.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .contextMenu {
            Button("Open…", action: open)
            if login.secret != nil { Button("Copy the Secret", action: copy) }
            Divider()
            Button("Delete…", role: .destructive, action: delete)
        }
    }
}

/// A login read or written. The secret of one that is already kept stays covered until Show is pressed.
struct LoginSheet: View {
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let login: Login?
    let folder: Int?
    let folders: [Folder]
    /// what it is for, its address, the secret, the folder → what went wrong ("" = stay)
    let save: (String, String, String, Int?) -> String?
    let delete: () -> Void
    @State private var description = ""
    @State private var url = ""
    @State private var secret = ""
    @State private var place: Int?
    @State private var showing = false
    @State private var problem: String?

    var body: some View {
        SheetBox(title: login == nil ? "New login" : (login?.title ?? "Login"), width: 560) {
            Labeled("What it is for (the first line is its name in the list)") { NotesBox(text: $description, height: 44) }
            HStack(alignment: .top, spacing: 12) {
                Labeled("Web address (optional)") { TextField("example.com", text: $url).fieldBox() }
                Labeled("Folder") { FolderPicker(folders: folders, selection: $place) }.frame(width: Z(200))
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("The secret (password, PIN, codes; any lines)").font(.system(size: Z(12), weight: .semibold)).foregroundStyle(p.muted)
                    Spacer()
                    if login != nil {
                        Button(showing ? "Hide" : "Show") { showing.toggle() }.buttonStyle(.appCompact)
                        Button("Copy") { SecretClipboard.copy(secret) }.buttonStyle(.appCompact).disabled(secret.isEmpty)
                            .help("Copies the secret. It is taken off the clipboard again in \(Int(SecretClipboard.keptFor)) seconds.")
                    }
                }
                if showing {
                    NotesBox(text: $secret, height: 120, mono: true, exact: true)
                } else {
                    Text(secret.isEmpty ? "Nothing kept." : "Covered. Press Show to read or change it.").font(.system(size: Z(13))).foregroundStyle(p.muted)
                        .frame(maxWidth: .infinity, minHeight: Z(120), alignment: .center)
                        .background(p.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.fieldEdge))
                }
            }
            if let problem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(p.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if login != nil {
                    Button { delete() } label: { Label("Delete…", systemImage: "trash") }.buttonStyle(.appDanger)
                    if !url.isEmpty { Button("Open Its Page") { openAddress(url) }.buttonStyle(.app) }
                }
                Spacer()
                Button("Cancel") { session.sheet = nil }.buttonStyle(.app).keyboardShortcut(.cancelAction)
                Button(login == nil ? "Add" : "Save") {
                    problem = save(description, url, secret, place)
                    if problem == nil { session.sheet = nil }
                }
                .buttonStyle(.appPrimary).disabled(description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            description = login?.description ?? ""; url = login?.url ?? ""; secret = login?.secret ?? ""; place = folder
            showing = login == nil
        }
    }
}
