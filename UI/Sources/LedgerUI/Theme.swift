import LedgerCore
import SharedUI
import SwiftUI

// Ledger's look is SharedUI's `SharedTheme.ledger` (Vault: warm graphite and ivory, gold leaf used sparingly, serif
// titles, monospaced figures), set once at each root with `.sharedTheme(.ledger)`. Views take colors from `ThemeColor`,
// type from `.textRole`, and spacing, radii and motion from SharedUI's tokens. This file holds what is Ledger's own:
// the colors people pick for labels and projects, and the status and priority glyphs.

/// The colors a label or project can have. They are data, stored as "#rrggbb" on the row, not part of the theme.
public enum StoredColor {
    /// Swatches offered for projects and new labels.
    public static let swatches: [String] = ["#c9a55a", "#d39a5e", "#d47c68", "#b98ca9", "#90a8ca", "#80b1ad", "#8fb68a", "#d6bf72", "#b7ad9a"]
}

extension Color {
    /// A theme color as a plain `Color`, for the few places drawn outside the view's environment (the window toolbar,
    /// swipe actions, bar buttons, a list's separators), where `ThemeColor` would read SharedUI's default theme.
    static func ledger(_ role: ColorRole) -> Color { SharedTheme.ledger.color(role) }

    /// A color the user picked for a label or project, stored as "#rrggbb"; anything unreadable draws as dim text.
    static func stored(_ hex: String) -> Color {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return .ledger(.dim) }
        #if canImport(UIKit)
        return Color(uiColor: RGB(value).platformColor)
        #else
        return Color(nsColor: RGB(value).platformColor)
        #endif
    }
}

extension View {
    /// Group, column and window names: the theme's title face (New York) at the size of the text around it.
    /// SharedUI's own title roles (`.title`, `.display`) are for a screen's one large title.
    func headingFont(_ style: Font.TextStyle) -> some View {
        font(.system(style, design: TextRole.title.design(in: .ledger), weight: .semibold))
    }

    /// A sheet's or the Settings window's root on the Mac, where a new window doesn't take the main window's theme.
    func windowTheme() -> some View {
        #if os(macOS)
        sharedTheme(.ledger)
        #else
        self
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
    public var tint: ThemeColor {
        switch self {
        case .inbox: return .dim
        case .todo: return .text
        case .today: return .accent
        case .done: return .done
        case .canceled, .duplicate: return .faint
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
    public var tint: ThemeColor {
        switch self {
        case .none: return .faint
        case .urgent: return .danger
        case .high: return .warning
        case .medium: return .accentBright
        case .low: return .info
        }
    }
}

struct StatusGlyph: View {
    let status: Status
    var body: some View { Image(systemName: status.symbol).foregroundStyle(status.tint).frame(width: 16).accessibilityLabel(status.title) }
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
