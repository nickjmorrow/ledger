import Foundation
import GRDB
import LedgerCore
import Observation
import os
import SharedUI

public enum Scope: Hashable, Sendable {
    case inbox, today, cycle(String?), all, projects, project(String), label(String), view(String)

    /// Kept in UserDefaults so the app comes back on the same screen after a relaunch (LiveReload included). A saved
    /// view isn't kept: it opens through `go`, which needs the views loaded.
    var stored: String? {
        switch self {
        case .inbox: "inbox"
        case .today: "today"
        case let .cycle(id): "cycle:" + (id ?? "")
        case .all: "all"
        case .projects: "projects"
        case let .project(id): "project:" + id
        case let .label(id): "label:" + id
        case .view: nil
        }
    }

    init?(stored: String) {
        let (kind, id) = stored.firstIndex(of: ":").map { (String(stored[..<$0]), String(stored[stored.index(after: $0)...])) } ?? (stored, "")
        switch kind {
        case "inbox": self = .inbox
        case "today": self = .today
        case "cycle": self = .cycle(id.isEmpty ? nil : id)
        case "all": self = .all
        case "projects": self = .projects
        case "project" where !id.isEmpty: self = .project(id)
        case "label" where !id.isEmpty: self = .label(id)
        default: return nil
        }
    }
}

public enum Layout: String, Sendable { case list, board }
public enum PickerKind: String, CaseIterable, Sendable { case status, priority, label, due }

/// The app's state: the database, lists kept current by GRDB, what's selected and open, and sync.
@MainActor @Observable
public final class LedgerModel {
    public let ledger: Ledger

    // Data, kept current by observation.
    public private(set) var issues: [Issue] = []
    public private(set) var labels: [Label] = []
    public private(set) var projects: [Project] = []
    public private(set) var cycles: [Cycle] = []
    public private(set) var views: [SavedView] = []
    public private(set) var currentCycleID: String?
    @ObservationIgnored private var byID: [String: Issue] = [:]
    @ObservationIgnored private var childrenOf: [String: [Issue]] = [:]

    // What's on screen.
    public var scope: Scope = .cycle(nil) { didSet { defaults.set(scope.stored, forKey: "scope") } }
    public var layout: Layout = .list { didSet { defaults.set(layout.rawValue, forKey: "layout") } }
    public var filter = ViewFilter()
    public var selectedID: String? { didSet { defaults.set(selectedID, forKey: "selectedID") } }
    public var detailOpen = false { didSet { defaults.set(detailOpen, forKey: "detailOpen") } }
    public var searchText = "" { didSet { refreshSearch() } }
    public var searchFocus = 0
    public var searchFocused = false
    public var collapsed: Set<Status> = IssueGrouping.collapsedByDefault
    /// Bumped when board columns change, so views reading them (from UserDefaults) redraw.
    var columnsVersion = 0
    public var palette = false
    public var picker: PickerKind?
    public var pickerIndex = 0
    public var composing = false
    public var composeStatus: Status = .inbox
    public var deleting: Issue?
    public var error: String?
    /// Set when the lists couldn't be read from the database; what's on screen may be out of date until `reload()` works.
    public private(set) var loadError: String?
    @ObservationIgnored private var searchHits: Set<String> = []

    // Sync.
    public private(set) var syncing = false
    public private(set) var lastSync: Date?
    public private(set) var syncError: String?
    public private(set) var settings: SyncSettings?
    @ObservationIgnored var transport: SyncTransport?
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private let syncDelay: Duration
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var observation: AnyDatabaseCancellable?
    @ObservationIgnored private var observationGeneration = 0
    @ObservationIgnored private var observing = false

    public init(ledger: Ledger, settings: SyncSettings? = nil, transport: SyncTransport? = nil, defaults: UserDefaults = .standard, syncDelay: Duration = .seconds(2)) {
        self.ledger = ledger
        self.defaults = defaults
        self.syncDelay = syncDelay
        self.settings = settings
        self.transport = transport ?? settings?.transport()
        layout = Layout(rawValue: defaults.string(forKey: "layout") ?? "") ?? .list
        scope = defaults.string(forKey: "scope").flatMap(Scope.init(stored:)) ?? .cycle(nil)
        selectedID = defaults.string(forKey: "selectedID")
        detailOpen = selectedID != nil && defaults.bool(forKey: "detailOpen")
        rollCycles()
        refresh()
    }

