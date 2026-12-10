#if os(iOS)
import LedgerCore
import os
import SharedUI
import SwiftUI

public struct PhoneRootView: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var tab = 1
    @State private var settings = false
    /// Each tab's pushed issues; the add button shows only on a tab's list, as in direction A.
    @State private var paths: [[String]] = [[], [], []]

    public init() {}

    public var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottomTrailing) {
            TabView(selection: $tab) {
                Tab("Inbox", systemImage: "tray", value: 0) { page(.inbox, 0) }
                Tab("Current Cycle", systemImage: "arrow.triangle.2.circlepath", value: 1) { page(.cycle(nil), 1) }
                Tab("All Issues", systemImage: "list.bullet", value: 2) { page(.all, 2) }
            }
            if paths[tab].isEmpty {
                Button { model.compose(status: .inbox) } label: {
                    Image(systemName: "plus").textRole(.title, weight: .semibold).foregroundStyle(ThemeColor.onAccent)
                        .frame(width: 48, height: 48).background(ThemeColor.accent, in: Circle())
                        .shadow(color: ThemeOverlay.liftColor, radius: 6, y: 3)
                }
                .buttonStyle(.pressable)
                .padding(.trailing, Space.l).padding(.bottom, Space.xxl + Space.xl) // clears the tab bar
                .accessibilityLabel("New issue")
            }
        }
        .sheet(isPresented: $model.composing) { QuickAddSheet(status: model.composeStatus).themedSheet(detents: [.height(220), .medium]) }
        .sheet(isPresented: $settings) { NavigationStack { SettingsView().navigationTitle("Settings").navigationBarTitleDisplayMode(.inline) }.themedSheet(detents: [.large]) }
        .alert("Something went wrong", isPresented: Binding { model.error != nil } set: { if !$0 { model.error = nil } }) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .sharedTheme(.ledger)
        .onAppear { model.start() }
        .onChange(of: phase) { _, p in if p == .active { model.start() } else { model.stop() } }
        .environment(\.openSettings) { settings = true }
        .onChange(of: tab) { _, t in model.go([Scope.inbox, .cycle(nil), .all][t]) }
    }

    private func page(_ s: Scope, _ index: Int) -> some View {
        NavigationStack(path: $paths[index]) {
            PhonePage(scope: s)
                .safeAreaInset(edge: .top) { LoadNotice() }
                .navigationDestination(for: String.self) { IssueDetailView(id: $0).navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar) }
        }
    }
}

private struct OpenSettingsKey: EnvironmentKey { static let defaultValue: () -> Void = {} }
extension EnvironmentValues { var openSettings: () -> Void { get { self[OpenSettingsKey.self] } set { self[OpenSettingsKey.self] = newValue } } }

private struct PhonePage: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let scope: Scope
    @State private var search = ""

    var body: some View {
        Group {
            if scope == .projects { PhoneProjects() } else { PhoneList(scope: scope, search: search) }
        }
        .screenSurface()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The page draws its own title (PageHeader); the navigation title stays for the back button.
            ToolbarItem(placement: .principal) { Text("") }
            ToolbarItem(placement: .topBarTrailing) {
                Button { openSettings() } label: { Image(systemName: model.syncError == nil ? "gearshape" : "exclamationmark.triangle").foregroundStyle(SharedTheme.ledger.color(model.syncError == nil ? .dim : .danger)) }
                    .accessibilityLabel(model.syncError == nil ? "Settings" : "Settings, sync has a problem")
            }
        }
        .modifier(SearchIf(on: scope == .all, text: $search))
    }

    private var title: String {
        switch scope {
        case .cycle: return model.currentCycle.map { "Cycle \($0.number)" } ?? "Cycle"
        case .inbox: return "Inbox"
        case .today: return "Today"
        case .all: return "All Issues"
        default: return "Projects"
        }
    }
}

private struct SearchIf: ViewModifier {
    let on: Bool
    @Binding var text: String
    func body(content: Content) -> some View { if on { content.searchable(text: $text, prompt: "Search issues") } else { content } }
}

private struct PhoneList: View {
    @Environment(LedgerModel.self) private var model
    let scope: Scope
    let search: String

