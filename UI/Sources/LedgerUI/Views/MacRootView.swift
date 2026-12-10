#if os(macOS)
import AppKit
import LedgerCore
import SharedUI
import SwiftUI

public struct MacRootView: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var keys = KeyMonitor()

    public init() {}

    public var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            Content().safeAreaInset(edge: .top) { LoadNotice() }
        }
        .inspector(isPresented: $model.detailOpen) {
            Group { if let id = model.selectedID { IssueDetailView(id: id) } else { EmptyState("No issue selected", systemImage: "sidebar.right", message: "Pick an issue to see its details here.") } }
                .inspectorColumnWidth(min: 340, ideal: 420, max: 620)
        }
        .overlay { if model.picker != nil { PickerOverlay() } }
        .overlay { if model.palette { PaletteView() } }
        .sheet(isPresented: $model.composing) { NewIssueView(status: model.composeStatus) }
        .confirmationDialog("Delete \(model.deleting?.identifier ?? "")?", isPresented: Binding { model.deleting != nil } set: { if !$0 { model.deleting = nil } }, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let i = model.deleting { model.delete(i) }; model.deleting = nil }
            Button("Cancel", role: .cancel) { model.deleting = nil }
        } message: { Text(model.deleting?.title ?? "") }
        .alert("Something went wrong", isPresented: Binding { model.error != nil } set: { if !$0 { model.error = nil } }) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .sharedTheme(.ledger)
        .toolbar(removing: .title)
        .toolbarBackground(SharedTheme.ledger.color(.bar), for: .windowToolbar)
        .onAppear {
            keys.install(model); model.start()
            // The search field would otherwise take focus at launch, which turns the single-key shortcuts off.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .onChange(of: phase) { _, p in if p == .active { model.start() } }
    }
}

// MARK: keyboard

/// Linear's single-key shortcuts, active only while no text field has focus.
@MainActor final class KeyMonitor {
    private var token: Any?

    func install(_ model: LedgerModel) {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { Self.route(event, model) ? nil : event }
        }
    }

    static func route(_ e: NSEvent, _ model: LedgerModel) -> Bool {
        let responder = NSApp.keyWindow?.firstResponder
        let typing = responder is NSTextView
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        if typing {
            guard e.keyCode == 53, !model.palette, !model.composing else { return false }
            NSApp.keyWindow?.makeFirstResponder(nil)
            if model.searchFocused { model.searchText = "" }
            return true
        }
        if mods == .command, e.keyCode == 51 { return model.handle(.delete) }
        if !mods.isEmpty { return false }
        switch e.keyCode {
        case 53: return model.handle(.escape)
        case 36, 76: return model.handle(.return)
        case 51, 117: return model.handle(.delete)
        case 126, 125:
            if responder is NSTableView || responder is NSOutlineView { return false }   // the sidebar keeps its own arrows
            return model.handle(e.keyCode == 126 ? .up : .down)
        default:
            guard let c = e.charactersIgnoringModifiers?.lowercased().first else { return false }
            return model.handle(.char(c))
        }
    }
}

public struct LedgerCommands: Commands {
    let model: LedgerModel
    public init(model: LedgerModel) { self.model = model }
    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Issue") { model.compose() }.keyboardShortcut("n")
        }
        CommandGroup(after: .textEditing) {
            Button("Command Palette") { model.palette = true }.keyboardShortcut("k")
            Button("Search") { model.searchFocus += 1 }.keyboardShortcut("f")
            Button("Sync Now") { Task { await model.syncNow() } }.keyboardShortcut("r")
            Button("Toggle Board") { model.layout = model.layout == .list ? .board : .list }.keyboardShortcut("b", modifiers: [.command, .shift])
        }
    }
}

// MARK: sidebar

private struct Sidebar: View {
    @Environment(LedgerModel.self) private var model

    var body: some View {
        List(selection: Binding<Scope?>(get: { model.scope }, set: { if let s = $0 { model.go(s) } })) {
            row("Inbox", "tray", .inbox, count: model.count(.inbox))
            row("Current Cycle", "arrow.triangle.2.circlepath", .cycle(nil))
            row("All Issues", "list.bullet", .all)
            Section("Views") {
                ForEach(model.views) { v in
                    Label(v.name, systemImage: "line.3.horizontal.decrease.circle").tag(Scope.view(v.id))
                        .contextMenu { Button("Delete view", role: .destructive) { model.deleteView(v.id) } }
                }
            }
        }
        .listStyle(.sidebar).scrollContentBackground(.hidden).background(ThemeColor.bar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Space.s) {
                if model.syncing { ProgressView().controlSize(.mini) }
                Text(model.syncLabel).lineLimit(1).textRole(.caption).foregroundStyle(model.syncError == nil ? ThemeColor.faint : ThemeColor.danger)
                Spacer()
            }
            .padding(.horizontal, Space.m).padding(.vertical, Space.s).background(ThemeColor.bar).help(model.syncLabel)
        }
    }

    private func row(_ name: String, _ icon: String, _ scope: Scope, count: Int = 0) -> some View {
        HStack {
            Label(name, systemImage: icon)
            Spacer()
            if count > 0 { Text("\(count)").textRole(.figureSmall).foregroundStyle(ThemeColor.faint) }
        }.tag(scope)
    }
}

