// AstroForecastTests/TonightProviderTests.swift
//
// Purpose:
//   Tests for the Tonight widget's content and timeline entries.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// The widget's entry builder: which content a widget shows for a place choice, settings and fetch.
struct TonightProviderTests {
    /// London.
    private let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)

    /// Settings already migrated into the group.
    /// - Parameters:
    ///   - storage: The test's storage.
    ///   - ignoreMoon: Whether deep sky ignores the Moon; false by default.
    /// - Returns: The settings reader.
    private func migratedSettings(_ storage: TestStorage, ignoreMoon: Bool = false) -> SharedSettingsReader {
        storage.defaults.set(true, forKey: SharedStorageMigration.flagKey)
        storage.defaults.set(ignoreMoon, forKey: SettingsKey.ignoreMoonForDeepSky)
        return SharedSettingsReader(defaults: storage.defaults)
    }

    /// Builds widget content for "Same as app".
    /// - Parameters:
    ///   - places: The current location and saved places.
    ///   - settings: The settings.
    ///   - bundle: The forecast served, or nil for a failed fetch.
    ///   - servedFromCacheAfterError: Whether it is a cached fallback; false by default.
    ///   - now: The current time; the moonlit sample's afternoon by default.
    /// - Returns: The content.
    private func content(
        places: (current: Place?, saved: [Place]), settings: SharedSettingsReader,
        bundle: ForecastBundle? = nil, servedFromCacheAfterError: Bool = false, now: Date = MoonlitLondon.afternoon
    ) async -> TonightEntryContent {
        await TonightEntryContent.makeContent(
            choice: .sameAsApp, places: places, settings: settings,
            fetch: { _ in
                guard let bundle else { throw URLError(.notConnectedToInternet) }
                return (bundle, servedFromCacheAfterError: servedFromCacheAfterError)
            },
            now: now
        )
    }

    /// Test: Content set up when not migrated.
    @Test func contentSetUpWhenNotMigrated() async {
        let storage = TestStorage()
        let result = await content(places: (nil, []), settings: SharedSettingsReader(defaults: storage.defaults))
        #expect(result == .setUp)
    }

    /// Test: Content choose aplace when no places.
    @Test func contentChooseAPlaceWhenNoPlaces() async {
        let storage = TestStorage()
        let result = await content(places: (nil, []), settings: migratedSettings(storage))
        #expect(result == .chooseAPlace)
    }

    /// Test: Content uses ignore moon.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func contentUsesIgnoreMoon() async throws {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon)
        let moonlit = await content(places: (nil, [london]), settings: migratedSettings(TestStorage()), bundle: bundle)
        let dark = await content(
            places: (nil, [london]), settings: migratedSettings(TestStorage(), ignoreMoon: true), bundle: bundle
        )
        guard case let .summary(moonlitSummary) = moonlit, case let .summary(darkSummary) = dark else {
            Issue.record("Expected summaries, got \(moonlit) and \(dark)")
            return
        }
        #expect(moonlitSummary.placeID == london.id)
        #expect(darkSummary.night.deepSky.rating > moonlitSummary.night.deepSky.rating)
    }

    /// The widgets (and the watch, which shares this step) score with the place's Bortle class.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func contentUsesThePlacesBortleClass() async throws {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon)
        var city = london
        city.bortle = 8
        let result = await content(
            places: (nil, [city]), settings: migratedSettings(TestStorage(), ignoreMoon: true), bundle: bundle
        )
        guard case let .summary(summary) = result else {
            Issue.record("Expected a summary, got \(result)")
            return
        }
        #expect(summary.night.deepSky.rating == .poor)
        #expect(summary.night.deepSky.limitingFactor == .lightPollution(bortle: 8))
    }

    /// Test: Content stale after failed fetch.
    @Test func contentStaleAfterFailedFetch() async {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon.addingTimeInterval(-7 * 3600))
        let result = await content(
            places: (nil, [london]), settings: migratedSettings(TestStorage()), bundle: bundle,
            servedFromCacheAfterError: true
        )
        guard case let .summary(summary) = result else {
            Issue.record("Expected a summary, got \(result)")
            return
        }
        #expect(summary.isStale)
    }

    /// The settings form (the iOS widget's) gives what the value form (shared with the watch complications)
    /// gives for the same inputs, after its set-up check.
    @Test func iosWidgetContentUnchanged() async {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon)
        let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)
        let storage = TestStorage()
        storage.defaults.set(paris.id.uuidString, forKey: SettingsKey.selectedPlaceID)
        let settings = migratedSettings(storage, ignoreMoon: true)
        for places in [(current: Place?.none, saved: [london, paris]), (current: Place?.none, saved: [Place]())] {
            let viaSettings = await content(places: places, settings: settings, bundle: bundle)
            let viaValues = await TonightEntryContent.makeContent(
                choice: .sameAsApp, places: places, appSelected: paris.id, ignoreMoon: true,
                fetch: { _ in ForecastResult(bundle: bundle, servedFromCacheAfterError: false) },
                now: MoonlitLondon.afternoon
            )
            #expect(viaSettings == viaValues)
        }
        guard case let .summary(summary) = await content(places: (nil, [london, paris]), settings: settings, bundle: bundle) else {
            Issue.record("Expected a summary")
            return
        }
        #expect(summary.placeID == paris.id)
    }

    /// Test: Content unavailable when fetch fails without cache.
    @Test func contentUnavailableWhenFetchFailsWithoutCache() async {
        let result = await content(places: (nil, [london]), settings: migratedSettings(TestStorage()))
        #expect(result == .unavailable)
    }

    /// Test: Content not stale when failed fetch served recent cache.
    @Test func contentNotStaleWhenFailedFetchServedRecentCache() async {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon.addingTimeInterval(-5 * 3600))
        let result = await content(
            places: (nil, [london]), settings: migratedSettings(TestStorage()), bundle: bundle,
            servedFromCacheAfterError: true
        )
        guard case let .summary(summary) = result else {
            Issue.record("Expected a summary, got \(result)")
            return
        }
        #expect(!summary.isStale)
    }

    // MARK: Timeline entries

    /// - Parameters:
    ///   - fetchedAt: When the forecast was fetched.
    ///   - now: The current time.
    /// - Returns: Tonight's summary.
    /// - Throws: `TimelineTestError.noSummary` when the content isn't a summary.
    private func summary(fetchedAt: Date, now: Date) async throws -> TonightSummary {
        let result = await content(
            places: (nil, [london]), settings: migratedSettings(TestStorage()),
            bundle: MoonlitLondon.bundle(fetchedAt: fetchedAt), now: now
        )
        guard case let .summary(summary) = result else { throw TimelineTestError.noSummary }
        return summary
    }

    /// The content wasn't a summary.
    private enum TimelineTestError: Error {
        /// There was no summary.
        case noSummary
    }

    /// A fresh forecast turns stale 6 hours after it was fetched, even if WidgetKit defers the reload.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func timelineTurnsStaleSixHoursAfterTheFetch() async throws {
        let now = MoonlitLondon.afternoon
        let fresh = try await summary(fetchedAt: now, now: now)
        let entries = TonightEntryContent.timelineEntries(for: .summary(fresh), now: now)
        #expect(entries.map(\.date) == [now, now.addingTimeInterval(6 * 3600)])
        #expect(entries.map(\.content) == [.summary(fresh), .summary(fresh.markedStale())])
    }

    /// A fresh forecast still current at midnight is drawn again then, so the widget turns to "This Morning" on time.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func timelineRedrawsAtMidnight() async throws {
        let afternoon = MoonlitLondon.afternoon
        let midnight = try await summary(fetchedAt: afternoon, now: afternoon).night.window.midnight
        let now = midnight.addingTimeInterval(-2 * 3600)
        let fresh = try await summary(fetchedAt: now, now: now)
        let entries = TonightEntryContent.timelineEntries(for: .summary(fresh), now: now)
        #expect(entries.map(\.date) == [now, midnight, now.addingTimeInterval(6 * 3600)])
        #expect(entries.map(\.content) == [.summary(fresh), .summary(fresh), .summary(fresh.markedStale())])
        #expect(entries.map { NightLabel.current(fresh.night.window, at: $0.date) } == [.tonight, .thisMorning, .thisMorning])
    }

    /// When the night ends before the forecast would turn stale, the next night becomes tonight at dawn,
    /// then turns stale once the forecast is six hours old.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func timelineMovesToTheNextNightAtDawn() async throws {
        let afternoon = MoonlitLondon.afternoon
        let first = try await summary(fetchedAt: afternoon, now: afternoon)
        let dawn = try #require(first.night.hours.last?.time).addingTimeInterval(3600)
        let now = dawn.addingTimeInterval(-2 * 3600)
        let late = try await summary(fetchedAt: now, now: now)
        #expect(late.night.id == first.night.id)
        let next = try #require(late.advanced())
        let entries = TonightEntryContent.timelineEntries(for: .summary(late), now: now)
        #expect(entries.map(\.date) == [now, dawn, now.addingTimeInterval(6 * 3600)])
        #expect(entries.map(\.content) == [.summary(late), .summary(next), .summary(next.markedStale())])
    }

    /// With no later night to move on to, the ended night stays, shown as stale, rather than "no forecast".
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func timelineKeepsTheLastNightStaleAtDawn() async throws {
        let afternoon = MoonlitLondon.afternoon
        let first = try await summary(fetchedAt: afternoon, now: afternoon)
        let dawn = try #require(first.night.hours.last?.time).addingTimeInterval(3600)
        let now = dawn.addingTimeInterval(-2 * 3600)
        let late = try await summary(fetchedAt: now, now: now)
        let alone = try #require(
            TonightSummary.make(place: london, nights: [late.night], fetchedAt: now, fetchFailed: false, now: now)
        )
        let entries = TonightEntryContent.timelineEntries(for: .summary(alone), now: now)
        #expect(entries.map(\.date) == [now, dawn])
        #expect(entries.map(\.content) == [.summary(alone), .summary(alone.markedStale())])
    }

    /// A forecast that loads but has no dark hours ahead (the midnight sun) says so, rather than "Can't update".
    @Test func contentNoDarkHoursUnderTheMidnightSun() async {
        // December near the South Pole: the sun never sets.
        let pole = Place(name: "Amundsen-Scott", coordinate: Coordinate(latitude: -89.99, longitude: 0)!)
        let result = await content(
            places: (nil, [pole]), settings: migratedSettings(TestStorage()),
            bundle: MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon)
        )
        #expect(result == .noDarkHours)
    }

    /// Test: Timeline has one entry without afresh summary.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func timelineHasOneEntryWithoutAFreshSummary() async throws {
        let now = MoonlitLondon.afternoon
        let stale = try await summary(fetchedAt: now.addingTimeInterval(-7 * 3600), now: now).markedStale()
        #expect(TonightEntryContent.timelineEntries(for: .summary(stale), now: now).map(\.content) == [.summary(stale)])
        #expect(TonightEntryContent.timelineEntries(for: .chooseAPlace, now: now).map(\.date) == [now])
    }

    /// The app carries the widget extension on every platform: iPhone, iPad and the Mac.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func appEmbedsTheWidgetExtension() throws {
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)
        let widgets = plugIns.appendingPathComponent("AstroForecastWidgets.appex")
        #expect(FileManager.default.fileExists(atPath: widgets.path))
    }
}
