import LedgerCore
import SharedUI
import SwiftUI

/// Vault: warm graphite and ivory, with gold leaf used sparingly, like engraving. Serif titles, monospaced figures.
/// Meant to feel weighty and lasting: a bank, a church and a gym. Dark only. The values live in SharedUI's
/// `SharedTheme.ledger`; these names pass them through for code that needs a plain `Color`.
public enum Theme {
    private static let shared = SharedTheme.ledger

    public static let background = shared.color(.background)   // content
    public static let bar = shared.color(.bar)                 // sidebar, bars, sheets
    public static let card = shared.color(.card)               // cards, inputs
    public static let field = shared.color(.field)
    public static let raised = shared.color(.raised)           // selected and hovered rows
    public static let line = shared.color(.line)               // hairline rules

    public static let text = shared.color(.text)               // ivory
    public static let dim = shared.color(.dim)
    public static let faint = shared.color(.faint)

    public static let accent = shared.color(.accent)           // gold leaf: selection, progress, drop targets, Today
    public static let red = shared.color(.danger)
    public static let green = shared.color(.done)
    public static let blue = shared.color(.info)
    public static let orange = shared.color(.warning)
    public static let yellow = shared.color(.accentBright)

    /// Swatches offered for projects and new labels.
    public static let swatches: [String] = ["#c9a55a", "#d39a5e", "#d47c68", "#b98ca9", "#90a8ca", "#80b1ad", "#8fb68a", "#d6bf72", "#b7ad9a"]

    public static let radius: CGFloat = 3

    /// Titles and column names: New York.
    public static func serif(_ style: Font.TextStyle) -> Font { .system(style, design: .serif).weight(.semibold) }
    /// Identifiers, counts and dates: SF Mono, like figures in a ledger.
    public static func mono(_ style: Font.TextStyle = .caption) -> Font { .system(style, design: .monospaced) }
}

extension View {
    /// Section labels: small letter-spaced capitals.
    func caps() -> some View { font(.caption2.weight(.semibold)).textCase(.uppercase).tracking(1.4).foregroundStyle(Theme.faint) }

    /// A sheet's or the Settings window's root on the Mac, where a new window doesn't take the main window's theme.
    func windowTheme() -> some View {
        #if os(macOS)
        sharedTheme(.ledger)
        #else
        self
        #endif
    }
}

extension Color {
    /// A color the user picked for a label or project, stored as "#rrggbb". Data, not part of the theme;
    /// anything unreadable draws as dim text.
    static func stored(_ hex: String) -> Color {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return Theme.dim }
        #if canImport(UIKit)
        return Color(uiColor: RGB(value).platformColor)
        #else
        return Color(nsColor: RGB(value).platformColor)
        #endif
    }
}

extension Status {
    public var symbol: String {
        switch self {
        case .inbox: return "tray"
        case .todo: return "circle"
        case .today: return "sun.max.fill"
        case .done: return "checkmark.circle.fill"
        case .canceled: return "xmark.circle"
        case .duplicate: return "equal.circle"
        }
    }
    public var tint: Color {
        switch self {
        case .inbox: return Theme.dim
        case .todo: return Theme.text
        case .today: return Theme.accent
        case .done: return Theme.green
        case .canceled, .duplicate: return Theme.faint
        }
    }
}

extension Priority {
    /// Bars like Linear's: more bars, more urgent; urgent is a filled square.
    public var symbol: String {
        switch self {
        case .none: return "minus"
        case .urgent: return "exclamationmark.square.fill"
        case .high, .medium, .low: return "cellularbars"
        }
    }
    public var level: Double? { [.high: 1.0, .medium: 0.66, .low: 0.33][self] }
    public var tint: Color {
        switch self {
        case .none: return Theme.faint
        case .urgent: return Theme.red
        case .high: return Theme.orange
        case .medium: return Theme.yellow
        case .low: return Theme.blue
        }
    }
}

struct StatusGlyph: View {
    let status: Status
    var body: some View { Image(systemName: status.symbol).foregroundStyle(status.tint).frame(width: 16) }
}

struct PriorityGlyph: View {
    let priority: Int
    var body: some View {
        let p = Priority(rawValue: priority) ?? .none
        Group {
            if let v = p.level { Image(systemName: p.symbol, variableValue: v) } else { Image(systemName: p.symbol) }
        }
        .foregroundStyle(p.tint).frame(width: 16)
    }
}