// MARK: content

private struct Content: View {
    @Environment(LedgerModel.self) private var model
    @FocusState private var searchField: Bool
    @State private var showDisplay = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            switch model.scope {
            case .projects where !model.searching: ProjectsView()
            default:
                if case .cycle = model.scope, !model.searching { CycleHeader(cycle: model.cycle({ if case let .cycle(id) = model.scope { return id ?? model.currentCycleID } else { return nil } }())) }
                IssueFilterBar()
                Divider().overlay(ThemeColor.line)
                if model.layout == .board, !model.isPlainList { BoardView() } else { IssueList() }
            }
        }
        .background(ThemeColor.background)
        // One bar for the whole window: the screen's title on the left, search and actions on the right.
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: Space.s) {
                    Text(model.title).textRole(.titleSmall)
                    Text("\(model.visible.count)").textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                }
                .fixedSize()
            }
            .titleWithoutGlass()
            if #available(macOS 26, *) { ToolbarSpacer(.flexible) }
            ToolbarItemGroup(placement: .primaryAction) {
                SearchField("Search", text: $model.searchText).focused($searchField).frame(width: 200)
                    .onChange(of: searchField) { _, f in model.searchFocused = f }
                if model.scope != .projects, !model.isPlainList {
                    SegmentedPill("Layout", selection: $model.layout, options: [Layout.list, .board]) { $0 == .list ? "List" : "Board" }
                        .segmentImage(iconOnly: true) { $0 == .list ? "list.bullet" : "rectangle.split.3x1" }
                        .controlSize(.small)
                }
                if model.layout == .board, model.scope != .projects, !model.isPlainList {
                    Button { showDisplay.toggle() } label: { Image(systemName: "slider.horizontal.3") }.help("Display options").accessibilityLabel("Display options")
                        .popover(isPresented: $showDisplay, arrowEdge: .bottom) { DisplayOptions() }
                }
                Button { model.compose() } label: { Image(systemName: "plus") }.help("New issue (C)").accessibilityLabel("New issue")
                Button { model.detailOpen.toggle() } label: { Image(systemName: "sidebar.right") }.help("Detail (Return)").accessibilityLabel("Show or hide the detail")
            }
        }
        .onChange(of: model.searchFocus) { _, _ in searchField = true }
    }
}

private extension ToolbarContent {
    /// The title reads as text, not as a button in a glass capsule (macOS 26).
    @ToolbarContentBuilder func titleWithoutGlass() -> some ToolbarContent {
        if #available(macOS 26, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}

private struct IssueList: View {
    @Environment(LedgerModel.self) private var model

    var body: some View {
        let groups = model.groups
        VStack(spacing: 0) { list(groups) }
    }

    @ViewBuilder private func list(_ groups: [IssueGrouping.Group]) -> some View {
        // The rows' columns: priority and number, status and title, then labels, project and due date.
        ColumnHeaderRow {
            ColumnHeader("ID").frame(width: 16 + Space.s + 58, alignment: .leading)
            ColumnHeader("Title")
            ColumnHeader("Details", alignment: .trailing).frame(width: 160)
        }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: []) {
                    ForEach(groups) { g in
                        if !model.isPlainList { GroupHeader(group: g) }
                        if model.isPlainList || !model.collapsed.contains(g.status) {
                            ForEach(g.issues) { i in
                                IssueRow(issue: i, selected: model.selectedID == i.id).id(i.id)
                                    .onTapGesture { model.select(i.id, open: true) }
                                    .contextMenu { IssueMenu(issue: i) }
                            }
                        }
                    }
                    if groups.isEmpty {
                        if model.searching { EmptyState("No matches", systemImage: "magnifyingglass", message: "No issue has those words.") }
                        else { EmptyState("Nothing here", systemImage: "checklist", message: "Press C to add an issue.") }
                    }
                }
            }
            .onChange(of: model.selectedID) { _, id in if let id { proxy.scrollTo(id) } }
        }
        let count = groups.reduce(0) { $0 + $1.issues.count }
        TableFooter(count == 1 ? "1 issue" : "\(count) issues")
    }
}

