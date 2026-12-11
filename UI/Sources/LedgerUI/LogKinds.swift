import GRDB
import LedgerCore
import SharedUI

// Two errors say more in the log than their type and case: the hub's HTTP status and SQLite's result code.
// Neither includes the server's text or anything someone typed.

extension SyncHTTPError: @retroactive LogKind {
    public var logKind: String {
        switch self {
        case let .status(code, _): "hub status \(code)"
        }
    }
}

extension DatabaseError: @retroactive LogKind {
    public var logKind: String { "DatabaseError \(resultCode.rawValue)" }
}
