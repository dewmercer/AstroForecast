import AstroForecastKit
import Foundation
import UserNotifications

/// What the app needs from the notification center; a seam for tests.
protocol NotificationCenterProtocol: Sendable {
    func add(_ request: UNNotificationRequest) async throws
    func requestAuthorization() async throws -> Bool
}

extension UNUserNotificationCenter: NotificationCenterProtocol {
    func requestAuthorization() async throws -> Bool {
        try await requestAuthorization(options: [.alert, .sound])
    }
}

/// Turns a notification decision into a local notification at the user's chosen time.
struct NotificationScheduler {
    /// The device calendar: the target time is in the device's zone, not the place's.
    var calendar: Calendar = .current
    var locale: Locale = .current

    /// Delivers at today's `rule.hour:rule.minute` if that is still ahead of `now`, else immediately.
    /// The body's times are in `displayTimeZone`. The night key is the request id, so a repeat replaces it.
    func scheduleIfNeeded(
        decision: NotificationDecision, placeName: String, rule: NotificationRule, now: Date,
        displayTimeZone: TimeZone, center: NotificationCenterProtocol
    ) async throws {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Observing forecast", locale: locale, comment: "Title of the evening notification")
        content.body = body(decision: decision, placeName: placeName, timeZone: displayTimeZone)
        content.sound = .default

        var trigger: UNCalendarNotificationTrigger?
        if let target = calendar.date(bySettingHour: rule.hour, minute: rule.minute, second: 0, of: now), target > now {
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: target)
            trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        }
        try await center.add(UNNotificationRequest(identifier: decision.nightKey, content: content, trigger: trigger))
    }

    /// e.g. "Planetary: Good 01:00–04:00 · Home".
    private func body(decision: NotificationDecision, placeName: String, timeZone: TimeZone) -> String {
        let kind = localized(decision.kind == .deepSky ? NightScoreKind.deepSky.name : NightScoreKind.planetary.name)
        let rating = localized(decision.rating.label)
        let window = Formatters.interval(decision.window, in: timeZone, locale: locale)
        return String(
            localized: "\(kind): \(rating) \(window) · \(placeName)", locale: locale,
            comment: "Evening notification: score, rating, best window and place, e.g. 'Planetary: Good 01:00–04:00 · Home'"
        )
    }

    private func localized(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}