    var body: some View {
        let issues = pick()
        let groups = IssueGrouping.group(issues)
        List {
            if scope != .projects {
                PageHeader(scope: scope, count: issues.count).listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: Space.xxs, bottom: Space.s, trailing: Space.xxs))
            }
            ForEach(groups) { g in
                Section {
                    if scope == .inbox || !model.collapsed.contains(g.status) {
                        ForEach(g.issues) { i in
                            NavigationLink(value: i.id) { PhoneIssueRow(issue: i) }.listRowInsets(EdgeInsets())
                                .navigationLinkIndicatorVisibility(.hidden) // A's rows carry no chevron
                                .listRowBackground(ThemeColor.card.view).listRowSeparatorTint(SharedTheme.ledger.color(.line))
                                .swipeActions(edge: .leading) {
                                    Button { model.setStatus(i, .done) } label: { SwiftUI.Label("Done", systemImage: "checkmark") }.tint(ThemeColor.done)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { model.delete(i) } label: { SwiftUI.Label("Delete", systemImage: "trash") }.tint(ThemeColor.danger)
                                    Button { model.setStatus(i, .canceled) } label: { SwiftUI.Label("Cancel", systemImage: "xmark") }.tint(ThemeColor.warning)
                                }
                        }
                    }
                } header: {
                    if scope != .inbox { PhoneGroupHeader(group: g) }
                }
            }
            if groups.isEmpty { emptyState.listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden) }
        }
        .listStyle(.insetGrouped).listSurface().listSectionSpacing(Space.l)
        .refreshable { await model.syncNow() }
    }

    @ViewBuilder private var emptyState: some View {
        if !search.isEmpty {
            EmptyState("No matches", systemImage: "magnifyingglass", message: "No issue has those words.")
        } else if scope == .inbox {
            EmptyState("Inbox is empty", systemImage: "tray", message: "New issues land here until you sort them.")
        } else {
            EmptyState("Nothing here", systemImage: "checklist", message: "Issues show up here once they are added.")
        }
    }

    private func pick() -> [Issue] {
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            var f = IssueFilter(); f.text = q
            // A failed search shows no matches and is logged; typing again retries it.
            do { return try model.ledger.issues(f) } catch {
                Log.store.error("search failed: \(Log.kind(error), privacy: .public)")
                return []
            }
        }
        switch scope {
        case .inbox: return model.issues.filter { $0.status == .inbox }
        case .today: return model.issues.filter { $0.status == .today }
        case .cycle: return model.issues.filter { $0.cycleId == model.currentCycleID }
        default: return model.issues
        }
    }
}

private struct PhoneProjects: View {
    @Environment(LedgerModel.self) private var model
    @State private var editing: Project?
    @State private var creating = false

