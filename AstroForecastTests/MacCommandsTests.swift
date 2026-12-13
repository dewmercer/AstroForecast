// AstroForecastTests/MacCommandsTests.swift
//
// Purpose:
//   Tests for the Mac menu commands: refresh and choosing places.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

/// A location source with access denied: the commands work with saved places only.
@MainActor
private final class DeniedLocation: LocationProviding {
    /// Location access: denied.
    var authorization: CLAuthorizationStatus = .denied
    /// Never authorized.
    var isAuthorized: Bool { false }
    /// Does nothing.
    func requestWhenInUse() {}
    /// - Returns: Never a fix.
    func currentCoordinate() async -> Coordinate? { nil }
    /// - Parameter coordinate: Ignored.
    /// - Returns: Never a name.
    func placeName(for coordinate: Coordinate) async -> String? { nil }
}

/// The entry points behind the Mac menu commands (File > New Place…, View > Refresh).
@MainActor
struct MacCommandsTests {
    /// An app model on the harness.
    /// - Parameters:
    ///   - h: The harness.
    ///   - reloader: The widget reloader; a new fake by default.
    /// - Returns: The model.
    private func makeModel(_ h: Harness, reloader: FakeWidgetReloader = FakeWidgetReloader()) -> AppModel {
        AppModel(
            places: h.places, location: DeniedLocation(), forecast: h.viewModel, client: h.client,
            settings: h.settings, reloader: reloader
        )
    }

    /// Refresh forces a fetch of a forecast that a plain load would still serve from the cache, but
    /// not within the manual-refresh throttle (10 minutes) of the last fetch.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func refreshNowForcesReloadRespectingThrottle() async throws {
        let h = try Harness()
        h.places.add(h.london)
        let reloader = FakeWidgetReloader()
        let model = makeModel(h, reloader: reloader)
        await model.forecast.load()
        #expect(h.fetcher.callCount == 2)  // forecast and air quality

        // 30 minutes on: fresh enough for a plain load, old enough for a forced one.
        h.clock.advance(hours: 0.5)
        await model.forecast.load()
        #expect(h.fetcher.callCount == 2)
        await model.refreshNow()
        #expect(h.fetcher.callCount == 4)
        // The widgets pick up the newer shared cache.
        #expect(reloader.count == 1)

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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func requestNewPlaceShowsAddPlace() throws {
        let model = makeModel(try Harness())
        #expect(model.isAddingPlace == false)
        model.requestNewPlace()
        #expect(model.isAddingPlace == true)
    }

    /// ⌘N while the Places sheet is up closes it, then shows add-place once it has gone, since one
    /// view can present only one sheet at a time.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func requestNewPlaceWhilePlacesOpen() throws {
        let model = makeModel(try Harness())
        model.isShowingPlaces = true
        model.requestNewPlace()
        #expect(model.isShowingPlaces == false)
        #expect(model.isAddingPlace == false)  // not yet: the Places sheet is still going away

        model.placesSheetDismissed()
        #expect(model.isAddingPlace == true)

        // Closing Places by other routes shows nothing.
        model.isAddingPlace = false
        model.isShowingPlaces = true
        model.isShowingPlaces = false
        model.placesSheetDismissed()
        #expect(model.isAddingPlace == false)
    }
}
