import LedgerCore
import SharedUI
import SwiftUI

struct IssueRow: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue
    var selected = false

    var body: some View {
        let chips = issue.labels.compactMap { model.label($0) }
        let project = model.project(issue.projectId)
        let kids = model.children(of: issue.id)
        let overdue = Format.isOverdue(issue)
        let meta = HStack(spacing: Space.s) {
            ForEach(chips.prefix(3)) { Chip($0.name, color: .stored($0.color)) }
            if chips.count > 3 { Text("+\(chips.count - 3)").textRole(.figureSmall).foregroundStyle(ThemeColor.faint) }
            if let project {
                HStack(spacing: Space.xs) { Circle().fill(Color.stored(project.color)).frame(width: 6, height: 6).accessibilityHidden(true); Text(project.name).lineLimit(1) }
                    .textRole(.caption).foregroundStyle(ThemeColor.dim)
            }
            if !kids.isEmpty {
                HStack(spacing: Space.xs) { Image(systemName: "arrow.turn.down.right").accessibilityLabel("Sub-issues done"); Text("\(kids.filter { $0.status.isClosed }.count)/\(kids.count)") }
                    .textRole(.figureSmall).foregroundStyle(ThemeColor.dim)
            }
            if let d = issue.dueDate {
                Text(Format.due(d)).textRole(.figureSmall).foregroundStyle(overdue ? ThemeColor.danger : ThemeColor.dim)
            }
            if issue.recur != nil { Image(systemName: "repeat").textRole(.caption).foregroundStyle(ThemeColor.faint).accessibilityLabel("Repeats") }
        }
        HStack(spacing: Space.s) {
            PriorityGlyph(priority: issue.priority)
            Text(issue.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.faint).frame(width: 58, alignment: .leading)
            StatusGlyph(status: issue.status)
            Text(issue.title).textRole(.body).foregroundStyle(issue.status.isClosed ? ThemeColor.dim : ThemeColor.text).lineLimit(1)
            Spacer(minLength: Space.s)
            meta.layoutPriority(1)
        }
        .padding(.horizontal, Space.l).frame(height: 34)
        .background(ThemeColor.raised.opacity(selected ? 1 : 0))
        .overlay(alignment: .leading) { if selected { Rectangle().fill(ThemeColor.accent).frame(width: 2) } }
        .contentShape(Rectangle())
    }
}

/// The filter bar: a menu chip per property, "Save as view" or "Update view", and Clear.
struct IssueFilterBar: View {
    @Environment(LedgerModel.self) private var model
    @State private var naming = false
    @State private var viewName = ""

