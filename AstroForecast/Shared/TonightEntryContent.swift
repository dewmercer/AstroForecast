import AstroForecastKit
import Foundation

/// What a Tonight widget shows. Built without WidgetKit, so the app's tests can cover it.
enum TonightEntryContent: Equatable, Sendable {
    case summary(TonightSummary)
    /// The app has not yet moved its places and settings into the App Group.
    case setUp
    /// There are no places at all.
    case chooseAPlace
    /// No forecast: the fetch failed with nothing cached.
    case unavailable
    /// The forecast loaded, but no night ahead has dark hours (the midnight sun).
    case noDarkHours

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
        ) else { return .noDarkHours }
        return .summary(summary)
    }

    /// The timeline's entries: `content` now and, for a fresh summary, later entries so a deferred reload
    /// never leaves old data looking current. At dawn the next night becomes tonight (or, with none, the
    /// ended night stays, shown as stale), and once the forecast is `staleAfter` old it is shown as stale.
    static func timelineEntries(
        for content: TonightEntryContent, now: Date
    ) -> [(date: Date, content: TonightEntryContent)] {
        var entries = [(date: now, content: content)]
        guard case var .summary(shown) = content, !shown.isStale else { return entries }
        let staleAt = shown.fetchedAt.addingTimeInterval(TonightSummary.staleAfter)
        // At most three nights, so this ends after a few steps.
        while let last = entries.last?.date {
            let dawn = shown.night.hours.last.map { $0.time.addingTimeInterval(3600) } ?? shown.night.window.end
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
