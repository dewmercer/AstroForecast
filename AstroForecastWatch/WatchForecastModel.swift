// AstroForecastWatch/WatchForecastModel.swift
//
// Purpose:
//   The watch's forecast model: loads the snapshot's place through the Kit's client and cache, scores
//   it with the phone's settings, and tells the complications when a new forecast is shown.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation

/// What the watch shows.
enum WatchContent: Equatable, Sendable {
    /// No snapshot from the iPhone yet, or one without places.
    case setUp
    /// The forecast is loading.
    case loading
    /// No forecast: the fetch failed with nothing cached.
    case unavailable
    /// The forecast loaded, but no night ahead has dark hours (the midnight sun).
    case noDarkHours
    /// The forecast.
    case forecast(WatchForecast)
}

/// Tonight, the nights after it, and how fresh the forecast is.
struct WatchForecast: Equatable, Sendable {
    /// Tonight, picked with the app's rule, and the forecast's freshness (stale after 6 hours of failed fetches).
    let summary: TonightSummary
    /// The nights after tonight that have dark hours.
    let nextNights: [NightForecast]
    /// Tonight's planets, meteor showers and any lunar eclipse, for the place shown.
    let sky: SkyTonight

    /// Tonight or a later night, by id.
    /// - Parameter id: The night's id.
    /// - Returns: The night, or nil.
    func night(_ id: NightForecast.ID) -> NightForecast? {
        summary.night.id == id ? summary.night : nextNights.first { $0.id == id }
    }
}

/// Loads the forecast for the snapshot's place, as the widgets do: through the Kit's client and its
/// 1-hour cache, scored with the phone's settings.
@MainActor
@Observable
final class WatchForecastModel {
    /// What the watch shows.
    private(set) var content: WatchContent = .loading
    /// Fetches a place's forecast.
    @ObservationIgnored private let fetch: @Sendable (Coordinate) async throws -> ForecastResult
    /// The current time (replaceable in tests).
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Told when a new forecast is shown, so the complications follow it.
    @ObservationIgnored private let complications: ComplicationReloader
    /// Counts refreshes, so a slow one never overwrites a later one.
    @ObservationIgnored private var generation = 0
    /// The load under way, and the snapshot it is for.
    @ObservationIgnored private var inFlight: (snapshot: WatchSnapshot?, task: Task<WatchContent, Never>)?

    /// - Parameters:
    ///   - fetch: Fetches a place's forecast.
    ///   - now: The current time; the system clock by default.
    ///   - complications: Reloads the complications; does nothing by default.
    init(fetch: @escaping @Sendable (Coordinate) async throws -> ForecastResult,
         now: @escaping @Sendable () -> Date = Date.init,
         complications: ComplicationReloader = .none) {
        self.fetch = fetch
        self.now = now
        self.complications = complications
    }

    /// The real model: Open-Meteo, cached in the watch App Group (or, without it, the app's own caches).
    /// - Parameter complications: Reloads the complications.
    /// - Returns: The model.
    static func live(complications: ComplicationReloader) -> WatchForecastModel {
        let directory = WatchGroup.containerURL().map(WatchGroup.forecastCacheDirectory(in:))
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("forecasts", isDirectory: true)
        let client = OpenMeteoClient(fetcher: URLSessionFetcher(), cache: ForecastCache(directory: directory))
        return WatchForecastModel(
            fetch: {
                // The phone's weather model, read at each fetch so a change sent from the phone applies.
                let model = WatchDisplay(snapshot: WatchGroup.savedSnapshot()).weatherModel
                return try await client.forecast(for: $0, model: model, forceRefresh: false)
            },
            complications: complications
        )
    }

    /// Refetches (or reuses the cache) and rebuilds. The current forecast stays up while it loads, unless
    /// the place has changed. A refresh for the snapshot already loading joins that load rather than
    /// fetching again (at launch, the first appearance and the scene becoming active arrive together).
    /// - Parameter snapshot: The phone's snapshot, or nil before one arrives.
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
        let changed = content != self.content
        self.content = content
        if changed, case .forecast = content { complications.reloadTimelines() }
    }

    /// The place to show: the phone's selection, falling back as the phone and the widget do.
    /// - Parameter snapshot: The phone's snapshot.
    /// - Returns: The place, or nil when there are none.
    static func place(for snapshot: WatchSnapshot) -> Place? {
        WidgetPlace.resolve(.sameAsApp, current: snapshot.current, saved: snapshot.saved, appSelected: snapshot.selectedPlaceID)
    }

    /// Loads and scores the snapshot's place.
    /// - Parameters:
    ///   - snapshot: The phone's snapshot, or nil.
    ///   - fetch: Fetches a place's forecast.
    ///   - now: The current time.
    /// - Returns: The content.
    static func makeContent(
        snapshot: WatchSnapshot?,
        fetch: @Sendable (Coordinate) async throws -> ForecastResult,
        now: Date
    ) async -> WatchContent {
        guard let snapshot, let place = place(for: snapshot) else { return .setUp }
        // The same fetch, scoring and choice of tonight as the widgets and the complications.
        switch await TonightEntryContent.load(
            place: place, ignoreMoon: snapshot.ignoreMoonForDeepSky,
            nightRating: snapshot.nightRating ?? NightRatingOptions(), fetch: fetch, now: now
        ) {
        case .unavailable: return .unavailable
        case .noDarkHours: return .noDarkHours
        case let .loaded(summary, nights):
            let later = nights.drop { $0.id != summary.night.id }.dropFirst().filter { !$0.hours.isEmpty }
            let sky = SkyCache.shared.sky(window: summary.night.window, coordinate: place.coordinate)
            return .forecast(WatchForecast(summary: summary, nextNights: Array(later), sky: sky))
        }
    }
}
