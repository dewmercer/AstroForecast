// AstroForecast/Shared/DisplaySettings.swift
//
// Purpose:
//   Display settings shared by the app, widgets and watch: local or UTC times, the 12- or 24-hour
//   clock, the coordinate format, and the unit choices and their saved keys.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Observation

// Display settings shared by the app, the widgets and the Apple Watch app. Pure values, so the watch can
// compile this file without the App Group code.

/// How times are shown: in each place's own time zone, or in UTC.
enum TimeDisplay: String, CaseIterable, Sendable {
    /// The place's own time zone; UTC.
    case local, utc

    /// The zone to show a place's times in. Nights themselves are always computed in the place's zone.
    /// - Parameter placeTimeZone: The place's time zone.
    /// - Returns: The zone to show times in.
    func timeZone(for placeTimeZone: TimeZone) -> TimeZone {
        switch self {
        case .local: placeTimeZone
        case .utc: .gmt
        }
    }
}

/// A 12- or 24-hour clock for times. No choice (nil in the settings) follows the device.
enum ClockFormat: String, CaseIterable, Sendable {
    /// A 12-hour clock; a 24-hour clock.
    case twelveHour, twentyFourHour

    /// `base` with its hour cycle replaced, so Foundation formats times on this clock in `base`'s language.
    /// - Parameter base: The locale.
    /// - Returns: It on this clock.
    func locale(_ base: Locale) -> Locale {
        var components = Locale.Components(locale: base)
        components.hourCycle = self == .twelveHour ? .oneToTwelve : .zeroToTwentyThree
        return Locale(components: components)
    }

    /// The locale to format times with: `base`, on the chosen clock if there is one.
    /// - Parameters:
    ///   - clock: The clock, or nil to follow `base`.
    ///   - base: The locale; the current one by default.
    /// - Returns: The locale.
    static func locale(_ clock: ClockFormat?, base: Locale = .current) -> Locale {
        clock?.locale(base) ?? base
    }
}

/// The app's clock choice, as `Formatters` read it by default. Observable, so SwiftUI views that format times
/// redraw when it changes. Only the app sets the shared one (`AppModel`); the widgets and the watch pass their
/// locale explicitly, because WidgetKit may render an entry in a fresh process.
@Observable
final class DisplayClock: @unchecked Sendable {
    /// The app's clock.
    static let shared = DisplayClock()

    /// The chosen clock, or nil to follow the device.
    var format: ClockFormat?
    /// The base locale, or nil for the current one.
    @ObservationIgnored private let base: Locale?

    /// `base` nil uses the device's current locale each time.
    /// - Parameter base: The base locale, or nil.
    init(base: Locale? = nil) {
        self.base = base
    }

    /// The locale to format times with.
    var locale: Locale {
        ClockFormat.locale(format, base: base ?? .current)
    }
}

/// How coordinates are shown: 51.51°, -0.13° or 51°30′27″N, 0°07′40″W.
enum CoordinateFormat: String, CaseIterable, Sendable {
    /// Decimal degrees; degrees, minutes and seconds.
    case decimal, degreesMinutesSeconds
}

/// The units offered in Settings and the keys they are saved (and sent to the watch) under. A nil key or
/// unit means "Automatic": the region's unit.
enum UnitKeys {
    /// The temperature units and their keys.
    static let temperatureUnits: [(key: String, unit: UnitTemperature)] = [("C", .celsius), ("F", .fahrenheit)]
    /// The wind-speed units and their keys.
    static let speedUnits: [(key: String, unit: UnitSpeed)] = [
        ("kmh", .kilometersPerHour), ("ms", .metersPerSecond), ("mph", .milesPerHour), ("kn", .knots),
    ]

    /// - Parameter key: A saved key, or nil.
    /// - Returns: Its unit, or nil (Automatic).
    static func temperatureUnit(forKey key: String?) -> UnitTemperature? {
        temperatureUnits.first { $0.key == key }?.unit
    }

    /// - Parameter key: A saved key, or nil.
    /// - Returns: Its unit, or nil (Automatic).
    static func speedUnit(forKey key: String?) -> UnitSpeed? {
        speedUnits.first { $0.key == key }?.unit
    }

    /// - Parameter unit: A temperature unit.
    /// - Returns: Its key, or nil when it isn't offered.
    static func key(for unit: UnitTemperature) -> String? {
        temperatureUnits.first { $0.unit == unit }?.key
    }

    /// - Parameter unit: A speed unit.
    /// - Returns: Its key, or nil when it isn't offered.
    static func key(for unit: UnitSpeed) -> String? {
        speedUnits.first { $0.unit == unit }?.key
    }

    /// A chosen unit, or the region's when nil ("Automatic").
    /// - Parameters:
    ///   - unit: The chosen unit, or nil.
    ///   - locale: The region's locale.
    /// - Returns: The unit to use.
    static func resolved(_ unit: UnitTemperature?, locale: Locale) -> UnitTemperature {
        unit ?? Formatters.defaultTemperatureUnit(for: locale)
    }

    /// A chosen unit, or the region's when nil ("Automatic").
    /// - Parameters:
    ///   - unit: The chosen unit, or nil.
    ///   - locale: The region's locale.
    /// - Returns: The unit to use.
    static func resolved(_ unit: UnitSpeed?, locale: Locale) -> UnitSpeed {
        unit ?? Formatters.defaultSpeedUnit(for: locale)
    }
}