    /// GRDB ends an observation at its first error, so the next successful read starts a new one. An error from an older
    /// observation that arrives after that is ignored, so the notice doesn't come back for a failure already recovered from.
    private func observe() {
        observing = true
        observationGeneration += 1
        let generation = observationGeneration
        observation = ValueObservation.tracking { try Self.snapshot($0) }
            .start(in: ledger.db, onError: { [weak self] e in
                Task { @MainActor in
                    guard let self, generation == self.observationGeneration else { return }
                    self.observing = false
                    self.readFailed(e, during: "observing lists")
                }
            },
                   onChange: { [weak self] s in MainActor.assumeIsolated { self?.load(s); self?.loadError = nil } })
    }

    /// The database at $LEDGER_DB, else the app's Application Support folder, with sync from Settings, Info.plist or sync.json.
    /// A $LEDGER_DB database is a scratch copy: it doesn't sync (so it can't reach the real hub) unless $LEDGER_SYNC=1.
    ///
    /// Debug and simulator builds set the Info.plist key LedgerStore to "sample" (App/project.yml). They open a separate
    /// "Ledger Sample" folder seeded with made-up issues and their own defaults, and they sync only to a hub passed on the
    /// xcodebuild line (the Info.plist keys), never to the saved Settings or sync.json that a real install uses.
    public static func openDefault(defaults: UserDefaults = .standard, info: [String: Any]? = Bundle.main.infoDictionary) throws -> LedgerModel {
        let env = ProcessInfo.processInfo.environment
        let sample = isSampleBuild(info)
        let defaults = sample ? (UserDefaults(suiteName: "ledger.sample") ?? defaults) : defaults
        let settings = sample ? SyncSettings.fromInfo(info) : SyncSettings.resolve(defaults: defaults, info: info)
        if let p = env["LEDGER_DB"], !p.isEmpty {
            return LedgerModel(ledger: try Ledger(path: p), settings: env["LEDGER_SYNC"] == "1" ? settings : nil, defaults: defaults)
        }
        let dir = sample ? SyncSettings.supportDirectory(name: "Ledger Sample") : SyncSettings.supportDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ledger = try Ledger(path: dir.appendingPathComponent("ledger.sqlite").path)
        if sample { try SampleData.seed(ledger) }
        return LedgerModel(ledger: ledger, settings: settings, defaults: defaults)
    }

    /// True for Debug and simulator builds (Info.plist LedgerStore = "sample").
    public nonisolated static func isSampleBuild(_ info: [String: Any]?) -> Bool { (info?["LedgerStore"] as? String) == "sample" }

    struct Snapshot { var issues: [Issue], labels: [Label], projects: [Project], cycles: [Cycle], views: [SavedView] }

    nonisolated static func snapshot(_ db: DatabaseQueue) throws -> Snapshot { try db.read { try snapshot($0) } }
    nonisolated static func snapshot(_ db: Database) throws -> Snapshot {
        Snapshot(
            issues: try Issue.fetchAll(db, sql: "SELECT * FROM issues WHERE deleted = 0 AND archivedAt IS NULL"),
            labels: try Label.fetchAll(db, sql: "SELECT * FROM labels WHERE deleted = 0 ORDER BY name"),
            projects: try Project.fetchAll(db, sql: "SELECT * FROM projects WHERE deleted = 0 ORDER BY name"),
            cycles: try Cycle.fetchAll(db, sql: "SELECT * FROM cycles WHERE deleted = 0 ORDER BY number DESC"),
            views: try SavedView.fetchAll(db, sql: "SELECT * FROM savedViews WHERE deleted = 0 ORDER BY sortOrder, name"))
    }

    static let loadFailedMessage = "What you see may be out of date."

    /// The retry behind the "couldn't load" notice.
    public func reload() { refresh() }

    /// Reads the lists. A failed read keeps what's on screen and says so, rather than leaving a stale list that looks current;
    /// a good one clears the notice and, if a failure had ended the observation, starts it again so the lists stay current.
    func refresh() {
        do {
            load(try Self.snapshot(ledger.db))
            loadError = nil
            if !observing { observe() }
        } catch { readFailed(error, during: "reading lists") }
    }

