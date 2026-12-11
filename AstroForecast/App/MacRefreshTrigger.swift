#if os(macOS)
import AppKit

/// Refreshes the forecast while the Mac app stays open. Its scene stays active the whole time, so the
/// scene phase never says when: a window left open overnight would still show yesterday's night. It
/// fires when the app becomes active again (at most every 15 minutes: each refresh also locates, geocodes
/// and reloads the widgets), on a new day, and every hour.
@MainActor
final class MacRefreshTrigger {
    /// The app's notifications: coming back to the app, and a new calendar day.
    static let appNotifications: [Notification.Name] = [NSApplication.didBecomeActiveNotification, .NSCalendarDayChanged]
    static let hourly: TimeInterval = 3600
    /// Notifications ignored within `quickReturn` of the last refresh: switching back to the app.
    static let throttledNotifications: [Notification.Name] = [NSApplication.didBecomeActiveNotification]
    static let quickReturn: TimeInterval = 15 * 60

    private let center: NotificationCenter
    private var observers: [any NSObjectProtocol] = []
    private var timer: Timer?
    private var lastFired: Date?

    init(
        center: NotificationCenter = .default, names: [Notification.Name] = appNotifications,
        throttled: [Notification.Name] = throttledNotifications, interval: TimeInterval = hourly,
        minimumInterval: TimeInterval = quickReturn, now: @escaping () -> Date = Date.init,
        action: @escaping @MainActor () -> Void
    ) {
        self.center = center
        let fire: @MainActor (Bool) -> Void = { [weak self] isThrottled in
            guard let self else { return }
            let time = now()
            if isThrottled, let last = self.lastFired, time.timeIntervalSince(last) < minimumInterval { return }
            self.lastFired = time
            action()
        }
        observers = names.map { name in
            let isThrottled = throttled.contains(name)
            return center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { fire(isThrottled) }
            }
        }
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { fire(false) }
        }
        // A late fire after sleep is fine.
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    isolated deinit {
        stop()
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