    var body: some View {
        List {
            ForEach(model.projects) { p in
                NavigationLink {
                    ProjectIssues(project: p)
                } label: {
                    HStack(spacing: Space.m) {
                        Circle().fill(Color.stored(p.color)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(p.name).textRole(.body)
                        Spacer()
                        let c = model.projectCounts(p.id)
                        Text("\(c.open) open").textRole(.figureSmall).foregroundStyle(ThemeColor.dim)
                    }
                }
                .listRowBackground(ThemeColor.card.view)
                .swipeActions { Button("Edit") { editing = p }.tint(ThemeColor.info) }
            }
            if model.projects.isEmpty {
                EmptyState("No projects yet", systemImage: "folder", message: "Tap + to group issues under a project.")
                    .listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped).listSurface()
        .toolbar { ToolbarItem(placement: .topBarLeading) { Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New project") } }
        .sheet(isPresented: $creating) { ProjectEditor(project: nil).themedSheet(detents: [.medium]) }
        .sheet(item: $editing) { ProjectEditor(project: $0).themedSheet(detents: [.medium]) }
    }
}

private struct ProjectIssues: View {
    @Environment(LedgerModel.self) private var model
    let project: Project
    var body: some View {
        let groups = IssueGrouping.group(model.issues.filter { $0.projectId == project.id })
        List {
            ForEach(groups) { g in
                Section {
                    if !model.collapsed.contains(g.status) {
                        ForEach(g.issues) { i in
                            NavigationLink(value: i.id) { PhoneIssueRow(issue: i) }.listRowInsets(EdgeInsets()).navigationLinkIndicatorVisibility(.hidden).listRowBackground(ThemeColor.card.view)
                        }
                    }
                } header: { PhoneGroupHeader(group: g) }
            }
            if groups.isEmpty {
                EmptyState("No issues in this project", systemImage: "folder", message: "Give an issue this project to see it here.")
                    .listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped).listSurface()
        .navigationTitle(project.name)
    }
}
/// Direction A's page header: the scope in small capitals over a serif title, and on the cycle page its progress.
private struct PageHeader: View {
    @Environment(LedgerModel.self) private var model
    let scope: Scope
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if case .cycle = scope, let cycle = model.currentCycle {
                let mine = model.issues.filter { $0.cycleId == cycle.id && $0.status != .canceled && $0.status != .duplicate }
                let done = mine.filter { $0.status == .done }.count
                HStack(alignment: .firstTextBaseline) {
                    Text("Cycle \(cycle.number) · \(Format.range(cycle))".uppercased()).textRole(.label).foregroundStyle(ThemeColor.dim)
                    Spacer()
                    Text("\(done) of \(mine.count) done".uppercased()).textRole(.label).monospacedDigit().foregroundStyle(ThemeColor.accent)
                }
                Text("Current Cycle").titleFace(size: 26, relativeTo: .title, bold: false).foregroundStyle(ThemeColor.text)
                    .accessibilityAddTraits(.isHeader)
                ProgressLine(Double(done) / Double(max(mine.count, 1)), thickness: 3, label: "\(done) of \(mine.count) done")
                    .padding(.top, Space.s)
            } else {
                Text("\(count) \(count == 1 ? "issue" : "issues")".uppercased()).textRole(.label).foregroundStyle(ThemeColor.dim)
                Text(scope == .inbox ? "Inbox" : scope == .all ? "All Issues" : "Today").titleFace(size: 26, relativeTo: .title, bold: false)
                    .foregroundStyle(ThemeColor.text).accessibilityAddTraits(.isHeader)
            }
        }
        .padding(.top, Space.s)
    }
}

/// A group's label over its card: status in small capitals and its count; tapping folds the group.
private struct PhoneGroupHeader: View {
    @Environment(LedgerModel.self) private var model
    let group: IssueGrouping.Group

    var body: some View {
        CollapsibleSectionLabel(group.status.title, count: group.issues.count, isExpanded: Binding {
            !model.collapsed.contains(group.status)
        } set: { open in
            if open == model.collapsed.contains(group.status) { model.toggleCollapsed(group.status) }
        })
    }
}

/// Direction A's compact row on SharedUI's ListRow: status and priority glyphs, the number and due date over a
/// one-line title, a label at the end. Inside a List it takes no row insets of its own (ListRow pads itself).
struct PhoneIssueRow: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue

    var body: some View {
        let chips = issue.labels.compactMap { model.label($0) }
        let closed = issue.status.isClosed
        ListRow(issue.title) {
            HStack(spacing: Space.s) {
                StatusGlyph(status: issue.status)
                PriorityGlyph(priority: issue.priority)
            }
            .textRole(.footnote)
        } trailing: {
            HStack(spacing: Space.xs) {
                ForEach(chips.prefix(1)) { Chip($0.name, color: .stored($0.color)) }
                if chips.count > 1 { Text("+\(chips.count - 1)").textRole(.figureSmall).foregroundStyle(ThemeColor.dim) }
            }
        }
        .overline(overline(closed: closed))
        .done(closed)
        .titleLineLimit(1)
    }

    /// The number, then the due date in the danger color when it is today or past.
    private func overline(closed: Bool) -> Text {
        guard let d = issue.dueDate, !closed else { return Text(issue.identifier) }
        let urgent = Format.isOverdue(issue) || d == Ledger.day()
        return Text("\(issue.identifier)  ") + Text(Format.due(d)).foregroundStyle(urgent ? ThemeColor.danger : ThemeColor.dim)
    }
}
#endif
