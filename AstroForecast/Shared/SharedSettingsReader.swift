import Foundation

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

/// The keys the settings are saved under, in the App Group's defaults. `SharedStorageMigration` copies all of them.
enum SettingsKey {
    static let temperatureUnit = "temperatureUnit"
    static let speedUnit = "speedUnit"
    static let coordinateFormat = "coordinateFormat"
    static let timeDisplay = "timeDisplay"
    static let ignoreMoonForDeepSky = "ignoreMoonForDeepSky"
    static let notificationRule = "notificationRule"
    static let sentNightKeys = "sentNightKeys"
    static let selectedPlaceID = "selectedPlaceID"

    static let all = [
        temperatureUnit, speedUnit, coordinateFormat, timeDisplay, ignoreMoonForDeepSky, notificationRule,
        sentNightKeys, selectedPlaceID,
    ]
}

/// The settings the widgets need, read once from the shared defaults. Read-only and free of side effects:
/// the app's `AppSettings` is the only writer.
struct SharedSettingsReader: Sendable {
    let speedUnit: UnitSpeed
    let temperatureUnit: UnitTemperature
    let timeDisplay: TimeDisplay
    let ignoreMoonForDeepSky: Bool
    let selectedPlaceID: UUID?
    /// False until the app has copied its places and settings into the App Group.
    let hasMigrated: Bool

    init(defaults: UserDefaults, locale: Locale = .current) {
        speedUnit = Self.resolved(Self.speedUnit(forKey: defaults.string(forKey: SettingsKey.speedUnit)), locale: locale)
        temperatureUnit = Self.resolved(
            Self.temperatureUnit(forKey: defaults.string(forKey: SettingsKey.temperatureUnit)), locale: locale
        )
        timeDisplay = defaults.string(forKey: SettingsKey.timeDisplay).flatMap(TimeDisplay.init) ?? .local
        ignoreMoonForDeepSky = defaults.bool(forKey: SettingsKey.ignoreMoonForDeepSky)
        selectedPlaceID = defaults.string(forKey: SettingsKey.selectedPlaceID).flatMap(UUID.init(uuidString:))
        hasMigrated = defaults.bool(forKey: SharedStorageMigration.flagKey)
    }

    // MARK: Units, shared with AppSettings

    /// The units offered in Settings, with the keys they are saved under.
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
