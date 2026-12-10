#if os(macOS)
import AppKit

/// Refreshes the forecast while the Mac app stays open. Its scene stays active the whole time, so the
/// scene phase never says when: a window left open overnight would still show yesterday's night. It
/// fires when the app becomes active again and every hour; the forecast cache keeps extra calls cheap.
@MainActor
final class MacRefreshTrigger {
    /// The app's notifications: coming back to the app, and a new calendar day.
    static let appNotifications: [Notification.Name] = [NSApplication.didBecomeActiveNotification, .NSCalendarDayChanged]
    static let hourly: TimeInterval = 3600

    private let center: NotificationCenter
    private var observers: [any NSObjectProtocol] = []
    private var timer: Timer?

    init(
        center: NotificationCenter = .default, names: [Notification.Name] = appNotifications,
        interval: TimeInterval = hourly, action: @escaping @MainActor () -> Void
    ) {
        self.center = center
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { action() }
            }
        }
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { action() }
        }
        // A late fire after sleep is fine.
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Stops watching. The app's trigger lives as long as the app; tests stop theirs.
    func stop() {
        observers.forEach(center.removeObserver)
        observers = []
        timer?.invalidate()
        timer = nil
    }
}
#endif