struct IssueMenu: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue
    var body: some View {
        ForEach([PickerKind.status, .priority], id: \.self) { k in
            Menu(model.title(of: k)) { ForEach(model.options(k, for: issue)) { o in Button(o.title) { model.choose(o) } } }
        }
        Button("Open") { model.select(issue.id, open: true) }
        Divider()
        Button("Delete", role: .destructive) { model.deleting = issue }
    }
}

// MARK: board

private struct BoardView: View {
    @Environment(LedgerModel.self) private var model
    static let columnPrefix = "column:"
    static let cardShape = RoundedRectangle(cornerRadius: Radius.nested(in: Radius.card, padding: Space.s), style: .continuous)

    var body: some View {
        let byStatus = Dictionary(grouping: model.visible, by: \.status)
        let columns = model.boardColumns
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Space.m) {
                ForEach(columns, id: \.self) { s in
                    BoardColumn(group: IssueGrouping.Group(status: s, issues: IssueGrouping.sorted(byStatus[s] ?? [], closed: s.isClosed)), columns: columns)
                }
                if !model.hiddenColumns.isEmpty { HiddenColumns(counts: byStatus.mapValues(\.count)) }
            }
            .padding(Space.m)
        }
    }

    /// One status column; lights up while a card or column is dragged over it.
    private struct BoardColumn: View {
        @Environment(LedgerModel.self) private var model
        let group: IssueGrouping.Group
        let columns: [Status]
        @State private var targeted = false

        var body: some View {
            let g = group
            VStack(spacing: Space.s) {
                HStack(spacing: Space.s) {
                    StatusGlyph(status: g.status); Text(g.status.title).titleFace(.body)
                    Text("\(g.issues.count)").textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                    Spacer()
                    Menu { ColumnMenu(status: g.status, columns: columns) } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize().foregroundStyle(ThemeColor.dim).help("Column options").accessibilityLabel("Column options")
                    Button { model.compose(status: g.status) } label: { Image(systemName: "plus") }.buttonStyle(.plain).foregroundStyle(ThemeColor.dim)
                        .accessibilityLabel("New \(g.status.title) issue")
                }
                .padding(.horizontal, Space.s)
                .contentShape(Rectangle())
                .draggable(BoardView.columnPrefix + g.status.rawValue) {
                    HStack(spacing: Space.s) { StatusGlyph(status: g.status); Text(g.status.title) }.padding(Space.s).background(ThemeColor.raised, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                }
                .contextMenu { ColumnMenu(status: g.status, columns: columns) }
                Rectangle().fill(ThemeColor.line).frame(height: 1)
                ScrollView {
                    LazyVStack(spacing: Space.s) {
                        ForEach(g.issues.prefix(g.status.isClosed ? 30 : 500)) { i in IssueCard(issue: i) }
                        if g.status.isClosed, g.issues.count > 30 { Text("+\(g.issues.count - 30) more").textRole(.caption).foregroundStyle(ThemeColor.faint) }
                    }
                }
            }
            .frame(width: 270).padding(Space.s)
            .background(targeted ? AnyShapeStyle(ThemeColor.raised.opacity(0.55)) : AnyShapeStyle(ThemeColor.bar), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColor.accent.opacity(targeted ? 0.7 : 0), lineWidth: 1.5))
            .animate(Motion.press, value: targeted)
            .dropDestination(for: String.self) { ids, _ in
                withAnimation(Motion.standard) {
                    for id in ids {
                        if let s = BoardView.column(from: id) { model.moveColumn(s, to: g.status) }
                        else if let i = model.issue(id), i.status != g.status { model.setStatus(i, g.status) }
                    }
                }
                return !ids.isEmpty
            } isTargeted: { targeted = $0 }
        }
    }

    static func column(from dragged: String) -> Status? {
        dragged.hasPrefix(columnPrefix) ? Status(rawValue: String(dragged.dropFirst(columnPrefix.count))) : nil
    }

    /// Linear's "Hidden columns": what's off the board, with counts; click to put one back, or drop a column here to hide it.
    private struct HiddenColumns: View {
        @Environment(LedgerModel.self) private var model
        let counts: [Status: Int]
        var body: some View {
            VStack(alignment: .leading, spacing: Space.xs) {
                SectionLabel("Hidden columns").padding(.horizontal, Space.s).padding(.bottom, Space.xxs)
                ForEach(model.hiddenColumns, id: \.self) { s in
                    HStack(spacing: Space.s) {
                        StatusGlyph(status: s); Text(s.title).textRole(.secondary)
                        Spacer()
                        Text("\(counts[s] ?? 0)").textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                    }
                    .padding(.horizontal, Space.s).frame(height: 26)
                    .contentShape(Rectangle())
                    .onTapGesture { model.showColumn(s) }
                    .draggable(BoardView.columnPrefix + s.rawValue)
                    .help("Show column")
                }
            }
            .frame(width: 170).padding(Space.s)
            .background(ThemeColor.bar.opacity(0.5), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .dropDestination(for: String.self) { ids, _ in
                let cols = ids.compactMap(BoardView.column(from:))
                cols.forEach(model.hideColumn)
                return !cols.isEmpty
            }
        }
    }

    /// One issue on the board. Its corners sit inside the column's, so they take the nested radius.
    private struct IssueCard: View {
        @Environment(LedgerModel.self) private var model
        let issue: Issue
        var body: some View {
            let selected = model.selectedID == issue.id
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Text(issue.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                    Spacer()
                    PriorityGlyph(priority: issue.priority)
                }
                Text(issue.title).textRole(.secondary).foregroundStyle(issue.status.isClosed ? ThemeColor.dim : ThemeColor.text).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Space.xs) {
                    ForEach(issue.labels.compactMap { model.label($0) }.prefix(3)) { Chip($0.name, color: .stored($0.color)) }
                    Spacer()
                    if let d = issue.dueDate { Text(Format.due(d)).textRole(.figureSmall).foregroundStyle(Format.isOverdue(issue) ? ThemeColor.danger : ThemeColor.dim) }
                }
            }
            .padding(Space.m)
            .background(selected ? ThemeColor.raised : ThemeColor.card, in: BoardView.cardShape)
            .overlay(BoardView.cardShape.stroke(selected ? ThemeColor.accent : ThemeColor.line, lineWidth: selected ? 1.5 : 0.5))
            .onTapGesture { model.select(issue.id, open: true) }
            .draggable(issue.id) { DragPreview(issue: issue) }
            .contextMenu { IssueMenu(issue: issue) }
        }
    }
}

