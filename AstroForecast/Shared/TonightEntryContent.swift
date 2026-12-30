// AstroForecast/Shared/TonightEntryContent.swift
//
// Purpose:
//   What a Tonight widget or complication shows, built without WidgetKit: resolving the place, loading
//   and scoring the forecast, sample content, and the timeline's later entries.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// What a Tonight widget shows. Built without WidgetKit, so the app's tests can cover it.
enum TonightEntryContent: Equatable, Sendable {
    /// Tonight's summary.
    case summary(TonightSummary)
    /// The app has not yet moved its places and settings into the App Group.
    case setUp
    /// There are no places at all.
    case chooseAPlace
    /// No forecast: the fetch failed with nothing cached.
    case unavailable
    /// The forecast loaded, but no night ahead has dark hours (the midnight sun).
    case noDarkHours

    /// Resolves the widget's place, fetches (or reuses the cache) and summarizes tonight, scored with the
    /// given settings. Takes plain values, so the iOS widget (through `SharedSettingsReader`) and the watch
    /// complications (through the watch's `WatchSnapshot`) share it.
    /// - Parameters:
    ///   - choice: The widget's place choice.
    ///   - places: The current-location place and the saved places.
    ///   - appSelected: The app's selected place, or nil.
    ///   - ignoreMoon: Rate deep sky by the Sun alone.
    ///   - nightRating: The observing options; the defaults by default.
    ///   - fetch: Fetches a place's forecast.
    ///   - now: The current time.
    /// - Returns: The content.
    static func makeContent(
        choice: WidgetPlaceChoice,
        places: (current: Place?, saved: [Place]),
        appSelected: UUID?,
        ignoreMoon: Bool,
        nightRating: NightRatingOptions = NightRatingOptions(),
        fetch: (Coordinate) async throws -> ForecastResult,
        now: Date
    ) async -> TonightEntryContent {
        guard let place = WidgetPlace.resolve(
            choice, current: places.current, saved: places.saved, appSelected: appSelected
        ) else { return .chooseAPlace }
        switch await load(place: place, ignoreMoon: ignoreMoon, nightRating: nightRating, fetch: fetch, now: now) {
        case .unavailable: return .unavailable
        case .noDarkHours: return .noDarkHours
        case let .loaded(summary, _): return .summary(summary)
        }
    }

    /// A place's forecast, scored and summarized: the step shared by the widgets, the complications and the
    /// watch app.
    enum Load: Sendable {
        /// The fetch failed with nothing cached.
        case unavailable
        /// No night ahead has dark hours.
        case noDarkHours
        /// Tonight's summary, and every night it was picked from.
        case loaded(TonightSummary, nights: [NightForecast])
    }

    /// Fetches a place's forecast and summarizes tonight.
    /// - Parameters:
    ///   - place: The place.
    ///   - ignoreMoon: Rate deep sky by the Sun alone.
    ///   - nightRating: The observing options; the defaults by default.
    ///   - fetch: Fetches a place's forecast.
    ///   - now: The current time.
    /// - Returns: The result.
    static func load(
        place: Place, ignoreMoon: Bool, nightRating: NightRatingOptions = NightRatingOptions(),
        fetch: (Coordinate) async throws -> ForecastResult, now: Date
    ) async -> Load {
        guard let result = try? await fetch(place.coordinate) else { return .unavailable }
        let nights = ForecastBuilder.build(
            result.bundle, coordinate: place.coordinate, now: now, options: ScoringOptions(ignoreMoon: ignoreMoon, bortle: place.bortle, night: nightRating)
        )
        guard let summary = TonightSummary.make(
            place: place, nights: nights, fetchedAt: result.bundle.fetchedAt,
            fetchFailed: result.servedFromCacheAfterError, now: now
        ) else { return .noDarkHours }
        return .loaded(summary, nights: nights)
    }

    /// Sample nights for widget placeholders and galleries: the bundled London forecast
    /// (`sample-forecast.json`), mid-afternoon on its first day, as in the app's tests. `.unavailable`
    /// when the bundle lacks it.
    /// - Parameter bundle: The bundle holding the sample; the main bundle by default.
    /// - Returns: The sample content.
    static func sample(in bundle: Bundle = .main) -> TonightEntryContent {
        let place = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)
        guard let url = bundle.url(forResource: "sample-forecast", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let weather = try? OpenMeteoDecoder.forecast(from: data),
              let first = weather.hours.first?.time else { return .unavailable }
        let now = first.addingTimeInterval(15 * 3600)
        let forecast = ForecastBundle(weather: weather, aerosol: [:], fetchedAt: now)
        let nights = ForecastBuilder.build(forecast, coordinate: place.coordinate, now: now)
        guard let summary = TonightSummary.make(place: place, nights: nights, fetchedAt: now, fetchFailed: false, now: now)
        else { return .unavailable }
        return .summary(summary)
    }

    /// The timeline's entries: `content` now and, for a fresh summary, later entries so a deferred reload
    /// never leaves old data looking current. At midnight the same night is drawn again, as "This Morning"
    /// (`NightLabel`, from the entry's date). At dawn the next night becomes tonight (or, with none, the
    /// ended night stays, shown as stale), and once the forecast is `staleAfter` old it is shown as stale.
    /// - Parameters:
    ///   - content: The content now.
    ///   - now: The current time.
    /// - Returns: The entries, earliest first.
    static func timelineEntries(
        for content: TonightEntryContent, now: Date
    ) -> [(date: Date, content: TonightEntryContent)] {
        var entries = [(date: now, content: content)]
        guard case var .summary(shown) = content, !shown.isStale else { return entries }
        let staleAt = shown.fetchedAt.addingTimeInterval(TonightSummary.staleAfter)
        // At most three nights, so this ends after a few steps.
        while let last = entries.last?.date {
            let dawn = shown.night.hours.last.map { $0.time.addingTimeInterval(3600) } ?? shown.night.window.end
            let midnight = shown.night.window.midnight
            if midnight > last, midnight < min(dawn, staleAt) {
                entries.append((date: midnight, content: .summary(shown)))
            }
            if staleAt <= dawn {
                if staleAt > last { entries.append((date: staleAt, content: .summary(shown.markedStale()))) }
                break
            }
            guard dawn > last else { break }
            guard let next = shown.advanced() else {
                entries.append((date: dawn, content: .summary(shown.markedStale())))
                break
            }
            entries.append((date: dawn, content: .summary(next)))
            shown = next
        }
        return entries
    }
}