    private func readFailed(_ e: Error, during step: StaticString) {
        loadError = Self.loadFailedMessage
        AppLog.store.failed(step, e)
    }

    /// Shows a failed write to the person (the alert) and logs its kind with the record's id, never its text.
    private func writeFailed(_ e: Error, _ action: StaticString, id: String? = nil) {
        error = "\(e)"
        AppLog.store.failed(action, id: id, e)
    }

    /// Opens or rolls cycles. A failure keeps the cycle we had: the lists still work, the cycle header may lag a day.
    /// A synced model moves unfinished work only after a pull (`pulled`), so a device that was closed a while can't push
    /// its old copy of an issue over a newer edit from elsewhere; until then it only opens the cycles.
    private func rollCycles(pulled: Bool = false) {
        do {
            currentCycleID = try (transport == nil || pulled ? ledger.rollCycles() : ledger.openCycles()).id
        } catch { AppLog.store.failed("rolling cycles", error) }
    }

    func load(_ s: Snapshot) {
        issues = s.issues; labels = s.labels; projects = s.projects; cycles = s.cycles; views = s.views
        byID = Dictionary(uniqueKeysWithValues: s.issues.map { ($0.id, $0) })
        childrenOf = Dictionary(grouping: s.issues.filter { $0.parentId != nil }, by: { $0.parentId! })
        if let id = selectedID, byID[id] == nil { selectedID = nil; detailOpen = false }
        refreshSearch()
    }

    // MARK: lookups

    /// Reading `issues` first makes views that look one issue up redraw when it changes (the index itself isn't observed).
    public func issue(_ id: String?) -> Issue? { _ = issues; return id.flatMap { byID[$0] } }
    public func label(_ id: String) -> Label? { labels.first { $0.id == id } }
    public func project(_ id: String?) -> Project? { id.flatMap { id in projects.first { $0.id == id } } }
    public func cycle(_ id: String?) -> Cycle? { id.flatMap { id in cycles.first { $0.id == id } } }
    public func children(of id: String) -> [Issue] { _ = issues; return IssueGrouping.sorted(childrenOf[id] ?? [], closed: false) }
    public var selected: Issue? { issue(selectedID) }
    public var currentCycle: Cycle? { cycle(currentCycleID) }
    public func projectCounts(_ id: String) -> (open: Int, total: Int) {
        let mine = issues.filter { $0.projectId == id }
        return (mine.filter { !$0.status.isClosed }.count, mine.count)
    }

    // MARK: what the list shows

    public var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    func refreshSearch() {
        let t = searchText.trimmingCharacters(in: .whitespaces)
        var f = IssueFilter(); f.text = t; f.limit = 1000
        guard !t.isEmpty else { searchHits = []; return }
        do { searchHits = Set(try ledger.issues(f).map(\.id)) } catch {
            // A failed search shows no matches; there's nothing to retry but typing again.
            searchHits = []
            AppLog.store.failed("search", error)
        }
    }

    public var scopeIssues: [Issue] {
        switch scope {
        case .inbox: return issues.filter { $0.status == .inbox }
        case .today: return issues.filter { $0.status == .today }
        case let .cycle(id): let c = id ?? currentCycleID; return issues.filter { $0.cycleId == c }
        case let .project(id): return issues.filter { $0.projectId == id }
        case let .label(id): return issues.filter { $0.labels.contains(id) }
        case .all, .projects, .view: return issues
        }
    }

    public var visible: [Issue] {
        let today = Ledger.day()
        let base = searching ? issues.filter { searchHits.contains($0.id) } : scopeIssues
        return filter.isEmpty ? base : base.filter { filter.matches($0, today: today) }
    }

    public var groups: [IssueGrouping.Group] { IssueGrouping.group(visible) }
    /// The Inbox is one status, so it's a plain list: no board, no group headers.
    public var isPlainList: Bool { scope == .inbox && !searching }
    /// Issue ids in the order J and K walk them: expanded groups only.
    public var navigationOrder: [String] { groups.filter { !collapsed.contains($0.status) }.flatMap { $0.issues.map(\.id) } }

