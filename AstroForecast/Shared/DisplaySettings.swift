import Foundation

// Display settings shared by the app, the widgets and the Apple Watch app. Pure values, so the watch can
// compile this file without the App Group code.

/// How times are shown: in each place's own time zone, or in UTC.
enum TimeDisplay: String, CaseIterable, Sendable {
    case local, utc

    /// The zone to show a place's times in. Nights themselves are always computed in the place's zone.
    func timeZone(for placeTimeZone: TimeZone) -> TimeZone {
        switch self {
        case .local: placeTimeZone
        case .utc: .gmt
        }
    }
}

/// How coordinates are shown: 51.51°, -0.13° or 51°30′27″N, 0°07′40″W.
enum CoordinateFormat: String, CaseIterable, Sendable {
    case decimal, degreesMinutesSeconds
}

/// The units offered in Settings and the keys they are saved (and sent to the watch) under. A nil key or
/// unit means "Automatic": the region's unit.
enum UnitKeys {
    static let temperatureUnits: [(key: String, unit: UnitTemperature)] = [("C", .celsius), ("F", .fahrenheit)]
    static let speedUnits: [(key: String, unit: UnitSpeed)] = [
        ("kmh", .kilometersPerHour), ("ms", .metersPerSecond), ("mph", .milesPerHour), ("kn", .knots),
    ]

    static func temperatureUnit(forKey key: String?) -> UnitTemperature? {
        temperatureUnits.first { $0.key == key }?.unit
    }

    static func speedUnit(forKey key: String?) -> UnitSpeed? {
        speedUnits.first { $0.key == key }?.unit
    }

    static func key(for unit: UnitTemperature) -> String? {
        temperatureUnits.first { $0.unit == unit }?.key
    }

    static func key(for unit: UnitSpeed) -> String? {
        speedUnits.first { $0.unit == unit }?.key
    }

    /// A chosen unit, or the region's when nil ("Automatic").
    static func resolved(_ unit: UnitTemperature?, locale: Locale) -> UnitTemperature {
        unit ?? Formatters.defaultTemperatureUnit(for: locale)
    }

    /// A chosen unit, or the region's when nil ("Automatic").
    static func resolved(_ unit: UnitSpeed?, locale: Locale) -> UnitSpeed {
        unit ?? Formatters.defaultSpeedUnit(for: locale)
    }
}
