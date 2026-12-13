// AstroForecastTests/DeepLinkTests.swift
//
// Purpose:
//   Tests for the astroforecast://night deep links: parsing, choosing the place and night, and opening
//   it.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

/// Serves the London fixtures relabelled to another time zone, as a place there would get.
private struct ZoneFetcher: HTTPFetching {
    /// The time-zone id to report.
    let zone: String

    /// - Parameter url: The request.
    /// - Returns: The relabelled fixture.
    /// - Throws: An error when the fixture is missing.
    func data(from url: URL) async throws -> Data {
        let name = url.host == "api.open-meteo.com" ? "forecast-london" : "air-quality-london"
        let text = try #require(String(data: fixture(name), encoding: .utf8))
        return Data(text.replacingOccurrences(of: "\"timezone\":\"Europe/London\"", with: "\"timezone\":\"\(zone)\"").utf8)
    }
}

@MainActor
/// A location source with access denied.
private final class StubLocation: LocationProviding {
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

/// Opening a night from a widget link: `AppModel.open`.
@MainActor
struct DeepLinkTests {
    /// An app model on the harness.
    /// - Parameters:
    ///   - h: The harness.
    ///   - fetcher: A fetcher to use instead of the harness's; nil by default.
    /// - Returns: The model.
    private func makeModel(_ h: Harness, fetcher: (any HTTPFetching)? = nil) -> AppModel {
        var client = h.client
        var forecast = h.viewModel
        if let fetcher {
            let clock = h.clock
            client = OpenMeteoClient(fetcher: fetcher, cache: h.cache, now: { clock.now })
            forecast = ForecastViewModel(client: client, places: h.places, settings: h.settings, now: { clock.now })
        }
        return AppModel(
            places: h.places, location: StubLocation(), forecast: forecast, client: client, settings: h.settings,
            reloader: FakeWidgetReloader()
        )
    }

    /// The model's loaded nights.
    /// - Parameter model: The model.
    /// - Returns: The nights.
    /// - Throws: An error when no forecast is loaded.
    private func loadedNights(_ model: AppModel) throws -> [NightForecast] {
        guard case let .loaded(nights, _, _) = model.forecast.state else {
            Issue.record("Expected loaded, got \(model.forecast.state)")
            return []
        }
        return nights
    }

    /// Test: Open selects place and night.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func openSelectsPlaceAndNight() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.places.add(h.paris)
        h.settings.selectedPlaceID = h.paris.id
        let model = makeModel(h)
        await model.forecast.load()
        // London's own nights, to pick one from.
        h.settings.selectedPlaceID = h.london.id
        await model.forecast.load()
        let target = try #require(try loadedNights(model).dropFirst(2).first { !$0.hours.isEmpty })
        h.settings.selectedPlaceID = h.paris.id
        await model.forecast.load()

        let link = NightLink(placeID: h.london.id, nightStart: target.window.start, timeZone: target.window.timeZone)
        await model.open(link)
        #expect(model.forecast.selectedPlaceID == h.london.id)
        #expect(model.forecast.selectedNightID == target.id)
        #expect(model.forecast.shownNight?.id == target.id)
        #expect(model.forecast.pushedNightID == target.id)
    }

    /// Test: Open unknown place does nothing.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func openUnknownPlaceDoesNothing() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.settings.selectedPlaceID = h.london.id
        let model = makeModel(h)
        await model.forecast.load()
        let tonight = try #require(try loadedNights(model).first)

