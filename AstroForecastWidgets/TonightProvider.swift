import AstroForecastKit
import Foundation
import WidgetKit

/// One moment of a Tonight widget: what to show, and the display settings to show it with.
struct TonightEntry: TimelineEntry {
    let date: Date
    let content: TonightEntryContent
    let score: ScoreChoice
    let speedUnit: UnitSpeed
    let timeDisplay: TimeDisplay

    /// The zone the times are shown in, as in the app.
    func displayTimeZone(for summary: TonightSummary) -> TimeZone {
        timeDisplay.timeZone(for: summary.timeZone)
    }
}

/// Builds Tonight timelines: an entry now, reloaded at the `WidgetSchedule` points (hourly through the
/// night, every 3 hours by day, up to the next local noon). "Tonight" moves on at dawn, once the night's
/// last dark hour is over. Each reload goes through the shared forecast cache, which refetches only once
/// it is an hour old.
struct TonightProvider: AppIntentTimelineProvider {
    /// Without a forecast, try again in an hour.
    private static let retryInterval: TimeInterval = 3600

    func placeholder(in context: Context) -> TonightEntry {
        .sample
    }

    func snapshot(for configuration: TonightIntent, in context: Context) async -> TonightEntry {
        let entry = await entry(for: configuration, now: .now)
        // The widget gallery shows sample nights until the app has a forecast to show.
        switch entry.content {
        case .summary: return entry
        case .setUp, .chooseAPlace, .unavailable, .noDarkHours: return context.isPreview ? .sample : entry
        }
    }

    func timeline(for configuration: TonightIntent, in context: Context) async -> Timeline<TonightEntry> {
        let now = Date.now
        let entry = await entry(for: configuration, now: now)
        var next = now.addingTimeInterval(Self.retryInterval)
        if case let .summary(summary) = entry.content,
           let first = WidgetSchedule.reloadDates(after: now, night: summary.night, timeZone: summary.timeZone).first {
            next = first
        }
        // A later entry turns the forecast stale (or ends the night) if WidgetKit defers the reload.
        let entries = TonightEntryContent.timelineEntries(for: entry.content, now: now).map {
            TonightEntry(
                date: $0.date, content: $0.content, score: entry.score, speedUnit: entry.speedUnit,
                timeDisplay: entry.timeDisplay
            )
        }
        return Timeline(entries: entries, policy: .after(next))
    }

    private func entry(for configuration: TonightIntent, now: Date) async -> TonightEntry {
        guard let storage = WidgetStorage.open() else {
            let settings = SharedSettingsReader(defaults: UserDefaults())
            return TonightEntry(
                date: now, content: .setUp, score: configuration.score, speedUnit: settings.speedUnit,
                timeDisplay: settings.timeDisplay
            )
        }
        let places = storage.places
        let client = storage.client
        let content = await TonightEntryContent.makeContent(
            choice: configuration.placeChoice, places: (places.current, places.saved), settings: storage.settings,
            fetch: { coordinate in
                let result = try await client.forecast(for: coordinate, forceRefresh: false)
                return (result.bundle, servedFromCacheAfterError: result.servedFromCacheAfterError)
            },
            now: now
        )
        return TonightEntry(
            date: now, content: content, score: configuration.score, speedUnit: storage.settings.speedUnit,
            timeDisplay: storage.settings.timeDisplay
        )
    }
}

/// The App Group as the widgets see it: read-only settings and places, and the shared forecast cache.
/// The widgets never write places or settings; only the forecast cache is shared both ways.
struct WidgetStorage {
    let settings: SharedSettingsReader
    let places: PlacesSnapshot
    let client: OpenMeteoClient

    /// nil without the App Group (an unsigned build).
    static func open() -> WidgetStorage? {
        guard let container = AppGroup.containerURL(), let defaults = AppGroup.defaults() else { return nil }
        let cache = ForecastCache(directory: AppGroup.forecastCacheDirectory(in: AppGroup.cachesDirectory(in: container)))
        return WidgetStorage(
            settings: SharedSettingsReader(defaults: defaults),
            places: places(in: container) ?? PlacesSnapshot(saved: [], current: nil),
            client: OpenMeteoClient(fetcher: URLSessionFetcher(), cache: cache)
        )
    }

    /// The saved places and current location, or nil when there is no group or no `places.json` yet.
    static func places(in container: URL? = AppGroup.containerURL()) -> PlacesSnapshot? {
        guard let container else { return nil }
        return PlacesSnapshot.read(
            from: AppGroup.supportDirectory(in: container).appendingPathComponent(SharedStorageMigration.placesFileName)
        )
    }
}

extension TonightEntry {
    /// Sample nights for the gallery and placeholders: the bundled London forecast
    /// (`sample-forecast.json`), mid-afternoon on its first day, as in the app's tests.
    static let sample: TonightEntry = {
        let settings = SharedSettingsReader(defaults: UserDefaults())
        let place = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)
        var content = TonightEntryContent.unavailable
        if let url = Bundle.main.url(forResource: "sample-forecast", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let weather = try? OpenMeteoDecoder.forecast(from: data),
           let first = weather.hours.first?.time {
            let now = first.addingTimeInterval(15 * 3600)
            let bundle = ForecastBundle(weather: weather, aerosol: [:], fetchedAt: now)
            let nights = ForecastBuilder.build(bundle, coordinate: place.coordinate, now: now)
            if let summary = TonightSummary.make(place: place, nights: nights, fetchedAt: now, fetchFailed: false, now: now) {
                content = .summary(summary)
            }
        }
        return TonightEntry(
            date: .now, content: content, score: .both, speedUnit: settings.speedUnit, timeDisplay: .local
        )
    }()
}
