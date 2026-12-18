// AstroForecastKit/Tests/AstroForecastKitTests/LightPollutionClientTests.swift
//
// Purpose:
//   Tests for the light-pollution client and the brightness-to-Bortle conversion: the recorded London and Kielder
//   answers, every band boundary, a missing key, HTTP and decoding failures and the request's URL.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// A fake network: answers every request with one body or one error, and records the URLs asked for.
private final class StubFetcher: HTTPFetching, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// Every URL fetched, in order.
    private var _calls: [URL] = []
    /// What every fetch answers with.
    private let result: Result<Data, Error>

    /// Every URL fetched, in order.
    var calls: [URL] { lock.withLock { _calls } }

    /// - Parameter result: The body every fetch returns, or the error it throws.
    init(_ result: Result<Data, Error>) { self.result = result }

    /// - Parameter text: A plain-text body, as the service sends.
    convenience init(body text: String) { self.init(.success(Data(text.utf8))) }

    /// Records the URL and answers it.
    /// - Parameter url: The URL.
    /// - Returns: The configured body.
    /// - Throws: The configured error.
    func data(from url: URL) async throws -> Data {
        lock.withLock { _calls.append(url) }
        return try result.get()
    }
}

/// Tests for the light-pollution client and `BortleScale`.
struct LightPollutionClientTests {
    /// Where London is (recorded 2026-12-18: 11.3390111923218).
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!
    /// Where Kielder is (recorded 2026-12-18: 0.0190951488912106).
    private let kielder = Coordinate(latitude: 55.23, longitude: -2.58)!

    /// - Parameter sqm: A sky brightness in magnitudes per square arcsecond.
    /// - Returns: The artificial brightness in mcd/m² that gives it, with the 0.174 mcd/m² natural background.
    private func artificial(forSQM sqm: Double) -> Double {
        pow(10, -0.4 * sqm) * 1.08e5 * 1000 - 0.174
    }

    /// Test: London's recorded brightness is the brightest class band.
    @Test func londonIsClassNine() async throws {
        let client = LightPollutionClient(apiKey: "k", fetcher: StubFetcher(body: "11.3390111923218"))
        #expect(try await client.bortle(at: london) == 9)
    }

    /// Test: Kielder's recorded brightness is a dark rural class.
    @Test func kielderIsClassThree() async throws {
        let client = LightPollutionClient(apiKey: "k", fetcher: StubFetcher(body: "0.0190951488912106"))
        #expect(try await client.bortle(at: kielder) == 3)
    }

    /// Test: No light at all is class 1.
    @Test func zeroBrightnessIsClassOne() {
        #expect(BortleScale.bortleClass(forBrightness: 0) == 1)
    }

    /// Test: Each SQM band edge maps to its class and a hair brighter maps to the next.
    @Test func eachBoundaryMapsToItsClass() {
        let edges: [(sqm: Double, dark: Int)] = [
            (21.97, 1), (21.89, 2), (21.69, 3), (20.49, 4), (19.50, 5), (18.94, 6), (18.38, 7), (17.80, 8),
        ]
        for edge in edges {
            #expect(BortleScale.bortleClass(forBrightness: artificial(forSQM: edge.sqm + 0.001)) == edge.dark,
                    "just darker than \(edge.sqm)")
            #expect(BortleScale.bortleClass(forBrightness: artificial(forSQM: edge.sqm - 0.001)) == edge.dark + 1,
                    "just brighter than \(edge.sqm)")
        }
    }

    /// Test: Negative and not-a-number brightness give class 1 and the brightest class 9.
    @Test func oddInputsAreClamped() {
        #expect(BortleScale.bortleClass(forBrightness: -5) == 1)
        #expect(BortleScale.bortleClass(forBrightness: .nan) == 1)
        #expect(BortleScale.bortleClass(forBrightness: 1_000_000) == 9)
    }

    /// Test: No key throws and makes no request.
    @Test func missingKeyThrowsWithoutRequesting() async {
        for key in [nil, ""] as [String?] {
            let stub = StubFetcher(body: "1")
            let client = LightPollutionClient(apiKey: key, fetcher: stub)
            await #expect(throws: LightPollutionError.missingKey) { try await client.bortle(at: london) }
            #expect(stub.calls.isEmpty)
        }
    }

    /// Test: A non-2xx answer is reported with its status.
    @Test func httpErrorIsReported() async {
        let client = LightPollutionClient(apiKey: "k", fetcher: StubFetcher(.failure(OpenMeteoError.http(500))))
        await #expect(throws: LightPollutionError.http(500)) { try await client.bortle(at: london) }
    }

    /// Test: Text that isn't a number (the service's "Invalid or missing authentication") is a decoding error.
    @Test func nonNumericBodyIsDecodingError() async {
        let body = "Invalid or missing authentication. Please request a key for API use."
        let client = LightPollutionClient(apiKey: "k", fetcher: StubFetcher(body: body))
        await #expect(throws: LightPollutionError.decoding) { try await client.bortle(at: london) }
    }

    /// Test: A network failure passes through unchanged.
    @Test func networkFailurePassesThrough() async {
        let client = LightPollutionClient(apiKey: "k", fetcher: StubFetcher(.failure(URLError(.notConnectedToInternet))))
        await #expect(throws: URLError.self) { try await client.bortle(at: london) }
    }

    /// Test: The request uses longitude then latitude, rounded to two places, on the wa_2015 layer.
    @Test func requestUsesRoundedCoordinateLongitudeFirst() async throws {
        let stub = StubFetcher(body: "1")
        let client = LightPollutionClient(apiKey: "secret", fetcher: stub)
        _ = try await client.bortle(at: Coordinate(latitude: 51.5072, longitude: -0.1276)!)
        let url = try #require(stub.calls.first)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(url.host == "www.lightpollutionmap.info")
        #expect(url.absoluteString.hasPrefix("https://www.lightpollutionmap.info/QueryRaster/?"))
        #expect(items.first { $0.name == "ql" }?.value == "wa_2015")
        #expect(items.first { $0.name == "qt" }?.value == "point")
        #expect(items.first { $0.name == "qd" }?.value == "-0.13,51.51")
        #expect(items.first { $0.name == "key" }?.value == "secret")
    }

    /// Test: No error's description contains the key.
    @Test func keyIsNotInAnyErrorDescription() async {
        let errors: [LightPollutionError] = [.missingKey, .http(401), .decoding]
        for error in errors {
            #expect(!String(describing: error).contains("secret"))
            #expect(!error.localizedDescription.contains("secret"))
        }
    }
}