    public var title: String {
        if searching { return "Search" }
        switch scope {
        case .inbox: return "Inbox"
        case .today: return "Today"
        case let .cycle(id): return cycle(id ?? currentCycleID).map { "Cycle \($0.number)" } ?? "Cycle"
        case .all: return "All Issues"
        case .projects: return "Projects"
        case let .project(id): return project(id)?.name ?? "Project"
        case let .label(id): return label(id)?.name ?? "Label"
        case let .view(id): return views.first { $0.id == id }?.name ?? "View"
        }
    }

    public func count(_ s: Scope) -> Int {
        switch s {
        case .inbox: return issues.filter { $0.status == .inbox }.count
        case .today: return issues.filter { $0.status == .today }.count
        default: return 0
        }
    }

    // MARK: navigation

    public func go(_ s: Scope) {
        scope = s
        searchText = ""
        filter = ViewFilter()
        if case let .view(id) = s, let v = views.first(where: { $0.id == id }) {
            filter = ViewFilter.decode(v.filter)
            layout = Layout(rawValue: v.layout) ?? layout
        }
        selectedID = nil; detailOpen = false
    }

    public func select(_ id: String?, open: Bool = false) {
        selectedID = id
        if open { detailOpen = id != nil } else if id == nil { detailOpen = false }
    }

    public func move(_ by: Int) {
        let order = navigationOrder
        guard !order.isEmpty else { return }
        let i = selectedID.flatMap { order.firstIndex(of: $0) }
        select(order[min(max((i ?? (by > 0 ? -1 : order.count)) + by, 0), order.count - 1)], open: detailOpen)
    }

    public func compose(status: Status? = nil) {
        composeStatus = status ?? { if case .today = scope { return .today } else { return .inbox } }()
        composing = true
    }

    public func toggleCollapsed(_ s: Status) { if collapsed.contains(s) { collapsed.remove(s) } else { collapsed.insert(s) } }

    // MARK: board columns (kept per screen on this device)

    /// Every cycle shares one layout, as do all projects and all labels; each saved view has its own.
    var columnsKey: String {
        switch scope {
        case .inbox: return "inbox"
        case .today: return "today"
        case .cycle: return "cycle"
        case .all, .projects: return "all"
        case .project: return "project"
        case .label: return "label"
        case let .view(id): return "view:\(id)"
        }
    }

    public var boardColumns: [Status] {
        _ = columnsVersion
        let saved = (defaults.dictionary(forKey: "boardColumns") as? [String: [String]])?[columnsKey]
        return saved.map { $0.compactMap(Status.init(rawValue:)) } ?? BoardColumns.defaults(for: columnsKey)
    }
    public var hiddenColumns: [Status] { BoardColumns.hidden(boardColumns) }

    func setColumns(_ c: [Status]) {
        var all = defaults.dictionary(forKey: "boardColumns") as? [String: [String]] ?? [:]
        all[columnsKey] = c.map(\.rawValue)
        defaults.set(all, forKey: "boardColumns")
        columnsVersion += 1
    }

    public func hideColumn(_ s: Status) { setColumns(boardColumns.filter { $0 != s }) }
    public func showColumn(_ s: Status) { if !boardColumns.contains(s) { setColumns(boardColumns + [s]) } }
    public func toggleColumn(_ s: Status) { if boardColumns.contains(s) { hideColumn(s) } else { showColumn(s) } }
    public func moveColumn(_ s: Status, to target: Status?) { setColumns(BoardColumns.moving(s, to: target, in: boardColumns)) }
    public func shiftColumn(_ s: Status, by: Int) { setColumns(BoardColumns.shifting(s, by: by, in: boardColumns)) }
    public func resetColumns() {
        var all = defaults.dictionary(forKey: "boardColumns") as? [String: [String]] ?? [:]
        all[columnsKey] = nil
        defaults.set(all, forKey: "boardColumns")
        columnsVersion += 1
    }

    // MARK: edits (each one is written, then synced shortly after)

    @discardableResult
    public func edit(_ id: String, _ fields: [String: SyncValue]) -> Issue? {
        do { let i = try ledger.edit(id, fields); localEdit(); return i } catch { writeFailed(error, "edit", id: id); return nil }
    }