/// Move, hide and show columns: in each column's ⋯ menu and right-click menu.
private struct ColumnMenu: View {
    @Environment(LedgerModel.self) private var model
    let status: Status
    let columns: [Status]
    var body: some View {
        Button("Move left") { model.shiftColumn(status, by: -1) }.disabled(columns.first == status)
        Button("Move right") { model.shiftColumn(status, by: 1) }.disabled(columns.last == status)
        Button("Hide column") { model.hideColumn(status) }
        if !model.hiddenColumns.isEmpty {
            Divider()
            Menu("Show column") { ForEach(model.hiddenColumns, id: \.self) { s in Button(s.title) { model.showColumn(s) } } }
        }
        Divider()
        Button("Reset columns") { model.resetColumns() }
    }
}

/// The toolbar's Display popover, as in Linear: every status with a checkbox, in board order; drag to reorder.
private struct DisplayOptions: View {
    @Environment(LedgerModel.self) private var model
    var body: some View {
        let shown = model.boardColumns
        VStack(alignment: .leading, spacing: Space.s) {
            SectionLabel("Board columns")
            List {
                ForEach(shown + model.hiddenColumns, id: \.self) { s in
                    Toggle(isOn: Binding(get: { shown.contains(s) }, set: { _ in model.toggleColumn(s) })) {
                        HStack(spacing: Space.s) { StatusGlyph(status: s); Text(s.title) }
                    }
                    .moveDisabled(!shown.contains(s))
                }
                .onMove { from, to in
                    guard from.allSatisfy(shown.indices.contains) else { return }
                    var c = shown
                    c.move(fromOffsets: from, toOffset: min(to, shown.count))
                    model.setColumns(c)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).frame(height: 6 * 28)
            HStack {
                Text("Drag to reorder").textRole(.caption).foregroundStyle(ThemeColor.dim)
                Spacer()
                Button("Reset") { model.resetColumns() }
            }
        }
        .padding(Space.m).frame(width: 240)
    }
}

/// What follows the pointer while a card is dragged: the card, lifted and tilted slightly, in the accent outline.
private struct DragPreview: View {
    let issue: Issue
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                StatusGlyph(status: issue.status)
                Text(issue.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                Spacer()
                PriorityGlyph(priority: issue.priority)
            }
            Text(issue.title).textRole(.secondary).foregroundStyle(ThemeColor.text).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.m).frame(width: 250)
        .background(ThemeColor.raised, in: BoardView.cardShape)
        .overlay(BoardView.cardShape.stroke(ThemeColor.accent, lineWidth: 1.5))
        .rotationEffect(.degrees(-2))
        .padding(Space.m)
    }
}

