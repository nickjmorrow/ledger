import LedgerCore
import SharedUI
import SwiftUI

/// Saves a text edit shortly after typing stops, and when the view goes away, so each keystroke isn't a database write.
struct Autosave: ViewModifier {
    let text: String
    let original: String
    let save: (String) -> Void
    func body(content: Content) -> some View {
        content
            .task(id: text) {
                guard text != original else { return }
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { save(text) }
            }
            .onDisappear { if text != original { save(text) } }
    }
}

/// Everything about one issue: editable title, Markdown description, property pickers and sub-issues. Shared by the Mac inspector
/// and the iPhone's pushed screen.
public struct IssueDetailView: View {
    @Environment(LedgerModel.self) private var model
    let id: String

    public init(id: String) { self.id = id }

    public var body: some View {
        if let issue = model.issue(id) {
            DetailBody(issue: issue).id(issue.id)
        } else {
            EmptyState("Issue not found", systemImage: "questionmark.circle", message: "It may have been deleted on another device.")
        }
    }
}

private struct DetailBody: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue
    @State private var title: String
    @State private var notes: String
    @State private var editingNotes = false
    @Environment(\.dismiss) private var dismiss
    @State private var newChild = ""
    @State private var dueOpen = false
    @State private var parentOpen = false

    init(issue: Issue) {
        self.issue = issue
        _title = State(initialValue: issue.title)
        _notes = State(initialValue: issue.description)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack(spacing: Space.s) {
                        Chip(issue.identifier, tone: .accent)
                        ForEach(issue.labels.compactMap { model.label($0) }) { Chip($0.name, color: .stored($0.color)) }
                        Spacer(minLength: 0)
                    }
                    TextField("Title", text: $title, axis: .vertical)
                        .titleFace(size: 22, relativeTo: .title2, bold: false).textFieldStyle(.plain)
                        .modifier(Autosave(text: title, original: issue.title) { t in
                            let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty { model.edit(issue.id, ["title": .text(clean)]) }
                        })
                    description
                    Divider().overlay(ThemeColor.line)
                }
                properties
                subIssues
                actions
            }
            .padding(Space.l)
        }
        .screenSurface()
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: properties

    private var properties: some View {
        let r = issue.recurrence
        return RowGroup {
            PickerRow("Status", selection: Binding { issue.status } set: { model.setStatus(issue, $0) }, options: Status.allCases) { $0.title }
                .optionImage { $0.symbol }.keyHint("S")
            PickerRow("Priority", selection: Binding { issue.priority } set: { model.setPriority(issue, $0) }, options: [1, 2, 3, 4, 0]) {
                (Priority(rawValue: $0) ?? .none).title
            }
            .optionImage { (Priority(rawValue: $0) ?? .none).symbol }.keyHint("P")
            ListRow("Labels", leading: { EmptyView() }, trailing: { labelsChip.menuChipStyle(.plain) })
            PickerRow("Project", selection: Binding { issue.projectId } set: { model.setProject(issue, $0) },
                      options: [nil] + model.projects.map(\.id)) { model.project($0)?.name ?? "None" }
            PickerRow("Cycle", selection: Binding { issue.cycleId } set: { model.setCycle(issue, $0) }, options: cycleOptions) { id in
                model.cycle(id).map { "Cycle \($0.number)\($0.id == model.currentCycleID ? " (current)" : "")" } ?? "None"
            }
            Button { dueOpen = true } label: {
                ListRow("Due date", leading: { EmptyView() }, trailing: {
                    if let d = issue.dueDate { Text(Format.due(d)).foregroundStyle(Format.isOverdue(issue) ? ThemeColor.danger : ThemeColor.accent) }
                    else { Text("None").foregroundStyle(ThemeColor.faint) }
                })
            }
            .buttonStyle(.pressable)
            .popover(isPresented: $dueOpen) { DuePopover(issue: issue, close: { dueOpen = false }) }
            Button { parentOpen = true } label: {
                ListRow("Parent", leading: { EmptyView() }, trailing: {
                    if let p = model.issue(issue.parentId) { Text("\(p.identifier)  \(p.title)").lineLimit(1).frame(maxWidth: 200, alignment: .trailing).foregroundStyle(ThemeColor.accent) }
                    else { Text("None").foregroundStyle(ThemeColor.faint) }
                })
            }
            .buttonStyle(.pressable)
            .popover(isPresented: $parentOpen) {
                OptionList("Parent issue", selection: Binding { issue.parentId } set: { model.setParent(issue, $0) },
                           sections: [OptionSection(options: [nil] + parentCandidates)], searchPrompt: "Search issues") { id in
                    model.issue(id).map { "\($0.identifier)  \($0.title)" } ?? "No parent"
                }
                .frame(minWidth: 320, minHeight: 360)
                .presentationCompactAdaptation(.sheet)
            }
            PickerRow("Repeat", selection: Binding { r?.every } set: { unit in
                model.setRecurrence(issue, unit.map { Recurrence(every: $0, interval: r?.interval ?? 1) })
            }, options: [nil, Recurrence.Unit.day, .week, .month]) { unit in
                unit.map { ["day": "Daily", "week": "Weekly", "month": "Monthly"][$0.rawValue]! } ?? "Does not repeat"
            }
            if let r {
                StepperRow("Every", value: Binding { r.interval } set: { model.setRecurrence(issue, Recurrence(every: r.every, interval: max($0, 1))) },
                           in: 1...30) { "\($0) \(r.every.rawValue)\($0 == 1 ? "" : "s")" }
            }
        }
    }

    /// No cycle, the newest eight, and the issue's own if it is older.
    private var cycleOptions: [String?] {
        var ids = model.cycles.prefix(8).map(\.id)
        if let mine = issue.cycleId, !ids.contains(mine) { ids.append(mine) }
        return [nil] + ids
    }

    /// Any issue but this one and its own sub-issues: open ones first, newest first.
    private var parentCandidates: [String] {
        model.issues.filter { $0.id != issue.id && $0.parentId != issue.id }
            .sorted { ($0.status.isClosed ? 1 : 0, -($0.number ?? 0)) < ($1.status.isClosed ? 1 : 0, -($1.number ?? 0)) }
            .map(\.id)
    }

    /// Labels are several at once, so a menu chip rather than a picker row; it keeps "Manage Labels…" on the Mac.
    private var labelsChip: some View {
        let mine = issue.labels.compactMap { model.label($0) }
        // Always "on" so the plain style shows the value ("None" too) rather than the title the row already shows.
        return MenuChip("Labels", value: mine.first?.name ?? "None", extraCount: max(mine.count - 1, 0), isActive: true) {
            if model.labels.isEmpty { Text("No labels yet") }
            ForEach(model.labels) { l in
                Toggle(l.name, isOn: Binding { issue.labels.contains(l.id) } set: { _ in model.toggleLabel(issue, l.id) })
            }
            #if os(macOS)
            Divider()
            SettingsLink { Text("Manage Labels…") }
            #endif
        }
    }

    // MARK: description and sub-issues

    @ViewBuilder
    private var description: some View {
        if editingNotes || notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .trailing, spacing: Space.s) {
                TextEditor(text: $notes)
                    .scrollContentBackground(.hidden).font(.body.monospaced())
                    .frame(minHeight: 120)
                    .padding(Space.s).background(ThemeColor.field, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .modifier(Autosave(text: notes, original: issue.description) { model.edit(issue.id, ["description": .text($0)]) })
                    .overlay(alignment: .topLeading) {
                        if notes.isEmpty { Text("Add a description").foregroundStyle(ThemeColor.dim).padding(Space.m).allowsHitTesting(false) }
                    }
                if editingNotes { Button("Done") { editingNotes = false }.buttonStyle(.secondary).controlSize(.small) }
            }
        } else {
            Button { editingNotes = true } label: {
                MarkdownPreview(text: notes).textRole(.secondary).foregroundStyle(ThemeColor.dim)
                    .frame(maxWidth: .infinity, alignment: .topLeading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edits the description")
        }
    }

    private var subIssues: some View {
        let kids = model.children(of: issue.id)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                SectionLabel("Sub-issues")
                Spacer()
                if !kids.isEmpty { Text("\(kids.filter { $0.status.isClosed }.count) / \(kids.count)").textRole(.figureSmall).foregroundStyle(ThemeColor.accent) }
            }
            VStack(spacing: 0) {
                ForEach(kids) { k in
                    HStack(spacing: Space.s) {
                        Button { model.setStatus(k, k.status == .done ? .todo : .done) } label: { StatusGlyph(status: k.status).frame(width: Target.minimum, height: Target.minimum) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(k.status == .done ? "Reopen \(k.title)" : "Finish \(k.title)")
                        #if os(iOS)
                        NavigationLink(value: k.id) { subIssueLabel(k) }.buttonStyle(.plain)
                        #else
                        Button { model.select(k.id, open: true) } label: { subIssueLabel(k) }.buttonStyle(.plain)
                        #endif
                    }
                    .textRole(.secondary)
                    .padding(.trailing, Space.m).frame(minHeight: Target.minimum)
                    .overlay(alignment: .bottom) { Divider().overlay(ThemeColor.line) }
                }
                HStack(spacing: Space.s) {
                    Image(systemName: "plus").foregroundStyle(ThemeColor.dim).frame(width: Target.minimum).accessibilityHidden(true)
                    TextField("Add sub-issue", text: $newChild).textFieldStyle(.plain).textRole(.secondary)
                        .onSubmit {
                            let t = newChild.trimmingCharacters(in: .whitespaces)
                            guard !t.isEmpty else { return }
                            model.quickCreate(t, status: .todo, parentID: issue.id, extra: issue.projectId.map { ["projectId": .text($0)] } ?? [:])
                            newChild = ""
                        }
                }
                .padding(.trailing, Space.m).frame(minHeight: Target.minimum)
            }
            .cardSurface(.rows)
        }
    }

    private func subIssueLabel(_ k: Issue) -> some View {
        HStack(spacing: Space.s) {
            Text(k.title).lineLimit(1).strikethrough(k.status.isClosed).foregroundStyle(k.status.isClosed ? ThemeColor.dim : ThemeColor.text)
            Spacer(minLength: Space.s)
            Text(k.identifier).textRole(.figureSmall).foregroundStyle(ThemeColor.dim)
        }
        .contentShape(Rectangle())
    }

    // MARK: actions

    private var actions: some View {
        HStack(spacing: Space.s) {
            if issue.status == .done {
                Button { model.setStatus(issue, .todo) } label: { SwiftUI.Label("Reopen", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.primary)
            } else {
                Button { model.setStatus(issue, .done) } label: { SwiftUI.Label("Mark Complete", systemImage: "checkmark") }
                    .buttonStyle(.primary)
            }
            Menu {
                Button { model.setStatus(issue, .canceled) } label: { SwiftUI.Label("Cancel issue", systemImage: "xmark.circle") }
                Button { model.setStatus(issue, .duplicate) } label: { SwiftUI.Label("Mark as duplicate", systemImage: "equal.circle") }
                Divider()
                Button(role: .destructive) { model.delete(issue); dismiss() } label: { SwiftUI.Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").frame(width: Target.minimum - 2 * Space.m)
            }
            .menuStyle(.button).buttonStyle(.secondary).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More actions")
        }
    }
}

struct DuePopover: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(model.options(.due, for: issue)) { o in
                Button { model.choose(o); close() } label: { Text(o.title).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain)
            }
            Divider()
            DatePicker("", selection: Binding {
                issue.dueDate.flatMap { Ledger.date(fromDay: $0) } ?? Date()
            } set: { model.setDue(issue, Ledger.day($0)) }, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
        }
        .padding(Space.m).frame(width: 280).presentationCompactAdaptation(.popover)
    }
}