    public func setStatus(_ i: Issue, _ s: Status) { edit(i.id, ["status": .text(s.rawValue)]) }
    public func setPriority(_ i: Issue, _ p: Int) { edit(i.id, ["priority": .int(Int64(p))]) }
    public func setDue(_ i: Issue, _ day: String?) { edit(i.id, ["dueDate": day.map { .text($0) } ?? .null]) }
    public func setProject(_ i: Issue, _ id: String?) { edit(i.id, ["projectId": id.map { .text($0) } ?? .null]) }
    public func setCycle(_ i: Issue, _ id: String?) { edit(i.id, ["cycleId": id.map { .text($0) } ?? .null]) }
    public func setParent(_ i: Issue, _ id: String?) { edit(i.id, ["parentId": id.map { .text($0) } ?? .null]) }
    public func setRecurrence(_ i: Issue, _ r: Recurrence?) {
        // Encoding a Recurrence (an enum and an Int) can't fail.
        edit(i.id, ["recur": r.flatMap { try? String(decoding: JSONEncoder().encode($0), as: UTF8.self) }.map { .text($0) } ?? .null])
    }
    public func toggleLabel(_ i: Issue, _ lid: String) {
        var l = i.labels
        if let at = l.firstIndex(of: lid) { l.remove(at: at) } else { l.append(lid) }
        edit(i.id, ["labels": .text(String(decoding: (try? JSONEncoder().encode(l)) ?? Data("[]".utf8), as: UTF8.self))]) // [String] always encodes
    }

    @discardableResult
    public func create(title: String, status: Status = .inbox, _ more: [String: SyncValue] = [:]) -> Issue? {
        var f = more
        f["status"] = .text(status.rawValue)
        do {
            let i = try ledger.createIssue(title: title, f)
            localEdit()
            return i
        } catch { writeFailed(error, "create issue"); return nil }
    }

    /// A new issue from the composer or quick add; `text` may carry plain phrases ("tomorrow high priority") and shorthand, see `QuickAdd`.
    @discardableResult
    public func quickCreate(_ text: String, status: Status = .inbox, notes: String = "", projectID: String? = nil, parentID: String? = nil, extra: [String: SyncValue] = [:], ignoring: Set<QuickAdd.Field> = []) -> Issue? {
        let q = QuickAdd.parse(text, labels: labels, ignoring: ignoring)
        var f = extra
        if !notes.isEmpty { f["description"] = .text(notes) }
        if let d = q.due { f["dueDate"] = .text(d) }
        if let p = q.priority { f["priority"] = .int(Int64(p)) }
        // The JSON here is ours ([String] and Recurrence encode, and `extra` labels come from the composer), so try? can't hide a failure.
        if let r = q.recurrence, let json = try? JSONEncoder().encode(r) { f["recur"] = .text(String(decoding: json, as: UTF8.self)) }
        if let projectID { f["projectId"] = .text(projectID) }
        if let parentID { f["parentId"] = .text(parentID) }
        if case .project(let pid) = scope, projectID == nil { f["projectId"] = .text(pid) }
        let ids = Array(Set(q.labelIds + (extra["labels"]?.string.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []))).sorted()
        if !ids.isEmpty { f["labels"] = .text(String(decoding: (try? JSONEncoder().encode(ids)) ?? Data("[]".utf8), as: UTF8.self)) }
        if case let .label(lid) = scope, !ids.contains(lid) { f["labels"] = .text(String(decoding: (try? JSONEncoder().encode(ids + [lid])) ?? Data("[]".utf8), as: UTF8.self)) }
        return create(title: q.title.isEmpty ? text : q.title, status: status, f)
    }

    public func delete(_ i: Issue) {
        let order = navigationOrder
        let next = order.firstIndex(of: i.id).flatMap { order.indices.contains($0 + 1) ? order[$0 + 1] : ($0 > 0 ? order[$0 - 1] : nil) }
        do { try ledger.deleteIssue(i.id); localEdit(); if selectedID == i.id { select(next, open: detailOpen) } } catch { writeFailed(error, "delete issue", id: i.id) }
    }

    public func createLabel(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        do { _ = try ledger.putLabel(name: n, color: StoredColor.swatches[labels.count % StoredColor.swatches.count]); localEdit() } catch { writeFailed(error, "create label") }
    }