// MARK: overlays

/// The dimmed ground behind a picker or the palette; a click on it closes what's open.
private struct Scrim: View {
    let dismiss: () -> Void
    var body: some View {
        Rectangle().fill(ThemeColor.bar.opacity(0.5)).ignoresSafeArea().onTapGesture(perform: dismiss).accessibilityHidden(true)
    }
}

/// The S / P / L / D picker: a short list with the key that chooses each row.
private struct PickerOverlay: View {
    @Environment(LedgerModel.self) private var model

    var body: some View {
        if let kind = model.picker, let issue = model.selected {
            ZStack(alignment: .top) {
                Scrim { model.picker = nil }
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(model.title(of: kind)).textRole(.headline)
                        KeyCap(model.shortcut(of: kind))
                        Spacer()
                        Text(issue.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                    }
                    .padding(Space.m)
                    Divider().overlay(ThemeColor.line)
                    let opts = model.options(kind, for: issue)
                    ForEach(Array(opts.enumerated()), id: \.element.id) { n, o in
                        HStack(spacing: Space.s) {
                            Group { if let s = o.symbol { if let l = o.level { Image(systemName: s, variableValue: l) } else { Image(systemName: s) } } }.foregroundStyle(o.tint).frame(width: 18)
                            Text(o.title)
                            Spacer()
                            if o.selected { Image(systemName: "checkmark").foregroundStyle(ThemeColor.accent) }
                            if let h = o.hint { Text(h).textRole(.figureSmall).foregroundStyle(ThemeColor.faint) }
                        }
                        .padding(.horizontal, Space.m).frame(height: 30)
                        .background(ThemeColor.raised.opacity(n == model.pickerIndex ? 1 : 0))
                        .contentShape(Rectangle())
                        .onTapGesture { model.choose(o) }
                    }
                }
                .frame(width: 280).background(ThemeColor.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(ThemeColor.line))
                .padding(.top, 120)
            }
        }
    }
}

/// ⌘K: fuzzy jump to anything, and run actions.
private struct PaletteView: View {
    @Environment(LedgerModel.self) private var model
    @State private var query = ""
    @State private var index = 0
    @State private var items: [PaletteItem] = []
    @FocusState private var focused: Bool

    var body: some View {
        let results = Palette.rank(items, query: query)
        ZStack(alignment: .top) {
            Scrim { model.palette = false }
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(ThemeColor.faint).accessibilityHidden(true)
                    TextField("Jump to an issue, project, label or run a command", text: $query).textFieldStyle(.plain).font(.title3).focused($focused)
                        .onSubmit { run(results) }
                        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                        .onKeyPress(.downArrow) { index = min(index + 1, max(results.count - 1, 0)); return .handled }
                        .onKeyPress(.escape) { model.palette = false; return .handled }
                }
                .padding(Space.m)
                Divider().overlay(ThemeColor.line)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { n, r in
                                HStack(spacing: Space.m) {
                                    Image(systemName: r.symbol).foregroundStyle(r.kind == .action ? ThemeColor.accent : ThemeColor.dim).frame(width: 18)
                                    Text(r.title).lineLimit(1)
                                    Spacer()
                                    Text(r.subtitle).textRole(.caption).foregroundStyle(ThemeColor.faint)
                                }
                                .padding(.horizontal, Space.m).frame(height: 32)
                                .background(ThemeColor.raised.opacity(n == index ? 1 : 0))
                                .contentShape(Rectangle()).id(r.id)
                                .onTapGesture { index = n; run(results) }
                            }
                            if results.isEmpty { Text("No matches").foregroundStyle(ThemeColor.dim).padding(Space.xl) }
                        }
                    }
                    .frame(maxHeight: 340)
                    .onChange(of: index) { _, n in if results.indices.contains(n) { proxy.scrollTo(results[n].id) } }
                }
            }
            .frame(width: 560).background(ThemeColor.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(ThemeColor.line))
            .padding(.top, 90)
        }
        .onAppear { items = model.paletteItems(); focused = true }
        .onChange(of: query) { _, _ in index = 0 }
    }

    private func run(_ results: [PaletteItem]) {
        guard results.indices.contains(index) else { return }
        model.palette = false
        results[index].run()
    }
}
#endif
