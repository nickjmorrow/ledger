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
        VStack(spacing: 0) {
            row("Status", symbol: "circle.dashed", hint: "S") { menu(.status) { Text(issue.status.title) } icon: { StatusGlyph(status: issue.status) } }
            row("Priority", symbol: "arrow.up", hint: "P") { menu(.priority) { Text((Priority(rawValue: issue.priority) ?? .none).title) } icon: { PriorityGlyph(priority: issue.priority) } }
            row("Labels", symbol: "tag", hint: "L") { labelsMenu }
            row("Project", symbol: "folder") { projectMenu }
            row("Cycle", symbol: "clock") { cycleMenu }
            row("Due date", symbol: "calendar", hint: "D") { dueButton }
            row("Parent", symbol: "arrow.turn.left.up") { parentButton }
            row("Repeat", symbol: "repeat", last: true) { recurrence }
        }
        .cardSurface(.rows)
    }

    private func row<C: View>(_ name: String, symbol: String, hint: String? = nil, last: Bool = false, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol).foregroundStyle(ThemeColor.dim).frame(width: Space.l).accessibilityHidden(true)
            Text(name).foregroundStyle(ThemeColor.dim)
            #if os(macOS)
            if let hint { KeyHint(hint) }
            #endif
            Spacer(minLength: Space.s)
            content()
        }
        .textRole(.secondary)
        .padding(.horizontal, Space.m).frame(minHeight: Target.minimum)
        .overlay(alignment: .bottom) { if !last { Divider().overlay(ThemeColor.line) } }
    }

    private func menu<T: View, I: View>(_ kind: PickerKind, @ViewBuilder _ label: () -> T, @ViewBuilder icon: () -> I) -> some View {
        Menu {
            ForEach(model.options(kind, for: issue)) { o in
                Button { model.choose(o) } label: {
                    Text("\(o.selected ? "✓ " : "")\(o.title)\(o.hint.map { "    \($0)" } ?? "")")
                }
            }
        } label: { HStack(spacing: Space.s) { icon(); label() }.foregroundStyle(ThemeColor.text) }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private var labelsMenu: some View {
        let mine = issue.labels.compactMap { model.label($0) }
        return Menu {
            if model.labels.isEmpty { Text("No labels yet") }
            ForEach(model.labels) { l in
                Toggle(l.name, isOn: Binding { issue.labels.contains(l.id) } set: { _ in model.toggleLabel(issue, l.id) })
            }
            #if os(macOS)
            Divider()
            SettingsLink { Text("Manage Labels…") }
            #endif
        } label: {
            if mine.isEmpty { Text("None").foregroundStyle(ThemeColor.faint) }
            else { HStack(spacing: Space.xs) { ForEach(mine) { Chip($0.name, color: .stored($0.color)) } } }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private var projectMenu: some View {
        Menu {
            Button("No project") { model.setProject(issue, nil) }
            ForEach(model.projects) { p in Button("\(issue.projectId == p.id ? "✓ " : "")\(p.name)") { model.setProject(issue, p.id) } }
        } label: {
            if let p = model.project(issue.projectId) {
                HStack(spacing: Space.xs) { Circle().fill(Color.stored(p.color)).frame(width: 8, height: 8).accessibilityHidden(true); Text(p.name).foregroundStyle(ThemeColor.text) }
            } else { Text("None").foregroundStyle(ThemeColor.faint) }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private var cycleMenu: some View {
        Menu {
            Button("No cycle") { model.setCycle(issue, nil) }
            ForEach(model.cycles.prefix(8)) { c in
                Button("\(issue.cycleId == c.id ? "✓ " : "")Cycle \(c.number)  \(Format.range(c))\(c.id == model.currentCycleID ? "  (current)" : "")") { model.setCycle(issue, c.id) }
            }
        } label: {
            if let c = model.cycle(issue.cycleId) { Text("Cycle \(c.number)").foregroundStyle(ThemeColor.text) } else { Text("None").foregroundStyle(ThemeColor.faint) }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private var dueButton: some View {
        Button { dueOpen = true } label: {
            if let d = issue.dueDate { Text(Format.due(d)).foregroundStyle(Format.isOverdue(issue) ? ThemeColor.danger : ThemeColor.text) }
            else { Text("None").foregroundStyle(ThemeColor.faint) }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $dueOpen) { DuePopover(issue: issue, close: { dueOpen = false }) }
    }

    private var parentButton: some View {
        Button { parentOpen = true } label: {
            if let p = model.issue(issue.parentId) { Text("\(p.identifier) \(p.title)").lineLimit(1).foregroundStyle(ThemeColor.text) }
            else { Text("None").foregroundStyle(ThemeColor.faint) }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $parentOpen) { ParentPopover(issue: issue, close: { parentOpen = false }) }
    }

    private var recurrence: some View {
        let r = issue.recurrence
        return HStack(spacing: Space.s) {
            Menu {
                Button("Does not repeat") { model.setRecurrence(issue, nil) }
                ForEach([("Daily", Recurrence.Unit.day), ("Weekly", .week), ("Monthly", .month)], id: \.1) { name, unit in
                    Button("\(r?.every == unit ? "✓ " : "")\(name)") { model.setRecurrence(issue, Recurrence(every: unit, interval: r?.interval ?? 1)) }
                }
            } label: {
                Text(r.map { "Every \($0.interval == 1 ? "" : "\($0.interval) ")\($0.every.rawValue)\($0.interval == 1 ? "" : "s")" } ?? "None")
                    .foregroundStyle(r == nil ? ThemeColor.faint : ThemeColor.text)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            if let r {
                Stepper("", value: Binding { r.interval } set: { model.setRecurrence(issue, Recurrence(every: r.every, interval: max($0, 1))) }, in: 1...30).labelsHidden()
            }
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

/// The key that sets a property from the keyboard, drawn as a small key cap.
struct KeyHint: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key).textRole(.figureSmall).foregroundStyle(ThemeColor.faint)
            .padding(.horizontal, Space.xs).background(ThemeColor.field, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            .accessibilityLabel("Shortcut \(key)")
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

struct ParentPopover: View {
    @Environment(LedgerModel.self) private var model
    let issue: Issue
    let close: () -> Void
    @State private var query = ""
    var body: some View {
        let hits: [Issue] = {
            let all = model.issues.filter { $0.id != issue.id && $0.parentId != issue.id }
            let q = query.trimmingCharacters(in: .whitespaces)
            let ranked = q.isEmpty ? all.filter { !$0.status.isClosed }.sorted { ($0.number ?? 0) > ($1.number ?? 0) } : all.compactMap { i in
                (Fuzzy.score(q.replacingOccurrences(of: "mor-", with: "", options: .caseInsensitive), in: "\(i.number ?? 0) \(i.title)")).map { (i, $0) }
            }.sorted { $0.1 > $1.1 }.map(\.0)
            return Array(ranked.prefix(12))
        }()
        VStack(alignment: .leading, spacing: Space.s) {
            TextField("Parent issue", text: $query).textFieldStyle(.roundedBorder)
            if issue.parentId != nil { Button("Remove parent") { model.setParent(issue, nil); close() }.buttonStyle(.plain).foregroundStyle(ThemeColor.danger) }
            ForEach(hits) { i in
                Button { model.setParent(issue, i.id); close() } label: {
                    Text("\(i.identifier)  \(i.title)").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
            }
        }
        .padding(Space.m).frame(width: 320).presentationCompactAdaptation(.popover)
    }
}

/// Markdown as written: headings, bullets and checkboxes by line, bold, italic, code and links inside lines (AttributedString).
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