    public func updateLabel(_ id: String, name: String? = nil, color: String? = nil) {
        guard let l = label(id) else { return }
        let n = (name ?? l.name).trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        do { _ = try ledger.putLabel(id: id, name: n, color: color); localEdit() } catch { writeFailed(error, "update label", id: id) }
    }

    public func deleteLabel(_ id: String) {
        do { try ledger.delete(.labels, id: id) } catch { writeFailed(error, "delete label", id: id); return }
        if scope == .label(id) { go(.all) }
        localEdit()
    }

    public func saveProject(id: String? = nil, name: String, color: String, description: String, status: String) {
        do {
            _ = try ledger.putProject(id: id, ["name": .text(name), "color": .text(color), "description": .text(description), "status": .text(status)])
            localEdit()
        } catch { writeFailed(error, "save project", id: id) }
    }

    public func deleteProject(_ id: String) {
        do { try ledger.delete(.projects, id: id) } catch { writeFailed(error, "delete project", id: id); return }
        if scope == .project(id) { go(.projects) }
        localEdit()
    }

    public func saveView(name: String) {
        do {
            let v = try ledger.putView(["name": .text(name), "filter": .text(filter.encoded()), "layout": .text(layout.rawValue), "sortOrder": .double(Double(views.count))])
            localEdit(); go(.view(v.id))
        } catch { writeFailed(error, "save view") }
    }

    public func updateView(_ id: String) {
        do { _ = try ledger.putView(id: id, ["filter": .text(filter.encoded()), "layout": .text(layout.rawValue)]); localEdit() } catch { writeFailed(error, "update view", id: id) }
    }

    public func deleteView(_ id: String) {
        do { try ledger.delete(.savedViews, id: id) } catch { writeFailed(error, "delete view", id: id); return }
        if scope == .view(id) { go(.all) }
        localEdit()
    }

    /// True when the open saved view's filter or layout differs from what's stored.
    public var viewChanged: Bool {
        guard case let .view(id) = scope, let v = views.first(where: { $0.id == id }) else { return false }
        return ViewFilter.decode(v.filter) != filter || v.layout != layout.rawValue
    }

    // MARK: sync

    public var syncConfigured: Bool { transport != nil }

    public var syncLabel: String {
        if transport == nil { return "Not synced: set up the hub in Settings" }
        if syncing { return "Syncing…" }
        if let e = syncError { return "Sync failed: \(e)" }
        return lastSync.map { "Synced \(DisplayFormat.ago($0))" } ?? "Not synced yet"
    }

    public func localEdit() {
        refresh()
        guard transport != nil else { return }
        debounce?.cancel()
        debounce = Task { [weak self, syncDelay] in
            try? await Task.sleep(for: syncDelay) // throws only when cancelled, checked next
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    public func syncNow() async {
        guard let transport else { return }
        if syncing { return }
        syncing = true
        do {
            let r = try await ledger.sync(with: transport)
            lastSync = Date(); syncError = nil
            AppLog.sync.logger.info("synced: pushed \(r.pushed, privacy: .public), pulled \(r.pulled, privacy: .public)")
            rollCycles(pulled: true)
        } catch {
            syncError = Self.describe(error)
            AppLog.sync.failed("sync", error)
        }
        syncing = false
    }

    static func describe(_ e: Error) -> String {
        if case let SyncHTTPError.status(code, body) = e { return code == 401 ? "the hub refused the token" : "hub answered \(code) \(body.prefix(60))" }
        if let u = e as? URLError { return u.localizedDescription }
        return "\(e)"
    }

    /// Syncs on launch, on foreground (call `start()` again) and every minute while the app is open.
    public func start(interval: Duration = .seconds(60)) {
        rollCycles()
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncNow()
                try? await Task.sleep(for: interval) // throws only when cancelled, which ends the loop
            }
        }
    }

    public func stop() { loop?.cancel(); loop = nil }

    public func saveSettings(_ s: SyncSettings) {
        s.save(to: defaults)
        settings = s; transport = s.transport(); syncError = nil
        Task { await syncNow() }
    }

    public func clearSettings() {
        SyncSettings.clear(defaults)
        settings = SyncSettings.resolve(defaults: defaults); transport = settings?.transport(); syncError = nil
    }
}
