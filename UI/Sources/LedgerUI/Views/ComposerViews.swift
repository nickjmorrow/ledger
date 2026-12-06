import LedgerCore
import SharedUI
import SwiftUI

/// What the title's words were read as. Tapping a date, priority or repeat chip switches that reading off, so its words stay in the title.
private struct ParsedChips: View {
    @Environment(LedgerModel.self) private var model
    let parsed: QuickAdd
    @Binding var ignored: Set<QuickAdd.Field>

    var body: some View {
        HStack(spacing: Space.s) {
            if let p = parsed.priority { chip(Priority(rawValue: p)?.title ?? "", .priority) }
            if let d = parsed.due { chip(Format.due(d), .due) }
            if let r = parsed.recurrence { chip("Every \(r.interval == 1 ? "" : "\(r.interval) ")\(r.every.rawValue)\(r.interval == 1 ? "" : "s")", .repeats) }
            ForEach(parsed.labelIds, id: \.self) { id in if let l = model.label(id) { Chip(l.name, color: .stored(l.color)) } }
        }
    }

    private func chip(_ s: String, _ field: QuickAdd.Field) -> some View {
        Button { ignored.insert(field) } label: { Chip(s, tone: .accent) }
            .buttonStyle(.pressable).help("Keep these words in the title instead")
            .accessibilityHint("Keeps these words in the title instead")
    }
}

/// New issue: title first (plain words like "tomorrow high priority" and shorthand work, see `QuickAdd`), optional notes, a few properties. ⌘Return saves.
struct NewIssueView: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var status: Status
    @State private var priority = 0
    @State private var projectID: String?
    @State private var labelIDs: [String] = []
    @State private var due: String?
    @State private var ignored: Set<QuickAdd.Field> = []
    @FocusState private var focused: Bool

    init(status: Status) { _status = State(initialValue: status) }

    var body: some View {
        let q = QuickAdd.parse(title, labels: model.labels, ignoring: ignored)
        VStack(alignment: .leading, spacing: Space.m) {
            Text("New issue").textRole(.headline)
            TextField("Issue title", text: $title).textFieldStyle(.plain).textRole(.title)
                .focused($focused).onSubmit(save)
            if q.due != nil || q.priority != nil || q.recurrence != nil || !q.labelIds.isEmpty { ParsedChips(parsed: q, ignored: $ignored) }
            TextField("Add notes (Markdown)", text: $notes, axis: .vertical).textFieldStyle(.plain).lineLimit(3...8).foregroundStyle(ThemeColor.dim)
            HStack(spacing: Space.s) {
                Menu {
                    ForEach(Status.allCases, id: \.self) { s in Button { status = s } label: { Text(s.title) } }
                } label: { HStack(spacing: Space.xs) { StatusGlyph(status: status); Text(status.title) } }
                Menu {
                    ForEach([1, 2, 3, 4, 0], id: \.self) { p in Button(Priority(rawValue: p)!.title) { priority = p } }
                } label: { HStack(spacing: Space.xs) { PriorityGlyph(priority: priority); Text(Priority(rawValue: priority)!.title) } }
                Menu {
                    Button("No project") { projectID = nil }
                    ForEach(model.projects) { p in Button(p.name) { projectID = p.id } }
                } label: { Text(model.project(projectID)?.name ?? "Project") }
                Menu {
                    ForEach(model.labels) { l in Toggle(l.name, isOn: Binding { labelIDs.contains(l.id) } set: { on in if on { labelIDs.append(l.id) } else { labelIDs.removeAll { $0 == l.id } } }) }
                } label: { Text(labelIDs.isEmpty ? "Labels" : "\(labelIDs.count) labels") }
                Menu {
                    ForEach([("Today", 0), ("Tomorrow", 1), ("In a week", 7)], id: \.1) { n, d in
                        Button(n) { due = Ledger.day(Calendar.current.date(byAdding: .day, value: d, to: Date())!) }
                    }
                    Button("No due date") { due = nil }
                } label: { Text(due.map { Format.due($0) } ?? "Due") }
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).textRole(.secondary).foregroundStyle(ThemeColor.dim)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.secondary(fills: false))
                Button("Create issue") { save() }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.primary(compact: true))
                    .disabled(q.title.isEmpty && title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Space.l)
        #if os(macOS)
        .frame(width: 560)
        #endif
        .background(ThemeColor.bar)
        .windowTheme()
        .onAppear { focused = true }
    }

    private func save() {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        var extra: [String: SyncValue] = [:]
        if priority != 0 { extra["priority"] = .int(Int64(priority)) }
        if let due { extra["dueDate"] = .text(due) }
        if !labelIDs.isEmpty { extra["labels"] = .text(String(decoding: (try? JSONEncoder().encode(labelIDs)) ?? Data("[]".utf8), as: UTF8.self)) }
        if let i = model.quickCreate(title, status: status, notes: notes, projectID: projectID, extra: extra, ignoring: ignored) { model.select(i.id) }
        dismiss()
    }
}

/// The iPhone's quick add: just a title (plain words and shorthand work), status Inbox, one thumb.
struct QuickAddSheet: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var ignored: Set<QuickAdd.Field> = []
    @FocusState private var focused: Bool
    var status: Status = .inbox

    var body: some View {
        let q = QuickAdd.parse(title, labels: model.labels, ignoring: ignored)
        VStack(alignment: .leading, spacing: Space.m) {
            SheetHeader("New issue", doneTitle: "Add", doneDisabled: title.trimmingCharacters(in: .whitespaces).isEmpty,
                        onCancel: { dismiss() }, onDone: add)
            TextField("Title   (tomorrow, high priority, #label)", text: $title).focused($focused).onSubmit(add)
                .textFieldStyle(.plain).textRole(.title).submitLabel(.done)
            ParsedChips(parsed: q, ignored: $ignored)
            Spacer(minLength: 0)
        }
        .padding(Space.l).background(ThemeColor.bar)
        .onAppear { focused = true }
    }

    private func add() {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.quickCreate(title, status: status, ignoring: ignored)
        dismiss()
    }
}

