#if os(iOS)
import LedgerCore
import SharedUI
import SwiftUI

public struct PhoneRootView: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var tab = 1
    @State private var settings = false

    public init() {}

    public var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottomTrailing) {
            TabView(selection: $tab) {
                Tab("Inbox", systemImage: "tray", value: 0) { page(.inbox) }
                Tab("Current Cycle", systemImage: "arrow.triangle.2.circlepath", value: 1) { page(.cycle(nil)) }
                Tab("All Issues", systemImage: "list.bullet", value: 2) { page(.all) }
            }
            Button { model.compose(status: .inbox) } label: {
                Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(ThemeColor.onAccent)
                    .frame(width: 56, height: 56).background(ThemeColor.accent, in: Circle())
                    .shadow(color: ThemeOverlay.shadowColor, radius: 6, y: 3)
            }
            .buttonStyle(.pressable)
            .padding(.trailing, Space.l).padding(.bottom, 66)
            .accessibilityLabel("New issue")
        }
        .sheet(isPresented: $model.composing) { QuickAddSheet(status: model.composeStatus).presentationDetents([.height(220), .medium]) }
        .sheet(isPresented: $settings) { NavigationStack { SettingsView().navigationTitle("Settings").navigationBarTitleDisplayMode(.inline) }.presentationDetents([.large]) }
        .alert("Something went wrong", isPresented: Binding { model.error != nil } set: { if !$0 { model.error = nil } }) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .sharedTheme(.ledger)
        .onAppear { model.start() }
        .onChange(of: phase) { _, p in if p == .active { model.start() } else { model.stop() } }
        .environment(\.openSettings) { settings = true }
        .onChange(of: tab) { _, t in model.go([Scope.inbox, .cycle(nil), .all][t]) }
    }

    private func page(_ s: Scope) -> some View {
        NavigationStack {
            PhonePage(scope: s)
                .navigationDestination(for: String.self) { IssueDetailView(id: $0).navigationBarTitleDisplayMode(.inline) }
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
        .toolbar {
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
            if case .cycle = scope { CycleHeader(cycle: model.currentCycle).listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden) }
            ForEach(groups) { g in
                Section {
                    if scope == .inbox || !model.collapsed.contains(g.status) {
                        ForEach(g.issues) { i in
                            NavigationLink(value: i.id) { IssueRow(issue: i, compact: true) }
                                .listRowBackground(ThemeColor.background.view).listRowSeparatorTint(SharedTheme.ledger.color(.line))
                                .swipeActions(edge: .leading) {
                                    Button { model.setStatus(i, .done) } label: { SwiftUI.Label("Done", systemImage: "checkmark") }.tint(SharedTheme.ledger.color(.done))
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { model.delete(i) } label: { SwiftUI.Label("Delete", systemImage: "trash") }
                                    Button { model.setStatus(i, .canceled) } label: { SwiftUI.Label("Cancel", systemImage: "xmark") }.tint(SharedTheme.ledger.color(.faint))
                                }
                        }
                    }
                } header: {
                    if scope != .inbox { GroupHeader(group: g).listRowInsets(EdgeInsets()) }
                }
            }
            if groups.isEmpty { emptyState.listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden) }
        }
        .listStyle(.plain).listSurface()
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
            return (try? model.ledger.issues(f)) ?? []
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
                .listRowBackground(ThemeColor.background.view)
                .swipeActions { Button("Edit") { editing = p }.tint(SharedTheme.ledger.color(.info)) }
            }
            if model.projects.isEmpty {
                EmptyState("No projects yet", systemImage: "folder", message: "Tap + to group issues under a project.")
                    .listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain).listSurface()
        .toolbar { ToolbarItem(placement: .topBarLeading) { Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New project") } }
        .sheet(isPresented: $creating) { ProjectEditor(project: nil).presentationDetents([.medium]) }
        .sheet(item: $editing) { ProjectEditor(project: $0).presentationDetents([.medium]) }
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
                            NavigationLink(value: i.id) { IssueRow(issue: i, compact: true) }.listRowBackground(ThemeColor.background.view)
                        }
                    }
                } header: { GroupHeader(group: g).listRowInsets(EdgeInsets()) }
            }
            if groups.isEmpty {
                EmptyState("No issues in this project", systemImage: "folder", message: "Give an issue this project to see it here.")
                    .listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain).listSurface()
        .navigationTitle(project.name)
    }
}
#endif