        let link = NightLink(placeID: UUID(), nightStart: tonight.window.start, timeZone: tonight.window.timeZone)
        await model.open(link)
        #expect(model.forecast.selectedPlaceID == h.london.id)
        #expect(model.forecast.selectedNightID == nil)
        #expect(model.forecast.pushedNightID == nil)
    }

    /// A night that has passed is no longer listed, so the place shows its default night.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func openPastNightFallsBackToDefault() async throws {
        let h = try Harness()
        h.places.add(h.london)
        let model = makeModel(h)
        await model.forecast.load()
        let tonight = try #require(try loadedNights(model).first)

        let past = tonight.window.start.addingTimeInterval(-3 * 86400)
        await model.open(NightLink(placeID: h.london.id, nightStart: past, timeZone: tonight.window.timeZone))
        #expect(model.forecast.selectedPlaceID == h.london.id)
        #expect(model.forecast.selectedNightID == nil)
        #expect(model.forecast.pushedNightID == nil)
        #expect(model.forecast.shownNight?.id == ForecastViewModel.night(selected: nil, in: try loadedNights(model))?.id)
    }

    /// Auckland's evening noon (UTC+13 in December) falls on the previous UTC day, so matching in UTC
    /// would pick the wrong night.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func openUsesPlaceZone() async throws {
        let h = try Harness()
        let auckland = Place(name: "Auckland", coordinate: Coordinate(latitude: -36.85, longitude: 174.76)!)
        h.places.add(auckland)
        h.settings.selectedPlaceID = auckland.id
        let model = makeModel(h, fetcher: ZoneFetcher(zone: "Pacific/Auckland"))
        await model.forecast.load()
        let nights = try loadedNights(model)
        let target = try #require(nights.dropFirst().first { !$0.hours.isEmpty })
        #expect(target.window.timeZone.identifier == "Pacific/Auckland")

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let utcDay = utc.dateComponents([.year, .month, .day], from: target.window.start)
        #expect(utcDay != target.window.eveningDate)

        let link = NightLink(placeID: auckland.id, nightStart: target.window.start, timeZone: target.window.timeZone)
        await model.open(link)
        #expect(model.forecast.selectedNightID == target.id)
    }

    /// On a cold launch the refresh cancels the load `open` started; the link must still be applied.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func openSurvivesTheLaunchRefresh() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.settings.selectedPlaceID = h.london.id
        let model = makeModel(h)
        await model.forecast.load()
        let target = try #require(try loadedNights(model).dropFirst(2).first { !$0.hours.isEmpty })
        let link = NightLink(placeID: h.london.id, nightStart: target.window.start, timeZone: target.window.timeZone)

        // A fresh model, as on a cold launch: nothing loaded, the refresh and the link racing.
        let fresh = makeModel(try Harness())
        fresh.places.add(h.london)
        fresh.settings.selectedPlaceID = nil
        async let opened: Void = fresh.open(link)
        async let refreshed: Void = fresh.refresh()
        _ = await (opened, refreshed)
        #expect(fresh.forecast.selectedNightID == target.id)
        #expect(fresh.forecast.pushedNightID == target.id)
        #expect(fresh.forecast.pendingNightLink == nil)
    }

    /// A pushed night that is no longer listed after a reload is cleared, so no empty screen is shown.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func stalePushedNightIsCleared() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.places.add(h.paris)
        h.settings.selectedPlaceID = h.london.id
        let model = makeModel(h)
        await model.forecast.load()
        let tonight = try #require(try loadedNights(model).first)

        model.forecast.pushedNightID = .distantPast
        await model.forecast.load(forceRefresh: true)
        #expect(model.forecast.pushedNightID == nil)

        model.forecast.pushedNightID = tonight.id
        await model.forecast.load(forceRefresh: true)
        #expect(model.forecast.pushedNightID == tonight.id)  // still listed: kept

        h.settings.selectedPlaceID = h.paris.id
        await model.forecast.load()
        #expect(model.forecast.pushedNightID == nil)
    }

    /// In the sidebar layout the night is selected, never pushed.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func openDoesNotPushWhenNotCompact() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.settings.selectedPlaceID = h.london.id
        let model = makeModel(h)
        model.forecast.pushesNights = false
        await model.forecast.load()
        let target = try #require(try loadedNights(model).dropFirst(2).first { !$0.hours.isEmpty })
        await model.open(NightLink(placeID: h.london.id, nightStart: target.window.start, timeZone: target.window.timeZone))
        #expect(model.forecast.selectedNightID == target.id)
        #expect(model.forecast.pushedNightID == nil)
    }
}
