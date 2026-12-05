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

// The home-screen widget is drawn as the app icon's plate: deep teal tile, brass lines, cream text, sage marks. That
// palette is the icon's, not the app's theme, and the type is set to the plate's fixed size, so the SharedUI rules for
// theme colors, text roles and radius tokens are off for this file (see lint/suppressions.allow).
// swiftlint:disable shared_ui_color_literal shared_ui_fixed_font_size shared_ui_literal_radius
private let ink = Color(red: 0x0F / 255, green: 0x23 / 255, blue: 0x21 / 255)
private let brass = Color(red: 0xC9 / 255, green: 0xA8 / 255, blue: 0x5C / 255)
private let bone = Color(red: 0xE8 / 255, green: 0xDC / 255, blue: 0xC0 / 255)
private let sage = Color(red: 0x6A / 255, green: 0xA8 / 255, blue: 0x9A / 255)
private let muted = Color(red: 0x8D / 255, green: 0x8A / 255, blue: 0x80 / 255)

private let frameInset: CGFloat = 7
private let shownTitles = 3

/// The frame the home-screen widgets share: a brass hairline inset from the edge, with a dot on each side near the corners.
private struct PlateFrame: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 16).inset(by: frameInset).stroke(brass, lineWidth: 0.6).opacity(0.55)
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
            Text("Today").font(.system(size: 8.5)).tracking(1.8).textCase(.uppercase).foregroundStyle(brass)
            if let titles = entry.snapshot?.titles { content(titles) } else { note("Open Ledger to load today") }
        }
        .padding(.leading, 20).padding(.trailing, 12).padding(.top, 22).padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PlateFrame())
        .containerBackground(ink, for: .widget)
    }

    @ViewBuilder private func content(_ titles: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(titles.count)").font(.system(size: 26, weight: .semibold, design: .serif)).foregroundStyle(bone)
            Text(titles.count == 1 ? "issue" : "issues").font(.system(size: 12, design: .serif).italic()).foregroundStyle(muted)
        }
        .padding(.top, 2)
        if titles.isEmpty { note("Nothing set for today") }
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(titles.prefix(shownTitles).enumerated()), id: \.offset) { _, title in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Rectangle().fill(sage).frame(width: 4, height: 4).rotationEffect(.degrees(45)).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                    Text(title).font(.system(size: 11.5)).foregroundStyle(bone).lineLimit(titles.count > 2 ? 1 : 2)
                }
            }
            if titles.count > shownTitles { Text("and \(titles.count - shownTitles) more").font(.system(size: 10, design: .serif).italic()).foregroundStyle(muted).padding(.leading, 10) }
        }
        .padding(.top, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12, design: .serif).italic()).foregroundStyle(muted).padding(.top, 6)
    }
}

@main
struct LedgerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LedgerToday", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("Today")
            .description("The issues set for today.")
            .supportedFamilies([.systemSmall])
            .contentMarginsDisabled()
    }
}
