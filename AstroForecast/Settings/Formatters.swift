// AstroForecast/Settings/Formatters.swift
//
// Purpose:
//   Display formatting for times, intervals, nights, units, angles, percentages, seeing and
//   coordinates, all through Foundation formatters and the app's clock setting.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// Display formatting for times, nights and units. Everything goes through Foundation formatters. Times use the
/// app's clock setting (`DisplayClock`) unless a locale is passed.
enum Formatters {
    /// Hour and minute in the place's time zone, e.g. "06:00" (or "06:00 AM" where the locale uses 12-hour time).
    /// Two-digit hours keep columns of times aligned.
    /// - Parameters:
    ///   - date: The instant.
    ///   - timeZone: The zone to show it in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The time.
    static func time(_ date: Date, in timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        var style = Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "18:02–05:41" in the place's time zone.
    /// - Parameters:
    ///   - interval: The span.
    ///   - timeZone: The zone to show it in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The range.
    static func interval(_ interval: DateInterval, in timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        let start = time(interval.start, in: timeZone, locale: locale)
        let end = time(interval.end, in: timeZone, locale: locale)
        return String(localized: "\(start)–\(end)", locale: locale, comment: "A time range: start–end")
    }

    /// The shortest form of a range of whole hours, for tight spaces such as the Lock Screen: "5–8 AM" in a
    /// 12-hour locale, "05:00–08:00" in a 24-hour one. A range that does not start and end on the hour
    /// falls back to `interval`.
    /// - Parameters:
    ///   - interval: The span.
    ///   - timeZone: The zone to show it in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The range.
    static func compactInterval(_ interval: DateInterval, in timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let onTheHour = [interval.start, interval.end].allSatisfy { calendar.component(.minute, from: $0) == 0 }
        guard onTheHour else { return Self.interval(interval, in: timeZone, locale: locale) }
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).hour()
        return (interval.start..<interval.end).formatted(style)
    }

    /// Whether a best window is shorter than 2 hours (in practice one hour), so the rating alone could mislead.
    /// - Parameter window: The best window.
    /// - Returns: True when it is under two hours.
    static func isShortWindow(_ window: DateInterval) -> Bool {
        window.duration < 2 * 3600
    }

    /// "Best window 01:00–04:00", flagged "(1 h only)" when the window is short.
    /// - Parameters:
    ///   - window: The best window.
    ///   - timeZone: The zone to show it in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The text.
    static func bestWindow(_ window: DateInterval, in timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        let interval = interval(window, in: timeZone, locale: locale)
        if isShortWindow(window) {
            return String(
                localized: "Best window \(interval) (1\u{00A0}h only)", locale: locale,
                comment: "A score's best stretch of hours when it is only about an hour, e.g. 'Best window 07:00–08:00 (1\u{00A0}h only)'"
            )
        }
        return String(
            localized: "Best window \(interval)", locale: locale,
            comment: "A score's best stretch of hours, e.g. 'Best window 01:00–04:00'"
        )
    }

    /// A calendar date (year, month, day), e.g. "Mon 14 Dec".
    /// - Parameters:
    ///   - components: The year, month and day.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The date.
    static func day(_ components: DateComponents, locale: Locale = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var noon = components
        noon.hour = 12
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = .gmt
        return (calendar.date(from: noon) ?? .now).formatted(style)
    }

    /// The night's evening date, e.g. "Tue 9 Dec", prefixed with "Tonight" for the first night. From midnight the
    /// first night is "This Morning" with the morning's own date, e.g. "This Morning · Wed 10 Dec".
    /// - Parameters:
    ///   - window: The night.
    ///   - label: What the night is called.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The title.
    static func nightTitle(_ window: NightWindow, label: NightLabel, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = window.timeZone
        // `start` and `end` are local noon on the evening's date and the morning's, so they always fall on those dates.
        let date = (label == .thisMorning ? window.end : window.start).formatted(style)
        switch label {
        case .date:
            return date
        case .tonight:
            return String(localized: "Tonight · \(date)", locale: locale, comment: "Title of tonight's card")
        case .thisMorning:
            return String(
                localized: "This Morning · \(date)", locale: locale,
                comment: "Title of tonight's card after midnight; the argument is the morning's date"
            )
        }
    }

