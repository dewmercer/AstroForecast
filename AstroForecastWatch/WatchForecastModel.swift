import AstroForecastKit
import Foundation
import Observation

/// What the watch shows.
enum WatchContent: Equatable, Sendable {
    /// No snapshot from the iPhone yet, or one without places.
    case setUp
    case loading
    /// No forecast: the fetch failed with nothing cached.
    case unavailable
    /// The forecast loaded, but no night ahead has dark hours (the midnight sun).
    case noDarkHours
    case forecast(WatchForecast)
}

/// Tonight, the nights after it, and how fresh the forecast is.
struct WatchForecast: Equatable, Sendable {
    /// Tonight, picked with the app's rule, and the forecast's freshness (stale after 6 hours of failed fetches).
    let summary: TonightSummary
    /// The nights after tonight that have dark hours.
    let nextNights: [NightForecast]

    /// Tonight or a later night, by id.
    func night(_ id: NightForecast.ID) -> NightForecast? {
        summary.night.id == id ? summary.night : nextNights.first { $0.id == id }
    }
}

/// The snapshot's display settings, with "Automatic" units resolved for the watch's region as the phone does.
struct WatchDisplay: Equatable, Sendable {
    let temperatureUnit: UnitTemperature
    let speedUnit: UnitSpeed
    let timeDisplay: TimeDisplay

    init(snapshot: WatchSnapshot?, locale: Locale = .current) {
        temperatureUnit = UnitKeys.resolved(UnitKeys.temperatureUnit(forKey: snapshot?.temperatureUnitKey), locale: locale)
        speedUnit = UnitKeys.resolved(UnitKeys.speedUnit(forKey: snapshot?.speedUnitKey), locale: locale)
        timeDisplay = snapshot?.timeDisplayUTC == true ? .utc : .local
    }

    /// The zone to show a place's times in.
    func timeZone(for placeTimeZone: TimeZone) -> TimeZone {
        timeDisplay.timeZone(for: placeTimeZone)
    }
}

/// Loads the forecast for the snapshot's place, as the widgets do: through the Kit's client and its
/// 1-hour cache, scored with the phone's settings.
@MainActor
@Observable
final class WatchForecastModel {
    private(set) var content: WatchContent = .loading
    @ObservationIgnored private let fetch: @Sendable (Coordinate) async throws -> ForecastResult
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Counts refreshes, so a slow one never overwrites a later one.
    @ObservationIgnored private var generation = 0
    /// The load under way, and the snapshot it is for.
    @ObservationIgnored private var inFlight: (snapshot: WatchSnapshot?, task: Task<WatchContent, Never>)?

    init(fetch: @escaping @Sendable (Coordinate) async throws -> ForecastResult,
         now: @escaping @Sendable () -> Date = Date.init) {
        self.fetch = fetch
        self.now = now
    }

    /// The real model: Open-Meteo, cached in the watch App Group (or, without it, the app's own caches).
    static func live() -> WatchForecastModel {
        let directory = WatchGroup.containerURL().map(WatchGroup.forecastCacheDirectory(in:))
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("forecasts", isDirectory: true)
        let client = OpenMeteoClient(fetcher: URLSessionFetcher(), cache: ForecastCache(directory: directory))
        return WatchForecastModel(fetch: { try await client.forecast(for: $0, forceRefresh: false) })
    }

    /// Refetches (or reuses the cache) and rebuilds. The current forecast stays up while it loads, unless
    /// the place has changed. A refresh for the snapshot already loading joins that load rather than
    /// fetching again (at launch, the first appearance and the scene becoming active arrive together).
    func refresh(snapshot: WatchSnapshot?) async {
        if let inFlight, inFlight.snapshot == snapshot {
            _ = await inFlight.task.value
            return
        }
        generation += 1
        let current = generation
        let place = snapshot.flatMap(Self.place(for:))
        if case let .forecast(shown) = content, shown.summary.placeID == place?.id {
            // Keep it.
        } else if place != nil {
            content = .loading
        }
        let fetch = self.fetch
        let now = self.now()
        let task = Task { await Self.makeContent(snapshot: snapshot, fetch: fetch, now: now) }
        inFlight = (snapshot, task)
        let content = await task.value
        guard current == generation else { return }
        inFlight = nil
        self.content = content
    }

    /// The place to show: the phone's selection, falling back as the phone and the widget do.
    static func place(for snapshot: WatchSnapshot) -> Place? {
        WidgetPlace.resolve(.sameAsApp, current: snapshot.current, saved: snapshot.saved, appSelected: snapshot.selectedPlaceID)
    }

    static func makeContent(
        snapshot: WatchSnapshot?,
        fetch: @Sendable (Coordinate) async throws -> ForecastResult,
        now: Date
    ) async -> WatchContent {
        guard let snapshot, let place = place(for: snapshot) else { return .setUp }
        guard let result = try? await fetch(place.coordinate) else { return .unavailable }
        let nights = ForecastBuilder.build(
            result.bundle, coordinate: place.coordinate, now: now,
            options: ScoringOptions(ignoreMoon: snapshot.ignoreMoonForDeepSky)
        )
        guard let summary = TonightSummary.make(
            place: place, nights: nights, fetchedAt: result.bundle.fetchedAt,
            fetchFailed: result.servedFromCacheAfterError, now: now
        ) else { return .noDarkHours }
        let later = nights.drop { $0.id != summary.night.id }.dropFirst().filter { !$0.hours.isEmpty }
        return .forecast(WatchForecast(summary: summary, nextNights: Array(later)))
    }
}
