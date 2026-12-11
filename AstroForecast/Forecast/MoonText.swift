import AstroForecastKit
import Foundation

/// The Moon line: its illumination while up and its rises and sets, with times in the display zone.
enum MoonText {
    /// The whole night (noon to noon), e.g. "Moon 78% · rises 21:40 · sets 09:12", "Moon 12% · up all night"
    /// or "Moon below horizon all night".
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
    static func tonight(
        _ moon: MoonNight, dark: DateInterval?, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale
    ) -> String? {
        guard let dark, moon.isUp(during: dark), let illumination = moon.illumination else { return nil }
        let percent = Formatters.percent(illumination, locale: locale)
        guard let next = moon.nextEvent(after: dark.start) else { return upAllNight(percent, locale: locale) }
        return line(percent, event(next, timeZone: timeZone, locale: locale), locale: locale)
    }

    private static func line(_ percent: String, _ events: String, locale: Locale) -> String {
        String(localized: "Moon \(percent) · \(events)", locale: locale,
               comment: "Moon line: illumination while up (e.g. '78%'), then its rises and sets, e.g. 'rises 21:40 · sets 09:12'")
    }

    private static func upAllNight(_ percent: String, locale: Locale) -> String {
        String(localized: "Moon \(percent) · up all night", locale: locale,
               comment: "Moon line: illumination (e.g. '12%'); the Moon stays above the horizon")
    }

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
