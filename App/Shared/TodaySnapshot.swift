import Foundation

/// What the home-screen widget shows. The app writes it into the App Group whenever today's issues change; the widget only reads it.
struct TodaySnapshot: Codable, Equatable {
    static let group = "group.com.nicholai.ledger"
    static let fileName = "today.json"

    var updated: Date
    /// Titles of the issues set for today, in list order.
    var titles: [String]

    static var url: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(fileName) }

    func write() {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func read() -> TodaySnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TodaySnapshot.self, from: data)
    }

    static let placeholder = TodaySnapshot(updated: Date(), titles: ["Renew the library card", "Water the plants", "Book the dentist", "Send the invoice"])
}
