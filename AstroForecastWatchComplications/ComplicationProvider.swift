// AstroForecastWatchComplications/ComplicationProvider.swift
//
// Purpose:
//   The complications' timeline entries and provider: fetches through the watch's shared forecast
//   cache with the iPhone's last snapshot, and recommends a configuration per saved place.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import WidgetKit

/// One moment of a complication: what to show, and the zone to show its times in.
struct ComplicationEntry: TimelineEntry {
    /// When the entry is shown.
    let date: Date
    /// What it shows.
    let content: TonightEntryContent
    /// The display settings.
    let display: WatchDisplay

    /// "Tonight", or "This Morning" once the entry's time is past midnight at the place.
    /// - Parameter summary: Tonight's summary.
    /// - Returns: The label.
    func label(for summary: TonightSummary) -> NightLabel {
        .current(summary.night.window, at: date)
    }

    /// The zone the times are shown in, as in the app.
    /// - Parameter summary: Tonight's summary.
    /// - Returns: The zone to show times in.
    func displayTimeZone(for summary: TonightSummary) -> TimeZone {
        display.timeZone(for: summary.timeZone)
    }

    /// The bundled London sample, for placeholders and the face gallery.
    static let sample = ComplicationEntry(date: .now, content: .sample(), display: WatchDisplay(snapshot: nil))
}

/// Builds complication timelines as the iPhone widget does: an entry now, reloaded at the `WidgetSchedule`
/// points, with later entries for dawn and staleness. The places and settings are the iPhone's last
/// snapshot, and the forecast cache is the watch app's, both in the watch App Group.
struct ComplicationProvider: AppIntentTimelineProvider {
    /// Without a forecast, try again in an hour.
    private static let retryInterval: TimeInterval = 3600

    /// - Parameter context: The complication's context.
    /// - Returns: The sample entry.
    func placeholder(in context: Context) -> ComplicationEntry {
        .sample
    }

    /// The gallery's and transient views' entry.
    /// - Parameters:
    ///   - configuration: The complication's settings.
    ///   - context: The complication's context.
    /// - Returns: The entry, or the sample in the gallery when there is no forecast yet.
    func snapshot(for configuration: ComplicationIntent, in context: Context) async -> ComplicationEntry {
        let entry = await entry(for: configuration, now: .now)
        // The face gallery shows the sample until the watch has a forecast to show.
        switch entry.content {
        case .summary: return entry
        case .setUp, .chooseAPlace, .unavailable, .noDarkHours: return context.isPreview ? .sample : entry
        }
    }

    /// - Parameters:
    ///   - configuration: The complication's settings.
    ///   - context: The complication's context.
    /// - Returns: The entries, reloaded at the next schedule point.
    func timeline(for configuration: ComplicationIntent, in context: Context) async -> Timeline<ComplicationEntry> {
        let now = Date.now
        let entry = await entry(for: configuration, now: now)
        var next = now.addingTimeInterval(Self.retryInterval)
        if case let .summary(summary) = entry.content,
           let first = WidgetSchedule.reloadDates(after: now, night: summary.night, timeZone: summary.timeZone).first {
            next = first
        }
        let entries = TonightEntryContent.timelineEntries(for: entry.content, now: now).map {
            ComplicationEntry(date: $0.date, content: $0.content, display: entry.display)
        }
        return Timeline(entries: entries, policy: .after(next))
    }

    /// The faces' choices: "Same as app", then each saved place.
    /// - Returns: One configuration per choice.
    func recommendations() -> [AppIntentRecommendation<ComplicationIntent>] {
        ComplicationPlaceQuery.all().map { place in
            AppIntentRecommendation(intent: ComplicationIntent(place: place), description: place.displayRepresentation.title)
        }
    }

    /// The entry now.
    /// - Parameters:
    ///   - configuration: The complication's settings.
    ///   - now: The current time.
    /// - Returns: The entry.
    private func entry(for configuration: ComplicationIntent, now: Date) async -> ComplicationEntry {
        let snapshot = WatchGroup.savedSnapshot()
        let display = WatchDisplay(snapshot: snapshot)
        guard let container = WatchGroup.containerURL() else {
            return ComplicationEntry(date: now, content: .setUp, display: display)
        }
        let client = OpenMeteoClient(
            fetcher: URLSessionFetcher(), cache: ForecastCache(directory: WatchGroup.forecastCacheDirectory(in: container))
        )
        let content = await TonightEntryContent.makeContent(
            snapshot: snapshot, choice: configuration.placeChoice,
            fetch: { try await client.forecast(for: $0, model: display.weatherModel, forceRefresh: false) }, now: now
        )
        return ComplicationEntry(date: now, content: content, display: display)
    }
}
