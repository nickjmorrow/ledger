import Foundation
import GRDB
import LedgerCore
import os

/// Failures written to the unified log, so `log show --predicate 'subsystem == "<bundle id>"'` can explain a failed sync or a
/// list that stopped updating. Only ids and error kinds go in, never an issue's title, description or other text someone typed.
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "LedgerUI"
    static let sync = Logger(subsystem: subsystem, category: "sync")
    static let store = Logger(subsystem: subsystem, category: "store")

    /// What kind of error this was, without its message: messages can quote typed text (a label name, a hub's reply).
    static func kind(_ e: Error) -> String {
        switch e {
        case let SyncHTTPError.status(code, _): return "hub status \(code)"
        case let u as URLError: return "URLError \(u.code.rawValue)"
        case let d as DatabaseError: return "DatabaseError \(d.resultCode.rawValue)"
        case let l as LedgerError:
            switch l {
            case .invalid: return "LedgerError.invalid"
            case .notFound: return "LedgerError.notFound"
            }
        case is DecodingError: return "DecodingError"
        case is EncodingError: return "EncodingError"
        default:
            let ns = e as NSError
            return "\(ns.domain) \(ns.code)"
        }
    }
}
