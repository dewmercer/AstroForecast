// AstroForecastKit/Tests/AstroForecastKitTests/LightPollutionTests.swift
//
// Purpose:
//   Tests for automatic Bortle classes: the brightness-to-Bortle conversion, the lightpollutionmap.info client,
//   and how a place keeps the user's own class over an estimate, including places saved before estimates.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Answers every fetch with one body, or fails, and records the URLs.
private final class BodyFetcher: HTTPFetching, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The body served.
    private let body: String?
    /// Every URL fetched.
    private var _urls: [URL] = []

    /// Every URL fetched, in order.
    var urls: [URL] { lock.withLock { _urls } }

    /// - Parameter body: The body to serve, or nil to fail every fetch.
    init(_ body: String?) { self.body = body }

    /// Serves the body or fails.
    /// - Parameter url: The URL.
    /// - Returns: The body.
    /// - Throws: `URLError(.notConnectedToInternet)` without a body.
    func data(from url: URL) async throws -> Data {
        lock.withLock { _urls.append(url) }
        guard let body else { throw URLError(.notConnectedToInternet) }
        return Data(body.utf8)
    }
}

/// London.
private let london = Coordinate(latitude: 51.50735, longitude: -0.12776)!

/// Tests for the brightness-to-Bortle conversion.
struct BortleEstimateTests {
    /// Test: A sky with no artificial light reads about 22.0 mag/arcsec², the natural sky.
    @Test func naturalSkyIsAbout22() {
        #expect(abs(BortleEstimate.skyQuality(artificialBrightness: 0) - 22.0) < 0.01)
        // Negative values (noise in the model) count as zero.
        #expect(BortleEstimate.skyQuality(artificialBrightness: -1) == BortleEstimate.skyQuality(artificialBrightness: 0))
    }

    /// Test: More artificial light gives a brighter (smaller) sky quality.
    @Test func brighterSkyHasSmallerSkyQuality() {
        #expect(BortleEstimate.skyQuality(artificialBrightness: 3) < BortleEstimate.skyQuality(artificialBrightness: 0.5))
    }

    /// Test: The sky quality bands map to the nine classes, edges included.
    @Test(arguments: [
        (22.10, 1), (21.99, 1), (21.95, 2), (21.89, 2), (21.80, 3), (21.69, 3), (21.00, 4), (20.49, 4),
        (20.00, 5), (19.50, 5), (19.20, 6), (18.94, 6), (18.50, 7), (18.38, 7), (18.00, 8), (17.80, 8),
        (17.79, 9), (15.00, 9),
    ])
    func skyQualityBands(sqm: Double, expected: Int) {
        #expect(BortleEstimate.bortle(skyQuality: sqm) == expected)
    }

    /// Test: A sky quality that isn't a number reads as the brightest class.
    @Test func notANumberIsClass9() {
        #expect(BortleEstimate.bortle(skyQuality: .nan) == 9)
    }

    /// Test: Typical artificial brightnesses (mcd/m²) give the expected classes.
    @Test(arguments: [(0.0, 1), (0.005, 2), (0.02, 3), (0.453, 4), (1.5, 5), (3.0, 7), (6.0, 8), (10.0, 9)])
    func artificialBrightnessClasses(brightness: Double, expected: Int) {
        #expect(BortleEstimate.bortle(artificialBrightness: brightness) == expected)
    }
}

/// Tests for the lightpollutionmap.info client.
struct LightPollutionClientTests {
    /// Test: Without a key (missing, blank, or an unexpanded build setting) there is no client.
    @Test func noKeyNoClient() {
        #expect(LightPollutionClient(key: nil) == nil)
        #expect(LightPollutionClient(key: "  ") == nil)
        #expect(LightPollutionClient(key: "$(LIGHT_POLLUTION_API_KEY)") == nil)
        #expect(LightPollutionClient(key: "abc") != nil)
    }

    /// Test: The point query sends longitude first, rounded to about 1 km, with the layer and key.
    @Test func pointQueryURL() throws {
        let client = try #require(LightPollutionClient(key: "KEY", fetcher: BodyFetcher("0")))
        let url = client.url(for: london)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(url.host == "www.lightpollutionmap.info")
        #expect(url.path == "/api/queryraster")
        #expect(query == ["ql": "sb_2025", "qt": "point", "qd": "-0.13,51.51", "key": "KEY"])
    }

    /// Test: A number in the body is the brightness; whitespace around it is ignored.
    @Test func parsesBrightness() throws {
        #expect(try LightPollutionClient.brightness(from: Data("0.453\n".utf8)) == 0.453)
    }

    /// Test: An error message (the service reports errors with status 200) or a negative value is refused.
    @Test(arguments: ["Daily quota exceeded.", "", "-1", "nan"])
    func refusesNonBrightness(body: String) {
        #expect(throws: LightPollutionError.self) { try LightPollutionClient.brightness(from: Data(body.utf8)) }
    }

