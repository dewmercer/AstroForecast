// AstroForecastKit/Sources/AstroForecastKit/LightPollution/LightPollutionClient.swift
//
// Purpose:
//   Looks up a place's Bortle class from lightpollutionmap.info's raster query (the World Atlas 2015 artificial
//   sky brightness at a point).
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Why a light-pollution lookup failed. None of the descriptions contain the key.
public enum LightPollutionError: Error, Equatable {
    /// The client has no API key, so no request was made.
    case missingKey
    /// The service answered with this HTTP status code (not 2xx).
    case http(Int)
    /// The answer wasn't a number (including the service's authentication message).
    case decoding
}

/// Fetches the Bortle class of a point.
public struct LightPollutionClient: Sendable {
    /// The API key, or nil or empty when the build has none.
    private let apiKey: String?
    /// How URLs are fetched.
    private let fetcher: HTTPFetching

    /// Creates a client.
    /// - Parameters:
    ///   - apiKey: The lightpollutionmap.info API key; nil or empty makes every lookup throw `.missingKey`.
    ///   - fetcher: How URLs are fetched; `URLSession` by default.
    public init(apiKey: String?, fetcher: HTTPFetching = URLSessionFetcher()) {
        self.apiKey = apiKey
        self.fetcher = fetcher
    }

    /// The Bortle class at a point.
    /// - Parameter coordinate: The place; it is rounded to 2 decimal places (about 1 km) before it is sent.
    /// - Returns: The class, 1 to 9.
    /// - Throws: `LightPollutionError.missingKey` (no request is made), `.http` for a non-2xx status, `.decoding`
    ///   when the body isn't a number, or the fetcher's own error (such as `URLError`) when the request fails.
    public func bortle(at coordinate: Coordinate) async throws -> Int {
        guard let apiKey, !apiKey.isEmpty else { throw LightPollutionError.missingKey }
        let point = coordinate.rounded(toPlaces: 2)
        var components = URLComponents(string: "https://www.lightpollutionmap.info/QueryRaster/")!
        components.queryItems = [
            URLQueryItem(name: "ql", value: "wa_2015"),
            URLQueryItem(name: "qt", value: "point"),
            URLQueryItem(name: "qd", value: "\(point.longitude),\(point.latitude)"),
            URLQueryItem(name: "key", value: apiKey),
        ]
        let data: Data
        do {
            data = try await fetcher.data(from: components.url!)
        } catch OpenMeteoError.http(let status) {
            throw LightPollutionError.http(status)
        }
        guard let text = String(data: data, encoding: .utf8),
              let brightness = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              brightness.isFinite else { throw LightPollutionError.decoding }
        return BortleScale.bortleClass(forBrightness: brightness)
    }
}
