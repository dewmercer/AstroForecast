// AstroForecastTests/AddPlaceViewModelTests.swift
//
// Purpose:
//   Tests for the Add Place view model: debounced search, results, errors and adding a place.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Add Place View Model.
@MainActor
struct AddPlaceViewModelTests {
    /// A view model on a harness's client, without debounce.
    /// - Returns: The model and the stub fetcher.
    /// - Throws: An error from building the harness.
    private func makeModel() throws -> (AddPlaceViewModel, StubFetcher) {
        let h = try Harness()
        return (AddPlaceViewModel(client: h.client, debounce: .zero), h.fetcher)
    }

    /// Test: Coordinate query skips search.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func coordinateQuerySkipsSearch() async throws {
        let (model, fetcher) = try makeModel()
        model.query = "48,8566; 2,3522"
        await model.update()
        let coordinate = try #require(model.parsedCoordinate)
        #expect(abs(coordinate.latitude - 48.8566) < 1e-9)
        #expect(abs(coordinate.longitude - 2.3522) < 1e-9)
        #expect(model.results.isEmpty)
        #expect(fetcher.callCount == 0)
    }

    /// Test: Short query no search.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func shortQueryNoSearch() async throws {
        let (model, fetcher) = try makeModel()
        model.query = "P"
        await model.update()
        #expect(model.parsedCoordinate == nil)
        #expect(model.results.isEmpty)
        #expect(fetcher.callCount == 0)
    }

    /// Test: Name query searches.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func nameQuerySearches() async throws {
        let (model, fetcher) = try makeModel()
        model.query = "Paris"
        await model.update()
        #expect(!model.results.isEmpty)
        #expect(model.parsedCoordinate == nil)
        #expect(!model.searchFailed)
        #expect(fetcher.callCount == 1)
    }

    /// Test: Offline search sets failure without results.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func offlineSearchSetsFailureWithoutResults() async throws {
        let (model, fetcher) = try makeModel()
        fetcher.setOffline(true)
        model.query = "Paris"
        await model.update()
        #expect(model.searchFailed)
        #expect(model.results.isEmpty)
    }

    /// Test: Changing query to coordinate clears results.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func changingQueryToCoordinateClearsResults() async throws {
        let (model, _) = try makeModel()
        model.query = "Paris"
        await model.update()
        model.query = "48.85 2.35"
        await model.update()
        #expect(model.results.isEmpty)
        #expect(model.parsedCoordinate != nil)
    }

    /// Test: Stale search is dropped.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func staleSearchIsDropped() async throws {
        let (model, fetcher) = try makeModel()
        fetcher.setGating(true)
        model.query = "Paris"
        let first = Task { await model.update() }
        try await waitUntil { fetcher.heldCount == 1 }
        model.query = "P"
        await model.update()
        fetcher.releaseHeld()
        await first.value
        #expect(model.results.isEmpty)
    }

    /// Test: Places from result and coordinate.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func placesFromResultAndCoordinate() throws {
        let (model, _) = try makeModel()
        let result = GeocodingResult(
            id: 1, name: "Paris", admin1: "Île-de-France", country: "France",
            coordinate: Coordinate(latitude: 48.85, longitude: 2.35)!
        )
        let fromResult = model.place(from: result)
        #expect(fromResult.name == result.displayName)
        #expect(fromResult.coordinate == result.coordinate)
        #expect(!fromResult.isCurrentLocation)

        let coordinate = Coordinate(latitude: 10, longitude: 20)!
        #expect(model.place(from: coordinate, name: "  Dark site ").name == "Dark site")
        #expect(model.place(from: coordinate, name: "  ").name == Formatters.coordinate(coordinate, format: .decimal))
    }

    /// Out-of-range numbers are still searched by name; with nothing found, the error shows.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func outOfRangeNumbersShowErrorWhenSearchFindsNothing() async throws {
        let (model, fetcher) = try makeModel()
        fetcher.setEmptySearch(true)
        model.query = "95, 200"
        await model.update()
        #expect(model.parsedCoordinate == nil)
        #expect(model.coordinatesOutOfRange)
        #expect(model.results.isEmpty)
        #expect(fetcher.callCount == 1)
    }

    /// Offline, coordinate-like text is reported as a failed search, not as out of range: the search
    /// never ran, so it may be a postcode.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func offlineCoordinateLikeTextIsAFailedSearch() async throws {
        let (model, fetcher) = try makeModel()
        fetcher.setOffline(true)
        for query in ["95, 200", "SE1 4EE"] {
            model.query = query
            await model.update()
            #expect(model.parsedCoordinate == nil)
            #expect(model.searchFailed)
            #expect(!model.coordinatesOutOfRange)
            #expect(model.results.isEmpty)
        }
    }

    /// Coordinate-like text that is really a name or code (a UK postcode, a Swedish postal code)
    /// gets its search results and no error.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func coordinateLikeNamesStillSearch() async throws {
        let (model, fetcher) = try makeModel()
        for query in ["SE1 4EE", "123 45"] {
            model.query = query
            await model.update()
            #expect(model.parsedCoordinate == nil)
            #expect(!model.results.isEmpty)
            #expect(!model.coordinatesOutOfRange)
        }
        #expect(fetcher.callCount == 2)
    }

    /// Test: Postal code searches.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func postalCodeSearches() async throws {
        let (model, fetcher) = try makeModel()
        for code in ["75001", "10115"] {
            model.query = code
            await model.update()
            #expect(!model.coordinatesOutOfRange)
        }
        #expect(fetcher.callCount == 2)
    }

    /// Test: Names are not out of range.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func namesAreNotOutOfRange() async throws {
        let (model, _) = try makeModel()
        model.query = "Paris"
        await model.update()
        #expect(!model.coordinatesOutOfRange)
    }

    /// Test: Previous results stay until new ones arrive.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func previousResultsStayUntilNewOnesArrive() async throws {
        let (model, fetcher) = try makeModel()
        model.query = "Paris"
        await model.update()
        let before = model.results
        fetcher.setGating(true)
        model.query = "Pari"
        let task = Task { await model.update() }
        try await waitUntil { fetcher.heldCount == 1 }
        #expect(model.results == before)
        fetcher.releaseHeld()
        await task.value
    }
}
