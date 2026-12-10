import AstroForecastKit
import Foundation
import Observation
import UserNotifications

/// How times are shown: in each place's own time zone, or in UTC.
enum TimeDisplay: String, CaseIterable {
    case local, utc
}

/// How coordinates are shown: 51.51°, -0.13° or 51°30′27″N, 0°07′40″W.
enum CoordinateFormat: String, CaseIterable {
    case decimal, degreesMinutesSeconds
}

/// The user's display and notification choices, saved in `UserDefaults` on every change.
/// Views read units and the display time zone from here and nowhere else.
@MainActor @Observable
final class AppSettings {
    /// nil follows the region ("Automatic").
    var temperatureUnit: UnitTemperature? {
        didSet { defaults.set(temperatureUnit.flatMap(Self.key(for:)), forKey: Key.temperatureUnit) }
    }
    /// nil follows the region ("Automatic"). Applies to surface wind and the jet stream.
    var speedUnit: UnitSpeed? {
        didSet { defaults.set(speedUnit.flatMap(Self.key(for:)), forKey: Key.speedUnit) }
    }
    var coordinateFormat: CoordinateFormat {
        didSet { defaults.set(coordinateFormat.rawValue, forKey: Key.coordinateFormat) }
    }
    var timeDisplay: TimeDisplay {
        didSet { defaults.set(timeDisplay.rawValue, forKey: Key.timeDisplay) }
    }
    /// Rate deep sky by twilight alone, e.g. for narrowband imaging. Off by default. Like a rule edit,
    /// a change withdraws the pending alert and forgets the nights already notified.
    var ignoreMoonForDeepSky: Bool {
        didSet {
            guard ignoreMoonForDeepSky != oldValue else { return }
            defaults.set(ignoreMoonForDeepSky, forKey: Key.ignoreMoonForDeepSky)
            withdrawAlerts()
        }
    }
    /// Any change (on/off, place, score, threshold, time) withdraws the pending alert and forgets the
    /// nights already notified, so the new rule can alert tonight.
    var notificationRule: NotificationRule {
        didSet {
            guard notificationRule != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(notificationRule), forKey: Key.notificationRule)
            withdrawAlerts()
        }
    }

    /// The place last viewed, so the app reopens on it. nil means the default (see `ForecastViewModel`).
    var selectedPlaceID: UUID? {
        didSet {
            guard selectedPlaceID != oldValue else { return }
            defaults.set(selectedPlaceID?.uuidString, forKey: Key.selectedPlaceID)
        }
    }

    /// Nights already notified, oldest first; only the latest `sentKeyLimit` are kept.
    @ObservationIgnored private var sentKeys: [String] {
        didSet { defaults.set(sentKeys, forKey: Key.sentNightKeys) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored let notificationCenter: NotificationCenterProtocol

    private static let sentKeyLimit = 14

    /// The keys the settings are saved under. `SharedStorageMigration` copies all of them.
    enum Key {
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

    /// The units offered in Settings, with the keys they are saved under.
    static let temperatureUnits: [(key: String, unit: UnitTemperature)] = [("C", .celsius), ("F", .fahrenheit)]
    static let speedUnits: [(key: String, unit: UnitSpeed)] = [
        ("kmh", .kilometersPerHour), ("ms", .metersPerSecond), ("mph", .milesPerHour), ("kn", .knots),
    ]

    init(
        defaults: UserDefaults = .standard, locale: Locale = .current,
        notificationCenter: NotificationCenterProtocol = UNUserNotificationCenter.current()
    ) {
        self.defaults = defaults
        self.locale = locale
        self.notificationCenter = notificationCenter
        let temperatureKey = defaults.string(forKey: Key.temperatureUnit)
        temperatureUnit = Self.temperatureUnits.first { $0.key == temperatureKey }?.unit
        let speedKey = defaults.string(forKey: Key.speedUnit)
        speedUnit = Self.speedUnits.first { $0.key == speedKey }?.unit
        coordinateFormat = defaults.string(forKey: Key.coordinateFormat).flatMap(CoordinateFormat.init) ?? .decimal
        timeDisplay = defaults.string(forKey: Key.timeDisplay).flatMap(TimeDisplay.init) ?? .local
        ignoreMoonForDeepSky = defaults.bool(forKey: Key.ignoreMoonForDeepSky)
        notificationRule = defaults.data(forKey: Key.notificationRule)
            .flatMap { try? JSONDecoder().decode(NotificationRule.self, from: $0) } ?? NotificationRule()
        sentKeys = defaults.stringArray(forKey: Key.sentNightKeys) ?? []
        selectedPlaceID = defaults.string(forKey: Key.selectedPlaceID).flatMap(UUID.init(uuidString:))
    }

    var resolvedTemperatureUnit: UnitTemperature {
        temperatureUnit ?? Formatters.defaultTemperatureUnit(for: locale)
    }

    var resolvedSpeedUnit: UnitSpeed {
        speedUnit ?? Formatters.defaultSpeedUnit(for: locale)
    }

    /// The zone to show a place's times in. Nights themselves are always computed in the place's zone.
    func displayTimeZone(for placeTimeZone: TimeZone) -> TimeZone {
        switch timeDisplay {
        case .local: placeTimeZone
        case .utc: .gmt
        }
    }

    /// How the forecast and the evening check score hours.
    var scoringOptions: ScoringOptions {
        ScoringOptions(ignoreMoon: ignoreMoonForDeepSky)
    }

    // MARK: Notifications

    var sentNightKeys: Set<String> { Set(sentKeys) }

    /// Withdraws the pending alert and forgets the nights already notified, so tonight is checked afresh.
    private func withdrawAlerts() {
        notificationCenter.removePendingNotificationRequests(withIdentifiers: sentKeys)
        sentKeys = []
    }

    func recordSent(_ nightKey: String) {
        guard !sentKeys.contains(nightKey) else { return }
        sentKeys = Array((sentKeys + [nightKey]).suffix(Self.sentKeyLimit))
    }

    /// Asks for notification permission and turns the rule on only if it is granted. Returns whether it was.
    func enableNotifications() async -> Bool {
        let granted = (try? await notificationCenter.requestAuthorization()) ?? false
        notificationRule.enabled = granted
        return granted
    }

    private static func key(for unit: UnitTemperature) -> String? {
        temperatureUnits.first { $0.unit == unit }?.key
    }

    private static func key(for unit: UnitSpeed) -> String? {
        speedUnits.first { $0.unit == unit }?.key
    }
}
