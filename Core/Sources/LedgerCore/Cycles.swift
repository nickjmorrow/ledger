import Foundation
import GRDB

/// Two-week cycles starting on Mondays, numbered from 29 = 2026-11-02 (Linear's numbering, so imported history lines up).
/// Rows have deterministic ids (`cycle-29`), so every device creating the same cycle converges on one row.
extension Ledger {
    static let anchorNumber = 29
    static let anchorStart = "2026-11-02"
    static let cycleDays = 14

    public static func cycleNumber(on day: String) -> Int {
        let cal = Calendar.current
        let a = date(fromDay: anchorStart)!, d = date(fromDay: day)!
        let days = cal.dateComponents([.day], from: a, to: d).day ?? 0
        return anchorNumber + Int((Double(days) / Double(cycleDays)).rounded(.down))
    }

    static func cycleDates(_ number: Int) -> (start: String, end: String) {
        let a = date(fromDay: anchorStart)!
        let start = Calendar.current.date(byAdding: .day, value: (number - anchorNumber) * cycleDays, to: a)!
        let end = Calendar.current.date(byAdding: .day, value: cycleDays, to: start)!
        return (day(start), day(end))
    }

    /// Makes sure the current and next cycles exist, without touching any issue. A synced device calls this until it has
    /// pulled, because moving an issue stamps the whole row as new here and would push its old text over a newer edit.
    @discardableResult
    public func openCycles(today: String = Ledger.day()) throws -> Cycle {
        try db.write { try openCycles(today: today, in: $0) }
    }

    private func openCycles(today: String, in db: Database) throws -> Cycle {
        let n = Ledger.cycleNumber(on: today)
        for k in [n, n + 1] where try !(Bool.fetchOne(db, sql: "SELECT 1 FROM cycles WHERE id = ?", arguments: ["cycle-\(k)"]) ?? false) {
            let d = Ledger.cycleDates(k)
            try put(.cycles, id: "cycle-\(k)", ["number": .int(Int64(k)), "startsAt": .text(d.start), "endsAt": .text(d.end)], in: db)
        }
        return try Cycle.fetchOne(db, sql: "SELECT * FROM cycles WHERE id = ?", arguments: ["cycle-\(n)"])!
    }

    /// Opens the current and next cycles and moves unfinished work out of cycles that have ended. Safe to call often; a synced
    /// device calls it only after a pull (see `openCycles`).
    @discardableResult
    public func rollCycles(today: String = Ledger.day()) throws -> Cycle {
        try db.write { db in
            let current = try openCycles(today: today, in: db)
            let stale = try String.fetchAll(db, sql: """
                SELECT issues.id FROM issues JOIN cycles ON cycles.id = issues.cycleId
                WHERE issues.deleted = 0 AND issues.archivedAt IS NULL AND issues.status IN ('inbox','todo','today') AND cycles.endsAt <= ?
                """, arguments: [today])
            for id in stale { try put(.issues, id: id, ["cycleId": .text(current.id)], in: db) }
            return current
        }
    }

    public func cycles() throws -> [Cycle] {
        try db.read { try Cycle.fetchAll($0, sql: "SELECT * FROM cycles WHERE deleted = 0 ORDER BY number DESC") }
    }
}
