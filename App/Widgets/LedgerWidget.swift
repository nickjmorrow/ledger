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

/// The widget on the earth plate: "Today" over today's issues.
struct WidgetView: View {
    let entry: Entry

    var body: some View {
        WidgetFrame("Today", element: .earth, size: .small) {
            TodayRows(titles: entry.snapshot?.titles)
        }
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
