import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

@MainActor
struct AddPlaceViewModelTests {
    private func makeModel() throws -> (AddPlaceViewModel, StubFetcher) {
        let h = try Harness()
        return (AddPlaceViewModel(client: h.client, debounce: .zero), h.fetcher)
    }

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

    @Test func shortQueryNoSearch() async throws {
        let (model, fetcher) = try makeModel()
        model.query = "P"
        await model.update()
        #expect(model.parsedCoordinate == nil)
        #expect(model.results.isEmpty)
        #expect(fetcher.callCount == 0)
    }

    @Test func nameQuerySearches() async throws {
        let (model, fetcher) = try makeModel()
        model.query = "Paris"
        await model.update()
        #expect(!model.results.isEmpty)
        #expect(model.parsedCoordinate == nil)
        #expect(!model.searchFailed)
        #expect(fetcher.callCount == 1)
    }

    @Test func offlineSearchSetsFailureWithoutResults() async throws {
        let (model, fetcher) = try makeModel()
        fetcher.setOffline(true)
        model.query = "Paris"
        await model.update()
        #expect(model.searchFailed)
        #expect(model.results.isEmpty)
    }

    @Test func changingQueryToCoordinateClearsResults() async throws {
        let (model, _) = try makeModel()
        model.query = "Paris"
        await model.update()
        model.query = "48.85 2.35"
        await model.update()
        #expect(model.results.isEmpty)
        #expect(model.parsedCoordinate != nil)
    }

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

    @Test func postalCodeSearches() async throws {
        let (model, fetcher) = try makeModel()
        for code in ["75001", "10115"] {
            model.query = code
            await model.update()
            #expect(!model.coordinatesOutOfRange)
        }
        #expect(fetcher.callCount == 2)
    }

    @Test func namesAreNotOutOfRange() async throws {
        let (model, _) = try makeModel()
        model.query = "Paris"
        await model.update()
        #expect(!model.coordinatesOutOfRange)
    }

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
