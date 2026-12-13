import Foundation

/// What the iPhone sends the Apple Watch: the places, the selection and the settings that change a
/// forecast. Unit keys are the app's own ("C", "F", "kn", ...); nil means automatic.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    static let contextKey = "snapshot"

    public var current: Place?
    public var saved: [Place]
    public var selectedPlaceID: UUID?
    public var temperatureUnitKey: String?
    public var speedUnitKey: String?
    public var timeDisplayUTC: Bool
    public var ignoreMoonForDeepSky: Bool
    /// Observation windows, twilight and run length; nil (or absent, from an older phone) is the default.
    public var nightRating: NightRatingOptions?
    /// The app's clock choice ("twelveHour" or "twentyFourHour"); nil follows the watch. Optional, so a snapshot
    /// from a phone without the setting still reads.
    public var clockKey: String?
    /// The app's weather model (a `WeatherModel` raw value); nil is best match.
    public var weatherModelKey: String?
    public var version: Int

    public init(
        current: Place? = nil,
        saved: [Place] = [],
        selectedPlaceID: UUID? = nil,
        temperatureUnitKey: String? = nil,
        speedUnitKey: String? = nil,
        timeDisplayUTC: Bool = false,
        ignoreMoonForDeepSky: Bool = false,
        nightRating: NightRatingOptions? = nil,
        clockKey: String? = nil,
        weatherModelKey: String? = nil,
        version: Int = WatchSnapshot.currentVersion
    ) {
        self.current = current
        self.saved = saved
        self.selectedPlaceID = selectedPlaceID
        self.temperatureUnitKey = temperatureUnitKey
        self.speedUnitKey = speedUnitKey
        self.timeDisplayUTC = timeDisplayUTC
        self.ignoreMoonForDeepSky = ignoreMoonForDeepSky
        self.nightRating = nightRating
        self.clockKey = clockKey
        self.weatherModelKey = weatherModelKey
        self.version = version
    }

    /// A WatchConnectivity application context: one key, `"snapshot"`, holding JSON `Data`.
    public func encoded() throws -> [String: Any] {
        [Self.contextKey: try JSONEncoder().encode(self)]
    }

    /// Nil when the context has no readable snapshot or it comes from a newer version.
    public init?(context: [String: Any]) {
        guard let data = context[Self.contextKey] as? Data,
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.version <= Self.currentVersion else { return nil }
        self = snapshot
    }
}
