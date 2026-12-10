import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

@MainActor
struct ForecastViewModelTests {
    /// A newer load cancels the one in flight; the older one's late result never lands.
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

    @Test func noPlacesGivesNoPlaceState() async throws {
        let h = try Harness()
        await h.viewModel.load()
        #expect(h.viewModel.state == .noPlace)
        #expect(h.fetcher.callCount == 0)
    }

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

    @Test func offlineFirstLaunchFails() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.fetcher.setOffline(true)
        await h.viewModel.load()
        #expect(h.viewModel.state == .failed(.offlineNoCache))
    }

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
