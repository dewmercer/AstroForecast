// AstroForecast/Notifications/NotificationScheduler.swift
//
// Purpose:
//   Schedules the evening (or best-night) alert as a local notification at the user's chosen time,
//   with the score, window and place in its body.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import UserNotifications

/// What the app needs from the notification center; a seam for tests.
protocol NotificationCenterProtocol: Sendable {
    /// Schedules a notification request.
    /// - Parameter request: The request.
    /// - Throws: The notification center's error when it can't be scheduled.
    func add(_ request: UNNotificationRequest) async throws
    /// Asks permission to show alerts and play sounds.
    /// - Returns: True when granted.
    /// - Throws: The notification center's error.
    func requestAuthorization() async throws -> Bool
    /// Removes pending requests.
    /// - Parameter identifiers: The requests' ids.
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

/// The real notification center.
extension UNUserNotificationCenter: NotificationCenterProtocol {
    /// Asks permission to show alerts and play sounds.
    /// - Returns: True when granted.
    /// - Throws: The notification center's error.
    func requestAuthorization() async throws -> Bool {
        try await requestAuthorization(options: [.alert, .sound])
    }
}

/// Turns a notification decision into a local notification at the user's chosen time.
struct NotificationScheduler {
    /// The device calendar: the target time is in the device's zone, not the place's.
    var calendar: Calendar = .current
    /// The locale the text is written in.
    var locale: Locale = .current

    /// Delivers at today's `rule.hour:rule.minute` if that is still ahead of `now`, else immediately.
    /// Skips (returning false) when the window would be over by delivery, e.g. a run at 00:30 about
    /// a night whose window has ended before the 16:00 alert. The body's times are in `displayTimeZone`.
    /// The night key is the request id, so a repeat replaces it.
    @discardableResult
    /// - Parameters:
    ///   - decision: The alert decided on.
    ///   - isBestNight: True for the week's best-night alert, false for tonight's.
    ///   - placeName: The place's name.
    ///   - rule: The alert rule, for the delivery time.
    ///   - now: The current time.
    ///   - displayTimeZone: The zone the body's times are in.
    ///   - center: The notification center.
    /// - Returns: True when scheduled, false when skipped.
    /// - Throws: The notification center's error when it can't be scheduled.
    func scheduleIfNeeded(
        decision: NotificationDecision, isBestNight: Bool = false, placeName: String, rule: NotificationRule, now: Date,
        displayTimeZone: TimeZone, center: NotificationCenterProtocol
    ) async throws -> Bool {
        // Today's target time, or nil (deliver now) once it has passed.
        let target = calendar.date(bySettingHour: rule.hour, minute: rule.minute, second: 0, of: now)
            .flatMap { $0 > now ? $0 : nil }
        guard decision.window.end > (target ?? now) else { return false }

        let content = UNMutableNotificationContent()
        if isBestNight {
            content.title = String(localized: "Best night this week", locale: locale,
                                   comment: "Title of the notification about the coming week's best night")
            let day = Formatters.day(decision.eveningDate, locale: locale)
            content.body = day + " · " + body(decision: decision, placeName: placeName, timeZone: displayTimeZone)
        } else {
            content.title = String(localized: "Observing forecast", locale: locale, comment: "Title of the evening notification")
            content.body = body(decision: decision, placeName: placeName, timeZone: displayTimeZone)
        }
        content.sound = .default

        let trigger = target.map {
            UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0), repeats: false
            )
        }
        try await center.add(UNNotificationRequest(identifier: decision.nightKey, content: content, trigger: trigger))
        return true
    }

    /// e.g. "Planetary: Good 01:00–04:00 · Home". When the times are not in the device's zone they
    /// carry its abbreviation, or "UTC", e.g. "Planetary: Good 10:00–13:00 GMT+9 · Home".
    /// - Parameters:
    ///   - decision: The alert.
    ///   - placeName: The place's name.
    ///   - timeZone: The zone the times are in.
    /// - Returns: The body text.
    private func body(decision: NotificationDecision, placeName: String, timeZone: TimeZone) -> String {
        let kind = localized(decision.kind == .deepSky ? NightScoreKind.deepSky.name : NightScoreKind.planetary.name)
        let rating = localized(decision.rating.label)
        var window = Formatters.interval(decision.window, in: timeZone, locale: locale)
        if let zone = Formatters.zoneLabelIfDifferent(timeZone, device: calendar.timeZone, at: decision.window.start) {
            window += " " + (timeZone.identifier == TimeZone.gmt.identifier ? "UTC" : zone)
        }
        return String(
            localized: "\(kind): \(rating) \(window) · \(placeName)", locale: locale,
            comment: "Evening notification: score, rating, best window and place, e.g. 'Planetary: Good 01:00–04:00 · Home'"
        )
    }

    /// - Parameter resource: A localized string.
    /// - Returns: It in `locale`.
    private func localized(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}
