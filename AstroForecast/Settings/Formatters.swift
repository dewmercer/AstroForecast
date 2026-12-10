import AstroForecastKit
import Foundation

/// Display formatting for times, nights and units. Everything goes through Foundation formatters.
enum Formatters {
    /// Hour and minute in the place's time zone, e.g. "06:00" (or "06:00 AM" where the locale uses 12-hour time).
    /// Two-digit hours keep columns of times aligned.
    static func time(_ date: Date, in timeZone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "18:02–05:41" in the place's time zone.
    static func interval(_ interval: DateInterval, in timeZone: TimeZone, locale: Locale = .current) -> String {
        let start = time(interval.start, in: timeZone, locale: locale)
        let end = time(interval.end, in: timeZone, locale: locale)
        return String(localized: "\(start)–\(end)", locale: locale, comment: "A time range: start–end")
    }

    /// The night's evening date, e.g. "Tue 9 Dec", prefixed with "Tonight" for the first night.
    static func nightTitle(_ window: NightWindow, isTonight: Bool, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = window.timeZone
        // `start` is local noon on the evening date, so it always falls on that date.
        let date = window.start.formatted(style)
        guard isTonight else { return date }
        return String(localized: "Tonight · \(date)", locale: locale, comment: "Title of tonight's card")
    }

    /// A speed given in m/s, converted to `unit` and rounded to a whole number, e.g. "36 km/h".
    static func speed(_ metersPerSecond: Double, unit: UnitSpeed, locale: Locale = .current) -> String {
        Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond).converted(to: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
            .locale(locale)
        )
    }

    /// A temperature given in °C, converted to `unit` and rounded to a whole number, e.g. "12°C".
    static func temperature(_ celsius: Double, unit: UnitTemperature, locale: Locale = .current) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
            .locale(locale)
        )
    }

    /// The zone's abbreviation (e.g. "JST") when its clock differs from the device's at `date`; nil otherwise.
    static func zoneLabelIfDifferent(
        _ timeZone: TimeZone, device: TimeZone = .current, at date: Date = .now
    ) -> String? {
        guard timeZone.secondsFromGMT(for: date) != device.secondsFromGMT(for: date) else { return nil }
        return timeZone.abbreviation(for: date) ?? timeZone.identifier
    }

    /// The hour alone in the place's time zone, for grid headers, e.g. "18" (or "6 PM").
    static func hour(_ date: Date, in timeZone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale).hour(.defaultDigits(amPM: .narrow))
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// A speed in `unit` as a bare whole number, for grid cells whose row names the unit.
    static func speedValue(_ metersPerSecond: Double, unit: UnitSpeed, locale: Locale = .current) -> String {
        Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond).converted(to: unit).value
            .formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// A temperature in `unit` as a bare whole number, for grid cells whose row names the unit.
    static func temperatureValue(_ celsius: Double, unit: UnitTemperature, locale: Locale = .current) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).value
            .formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// The unit's standard abbreviation, e.g. "mph", "km/h", "m/s", "kn" or "°C". These symbols are
    /// used internationally; ICU's short names are less familiar ("mi/hr" in en_US).
    static func unitName(_ unit: Dimension) -> String {
        unit.symbol
    }

    /// An angle in whole degrees, e.g. "32°".
    static func degrees(_ value: Double, locale: Locale = .current) -> String {
        Measurement(value: value, unit: UnitAngle.degrees).formatted(
            .measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale)
        )
    }

    /// A 0–1 fraction as a whole percentage, e.g. "78%".
    static func percent(_ fraction: Double, locale: Locale = .current) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// An indicative seeing band, e.g. "≈1.0–1.5″". Only the night detail shows this.
    static func arcseconds(_ band: ClosedRange<Double>, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(locale)
        let lower = band.lowerBound.formatted(style)
        let upper = band.upperBound.formatted(style)
        return String(localized: "≈\(lower)–\(upper)″", locale: locale, comment: "Seeing range in arcseconds")
    }

    /// Jet-stream speeds are always km/h, whatever the locale or speed setting (ruling R17).
    /// Surface wind follows the locale.
    static let jetStreamUnit = UnitSpeed.kilometersPerHour

    /// The locale's usual speed unit. Settings will add an override.
    static func defaultSpeedUnit(for locale: Locale = .current) -> UnitSpeed {
        switch locale.measurementSystem {
        case .us, .uk: .milesPerHour
        default: .kilometersPerHour
        }
    }

    /// The locale's usual temperature unit. Settings will add an override.
    static func defaultTemperatureUnit(for locale: Locale = .current) -> UnitTemperature {
        locale.measurementSystem == .us ? .fahrenheit : .celsius
    }
}
