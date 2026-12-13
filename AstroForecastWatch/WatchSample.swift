// AstroForecastWatch/WatchSample.swift
//
// Purpose:
//   DEBUG only: a London sample forecast for the watch tests and simulator screenshots, without the
//   iPhone, the network or the App Group.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

#if DEBUG
import AstroForecastKit
import Foundation

/// DEBUG only: London with the bundled sample forecast (`sample-forecast.json`, left out of Release
/// builds), mid-afternoon on its first day, as in the widget's gallery sample. The watch tests use it,
/// and launching with `-AFWatchSample` shows it in the simulator (for screenshots) without the iPhone,
/// the network or the App Group.
enum WatchSample {
    /// The launch argument that shows the sample.
    static let launchArgument = "-AFWatchSample"

    /// Whether the app was launched with the sample flag.
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    /// London, with a fixed id.
    static let london = Place(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000AF01")!,
        name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!
    )

    /// A snapshot with London selected.
    static let snapshot = WatchSnapshot(current: london, selectedPlaceID: london.id)

    /// The bundled sample forecast, or nil when it isn't bundled.
    private static let weather: WeatherForecast? = {
        guard let url = Bundle.main.url(forResource: "sample-forecast", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? OpenMeteoDecoder.forecast(from: data)
    }()

    /// 15:00 on the sample's first day, London time.
    static let now: Date = weather?.hours.first?.time.addingTimeInterval(15 * 3600) ?? Date(timeIntervalSince1970: 0)

    /// The sample forecast, fetched at `now`.
    /// - Returns: The bundle, or nil without the sample.
    static func bundle() -> ForecastBundle? {
        weather.map { ForecastBundle(weather: $0, aerosol: [:], fetchedAt: now) }
    }

    /// The model, serving the sample at the sample's time.
    @MainActor
    /// - Returns: The model.
    static func model() -> WatchForecastModel {
        let bundle = bundle()
        return WatchForecastModel(
            fetch: { _ in
                guard let bundle else { throw URLError(.fileDoesNotExist) }
                return ForecastResult(bundle: bundle, servedFromCacheAfterError: false)
            },
            now: { now }
        )
    }
}
#endif
