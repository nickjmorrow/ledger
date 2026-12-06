import Foundation
import LedgerCore

/// Made-up issues for Debug and simulator builds, which open their own sample store instead of the real database (see
/// `LedgerModel.openDefault`). Nothing here is anyone's real data.
public enum SampleData {
    /// Fills an empty database with a few labels, a project and a dozen issues. Does nothing if it already has issues.
    public static func seed(_ ledger: Ledger, today: Date = Date()) throws {
        guard try ledger.db.read({ try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM issues") ?? 0 }) == 0 else { return }
        let errands = try ledger.putLabel(name: "Errands", color: "#c9a55a").id
        let work = try ledger.putLabel(name: "Work", color: "#8fb68a").id
        let home = try ledger.putLabel(name: "Home", color: "#80b1ad").id
        let outdoors = try ledger.putLabel(name: "Outdoors", color: "#90a8ca").id
        let garden = try ledger.putProject(["name": .text("Spring garden"), "color": .text("#8fb68a"), "description": .text("Beds, seeds and a new hose.")]).id
        let cycle = try ledger.rollCycles(today: Ledger.day(today)).id
        func day(_ offset: Int) -> SyncValue { .text(Ledger.day(Calendar.current.date(byAdding: .day, value: offset, to: today)!)) }
        func add(_ title: String, _ status: Status, priority: Int = 0, labels: [String] = [], due: SyncValue = .null, project: String? = nil, notes: String = "") throws {
            let inCycle = status == .today || status == .todo || status == .done
            try ledger.createIssue(title: title, [
                "status": .text(status.rawValue), "priority": .int(Int64(priority)), "dueDate": due,
                "labels": .text(String(decoding: try JSONEncoder().encode(labels), as: UTF8.self)),
                "cycleId": inCycle ? .text(cycle) : .null, "projectId": project.map { .text($0) } ?? .null, "description": .text(notes),
            ])
        }
        try add("Renew passport photos", .today, priority: 2, labels: [errands], due: day(0))
        try add("Write release notes for 2.3", .today, priority: 3, labels: [work], notes: "Summarise the new **cycle header** and the quicker triage.\n\nKeep it short and link the changelog.")
        try add("Call the plumber about the kitchen sink", .today, priority: 1, labels: [home], due: day(-1))
        try add("Plan weekend hike route", .todo, priority: 4, labels: [outdoors], due: day(5))
        try add("Replace bike chain", .todo, priority: 3, labels: [errands, outdoors])
        try add("Order seed packets", .todo, labels: [home], project: garden)
        try add("Draft book club questions", .todo)
        try add("Look into a standing desk", .inbox)
        try add("Back up photo library", .inbox, priority: 2, labels: [home])
        try add("Pay electricity bill", .done, labels: [home])
        try add("Book dentist cleaning", .done)
    }
}
