import AstroForecastKit
import Foundation
import Observation
import UserNotifications

/// The user's display and notification choices, saved in `UserDefaults` on every change.
/// Views read units and the display time zone from here and nowhere else.
@MainActor @Observable
final class AppSettings {
    /// nil follows the region ("Automatic").
    var temperatureUnit: UnitTemperature? {
        didSet { defaults.set(temperatureUnit.flatMap(UnitKeys.key(for:)), forKey: Key.temperatureUnit) }
    }
    /// nil follows the region ("Automatic"). Applies to surface wind and the jet stream.
    var speedUnit: UnitSpeed? {
        didSet { defaults.set(speedUnit.flatMap(UnitKeys.key(for:)), forKey: Key.speedUnit) }
    }
    var coordinateFormat: CoordinateFormat {
        didSet { defaults.set(coordinateFormat.rawValue, forKey: Key.coordinateFormat) }
    }
    var timeDisplay: TimeDisplay {
        didSet { defaults.set(timeDisplay.rawValue, forKey: Key.timeDisplay) }
    }
    /// The Open-Meteo model forecasts come from; best match fills any other model's gaps.
    var weatherModel: WeatherModel {
        didSet { defaults.set(weatherModel.rawValue, forKey: Key.weatherModel) }
    }
    /// nil follows the device's 12- or 24-hour setting.
    var clock: ClockFormat? {
        didSet { defaults.set(clock?.rawValue, forKey: Key.clock) }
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
    /// The observation windows, whether twilight counts and the run of hours a night is scored by. Like the
    /// Moon setting, a change withdraws the pending alert and forgets the nights already notified.
    var nightRating: NightRatingOptions {
        didSet {
            guard nightRating != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(nightRating), forKey: Key.nightRating)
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
    typealias Key = SettingsKey

    /// The units offered in Settings, with the keys they are saved under.
    static let temperatureUnits = UnitKeys.temperatureUnits
    static let speedUnits = UnitKeys.speedUnits

    init(
        defaults: UserDefaults = .standard, locale: Locale = .current,
        notificationCenter: NotificationCenterProtocol = UNUserNotificationCenter.current()
    ) {
        self.defaults = defaults
        self.locale = locale
        self.notificationCenter = notificationCenter
        temperatureUnit = UnitKeys.temperatureUnit(forKey: defaults.string(forKey: Key.temperatureUnit))
        speedUnit = UnitKeys.speedUnit(forKey: defaults.string(forKey: Key.speedUnit))
        coordinateFormat = defaults.string(forKey: Key.coordinateFormat).flatMap(CoordinateFormat.init) ?? .decimal
        timeDisplay = defaults.string(forKey: Key.timeDisplay).flatMap(TimeDisplay.init) ?? .local
        clock = defaults.string(forKey: Key.clock).flatMap(ClockFormat.init)
        weatherModel = defaults.string(forKey: Key.weatherModel).flatMap(WeatherModel.init) ?? .bestMatch
        ignoreMoonForDeepSky = defaults.bool(forKey: Key.ignoreMoonForDeepSky)
        nightRating = NightRatingOptions.saved(in: defaults)
        notificationRule = defaults.data(forKey: Key.notificationRule)
            .flatMap { try? JSONDecoder().decode(NotificationRule.self, from: $0) } ?? NotificationRule()
        sentKeys = defaults.stringArray(forKey: Key.sentNightKeys) ?? []
        selectedPlaceID = defaults.string(forKey: Key.selectedPlaceID).flatMap(UUID.init(uuidString:))
    }

    var resolvedTemperatureUnit: UnitTemperature {
        UnitKeys.resolved(temperatureUnit, locale: locale)
    }

    var resolvedSpeedUnit: UnitSpeed {
        UnitKeys.resolved(speedUnit, locale: locale)
    }

    /// The zone to show a place's times in. Nights themselves are always computed in the place's zone.
    func displayTimeZone(for placeTimeZone: TimeZone) -> TimeZone {
        timeDisplay.timeZone(for: placeTimeZone)
    }

    /// How the forecast and the evening check score hours.
    var scoringOptions: ScoringOptions {
        ScoringOptions(ignoreMoon: ignoreMoonForDeepSky, night: nightRating)
    }

    /// Puts every choice on the Settings screen back to its default: units, time display, clock, weather model,
    /// the Moon, observing and the evening alert (which turns it off). Places, the observing log and the place
    /// last viewed are kept. Each change saves and, where it affects scores, withdraws alerts as an edit does.
    func resetToDefaults() {
        temperatureUnit = nil
        speedUnit = nil
        coordinateFormat = .decimal
        timeDisplay = .local
        clock = nil
        weatherModel = .bestMatch
        ignoreMoonForDeepSky = false
        nightRating = NightRatingOptions()
        notificationRule = NotificationRule()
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
}
