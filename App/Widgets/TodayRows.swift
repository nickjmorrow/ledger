import SharedUI
import SwiftUI

/// What the Today widget shows under the frame's mark: up to three of today's issues and how many more, or a note
/// when there are none or the app hasn't written them yet. About 76 pt of height on a small widget.
struct TodayRows: View {
    /// Today's issue titles; nil until the app has written them.
    let titles: [String]?

    private let shown = 3

    var body: some View {
        if let titles {
            if titles.isEmpty { note("Nothing set for today") } else { rows(titles) }
        } else {
            note("Open Ledger to load today")
        }
    }

    private func rows(_ titles: [String]) -> some View {
        // With more than three, the last row says how many are left instead of a third title.
        let visible = titles.count > shown ? Array(titles.prefix(shown - 1)) : titles
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(visible.enumerated()), id: \.offset) { _, title in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().strokeBorder(PlateInk.brass, lineWidth: 1).frame(width: 6, height: 6)
                    Text(title).font(.drawing(size: 12, weight: .medium, design: .serif)).foregroundStyle(PlateInk.bone)
                        .lineLimit(visible.count > 2 ? 1 : 2)
                }
            }
            if titles.count > visible.count {
                Text("and \(titles.count - visible.count) more").font(.drawing(size: 11, design: .serif).italic())
                    .foregroundStyle(PlateInk.muted).padding(.leading, 12)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.drawing(size: 12, design: .serif).italic()).foregroundStyle(PlateInk.muted)
    }
}