struct ProjectEditor: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project?
    @State private var name = ""
    @State private var color = StoredColor.swatches[0]
    @State private var notes = ""
    @State private var status = "active"

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            #if os(iOS)
            SheetHeader(project == nil ? "New project" : "Edit project", doneTitle: "Save", doneDisabled: name.trimmingCharacters(in: .whitespaces).isEmpty,
                        onCancel: { dismiss() }, onDone: save)
            #else
            Text(project == nil ? "New project" : "Edit project").textRole(.headline)
            #endif
            TextField("Name", text: $name).fieldSurface()
            TextField("Description", text: $notes, axis: .vertical).lineLimit(2...5).fieldSurface()
            HStack {
                ForEach(Array(StoredColor.swatches.enumerated()), id: \.element) { n, c in
                    Button { color = c } label: {
                        Circle().fill(Color.stored(c)).frame(width: 20, height: 20)
                            .overlay { if c == color { Circle().stroke(ThemeColor.text, lineWidth: 2).padding(-3) } }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Color \(n + 1)").accessibilityAddTraits(c == color ? .isSelected : [])
                }
            }
            Picker("Status", selection: $status) { ForEach(["active", "paused", "completed"], id: \.self) { Text($0.capitalized).tag($0) } }
            #if os(iOS)
            if let project { Button("Delete project", role: .destructive) { model.deleteProject(project.id); dismiss() }.buttonStyle(.secondary) }
            #else
            HStack {
                if let project { Button("Delete", role: .destructive) { model.deleteProject(project.id); dismiss() } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.secondary(fills: false))
                Button("Save", action: save)
                    .keyboardShortcut(.return, modifiers: .command).buttonStyle(.primary(compact: true)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            #endif
        }
        .padding(Space.l).frame(minWidth: 320).background(ThemeColor.bar)
        .windowTheme()
        .onAppear {
            if let project { name = project.name; color = project.color; notes = project.description; status = project.status }
        }
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.saveProject(id: project?.id, name: name.trimmingCharacters(in: .whitespaces), color: color, description: notes, status: status)
        dismiss()
    }
}

public struct SettingsView: View {
    @Environment(LedgerModel.self) private var model
    @State private var url = ""
    @State private var token = ""
    @State private var host = ""

    public init() {}

    public var body: some View {
        Form {
            Section("Sync") {
                TextField("Hub URL", text: $url, prompt: Text("http://hub-host:8455"))
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    #endif
                SecureField("Token", text: $token)
                TextField("Host header (only when connecting by IP)", text: $host)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    #endif
                HStack {
                    Button("Save") { model.saveSettings(SyncSettings(url: url, token: token, hostHeader: host)) }
                        .disabled(!SyncSettings(url: url, token: token, hostHeader: host).isValid)
                    if model.syncConfigured && model.settings != nil { Button("Reset to defaults") { model.clearSettings(); load() } }
                }
            }
            LabelsSection()
            Section("Status") {
                LabeledContent("Last sync", value: model.lastSync.map { DisplayFormat.ago($0) } ?? "never")
                if let e = model.syncError { Text(e).foregroundStyle(ThemeColor.danger) }
                Button { Task { await model.syncNow() } } label: { model.syncing ? AnyView(ProgressView()) : AnyView(Text("Sync now")) }
                    .disabled(model.syncing || !model.syncConfigured)
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden).background(ThemeColor.bar, ignoresSafeAreaEdges: .all)
        #if os(macOS)
        .frame(width: 460)
        #endif
        .windowTheme()
        .onAppear(perform: load)
    }

    private func load() {
        url = model.settings?.url ?? ""; token = model.settings?.token ?? ""; host = model.settings?.hostHeader ?? ""
    }
}

/// Labels live here rather than in the sidebar: rename, recolour, delete and add.
private struct LabelsSection: View {
    @Environment(LedgerModel.self) private var model
    @State private var newName = ""

    var body: some View {
        Section("Labels") {
            ForEach(model.labels) { l in LabelRow(label: l) }
            HStack {
                TextField("New label", text: $newName).onSubmit(add)
                Button("Add", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func add() { model.createLabel(newName); newName = "" }
}

private struct LabelRow: View {
    @Environment(LedgerModel.self) private var model
    let label: LedgerCore.Label
    @State private var name: String

    init(label: LedgerCore.Label) { self.label = label; _name = State(initialValue: label.name) }

    var body: some View {
        HStack(spacing: Space.s) {
            Menu {
                ForEach(StoredColor.swatches, id: \.self) { hex in
                    Button { model.updateLabel(label.id, color: hex) } label: { Text(hex == label.color ? "✓ \(hex)" : hex) }
                }
            } label: { Circle().fill(Color.stored(label.color)).frame(width: 12, height: 12).accessibilityLabel("Color") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Colour")
            TextField("Name", text: $name).onSubmit { model.updateLabel(label.id, name: name) }
            Button(role: .destructive) { model.deleteLabel(label.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Delete label").accessibilityLabel("Delete label")
        }
        .onChange(of: label.name) { _, n in name = n }
    }
}
