// Lists: checklists on the left, the chosen list's items on the right. An item has a box to tick and words that
// are edited in place; it can hold sub-items, move up and down among its neighbours, and be deleted. Ticking,
// editing and moving save at once, without asking (they are quick to undo); renaming and deleting ask first.
import SwiftUI
import MyBusinessManagerCore

@MainActor
final class ListsState: ObservableObject {
    @Published var lists: [Checklist] = []
    @Published var selected: Int?
    @Published var items: [ChecklistItem] = []
    /// how many items each list has, and how many are ticked
    @Published var counts: [Int: (done: Int, all: Int)] = [:]
    /// the item whose words should take the typing next (a sub-item just added)
    @Published var focus: Int?
    /// the item just added from the top of the page, so that the list can be scrolled to it
    @Published var added: Int?

    func load(_ files: ResourceStore) throws {
        lists = try files.checklists()
        if selected == nil || !lists.contains(where: { $0.id == selected }) { selected = lists.first?.id }
        var c: [Int: (done: Int, all: Int)] = [:]
        for list in lists {
            let its = try files.items(ofList: list.id)
            c[list.id] = (its.filter(\.done).count, its.count)
            if list.id == selected { items = its }
        }
        counts = c
        if selected == nil { items = [] }
    }

    /// The items as they are shown: each one after its parent, with how deep it sits.
    var rows: [(item: ChecklistItem, depth: Int)] {
        var out: [(ChecklistItem, Int)] = []
        func add(_ parent: Int?, _ depth: Int) {
            for item in items where item.parentID == parent {
                out.append((item, depth))
                if depth < 30 { add(item.id, depth + 1) }
            }
        }
        add(nil, 0)
        // an item whose parent is gone is still shown, at the top level
        let shown = Set(out.map { $0.0.id })
        for item in items where !shown.contains(item.id) { out.append((item, 0)) }
        return out.map { (item: $0.0, depth: $0.1) }
    }

    func hasChildren(_ item: ChecklistItem) -> Bool { items.contains { $0.parentID == item.id } }

    /// The whole list's order after moving one item up or down among the items beside it; nil when it can't move.
    func order(moving item: ChecklistItem, up: Bool) -> [Int]? {
        var siblings = items.filter { $0.parentID == item.parentID }
        guard let at = siblings.firstIndex(where: { $0.id == item.id }) else { return nil }
        let to = up ? at - 1 : at + 1
        guard siblings.indices.contains(to) else { return nil }
        siblings.swapAt(at, to)
        var ordered: [Int] = []
        var changed = items
        // the new order among these neighbours, everything else as it was
        let places = siblings.map(\.id)
        var next = 0
        for i in changed.indices where changed[i].parentID == item.parentID {
            if let moved = siblings.first(where: { $0.id == places[next] }) { changed[i] = moved }
            next += 1
        }
        ordered = changed.map(\.id)
        return ordered
    }
}

