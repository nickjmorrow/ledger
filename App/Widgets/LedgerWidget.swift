import SharedUI
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: TodaySnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in _: Context) -> Entry { Entry(date: Date(), snapshot: .placeholder) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: Date(), snapshot: context.isPreview ? .placeholder : TodaySnapshot.read())) }
    func getTimeline(in _: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // The app asks for a reload whenever today's issues change, so one entry is enough.
        completion(Timeline(entries: [Entry(date: Date(), snapshot: TodaySnapshot.read())], policy: .never))
    }
}

// The home-screen widget is drawn as the app icon's plate: deep teal tile, brass lines, cream text, sage marks. Those
// colors are the plate extras of SharedUI's Ledger theme, and the type is set to the plate's fixed size.
private let ink = SharedTheme.ledger.color(extra: "plateInk")
private let brass = ThemeExtra("brass")
private let bone = ThemeExtra("bone")
private let sage = ThemeExtra("sage")
private let muted = ThemeExtra("plateMuted")

private let frameInset: CGFloat = 7
private let shownTitles = 3

/// The frame the home-screen widgets share: a brass hairline inset from the edge, with a dot on each side near the corners.
private struct PlateFrame: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: Radius.widgetInset).inset(by: frameInset).stroke(brass, lineWidth: 0.6).opacity(0.55)
                Path { path in
                    for x in [frameInset, geo.size.width - frameInset] {
                        for y in [23, geo.size.height - 23] { path.addEllipse(in: CGRect(x: x - 1.3, y: y - 1.3, width: 2.6, height: 2.6)) }
                    }
                }.fill(brass)
            }
        }
    }
}

struct WidgetView: View {
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Today").font(.drawing(size: 8.5)).tracking(1.8).textCase(.uppercase).foregroundStyle(brass)
            if let titles = entry.snapshot?.titles { content(titles) } else { note("Open Ledger to load today") }
        }
        .padding(.leading, 20).padding(.trailing, 12).padding(.top, 22).padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PlateFrame())
        .themeOnly(.ledger)
        .containerBackground(ink, for: .widget)
    }

    @ViewBuilder private func content(_ titles: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(titles.count)").font(.drawing(size: 26, weight: .semibold, design: .serif)).foregroundStyle(bone)
            Text(titles.count == 1 ? "issue" : "issues").font(.drawing(size: 12, design: .serif).italic()).foregroundStyle(muted)
        }
        .padding(.top, 2)
        if titles.isEmpty { note("Nothing set for today") }
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(titles.prefix(shownTitles).enumerated()), id: \.offset) { _, title in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Rectangle().fill(sage).frame(width: 4, height: 4).rotationEffect(.degrees(45)).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                    Text(title).font(.drawing(size: 11.5)).foregroundStyle(bone).lineLimit(titles.count > 2 ? 1 : 2)
                }
            }
            if titles.count > shownTitles { Text("and \(titles.count - shownTitles) more").font(.drawing(size: 10, design: .serif).italic()).foregroundStyle(muted).padding(.leading, 10) }
        }
        .padding(.top, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.drawing(size: 12, design: .serif).italic()).foregroundStyle(muted).padding(.top, 6)
    }
}

@main
struct LedgerWidget: Widget {
    init() { SharedTheme.appDefault = .ledger }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LedgerToday", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("Today")
            .description("The issues set for today.")
            .supportedFamilies([.systemSmall])
            .contentMarginsDisabled()
    }
}
