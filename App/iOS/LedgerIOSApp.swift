import LedgerUI
import SwiftUI
import WidgetKit

@main
struct LedgerIOSApp: App {
    @State private var model: LedgerModel

    init() {
        LedgerTheme.install()
        do { _model = State(initialValue: try LedgerModel.openDefault()) } catch { fatalError("Can't open the Ledger database: \(error)") }
    }

    var body: some Scene {
        WindowGroup {
            PhoneRootView().environment(model)
                .onAppear { publish() }
                .onChange(of: todayTitles) { _, _ in publish() }
        }
    }

    private var todayTitles: [String] { IssueGrouping.today(model.issues).map(\.title) }

    /// Writes what the widget shows and asks it to redraw.
    private func publish() {
        TodaySnapshot(updated: Date(), titles: todayTitles).write()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