    /// A speed given in m/s, converted to `unit` and rounded to a whole number, e.g. "36 km/h".
    /// - Parameters:
    ///   - metersPerSecond: The speed, m/s.
    ///   - unit: The unit to show.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The speed with its unit.
    static func speed(_ metersPerSecond: Double, unit: UnitSpeed, locale: Locale = .current) -> String {
        Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond).converted(to: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
            .locale(locale)
        )
    }

    /// A temperature given in °C, converted to `unit` and rounded to a whole number, e.g. "12°C".
    /// - Parameters:
    ///   - celsius: The temperature, °C.
    ///   - unit: The unit to show.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The temperature with its unit.
    static func temperature(_ celsius: Double, unit: UnitTemperature, locale: Locale = .current) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
            .locale(locale)
        )
    }

    /// The zone's abbreviation (e.g. "JST") when its clock differs from the device's at `date`; nil otherwise.
    /// - Parameters:
    ///   - timeZone: The place's zone.
    ///   - device: The device's zone; the current one by default.
    ///   - date: When to compare the clocks; now by default.
    /// - Returns: The abbreviation (or identifier), or nil.
    static func zoneLabelIfDifferent(
        _ timeZone: TimeZone, device: TimeZone = .current, at date: Date = .now
    ) -> String? {
        guard timeZone.secondsFromGMT(for: date) != device.secondsFromGMT(for: date) else { return nil }
        return timeZone.abbreviation(for: date) ?? timeZone.identifier
    }

    /// The hour alone in the place's time zone, for grid headers, e.g. "18" (or "6 PM").
    /// - Parameters:
    ///   - date: The instant.
    ///   - timeZone: The zone to show it in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The hour.
    static func hour(_ date: Date, in timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        var style = Date.FormatStyle(locale: locale).hour(.defaultDigits(amPM: .narrow))
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// A speed in `unit` as a bare whole number, for grid cells whose row names the unit.
    /// - Parameters:
    ///   - metersPerSecond: The speed, m/s.
    ///   - unit: The unit.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The number.
    static func speedValue(_ metersPerSecond: Double, unit: UnitSpeed, locale: Locale = .current) -> String {
        Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond).converted(to: unit).value
            .formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// A temperature in `unit` as a bare whole number, for grid cells whose row names the unit.
    /// - Parameters:
    ///   - celsius: The temperature, °C.
    ///   - unit: The unit.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The number.
    static func temperatureValue(_ celsius: Double, unit: UnitTemperature, locale: Locale = .current) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).value
            .formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// The unit's standard abbreviation, e.g. "mph", "km/h", "m/s", "kn" or "°C". These symbols are
    /// used internationally; ICU's short names are less familiar ("mi/hr" in en_US).
    /// - Parameter unit: The unit.
    /// - Returns: Its symbol.
    static func unitName(_ unit: Dimension) -> String {
        unit.symbol
    }

    /// An angle in whole degrees, e.g. "32°".
    /// - Parameters:
    ///   - value: The angle in degrees.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The angle.
    static func degrees(_ value: Double, locale: Locale = .current) -> String {
        Measurement(value: value, unit: UnitAngle.degrees).formatted(
            .measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale)
        )
    }

    /// A 0–1 fraction as a whole percentage, e.g. "78%".
    /// - Parameters:
    ///   - fraction: The fraction, 0...1.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The percentage.
    static func percent(_ fraction: Double, locale: Locale = .current) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// An aerosol optical depth to one decimal place, e.g. "1.2".
    /// - Parameters:
    ///   - value: The AOD.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The number.
    static func aerosolOpticalDepth(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    /// An indicative seeing band, e.g. "≈1.0–1.5″". Only the night detail shows this.
    /// - Parameters:
    ///   - band: The seeing range, arcseconds.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The text.
    static func arcseconds(_ band: ClosedRange<Double>, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(locale)
        let lower = band.lowerBound.formatted(style)
        let upper = band.upperBound.formatted(style)
        return String(localized: "≈\(lower)–\(upper)″", locale: locale, comment: "Seeing range in arcseconds")
    }

    /// The locale's usual speed unit. `AppSettings` resolves "Automatic" with it.
    /// - Parameter locale: The locale; the current one by default.
    /// - Returns: Miles per hour in the US and UK, otherwise kilometres per hour.
    static func defaultSpeedUnit(for locale: Locale = .current) -> UnitSpeed {
        switch locale.measurementSystem {
        case .us, .uk: .milesPerHour
        default: .kilometersPerHour
        }
    }

    /// The locale's usual temperature unit. `AppSettings` resolves "Automatic" with it.
    /// - Parameter locale: The locale; the current one by default.
    /// - Returns: Fahrenheit in the US, otherwise Celsius.
    static func defaultTemperatureUnit(for locale: Locale = .current) -> UnitTemperature {
        locale.measurementSystem == .us ? .fahrenheit : .celsius
    }

    /// A coordinate as "51.51°, -0.13°" or, in degrees-minutes-seconds, "51°30′27″N, 0°07′40″W".
    /// - Parameters:
    ///   - coordinate: The coordinate.
    ///   - format: Decimal or degrees-minutes-seconds.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The text.
    static func coordinate(_ coordinate: Coordinate, format: CoordinateFormat, locale: Locale = .current) -> String {
        switch format {
        case .decimal:
            let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2)).locale(locale)
            let latitude = coordinate.latitude.formatted(style)
            let longitude = coordinate.longitude.formatted(style)
            return String(localized: "\(latitude)°, \(longitude)°", locale: locale, comment: "A coordinate: latitude, longitude")
        case .degreesMinutesSeconds:
            let latitude = dms(
                coordinate.latitude, hemisphere: coordinate.latitude < 0
                    ? String(localized: "S", locale: locale, comment: "Compass letter for south latitude")
                    : String(localized: "N", locale: locale, comment: "Compass letter for north latitude"),
                locale: locale
            )
            let longitude = dms(
                coordinate.longitude, hemisphere: coordinate.longitude < 0
                    ? String(localized: "W", locale: locale, comment: "Compass letter for west longitude")
                    : String(localized: "E", locale: locale, comment: "Compass letter for east longitude"),
                locale: locale
            )
            return String(localized: "\(latitude), \(longitude)", locale: locale, comment: "A coordinate in degrees, minutes and seconds: latitude, longitude")
        }
    }

    /// One component as "51°30′27″N", rounded to the nearest second (so 59.6″ carries into the minutes).
    /// - Parameters:
    ///   - value: The latitude or longitude, degrees.
    ///   - hemisphere: The compass letter.
    ///   - locale: The display locale.
    /// - Returns: The text.
    private static func dms(_ value: Double, hemisphere: String, locale: Locale) -> String {
        let totalSeconds = Int((abs(value) * 3600).rounded())
        let whole = IntegerFormatStyle<Int>.number.grouping(.never).locale(locale)
        let twoDigits = whole.precision(.integerLength(2))
        let degrees = (totalSeconds / 3600).formatted(whole)
        let minutes = (totalSeconds / 60 % 60).formatted(twoDigits)
        let seconds = (totalSeconds % 60).formatted(twoDigits)
        return String(
            localized: "\(degrees)°\(minutes)′\(seconds)″\(hemisphere)", locale: locale,
            comment: "Degrees, minutes, seconds and compass letter, e.g. 51°30′27″N"
        )
    }
}
