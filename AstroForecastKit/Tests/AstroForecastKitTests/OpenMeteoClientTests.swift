// AstroForecastKit/Tests/AstroForecastKitTests/OpenMeteoClientTests.swift
//
// Purpose:
//   Tests for the Open-Meteo client: caching, freshness, fallback on failure, prefetching and search.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// A fake network: answers each Open-Meteo endpoint with a fixture, records every URL asked for, and can fail on
/// request.
private final class StubFetcher: HTTPFetching, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// Every URL fetched, in order.
    private var _calls: [URL] = []
    /// When set, every fetch throws this.
    private var _failAll: Error?
    /// When true, the air-quality endpoint fails with HTTP 500.
    private var _failAirQuality = false
    /// When true, the forecast endpoint answers with something that isn't JSON.
    private var _garbageForecast = false

    /// Every URL fetched, in order.
    var calls: [URL] { lock.withLock { _calls } }
    /// How many fetches there were.
    var callCount: Int { calls.count }

    /// - Parameter error: The error every fetch throws, or nil to stop failing.
    func setFailAll(_ error: Error?) { lock.withLock { _failAll = error } }
    /// - Parameter value: Whether the air-quality endpoint fails.
    func setFailAirQuality(_ value: Bool) { lock.withLock { _failAirQuality = value } }
    /// - Parameter value: Whether the forecast endpoint answers with garbage.
    func setGarbageForecast(_ value: Bool) { lock.withLock { _garbageForecast = value } }

    /// Records the URL and answers it; a multi-place request gets an array of the single-place answer.
    /// - Parameter url: The URL.
    /// - Returns: The fixture body.
    /// - Throws: The `setFailAll` error, or whatever `answer` throws.
    func data(from url: URL) async throws -> Data {
        let failAll = lock.withLock {
            _calls.append(url)
            return _failAll
        }
        if let failAll { throw failAll }
        // Several places in one request: Open-Meteo answers with an array, one element per place.
        let places = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "latitude" }?.value?.split(separator: ",").count ?? 1
        if places > 1 {
            let one = try await answer(url)
            let element = String(decoding: one, as: UTF8.self)
            return Data(("[" + Array(repeating: element, count: places).joined(separator: ",") + "]").utf8)
        }
        return try await answer(url)
    }

    /// The single-place answer for a URL.
    /// - Parameter url: The URL.
    /// - Returns: The fixture body for its endpoint.
    /// - Throws: `OpenMeteoError.http(500)` for a failing air-quality endpoint, `URLError(.badURL)` for an unknown
    ///   host, or an error reading a fixture.
    private func answer(_ url: URL) async throws -> Data {
        let (failAQ, garbage) = lock.withLock { (_failAirQuality, _garbageForecast) }
        switch url.host {
        case "api.open-meteo.com" where url.query?.contains("hourly=cloud_cover&") == true:
            return Data(Self.spread.utf8)
        case "api.open-meteo.com":
            return garbage ? Data("not json".utf8) : try Self.fixture("forecast-london")
        case "air-quality-api.open-meteo.com":
            if failAQ { throw OpenMeteoError.http(500) }
            return try Self.fixture("air-quality-london")
        case "geocoding-api.open-meteo.com":
            return try Self.fixture("geocoding-paris-fr")
        default:
            throw URLError(.badURL)
        }
    }

    /// Three models' cloud cover for the fixture's first two hours: 10/30/70 (spread 60), then 50/50/null (0).
    static let spread = """
    {"timezone":"Europe/London","hourly":{"time":[1765497600,1765501200],
     "cloud_cover_ecmwf_ifs025":[10,50],"cloud_cover_gfs_seamless":[30,50],"cloud_cover_icon_seamless":[70,null]}}
    """

    /// Reads a JSON fixture bundled with the tests.
    /// - Parameter name: The fixture's file name, without the extension.
    /// - Returns: The file's contents.
    /// - Throws: An error when the fixture file is missing or unreadable.
    static func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}

/// A settable clock for the client.
private final class Clock: @unchecked Sendable {
    /// Guards `_now`.
    private let lock = NSLock()
    /// The current time.
    private var _now = Date(timeIntervalSince1970: 1_800_000_000)
    /// The current time.
    var now: Date { lock.withLock { _now } }
    /// Moves the clock on.
    /// - Parameter minutes: How far.
    func advance(minutes: Double) { lock.withLock { _now = _now.addingTimeInterval(minutes * 60) } }
}

/// A client wired to the stub fetcher, the clock and a fresh temporary cache.
private struct Harness {
    /// The fake network.
    let fetcher = StubFetcher()
    /// The clock.
    let clock = Clock()
    /// The cache, in a new temporary folder.
    let cache: ForecastCache
    /// The client under test.
    let client: OpenMeteoClient
    /// London.
    let london = Coordinate(latitude: 51.5074, longitude: -0.1278)!

