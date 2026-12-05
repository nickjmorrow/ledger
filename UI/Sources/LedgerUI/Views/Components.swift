import LedgerCore
import SharedUI
import SwiftUI

/// A label's name in the color the user gave it. Drawn to SharedUI's `Chip` measures; `Chip` itself only takes the
/// theme's tones, and a label's color is data.
struct LabelChip: View {
    let label: LedgerCore.Label
    var body: some View {
        let c = Color.stored(label.color)
        Text(label.name).font(.caption.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, Space.s).padding(.vertical, Space.xxs)
            .foregroundStyle(c).background(c.opacity(0.16), in: Capsule())
    }
}

struct IssueRow: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue
    var selected = false
    var compact = false

    var body: some View {
        let chips = issue.labels.compactMap { model.label($0) }
        let project = model.project(issue.projectId)
        let kids = model.children(of: issue.id)
        let overdue = Format.isOverdue(issue)
        let meta = HStack(spacing: Space.s) {
            ForEach(chips.prefix(3)) { LabelChip(label: $0) }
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
        if compact {
            HStack(alignment: .top, spacing: Space.m) {
                StatusGlyph(status: issue.status).padding(.top, Space.xxs)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(issue.title).textRole(.body).foregroundStyle(issue.status.isClosed ? ThemeColor.dim : ThemeColor.text).lineLimit(2)
                    HStack(spacing: Space.s) {
                        PriorityGlyph(priority: issue.priority).textRole(.caption)
                        Text(issue.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
                        meta
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: Space.s) {
                PriorityGlyph(priority: issue.priority)
                Text(issue.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.faint).frame(width: 58, alignment: .leading)
                StatusGlyph(status: issue.status)
                Text(issue.title).textRole(.body).foregroundStyle(issue.status.isClosed ? ThemeColor.dim : ThemeColor.text).lineLimit(1)
                Spacer(minLength: Space.s)
                meta.layoutPriority(1)
            }
            .padding(.horizontal, Space.m).frame(height: 34)
            .background(ThemeColor.raised.opacity(selected ? 1 : 0))
            .overlay(alignment: .leading) { if selected { Rectangle().fill(ThemeColor.accent).frame(width: 2) } }
            .contentShape(Rectangle())
        }
    }
}

/// The filter bar: a menu per property, "Save as view", and clear.
struct FilterBar: View {
    @Environment(LedgerModel.self) private var model
    @State private var naming = false
    @State private var viewName = ""

    var body: some View {
        @Bindable var model = model
        HStack(spacing: Space.s) {
            chip("Status", active: !model.filter.statuses.isEmpty) {
                ForEach(IssueGrouping.order, id: \.self) { s in
                    Toggle(isOn: toggle(\.statuses, s.rawValue)) { SwiftUI.Label(s.title, systemImage: s.symbol) }
                }
            }
            chip("Priority", active: !model.filter.priorities.isEmpty) {
                ForEach([1, 2, 3, 4, 0], id: \.self) { p in Toggle(Priority(rawValue: p)!.title, isOn: toggle(\.priorities, p)) }
            }
            chip("Label", active: !model.filter.labels.isEmpty) {
                if model.labels.isEmpty { Text("No labels yet") }
                ForEach(model.labels) { l in Toggle(l.name, isOn: toggle(\.labels, l.id)) }
                #if os(macOS)
                Divider()
                SettingsLink { Text("Manage Labels…") }
                #endif
            }
            chip("Project", active: model.filter.project != nil) {
                Button("Any project") { model.filter.project = nil }
                ForEach(model.projects) { p in Button { model.filter.project = p.id } label: { Text(model.filter.project == p.id ? "✓ \(p.name)" : p.name) } }
            }
            chip("Due", active: model.filter.due != nil) {
                Button("Any time") { model.filter.due = nil }
                ForEach(DueFilter.allCases, id: \.self) { d in Button { model.filter.due = d } label: { Text(model.filter.due == d ? "✓ \(d.title)" : d.title) } }
            }
            if !model.filter.isEmpty {
                Button("Clear") { model.filter = ViewFilter() }.buttonStyle(.plain).textRole(.caption).foregroundStyle(ThemeColor.dim)
            }
            Spacer()
            if case let .view(id) = model.scope {
                if model.viewChanged { Button("Update view") { model.updateView(id) }.textRole(.caption).buttonStyle(.borderless) }
            } else if !model.filter.isEmpty {
                Button("Save as view") { viewName = ""; naming = true }.textRole(.caption).buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.s)
        .alert("Save as view", isPresented: $naming) {
            TextField("Name", text: $viewName)
            Button("Save") { if !viewName.trimmingCharacters(in: .whitespaces).isEmpty { model.saveView(name: viewName) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func toggle<T: Hashable>(_ kp: WritableKeyPath<ViewFilter, [T]>, _ v: T) -> Binding<Bool> {
        Binding { model.filter[keyPath: kp].contains(v) } set: { on in
            if on { model.filter[keyPath: kp].append(v) } else { model.filter[keyPath: kp].removeAll { $0 == v } }
        }
    }

    private func chip<C: View>(_ name: String, active: Bool, @ViewBuilder _ content: () -> C) -> some View {
        Menu { content() } label: { Chip(name, tone: active ? .accent : .neutral, filled: active) }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}

/// A group's header: collapse chevron, status, count, and a + to add into that status.
struct GroupHeader: View {
    @Environment(LedgerModel.self) private var model
    let group: IssueGrouping.Group
    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: model.collapsed.contains(group.status) ? "chevron.right" : "chevron.down").textRole(.caption).foregroundStyle(ThemeColor.faint).frame(width: 12).accessibilityHidden(true)
            StatusGlyph(status: group.status)
            Text(group.status.title).headingFont(.subheadline).foregroundStyle(ThemeColor.text)
            Text("\(group.issues.count)").textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
            Spacer()
            #if os(macOS)
            Button { model.compose(status: group.status) } label: { Image(systemName: "plus") }.buttonStyle(.plain).foregroundStyle(ThemeColor.dim)
                .accessibilityLabel("New \(group.status.title) issue")
            #endif
        }
        .padding(.horizontal, Space.m).frame(minHeight: 32)
        .background(ThemeColor.bar)
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isHeader)
        .onTapGesture { model.toggleCollapsed(group.status) }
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