    /// Test: The estimate comes from the fetched brightness.
    @Test func estimatesFromFetchedBrightness() async throws {
        let fetcher = BodyFetcher("0.453")
        let client = try #require(LightPollutionClient(key: "KEY", fetcher: fetcher))
        #expect(try await client.estimatedBortle(at: london) == 4)
        #expect(fetcher.urls.count == 1)
    }

    /// Test: A failed fetch fails the estimate.
    @Test func fetchFailureThrows() async throws {
        let client = try #require(LightPollutionClient(key: "KEY", fetcher: BodyFetcher(nil)))
        await #expect(throws: URLError.self) { try await client.estimatedBortle(at: london) }
    }
}

/// Tests for a place's chosen and estimated Bortle classes.
struct PlaceBortleTests {
    /// A place with no class.
    private var place: Place { Place(name: "London", coordinate: london) }

    /// Test: A new place without a class needs an estimate, and the estimate becomes its class.
    @Test func estimateFillsAnUnsetPlace() {
        var p = place
        #expect(p.needsBortleEstimate)
        p.setEstimatedBortle(8)
        #expect(p.bortle == 8)
        #expect(p.estimatedBortle == 8)
        #expect(!p.bortleIsManual)
        #expect(!p.needsBortleEstimate)
    }

    /// Test: The user's class wins over the estimate, before and after it arrives.
    @Test func manualClassWinsOverEstimate() {
        var p = place
        p.chooseBortle(3)
        p.setEstimatedBortle(8)
        #expect(p.bortle == 3)
        #expect(p.estimatedBortle == 8)
        #expect(!p.needsBortleEstimate)

        var q = place
        q.setEstimatedBortle(8)
        q.chooseBortle(3)
        #expect(q.bortle == 3)
        q.setEstimatedBortle(7)
        #expect(q.bortle == 3)
    }

    /// Test: Choosing "Not set" is the user's choice too: an estimate doesn't fill it in.
    @Test func notSetIsKept() {
        var p = place
        p.setEstimatedBortle(6)
        p.chooseBortle(nil)
        #expect(p.bortle == nil)
        #expect(p.bortleIsManual)
        #expect(!p.needsBortleEstimate)
        p.setEstimatedBortle(7)
        #expect(p.bortle == nil)
    }

    /// Test: Going back to automatic uses the estimate again.
    @Test func backToAutomatic() {
        var p = place
        p.setEstimatedBortle(6)
        p.chooseBortle(2)
        p.useEstimatedBortle()
        #expect(p.bortle == 6)
        #expect(!p.bortleIsManual)
    }

    /// Test: Classes are clamped to 1–9.
    @Test func clamps() {
        var p = place
        p.setEstimatedBortle(12)
        #expect(p.bortle == 9)
        p.chooseBortle(0)
        #expect(p.bortle == 1)
    }

    /// Test: A class given when the place is made counts as the user's.
    @Test func initClassIsManual() {
        let p = Place(name: "Site", coordinate: london, bortle: 4)
        #expect(p.bortleIsManual)
        #expect(p.bortle == 4)
    }

    /// Test: Chosen and estimated classes survive a round trip.
    @Test func roundTrips() throws {
        var p = place
        p.setEstimatedBortle(8)
        p.chooseBortle(5)
        let decoded = try JSONDecoder().decode(Place.self, from: JSONEncoder().encode(p))
        #expect(decoded == p)
        #expect(decoded.bortle == 5)
        #expect(decoded.estimatedBortle == 8)
        #expect(decoded.bortleIsManual)
    }

    /// Test: In a file from before estimates, a stored class was the user's, and a place without one gets an
    /// estimate.
    @Test func decodesOlderFiles() throws {
        let id = UUID()
        let withClass = """
        {"id":"\(id)","name":"Site","coordinate":{"latitude":51.5,"longitude":-0.1},"isCurrentLocation":false,"bortle":4}
        """
        let site = try JSONDecoder().decode(Place.self, from: Data(withClass.utf8))
        #expect(site.bortle == 4)
        #expect(site.bortleIsManual)
        #expect(!site.needsBortleEstimate)

        let without = """
        {"id":"\(id)","name":"Site","coordinate":{"latitude":51.5,"longitude":-0.1},"isCurrentLocation":false}
        """
        let unset = try JSONDecoder().decode(Place.self, from: Data(without.utf8))
        #expect(unset.bortle == nil)
        #expect(!unset.bortleIsManual)
        #expect(unset.needsBortleEstimate)
    }

    /// Test: The class in use is stored as `bortle`, so readers that don't know estimates score with it.
    @Test func encodesClassInUse() throws {
        var p = place
        p.setEstimatedBortle(7)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
        #expect(json["bortle"] as? Int == 7)
        #expect(json["estimatedBortle"] as? Int == 7)
        #expect(json["bortleIsManual"] as? Bool == false)
    }
}
