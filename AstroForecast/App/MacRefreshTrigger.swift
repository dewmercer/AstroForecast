// AstroForecast/App/MacRefreshTrigger.swift
//
// Purpose:
//   Mac only: refreshes the forecast while the app stays open, when it becomes active again, on a new
//   day and every hour.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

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
    /// The timer's interval: an hour.
    static let hourly: TimeInterval = 3600
    /// Notifications ignored within `quickReturn` of the last refresh: switching back to the app.
    static let throttledNotifications: [Notification.Name] = [NSApplication.didBecomeActiveNotification]
    /// The shortest gap between refreshes from a throttled notification: 15 minutes.
    static let quickReturn: TimeInterval = 15 * 60

    /// The notification center observed.
    private let center: NotificationCenter
    /// The notification observers, removed on stop.
    private var observers: [any NSObjectProtocol] = []
    /// The hourly timer.
    private var timer: Timer?
    /// When the action last ran.
    private var lastFired: Date?

    /// Starts watching.
    /// - Parameters:
    ///   - center: The notification center; the default one by default.
    ///   - names: The notifications that trigger a refresh.
    ///   - throttled: Those ignored within `minimumInterval` of the last refresh.
    ///   - interval: The timer's interval.
    ///   - minimumInterval: The throttle interval.
    ///   - now: The current time (replaceable in tests).
    ///   - action: The refresh.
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

    /// Stops watching when released.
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
