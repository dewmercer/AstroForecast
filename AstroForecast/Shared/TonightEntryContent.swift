import AstroForecastKit
import Foundation

/// What a Tonight widget shows. Built without WidgetKit, so the app's tests can cover it.
enum TonightEntryContent: Equatable, Sendable {
    case summary(TonightSummary)
    /// The app has not yet moved its places and settings into the App Group.
    case setUp
    /// There are no places at all.
    case chooseAPlace
    /// No forecast: the fetch failed with nothing cached, or no night ahead has dark hours.
    case unavailable

    /// Resolves the widget's place, fetches (or reuses the cache) and summarizes tonight, scored with
    /// the app's settings.
    static func makeContent(
        choice: WidgetPlaceChoice,
        places: (current: Place?, saved: [Place]),
        settings: SharedSettingsReader,
        fetch: (Coordinate) async throws -> (ForecastBundle, servedFromCacheAfterError: Bool),
        now: Date
    ) async -> TonightEntryContent {
        guard settings.hasMigrated else { return .setUp }
        guard let place = WidgetPlace.resolve(
            choice, current: places.current, saved: places.saved, appSelected: settings.selectedPlaceID
        ) else { return .chooseAPlace }
        guard let (bundle, servedFromCacheAfterError) = try? await fetch(place.coordinate) else { return .unavailable }
        let nights = ForecastBuilder.build(
            bundle, coordinate: place.coordinate, now: now,
            options: ScoringOptions(ignoreMoon: settings.ignoreMoonForDeepSky)
        )
        guard let summary = TonightSummary.make(
            place: place, nights: nights, fetchedAt: bundle.fetchedAt, fetchFailed: servedFromCacheAfterError, now: now
        ) else { return .unavailable }
        return .summary(summary)
    }

    /// The timeline's entries: `content` now and, for a fresh summary, a second entry at the earlier of
    /// dawn and the time the forecast turns stale, so a deferred reload never leaves old data looking
    /// current. That entry shows the summary as stale or, once the night is over, no forecast.
    static func timelineEntries(
        for content: TonightEntryContent, now: Date
    ) -> [(date: Date, content: TonightEntryContent)] {
        let current = [(date: now, content: content)]
        guard case let .summary(summary) = content, !summary.isStale else { return current }
        let staleAt = summary.fetchedAt.addingTimeInterval(TonightSummary.staleAfter)
        let dawn = summary.night.hours.last.map { $0.time.addingTimeInterval(3600) } ?? summary.night.window.end
        let expiry = min(staleAt, dawn)
        guard expiry > now else { return current }
        return current + [(date: expiry, content: dawn <= staleAt ? .unavailable : .summary(summary.markedStale()))]
    }
}
