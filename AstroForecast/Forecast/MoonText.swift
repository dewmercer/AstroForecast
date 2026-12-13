// AstroForecast/Forecast/MoonText.swift
//
// Purpose:
//   The Moon line shown for a night and on tonight's card: illumination while up and its rise and set
//   times.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// The Moon line: its illumination while up and its rises and sets, with times in the display zone.
enum MoonText {
    /// The whole night (noon to noon), e.g. "Moon 78% · rises 21:40 · sets 09:12", "Moon 12% · up all night"
    /// or "Moon below horizon all night".
    /// - Parameters:
    ///   - moon: The Moon over the night.
    ///   - timeZone: The zone times are shown in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The line.
    static func detail(_ moon: MoonNight, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        guard let illumination = moon.illumination else {
            return String(localized: "Moon below horizon all night", locale: locale,
                          comment: "Night detail: the Moon does not rise this night")
        }
        let percent = Formatters.percent(illumination, locale: locale)
        guard !moon.events.isEmpty else { return upAllNight(percent, locale: locale) }
        let events = moon.events.map { event($0, timeZone: timeZone, locale: locale) }
        return line(percent, events.joined(separator: " · "), locale: locale)
    }

    /// Tonight's card: the first rise or set after dusk, e.g. "Moon 78% · sets 01:12", or nil when the Moon
    /// stays below the horizon while it is dark (or it never gets dark).
    /// - Parameters:
    ///   - moon: The Moon over the night.
    ///   - dark: The night's dark span, or nil.
    ///   - timeZone: The zone times are shown in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The line, or nil.
    static func tonight(
        _ moon: MoonNight, dark: DateInterval?, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale
    ) -> String? {
        guard let dark, moon.isUp(during: dark), let illumination = moon.illumination else { return nil }
        let percent = Formatters.percent(illumination, locale: locale)
        guard let next = moon.nextEvent(after: dark.start) else { return upAllNight(percent, locale: locale) }
        return line(percent, event(next, timeZone: timeZone, locale: locale), locale: locale)
    }

    /// Joins the illumination and the events into the Moon line.
    /// - Parameters:
    ///   - percent: The formatted illumination.
    ///   - events: The formatted rises and sets.
    ///   - locale: The display locale.
    /// - Returns: The line.
    private static func line(_ percent: String, _ events: String, locale: Locale) -> String {
        String(localized: "Moon \(percent) · \(events)", locale: locale,
               comment: "Moon line: illumination while up (e.g. '78%'), then its rises and sets, e.g. 'rises 21:40 · sets 09:12'")
    }

    /// The line for a Moon up all night.
    /// - Parameters:
    ///   - percent: The formatted illumination.
    ///   - locale: The display locale.
    /// - Returns: The line.
    private static func upAllNight(_ percent: String, locale: Locale) -> String {
        String(localized: "Moon \(percent) · up all night", locale: locale,
               comment: "Moon line: illumination (e.g. '12%'); the Moon stays above the horizon")
    }

    /// One rise or set, e.g. "rises 21:40".
    /// - Parameters:
    ///   - event: The event.
    ///   - timeZone: The zone its time is shown in.
    ///   - locale: The display locale.
    /// - Returns: The text.
    private static func event(_ event: MoonEvent, timeZone: TimeZone, locale: Locale) -> String {
        let time = Formatters.time(event.time, in: timeZone, locale: locale)
        switch event.kind {
        case .rise:
            return String(localized: "rises \(time)", locale: locale, comment: "Moon line: the Moon rises at this time")
        case .set:
            return String(localized: "sets \(time)", locale: locale, comment: "Moon line: the Moon sets at this time")
        }
    }
}