    /// Creates the harness.
    init() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AFCache-\(UUID().uuidString)")
        cache = ForecastCache(directory: dir)
        let clock = self.clock
        client = OpenMeteoClient(fetcher: fetcher, cache: cache, now: { clock.now })
    }
}

/// Tests for Open Meteo Client.
struct OpenMeteoClientTests {
    /// Test: First fetch populates cache.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func firstFetchPopulatesCache() async throws {
        let h = Harness()
        let result = try await h.client.forecast(for: h.london, forceRefresh: false)
        #expect(h.fetcher.callCount == 3)
        #expect(!result.servedFromCacheAfterError)
        #expect(!result.bundle.aerosol.isEmpty)
        #expect(h.cache.load(for: h.london) == result.bundle)
    }

    /// Test: Fresh cache skips network.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func freshCacheSkipsNetwork() async throws {
        let h = Harness()
        _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        h.clock.advance(minutes: 30)
        let result = try await h.client.forecast(for: h.london, forceRefresh: false)
        #expect(h.fetcher.callCount == 3)
        #expect(!result.servedFromCacheAfterError)
    }

    /// Test: Stale cache refetches.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func staleCacheRefetches() async throws {
        let h = Harness()
        let first = try await h.client.forecast(for: h.london, forceRefresh: false)
        h.clock.advance(minutes: 61)
        let second = try await h.client.forecast(for: h.london, forceRefresh: false)
        #expect(h.fetcher.callCount == 6)
        #expect(second.bundle.fetchedAt > first.bundle.fetchedAt)
    }

    /// Test: Force refresh throttled.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func forceRefreshThrottled() async throws {
        let h = Harness()
        _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        h.clock.advance(minutes: 5)
        _ = try await h.client.forecast(for: h.london, forceRefresh: true)
        #expect(h.fetcher.callCount == 3)
        h.clock.advance(minutes: 6)
        _ = try await h.client.forecast(for: h.london, forceRefresh: true)
        #expect(h.fetcher.callCount == 6)
    }

    /// Test: Air quality failure is non fatal.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func airQualityFailureIsNonFatal() async throws {
        let h = Harness()
        h.fetcher.setFailAirQuality(true)
        let result = try await h.client.forecast(for: h.london, forceRefresh: false)
        #expect(result.bundle.aerosol.isEmpty)
        #expect(!result.servedFromCacheAfterError)
    }

    /// Test: Offline with cache serves cache.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func offlineWithCacheServesCache() async throws {
        let h = Harness()
        let first = try await h.client.forecast(for: h.london, forceRefresh: false)
        h.clock.advance(minutes: 120)
        h.fetcher.setFailAll(URLError(.notConnectedToInternet))
        let result = try await h.client.forecast(for: h.london, forceRefresh: false)
        #expect(result.servedFromCacheAfterError)
        #expect(result.bundle == first.bundle)
    }

    /// Test: Offline without cache throws.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func offlineWithoutCacheThrows() async throws {
        let h = Harness()
        h.fetcher.setFailAll(URLError(.notConnectedToInternet))
        await #expect(throws: OpenMeteoError.offlineNoCache) {
            _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        }
    }

    /// Test: Http error without cache throws http.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func httpErrorWithoutCacheThrowsHTTP() async throws {
        let h = Harness()
        h.fetcher.setFailAll(OpenMeteoError.http(503))
        await #expect(throws: OpenMeteoError.http(503)) {
            _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        }
    }

    /// Test: Decoding failure without cache throws decoding.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func decodingFailureWithoutCacheThrowsDecoding() async throws {
        let h = Harness()
        h.fetcher.setGarbageForecast(true)
        await #expect(throws: OpenMeteoError.decoding) {
            _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        }
    }

    /// Test: Decoding failure with cache serves cache.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func decodingFailureWithCacheServesCache() async throws {
        let h = Harness()
        _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        h.clock.advance(minutes: 120)
        h.fetcher.setGarbageForecast(true)
        let result = try await h.client.forecast(for: h.london, forceRefresh: false)
        #expect(result.servedFromCacheAfterError)
    }

    /// The cache is keyed on the 0.05° grid the request uses: places a couple of km apart share a forecast, and
    /// either side of 0° shares one file.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func cacheKeyedOnTheForecastGrid() async throws {
        let h = Harness()
        _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        let nearby = Coordinate(latitude: 51.4900, longitude: -0.1400)!
        #expect(h.cache.load(for: nearby) != nil)
        let greenwich = Coordinate(latitude: 51.4779, longitude: 0.0010)!
        _ = try await h.client.forecast(for: greenwich, forceRefresh: false)
        #expect(h.cache.load(for: Coordinate(latitude: 51.4779, longitude: -0.0010)!) != nil)
        let far = Coordinate(latitude: 48.85, longitude: 2.35)!
        #expect(h.cache.load(for: far) == nil)
    }

    /// Each model has its own cache: switching model fetches, switching back serves the first one's cache.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func modelsAreFetchedAndCachedSeparately() async throws {
        let h = Harness()
        _ = try await h.client.forecast(for: h.london, model: .bestMatch, forceRefresh: false)
        #expect(h.fetcher.callCount == 3)
        let gfs = try await h.client.forecast(for: h.london, model: .gfs, forceRefresh: false)
        #expect(h.fetcher.callCount == 6)
        #expect(h.fetcher.calls.last {
            $0.host == "api.open-meteo.com" && $0.query?.contains("hourly=cloud_cover&") == false
        }?.query?.contains("models=gfs_seamless") == true)
        #expect(h.cache.load(for: h.london, model: .gfs) == gfs.bundle)
        _ = try await h.client.forecast(for: h.london, model: .bestMatch, forceRefresh: false)
        #expect(h.fetcher.callCount == 6)
        // Best match keeps the cache file earlier versions wrote.
        #expect(h.cache.load(for: h.london) != nil)
    }

    /// Test: Search returns results and hits geocoding host.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func searchReturnsResultsAndHitsGeocodingHost() async throws {
        let h = Harness()
        let results = try await h.client.search("Paris", languageCode: "fr")
        #expect(!results.isEmpty)
        #expect(h.fetcher.calls.first?.host == "geocoding-api.open-meteo.com")
    }

    /// Test: Search propagates errors.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func searchPropagatesErrors() async throws {
        let h = Harness()
        h.fetcher.setFailAll(OpenMeteoError.http(503))
        await #expect(throws: OpenMeteoError.http(503)) {
            _ = try await h.client.search("Paris", languageCode: "fr")
        }
    }

    /// The three global models' cloud cover comes in a small request of its own, and its spread is cached
    /// with the forecast; its failure, like the air quality's, costs only the spread.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func cloudSpreadIsFetchedAndCached() async throws {
        let h = Harness()
        let result = try await h.client.forecast(for: h.london, forceRefresh: false)
        let spreadURL = try #require(h.fetcher.calls.first { $0.query?.contains("hourly=cloud_cover&") == true })
        #expect(spreadURL.query?.contains("models=ecmwf_ifs025,gfs_seamless,icon_seamless") == true)
        #expect(result.bundle.cloudSpread == [Date(timeIntervalSince1970: 1765497600): 60,
                                              Date(timeIntervalSince1970: 1765501200): 0])
        #expect(h.cache.load(for: h.london)?.cloudSpread == result.bundle.cloudSpread)
    }

    /// Other places' forecasts come in one request per endpoint (three in all), and each lands in its own cache;
    /// places already fresh, or on the same grid point, are not asked for again.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func prefetchFetchesSeveralPlacesInOneRequest() async throws {
        let h = Harness()
        _ = try await h.client.forecast(for: h.london, forceRefresh: false)
        let paris = Coordinate(latitude: 48.8566, longitude: 2.3522)!
        let oxford = Coordinate(latitude: 51.752, longitude: -1.2577)!
        let nearOxford = Coordinate(latitude: 51.76, longitude: -1.26)!
        await h.client.prefetch([h.london, paris, oxford, nearOxford], model: .bestMatch)
        #expect(h.fetcher.callCount == 6)
        let combined = h.fetcher.calls.suffix(3)
        #expect(combined.allSatisfy { $0.query?.contains("latitude=48.85,51.75&longitude=2.35,-1.25") == true })
        #expect(h.cache.load(for: paris) != nil && h.cache.load(for: oxford) != nil)
        _ = try await h.client.forecast(for: paris, forceRefresh: false)
        #expect(h.fetcher.callCount == 6)
        // Nothing left to fetch: no request at all.
        await h.client.prefetch([paris, oxford], model: .bestMatch)
        #expect(h.fetcher.callCount == 6)
    }

    /// One place left to fetch is an ordinary request; a failure leaves the caches as they were.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func prefetchOfOnePlaceAndFailures() async throws {
        let h = Harness()
        await h.client.prefetch([h.london], model: .bestMatch)
        #expect(h.fetcher.callCount == 3 && h.cache.load(for: h.london) != nil)
        h.fetcher.setFailAll(URLError(.notConnectedToInternet))
        let paris = Coordinate(latitude: 48.8566, longitude: 2.3522)!
        await h.client.prefetch([paris, Coordinate(latitude: 40.4168, longitude: -3.7038)!], model: .bestMatch)
        #expect(h.cache.load(for: paris) == nil)
    }
}