struct MarkdownPreview: View {
    let text: String
    var body: some View {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Nothing to preview").foregroundStyle(ThemeColor.faint)
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in render(line) }
            }
            .textSelection(.enabled)
        }
    }

    @ViewBuilder private func render(_ line: String) -> some View {
        let t = line.trimmingCharacters(in: .whitespaces)
        if let h = t.range(of: #"^#{1,6} "#, options: .regularExpression) {
            let level = t.distance(from: t.startIndex, to: h.upperBound) - 1
            inline(String(t[h.upperBound...])).font(level == 1 ? .title3.bold() : .headline)
        } else if t.hasPrefix("- [ ] ") || t.hasPrefix("- [x] ") {
            HStack(alignment: .top, spacing: Space.s) { Image(systemName: t.hasPrefix("- [x]") ? "checkmark.square.fill" : "square").foregroundStyle(ThemeColor.dim); inline(String(t.dropFirst(6))) }
        } else if t.hasPrefix("- ") || t.hasPrefix("* ") {
            HStack(alignment: .top, spacing: Space.s) { Text("•").foregroundStyle(ThemeColor.dim); inline(String(t.dropFirst(2))) }
        } else if t.isEmpty {
            Spacer().frame(height: Space.xs)
        } else {
            inline(line)
        }
    }

    private func inline(_ s: String) -> Text {
        let a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        return Text(a)
    }
}
