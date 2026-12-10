import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

private final class BundleToken {}

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}

/// Serves the London fixtures, or fails every request when offline.
private final class StubFetcher: HTTPFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var _offline = false
    private var _callCount = 0

    var callCount: Int { lock.withLock { _callCount } }
    func setOffline(_ value: Bool) { lock.withLock { _offline = value } }

    func data(from url: URL) async throws -> Data {
        let offline = lock.withLock { _callCount += 1; return _offline }
        if offline { throw URLError(.notConnectedToInternet) }
        switch url.host {
        case "api.open-meteo.com": return try fixture("forecast-london")
        case "air-quality-api.open-meteo.com": return try fixture("air-quality-london")
        default: throw URLError(.badURL)
        }
    }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date
    init(_ now: Date) { _now = now }
    var now: Date { lock.withLock { _now } }
    func advance(hours: Double) { lock.withLock { _now = _now.addingTimeInterval(hours * 3600) } }
}

@MainActor
private struct Harness {
    let fetcher = StubFetcher()
    let clock: Clock
    let places: PlaceStore
    let viewModel: ForecastViewModel
    let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)

    init() throws {
        // Mid-afternoon of the fixture's first day, as in the Kit's ForecastBuilderTests.
        let firstHour = try OpenMeteoDecoder.forecast(from: fixture("forecast-london")).hours[0].time
        let clock = Clock(firstHour.addingTimeInterval(15 * 3600))
        self.clock = clock
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FVMTests-\(UUID().uuidString)")
        places = PlaceStore(fileURL: root.appendingPathComponent("places.json"))
        let client = OpenMeteoClient(
            fetcher: fetcher, cache: ForecastCache(directory: root.appendingPathComponent("forecasts")),
            now: { clock.now }
        )
        viewModel = ForecastViewModel(client: client, places: places, now: { clock.now })
    }
}

@MainActor
struct ForecastViewModelTests {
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
