import SharedUI
import SwiftUI

/// What the Today widget shows under its eyebrow: up to five of today's issues, each title on as many lines as the height allows, and how many more, or a note when
/// there are none or the app hasn't written them yet. About 105 pt of height on a small widget.
struct TodayRows: View {
    /// Today's issue titles; nil until the app has written them.
    let titles: [String]?

    private let shown = 5

    var body: some View {
        if let titles {
            if titles.isEmpty { note("Nothing set for today") } else { rows(titles) }
        } else {
            note("Open Ledger to load today")
        }
    }

    private func rows(_ titles: [String]) -> some View {
        // With more than five, the last row says how many are left instead of a fifth title.
        let visible = titles.count > shown ? Array(titles.prefix(shown - 1)) : titles
        // Titles take as many lines as the plate has room for: the first layout that fits, from whole titles down
        // to one line each.
        return ViewThatFits(in: .vertical) {
            ForEach([nil, 4, 3, 2, 1] as [Int?], id: \.self) { limit in
                list(visible, more: titles.count - visible.count, lineLimit: limit)
            }
        }
    }

    private func list(_ visible: [String], more: Int, lineLimit: Int?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(visible.enumerated()), id: \.offset) { _, title in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().strokeBorder(PlateInk.brass, lineWidth: 1).frame(width: 6, height: 6)
                    Text(title).font(.drawing(size: 12, weight: .medium, design: .serif)).foregroundStyle(PlateInk.bone)
                        .lineLimit(lineLimit).fixedSize(horizontal: false, vertical: true)
                }
            }
            if more > 0 {
                Text("and \(more) more").font(.drawing(size: 11, design: .serif).italic())
                    .foregroundStyle(PlateInk.muted).padding(.leading, 12)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.drawing(size: 12, design: .serif).italic()).foregroundStyle(PlateInk.muted)
    }
}
