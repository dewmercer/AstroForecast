// AstroForecastKit/Sources/AstroForecastKit/Watch/WatchSnapshot.swift
//
// Purpose:
//   The snapshot the iPhone sends the Apple Watch (places, selection and forecast settings), and its
//   WatchConnectivity encoding.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// What the iPhone sends the Apple Watch: the places, the selection and the settings that change a
/// forecast. Unit keys are the app's own ("C", "F", "kn", ...); nil means automatic.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    /// The snapshot format's version; a watch ignores snapshots from a newer one.
    public static let currentVersion = 1
    /// The application-context key holding the snapshot.
    static let contextKey = "snapshot"

    /// The current-location place, or nil.
    public var current: Place?
    /// The saved places.
    public var saved: [Place]
    /// The place selected on the phone, or nil.
    public var selectedPlaceID: UUID?
    /// The temperature unit ("C" or "F"), or nil for automatic.
    public var temperatureUnitKey: String?
    /// The wind-speed unit, or nil for automatic.
    public var speedUnitKey: String?
    /// Show times in UTC instead of the place's time.
    public var timeDisplayUTC: Bool
    /// Rate deep-sky darkness by the Sun alone.
    public var ignoreMoonForDeepSky: Bool
    /// Observation windows, twilight and run length; nil (or absent, from an older phone) is the default.
    public var nightRating: NightRatingOptions?
    /// The app's clock choice ("twelveHour" or "twentyFourHour"); nil follows the watch. Optional, so a snapshot
    /// from a phone without the setting still reads.
    public var clockKey: String?
    /// The app's weather model (a `WeatherModel` raw value); nil is best match.
    public var weatherModelKey: String?
    /// The format version the snapshot was written in.
    public var version: Int

    /// Creates a snapshot; the defaults are an empty one with the app's default settings.
    /// - Parameters:
    ///   - current: The current-location place.
    ///   - saved: The saved places.
    ///   - selectedPlaceID: The selected place's id.
    ///   - temperatureUnitKey: The temperature unit key.
    ///   - speedUnitKey: The wind-speed unit key.
    ///   - timeDisplayUTC: Show times in UTC.
    ///   - ignoreMoonForDeepSky: Ignore the Moon for deep sky.
    ///   - nightRating: The observing options.
    ///   - clockKey: The clock choice.
    ///   - weatherModelKey: The weather model.
    ///   - version: The format version; the current one by default.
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
    /// - Returns: The context dictionary.
    /// - Throws: `EncodingError` if the snapshot can't be encoded.
    public func encoded() throws -> [String: Any] {
        [Self.contextKey: try JSONEncoder().encode(self)]
    }

    /// Nil when the context has no readable snapshot or it comes from a newer version.
    /// - Parameter context: The received application context.
    public init?(context: [String: Any]) {
        guard let data = context[Self.contextKey] as? Data,
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.version <= Self.currentVersion else { return nil }
        self = snapshot
    }
}