struct ListsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: WindowSession
    @Environment(\.palette) private var p
    let resource: Resource
    @StateObject private var state = ListsState()

    private var files: ResourceStore? { model.files(of: resource) }
    private var current: Checklist? { state.lists.first { $0.id == state.selected } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Lists", subtitle: state.lists.count == 1 ? "1 list" : "\(state.lists.count) lists") {
                Button { newList() } label: { Label("New list", systemImage: "plus") }.buttonStyle(.appPrimary)
            }
            HStack(alignment: .top, spacing: 16) {
                lists.frame(width: Z(270))
                detail
            }
            .padding(.leading, 6).padding(.trailing, 24).padding(.bottom, 24).padding(.top, 2)
        }
        .onAppear(perform: reload)
        .onChange(of: model.saves[resource.id]) { _, _ in reload() }
    }

    private func reload() {
        guard let files else { return }
        do { try state.load(files) } catch { model.say("\(error)", isError: true) }
    }

    /// Does one change to the files, then reads them again and tells the other windows.
    private func change(_ work: (ResourceStore) throws -> Void) {
        guard let files else { return }
        do {
            try work(files)
            try state.load(files)
            model.saved(in: resource)
        } catch { model.say("\(error)", isError: true) }
    }

    private var lists: some View {
        VStack(alignment: .leading, spacing: 1) {
            GroupLabel("Lists").padding(.horizontal, 10).padding(.bottom, 6)
            if state.lists.isEmpty {
                EmptyHint(symbol: "checklist", title: "No lists yet", detail: "Use New list to start one.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(state.lists) { list in
                            ChoiceRow(chosen: state.selected == list.id, action: { state.selected = list.id; reload() }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "checklist").foregroundStyle(p.muted).frame(width: Z(18))
                                    Text(list.title).fontWeight(state.selected == list.id ? .semibold : .regular).lineLimit(1)
                                    Spacer(minLength: 6)
                                    if let c = state.counts[list.id], c.all > 0 { Text("\(c.done) of \(c.all)").font(.system(size: Z(12))).foregroundStyle(p.muted) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass()
    }

    @ViewBuilder private var detail: some View {
        if let list = current {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(list.title).font(.system(size: Z(22), weight: .bold)).lineLimit(1)
                    Spacer()
                    Button { rename(list) } label: { Label("Rename", systemImage: "pencil") }.buttonStyle(.app)
                    Button { delete(list) } label: { Label("Delete", systemImage: "trash") }.buttonStyle(.appDanger)
                }
                Rectangle().fill(p.rule).frame(height: 1)
                // adding is at the top, beside the items, and works like adding a sub-item: a new empty item
                // appears in the list, ready to be typed into (Matt, December 2026)
                HStack(spacing: 8) {
                    Button { addItem(to: list) } label: { Label("Add an item", systemImage: "plus") }.buttonStyle(.app)
                        .help("Adds a new, empty item at the bottom of the list, shows it, and puts the cursor in it")
                    Text(state.items.isEmpty ? "Nothing on this list yet." : "The + on an item adds one under it.").font(.system(size: Z(12))).foregroundStyle(p.muted)
                    Spacer(minLength: 0)
                }
                ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(state.rows, id: \.item.id) { row in
                            ItemRow(item: row.item, depth: row.depth, focus: $state.focus,
                                    canMoveUp: state.order(moving: row.item, up: true) != nil,
                                    canMoveDown: state.order(moving: row.item, up: false) != nil,
                                    tick: { change { try $0.updateItem(id: row.item.id, done: !row.item.done) } },
                                    retext: { words in change { try $0.updateItem(id: row.item.id, text: words) } },
                                    move: { up in if let order = state.order(moving: row.item, up: up) { change { try $0.reorderItems(ofList: list.id, order) } } },
                                    addUnder: { change { state.focus = try $0.addItem(toList: list.id, text: "", parent: row.item.id).id } },
                                    remove: { remove(row.item) })
                                .id(row.item.id)
                        }
                    }
                }
                // a new item at the end of a long list is brought into view
                .onChange(of: state.added) { _, id in if let id { withAnimation { scroller.scrollTo(id, anchor: .bottom) } } }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .glass()
        } else {
            EmptyHint(symbol: "checklist", title: "Make your first list", detail: "New list asks for a name. Then add items, tick them off, and nest items under others.")
                .glass()
        }
    }

    /// A new empty item at the end of the list, with the cursor in it.
    private func addItem(to list: Checklist) {
        change {
            let made = try $0.addItem(toList: list.id, text: "").id
            state.focus = made
            state.added = made
        }
    }

    private func newList() {
        guard let files else { return }
        session.sheet = .ask(Ask(title: "New list", label: "List name", button: "Create") { name in
            do {
                state.selected = try files.createChecklist(title: name).id
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        })
    }

    private func rename(_ list: Checklist) {
        guard let files else { return }
        session.sheet = .ask(Ask(title: "Rename list", label: "List name", initial: list.title, button: "Rename") { name in
            if name == list.title { return nil }
            guard Confirm.ask("Rename list?", message: "Rename \"\(list.title)\" to \"\(name)\"?", button: "Rename") else { return nil }
            do {
                try files.renameChecklist(id: list.id, to: name)
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        })
    }

    private func delete(_ list: Checklist) {
        guard let files else { return }
        session.sheet = .ask(Ask(title: "Delete \"\(list.title)\"?", message: "This removes the list and all of its items. For 30 days the History page can put them back.", button: "Delete", danger: true, mustType: list.title) { _ in
            do {
                try files.deleteChecklist(id: list.id)
                try state.load(files)
                model.saved(in: resource)
                return nil
            } catch { return "\(error)" }
        })
    }

    private func remove(_ item: ChecklistItem) {
        if state.hasChildren(item) {
            guard let files else { return }
            session.sheet = .ask(Ask(title: "Delete item and its sub-items?", message: "\"\(item.text.isEmpty ? "This item" : item.text)\" and every item under it will be deleted.", button: "Delete", danger: true, mustType: "delete") { _ in
                do {
                    try files.deleteItem(id: item.id)
                    try state.load(files)
                    model.saved(in: resource)
                    return nil
                } catch { return "\(error)" }
            })
        } else if Confirm.ask("Delete item?", message: item.text.isEmpty ? "This item will be deleted." : "\"\(item.text)\" will be deleted.", button: "Delete", danger: true) {
            change { try $0.deleteItem(id: item.id) }
        }
    }
}

/// One item: its box, its words (edited in place, saved on Return or when the typing moves away), and, under the
/// mouse, its buttons.
private struct ItemRow: View {
    @Environment(\.palette) private var p
    let item: ChecklistItem
    let depth: Int
    @Binding var focus: Int?
    let canMoveUp: Bool
    let canMoveDown: Bool
    let tick: () -> Void
    let retext: (String) -> Void
    let move: (Bool) -> Void
    let addUnder: () -> Void
    let remove: () -> Void
    @State private var words = ""
    @State private var hovering = false
    /// (the item is being deleted: what was typed into it is not saved on its way out)
    @State private var removed = false
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button(action: tick) {
                Image(systemName: item.done ? "checkmark.square.fill" : "square")
                    .font(.system(size: Z(16))).foregroundStyle(item.done ? p.accent : p.muted)
                    .frame(width: Z(22), height: Z(22)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.done ? "Done: \(item.text). Mark not done" : "Mark done: \(item.text)")
            TextField("Item text…", text: $words)
                .textFieldStyle(.plain)
                .strikethrough(item.done)
                .foregroundStyle(item.done ? p.muted : p.text)
                .focused($typing)
                .onSubmit(commit)
            if hovering || typing {
                IconButton(symbol: "arrow.up", label: "Move up") { move(true) }.disabled(!canMoveUp).opacity(canMoveUp ? 1 : 0.3)
                IconButton(symbol: "arrow.down", label: "Move down") { move(false) }.disabled(!canMoveDown).opacity(canMoveDown ? 1 : 0.3)
                IconButton(symbol: "plus", label: "Add a sub-item", action: addUnder)
                IconButton(symbol: "trash", label: "Delete item", danger: true) { removed = true; remove() }
            }
        }
        .padding(.leading, CGFloat(depth) * 24 + 4).padding(.trailing, 4).frame(minHeight: Z(30))
        .background(hovering ? p.hover : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering = $0 }
        .onAppear { words = item.text; if focus == item.id { typing = true; focus = nil } }
        .onChange(of: item.text) { _, new in if !typing { words = new } }
        .onChange(of: typing) { _, now in if !now { commit() } }
        // What is typed is kept a moment after the typing stops, and when the row goes away (another list or
        // page is chosen): not only on Return or a click elsewhere in the list. Typed words were lost by
        // clicking another list, and an empty item stayed behind.
        .task(id: words) {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if !Task.isCancelled, typing { commit() }
        }
        .onDisappear { if !removed { commit() } }
        // (the question was answered Cancel and the item is typed into again: it is not on its way out any
        // more. `removed` stayed set, and words typed after a Cancel were dropped when the row went away;
        // second review, D18)
        .onChange(of: words) { _, _ in removed = false }
        .onChange(of: focus) { _, new in if new == item.id { typing = true; focus = nil } }
    }

    private func commit() {
        let tidy = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if tidy != item.text { retext(tidy) }
    }
}
