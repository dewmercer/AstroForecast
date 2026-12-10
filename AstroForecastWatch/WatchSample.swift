#if DEBUG
import AstroForecastKit
import Foundation

/// DEBUG only: London with the bundled sample forecast (`sample-forecast.json`, left out of Release
/// builds), mid-afternoon on its first day, as in the widget's gallery sample. The watch tests use it,
/// and launching with `-AFWatchSample` shows it in the simulator (for screenshots) without the iPhone,
/// the network or the App Group.
enum WatchSample {
    static let launchArgument = "-AFWatchSample"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    static let london = Place(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000AF01")!,
        name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!
    )

    static let snapshot = WatchSnapshot(current: london, selectedPlaceID: london.id)

    private static let weather: WeatherForecast? = {
        guard let url = Bundle.main.url(forResource: "sample-forecast", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? OpenMeteoDecoder.forecast(from: data)
    }()

    /// 15:00 on the sample's first day, London time.
    static let now: Date = weather?.hours.first?.time.addingTimeInterval(15 * 3600) ?? Date(timeIntervalSince1970: 0)

    /// The sample forecast, fetched at `now`.
    static func bundle() -> ForecastBundle? {
        weather.map { ForecastBundle(weather: $0, aerosol: [:], fetchedAt: now) }
    }

    /// The model, serving the sample at the sample's time.
    @MainActor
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
