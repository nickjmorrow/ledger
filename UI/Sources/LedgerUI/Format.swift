import Foundation
import LedgerCore
import SharedUI

public enum Format {
    private static let short: DateFormatter = { let f = DateFormatter(); f.dateFormat = "MMM d"; return f }()

    /// A day ("yyyy-MM-dd") as SharedUI's `DisplayFormat.day` reads it: "Today", "Tomorrow", "Yesterday", else "Nov 5"
    /// (with the year when it isn't this one).
    public static func due(_ day: String, today: String = Ledger.day()) -> String {
        guard let d = Ledger.date(fromDay: day), let t = Ledger.date(fromDay: today) else { return day }
        return DisplayFormat.day(d, now: t)
    }

    public static func isOverdue(_ i: Issue, today: String = Ledger.day()) -> Bool {
        guard let d = i.dueDate, !i.status.isClosed else { return false }
        return d < today
    }

    public static func range(_ c: Cycle) -> String {
        guard let s = Ledger.date(fromDay: c.startsAt), let e = Ledger.date(fromDay: c.endsAt).flatMap({ Calendar.current.date(byAdding: .day, value: -1, to: $0) }) else { return "" }
        return "\(short.string(from: s)) – \(short.string(from: e))"
    }
}
