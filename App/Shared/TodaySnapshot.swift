import Foundation
import SharedUI

/// What the home-screen widget shows. The app writes it into the App Group whenever today's issues change; the widget only reads it.
struct TodaySnapshot: Codable, Equatable {
    static let group = "group.com.nicholai.ledger"
    static let fileName = "today.json"

    var updated: Date
    /// Titles of the issues set for today, in list order.
    var titles: [String]

    static var url: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(fileName) }

    /// A failed write leaves the widget showing the last snapshot, so it's logged (its kind only, never the titles).
    func write() {
        guard let url = Self.url else { return AppLog.store.logger.error("widget snapshot not written: no App Group container") }
        do { try JSONEncoder().encode(self).write(to: url, options: .atomic) } catch { AppLog.store.failed("writing widget snapshot", error) }
    }

    /// No file yet (a fresh install) or an unreadable one shows the widget's empty state.
    static func read() -> TodaySnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TodaySnapshot.self, from: data)
    }

    static let placeholder = TodaySnapshot(updated: Date(), titles: ["Renew the library card", "Water the plants", "Book the dentist", "Send the invoice"])
}