    var body: some View {
        @Bindable var model = model
        SharedUI.FilterBar(clear: model.filter.isEmpty ? nil : { model.filter = ViewFilter() }) {
            MenuChip("Status", selection: set(\.statuses), options: IssueGrouping.order.map(\.rawValue)) { Status(rawValue: $0)?.title ?? $0 }
                .optionImage { (raw: String) in Status(rawValue: raw)?.symbol }
            MenuChip("Priority", selection: set(\.priorities), options: [1, 2, 3, 4, 0]) { (Priority(rawValue: $0) ?? .none).title }
                .optionImage { (p: Int) in (Priority(rawValue: p) ?? .none).symbol }
            labelChip
            MenuChip("Project", selection: $model.filter.project, options: model.projects.map(\.id), noneLabel: "Any project") { model.project($0)?.name ?? "" }
            MenuChip("Due", selection: $model.filter.due, options: DueFilter.allCases, noneLabel: "Any time") { $0.title }
        } trailing: {
            if case let .view(id) = model.scope {
                if model.viewChanged { Button("Update view") { model.updateView(id) }.textRole(.caption).buttonStyle(.borderless) }
            } else if !model.filter.isEmpty {
                Button("Save as view") { viewName = ""; naming = true }.textRole(.caption).buttonStyle(.borderless)
            }
        }
        .filterBarStyle(.inline)
        .alert("Save as view", isPresented: $naming) {
            TextField("Name", text: $viewName)
            Button("Save") { if !viewName.trimmingCharacters(in: .whitespaces).isEmpty { model.saveView(name: viewName) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// The label chip keeps "Manage Labels…" at the end of its menu, so it takes a menu of its own.
    private var labelChip: some View {
        let chosen = model.filter.labels
        let names = model.labels.filter { chosen.contains($0.id) }.map(\.name)
        return MenuChip("Label", value: names.first, extraCount: max(names.count - 1, 0), isActive: !chosen.isEmpty) {
            if model.labels.isEmpty { Text("No labels yet") }
            ForEach(model.labels) { l in Toggle(l.name, isOn: Binding { model.filter.labels.contains(l.id) } set: { on in
                if on { model.filter.labels.append(l.id) } else { model.filter.labels.removeAll { $0 == l.id } }
            }) }
            if !chosen.isEmpty { Divider(); Button("Clear") { model.filter.labels = [] } }
            #if os(macOS)
            Divider()
            SettingsLink { Text("Manage Labels…") }
            #endif
        }
    }

    /// One of the filter's lists as the set a menu chip ticks, keeping the order things were chosen in (a saved view
    /// compares its filter as it was saved).
    private func set<T: Hashable>(_ kp: WritableKeyPath<ViewFilter, [T]>) -> Binding<Set<T>> {
        Binding { Set(model.filter[keyPath: kp]) } set: { new in
            let old = model.filter[keyPath: kp]
            model.filter[keyPath: kp] = old.filter(new.contains) + new.subtracting(old)
        }
    }
}

/// A group's header: the status and its count, folding the group, with a + to add into that status on the Mac.
struct GroupHeader: View {
    @Environment(LedgerModel.self) private var model
    let group: IssueGrouping.Group
    var body: some View {
        let label = CollapsibleSectionLabel(group.status.title, count: group.issues.count, isExpanded: Binding {
            !model.collapsed.contains(group.status)
        } set: { open in
            if open == model.collapsed.contains(group.status) { model.toggleCollapsed(group.status) }
        })
        Group {
            #if os(macOS)
            label.action("New \(group.status.title) issue", systemImage: "plus") { model.compose(status: group.status) }
            #else
            label
            #endif
        }
        .padding(.horizontal, Space.l)
    }
}

/// The cycle page's header: dates, days left and progress.
struct CycleHeader: View {
    @Environment(LedgerModel.self) private var model
    let cycle: Cycle?
    var body: some View {
        if let cycle {
            let mine = model.issues.filter { $0.cycleId == cycle.id && $0.status != .canceled && $0.status != .duplicate }
            let done = mine.filter { $0.status == .done }.count
            let left = Ledger.date(fromDay: cycle.endsAt).flatMap { Calendar.current.dateComponents([.day], from: Ledger.date(fromDay: Ledger.day())!, to: $0).day } ?? 0
            VStack(alignment: .leading, spacing: Space.s) {
                HStack {
                    // The cycle's name is already the screen's title, so only its dates go here.
                    Text(Format.range(cycle)).textRole(.figure).foregroundStyle(ThemeColor.dim)
                    Spacer()
                    Text(left > 0 ? "\(left) days left" : "ended").textRole(.secondary).foregroundStyle(ThemeColor.accent)
                }
                // Drawn rather than a ProgressView, whose fill ignores the tint on the Mac.
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ThemeColor.line)
                        Capsule().fill(ThemeColor.accent).frame(width: g.size.width * Double(done) / Double(max(mine.count, 1)))
                    }
                }
                .frame(height: 4).accessibilityHidden(true)
                Text("\(done) of \(mine.count) done").textRole(.figureSmall).foregroundStyle(ThemeColor.dim)
            }
            .padding(Space.m)
        }
    }
}
