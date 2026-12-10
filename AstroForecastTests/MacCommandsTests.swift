import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

/// A location source with access denied: the commands work with saved places only.
@MainActor
private final class DeniedLocation: LocationProviding {
    var authorization: CLAuthorizationStatus = .denied
    var isAuthorized: Bool { false }
    func requestWhenInUse() {}
    func currentCoordinate() async -> Coordinate? { nil }
    func placeName(for coordinate: Coordinate) async -> String? { nil }
}

/// The entry points behind the Mac menu commands (File > New Place…, View > Refresh).
@MainActor
struct MacCommandsTests {
    private func makeModel(_ h: Harness) -> AppModel {
        AppModel(
            places: h.places, location: DeniedLocation(), forecast: h.viewModel, client: h.client,
            settings: h.settings, reloader: FakeWidgetReloader()
        )
    }

    /// Refresh forces a fetch of a forecast that a plain load would still serve from the cache, but
    /// not within the manual-refresh throttle (10 minutes) of the last fetch.
    @Test func refreshNowForcesReloadRespectingThrottle() async throws {
        let h = try Harness()
        h.places.add(h.london)
        let model = makeModel(h)
        await model.forecast.load()
        #expect(h.fetcher.callCount == 2)  // forecast and air quality

        // 30 minutes on: fresh enough for a plain load, old enough for a forced one.
        h.clock.advance(hours: 0.5)
        await model.forecast.load()
        #expect(h.fetcher.callCount == 2)
        await model.refreshNow()
        #expect(h.fetcher.callCount == 4)

        // Within the throttle: served from the cache just written.
        h.clock.advance(hours: 0.1)
        await model.refreshNow()
        #expect(h.fetcher.callCount == 4)
        guard case .loaded = model.forecast.state else {
            Issue.record("Expected loaded, got \(model.forecast.state)")
            return
        }
    }

    /// File > New Place… shows the add-place sheet.
    @Test func requestNewPlaceShowsAddPlace() throws {
        let model = makeModel(try Harness())
        #expect(model.isAddingPlace == false)
        model.requestNewPlace()
        #expect(model.isAddingPlace == true)
    }
}
