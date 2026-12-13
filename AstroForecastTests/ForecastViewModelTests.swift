// AstroForecastTests/ForecastViewModelTests.swift
//
// Purpose:
//   Tests for the forecast view model: loading, caching, staleness, place changes and overlapping
//   loads.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Forecast View Model.
@MainActor
struct ForecastViewModelTests {
    /// The selection is saved in the settings, so a new view model over them reopens on the same place.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func selectionIsRememberedAcrossLaunches() throws {
        let h = try Harness()
        h.places.add(h.london)
        h.places.add(h.paris)
        #expect(h.viewModel.selectedPlace == h.london)
        h.viewModel.selectedPlaceID = h.paris.id
        #expect(h.settings.selectedPlaceID == h.paris.id)

        let relaunched = ForecastViewModel(
            client: h.client, places: h.places,
            settings: AppSettings(defaults: h.defaults, notificationCenter: FakeNotificationCenter())
        )
        #expect(relaunched.selectedPlaceID == h.paris.id)
        #expect(relaunched.selectedPlace == h.paris)
    }

    /// After a place loads, the app warms the other places' caches in one combined request; switching to one
    /// later needs no network.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func loadPrefetchesTheOtherPlaces() async throws {
        let h = try Harness()
        let rome = Place(name: "Rome", coordinate: Coordinate(latitude: 41.9, longitude: 12.5)!)
        h.places.add(h.london)
        h.places.add(h.paris)
        h.places.add(rome)
        let viewModel = ForecastViewModel(client: h.client, places: h.places, settings: h.settings,
                                          now: { h.clock.now }, prefetchesOtherPlaces: true)
        viewModel.selectedPlaceID = h.london.id
        await viewModel.load()
        await viewModel.prefetch?.value
        let combined = try #require(h.fetcher.combinedURLs.first { $0.host == "api.open-meteo.com" })
        #expect(combined.query?.contains("latitude=48.85,41.90&longitude=2.35,12.50") == true)
        // Off by default (the harness's view model): no combined request.
        let before = h.fetcher.combinedURLs.count
        h.viewModel.selectedPlaceID = h.paris.id
        await h.viewModel.load()
        #expect(h.viewModel.prefetch == nil && h.fetcher.combinedURLs.count == before)
    }

    /// A newer load cancels the one in flight; the older one's late result never lands.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func overlappingLoadsEndInSecondResult() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.places.add(h.paris)
        h.viewModel.selectedPlaceID = h.london.id

        h.fetcher.setGating(true)
        let first = Task { await h.viewModel.load() }
        try await waitUntil { h.fetcher.heldCount == 2 }  // forecast + air quality
        h.fetcher.setGating(false)

        h.viewModel.selectedPlaceID = h.paris.id
        await h.viewModel.load()
        guard case .loaded(_, _, isStale: false) = h.viewModel.state else {
            Issue.record("Expected Paris loaded, got \(h.viewModel.state)")
            return
        }

        // The first load now fails (it was cancelled), which must not replace the second result.
        h.fetcher.releaseHeld()
        await first.value
        #expect(h.fetcher.cancelledCount == 2)
        guard case .loaded(_, _, isStale: false) = h.viewModel.state else {
            Issue.record("Expected the second load's result, got \(h.viewModel.state)")
            return
        }
    }

    /// Reloading the place already on screen keeps the nights visible instead of showing `.loading`.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func reloadOfSamePlaceRefreshesInPlace() async throws {
        let h = try Harness()
        h.places.add(h.london)
        await h.viewModel.load()
        guard case let .loaded(_, firstFetch, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }

        h.clock.advance(hours: 2)  // older than the cache's freshness limit, so it refetches
        h.fetcher.setGating(true)
        let reload = Task { await h.viewModel.load() }
        try await waitUntil { h.fetcher.heldCount == 2 }
        guard case .loaded = h.viewModel.state else {
            Issue.record("Expected nights to stay on screen, got \(h.viewModel.state)")
            return
        }
        h.fetcher.setGating(false)
        h.fetcher.releaseHeld()
        await reload.value
        guard case let .loaded(_, fetchedAt, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        #expect(fetchedAt > firstFetch)
    }

    /// Switching place shows `.loading` rather than the previous place's nights.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func switchingPlaceShowsLoading() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.places.add(h.paris)
        h.viewModel.selectedPlaceID = h.london.id
        await h.viewModel.load()

        h.viewModel.selectedPlaceID = h.paris.id
        h.fetcher.setGating(true)
        let load = Task { await h.viewModel.load() }
        try await waitUntil { h.fetcher.heldCount == 2 }
        #expect(h.viewModel.state == .loading)
        h.fetcher.setGating(false)
        h.fetcher.releaseHeld()
        await load.value
    }

    /// Test: No places gives no place state.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func noPlacesGivesNoPlaceState() async throws {
        let h = try Harness()
        await h.viewModel.load()
        #expect(h.viewModel.state == .noPlace)
        #expect(h.fetcher.callCount == 0)
    }

    /// Test: Loads nights.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func loadsNights() async throws {
        let h = try Harness()
        h.places.add(h.london)
        await h.viewModel.load()
        guard case let .loaded(nights, fetchedAt, isStale) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        #expect(nights.count == 7)
        #expect(nights.contains { !$0.hours.isEmpty })
        #expect(fetchedAt == h.clock.now)
        #expect(!isStale)
    }

    /// Test: Offline first launch fails.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func offlineFirstLaunchFails() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.fetcher.setOffline(true)
        await h.viewModel.load()
        #expect(h.viewModel.state == .failed(.offlineNoCache))
    }

    /// Test: Offline with cache is stale.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func offlineWithCacheIsStale() async throws {
        let h = try Harness()
        h.places.add(h.london)
        await h.viewModel.load()
        let firstFetch = h.clock.now

        h.clock.advance(hours: 2)
        h.fetcher.setOffline(true)
        await h.viewModel.load()
        guard case let .loaded(nights, fetchedAt, isStale) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        #expect(nights.count == 7)
        #expect(fetchedAt == firstFetch)
        #expect(isStale)
    }

    /// Setting the shown place's Bortle class rebuilds its nights, capped by the sky glow, without a fetch.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func bortleRebuildsTheShownPlace() async throws {
        let h = try CloudyThenClear.harness()
        h.places.add(h.london)
        await h.viewModel.load()
        guard case let .loaded(before, _, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        let clear = try #require(before.dropFirst().first)
        #expect(clear.deepSky.rating > .poor)

        h.places.setBortle(id: h.london.id, to: 8)
        #expect(h.places.saved.first?.bortle == 8)
        h.viewModel.placesChanged()
        guard case let .loaded(after, _, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        let city = try #require(after.dropFirst().first)
        #expect(city.deepSky.rating == .poor)
        #expect(city.deepSky.limitingFactor == .lightPollution(bortle: 8))
        #expect(h.fetcher.callCount == 0)

        // Kept across launches.
        #expect(PlaceStore(fileURL: h.places.fileURL).saved.first?.bortle == 8)
        h.places.setBortle(id: h.london.id, to: nil)
        h.viewModel.placesChanged()
        guard case let .loaded(cleared, _, _) = h.viewModel.state else { return }
        #expect(cleared.dropFirst().first?.deepSky == clear.deepSky)
    }

    /// Ignoring the Moon rebuilds the nights on screen from the loaded forecast without a fetch, even
    /// once the cache is too old to be served.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func scoringOptionsRebuildWithoutFetching() async throws {
        let h = try MoonlitLondon.harness()
        h.places.add(h.london)
        await h.viewModel.load()
        guard case let .loaded(before, fetchedAt, false) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        let moonlit = try #require(before.first)
        #expect(moonlit.deepSkyLimitedByMoon)
        #expect(h.fetcher.callCount == 0)  // served from the cache

        h.clock.advance(hours: 2)  // the cache is now stale: going through the client would fetch
        h.viewModel.scoringOptions = ScoringOptions(ignoreMoon: true)
        guard case let .loaded(after, rebuiltFetchedAt, false) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        #expect(h.fetcher.callCount == 0)
        #expect(rebuiltFetchedAt == fetchedAt)
        let dark = try #require(after.first)
        #expect(!dark.deepSkyLimitedByMoon)
        #expect(dark.deepSky.rating > moonlit.deepSky.rating)
        // The Moon rows are still there.
        #expect(dark.hours.contains { $0.moonAltitude > 0 && $0.moonIllumination > 0.9 })

        h.viewModel.scoringOptions = ScoringOptions(ignoreMoon: false)
        guard case let .loaded(restored, _, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        #expect(restored.first?.deepSkyLimitedByMoon == true)
        #expect(h.fetcher.callCount == 0)
    }

    /// Test: Default selection prefers current location.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func defaultSelectionPrefersCurrentLocation() async throws {
        let h = try Harness()
        h.places.add(Place(name: "Nowhere", coordinate: Coordinate(latitude: 0, longitude: 0)!))
        h.places.updateCurrentLocation(h.london.coordinate, name: "London")
        #expect(h.viewModel.selectedPlace == h.places.current)

        let saved = try #require(h.places.saved.first)
        h.viewModel.selectedPlaceID = saved.id
        #expect(h.viewModel.selectedPlace == saved)

        h.places.delete(id: saved.id)
        #expect(h.viewModel.selectedPlace == h.places.current)
    }
}
