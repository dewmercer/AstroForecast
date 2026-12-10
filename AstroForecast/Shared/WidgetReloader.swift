import WidgetKit

/// Asks the widgets to rebuild their timelines. A protocol so tests can count reloads.
@MainActor
protocol WidgetReloading {
    func reloadAll()
}

/// Reloads every widget through WidgetKit.
struct WidgetCenterReloader: WidgetReloading {
    func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
