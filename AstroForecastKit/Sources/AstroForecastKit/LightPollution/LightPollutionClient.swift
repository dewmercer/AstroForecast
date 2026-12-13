// AstroForecastKit/Sources/AstroForecastKit/LightPollution/LightPollutionClient.swift
//
// Purpose:
//   Looks up a place's modelled artificial sky brightness from the lightpollutionmap.info raster API and turns it
//   into an estimated Bortle class.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Why a light pollution lookup failed.
public enum LightPollutionError: Error, Equatable {
    /// No API key is configured, so lookups are off.
    case noKey
    /// The service answered with text that isn't a brightness, e.g. "Daily quota exceeded." (it reports errors
    /// with status 200).
    case unexpectedResponse(String)
}

/// Something that can estimate a place's Bortle class; the app's only light pollution dependency, so tests can
/// replace it.
public protocol BortleLookup: Sendable {
    /// Estimates the Bortle class at a coordinate.
    /// - Parameter coordinate: Where.
    /// - Returns: The estimated class, 1 to 9.
    /// - Throws: A network error or `LightPollutionError`.
    func estimatedBortle(at coordinate: Coordinate) async throws -> Int
}

/// The lightpollutionmap.info raster API (Jurij Stare, www.lightpollutionmap.info): free to use, including in
/// commercial apps, with credit; a key allows 1,000 requests a day.
public struct LightPollutionClient: BortleLookup {
    /// The point query endpoint.
    static let endpoint = URL(string: "https://www.lightpollutionmap.info/api/queryraster")!
    /// The modelled artificial sky brightness layer (mcd/m²).
    public static let defaultLayer = "sb_2025"

    /// How URLs are fetched.
    private let fetcher: HTTPFetching
    /// The API key.
    private let key: String
    /// The layer queried.
    private let layer: String

    /// Creates a client.
    /// - Parameters:
    ///   - key: The API key; nil or blank turns lookups off.
    ///   - fetcher: How URLs are fetched; `URLSession` by default.
    ///   - layer: The sky brightness layer; `defaultLayer` by default.
    /// - Returns: The client, or nil without a key.
    public init?(key: String?, fetcher: HTTPFetching = URLSessionFetcher(), layer: String = defaultLayer) {
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty,
              !key.hasPrefix("$(") else { return nil }
        self.key = key
        self.fetcher = fetcher
        self.layer = layer
    }

    /// The point query for a coordinate. The service takes longitude first. The coordinate is sent rounded to
    /// 2 places (about 1 km), the precision the forecast requests use.
    /// - Parameter coordinate: Where.
    /// - Returns: The URL.
    func url(for coordinate: Coordinate) -> URL {
        let rounded = coordinate.rounded(toPlaces: 2)
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "ql", value: layer),
            URLQueryItem(name: "qt", value: "point"),
            URLQueryItem(name: "qd", value: "\(rounded.longitude),\(rounded.latitude)"),
            URLQueryItem(name: "key", value: key),
        ]
        return components.url!
    }

    /// Reads the brightness from a point query's body, e.g. "0.453".
    /// - Parameter data: The response body.
    /// - Returns: The artificial brightness in mcd/m².
    /// - Throws: `LightPollutionError.unexpectedResponse` when the body isn't a non-negative number.
    static func brightness(from data: Data) throws -> Double {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(text), value.isFinite, value >= 0 else {
            throw LightPollutionError.unexpectedResponse(String(text.prefix(80)))
        }
        return value
    }

    /// The modelled artificial zenith brightness at a coordinate.
    /// - Parameter coordinate: Where.
    /// - Returns: The brightness in mcd/m².
    /// - Throws: A network error, `OpenMeteoError.http` for a failed status, or
    ///   `LightPollutionError.unexpectedResponse`.
    public func artificialBrightness(at coordinate: Coordinate) async throws -> Double {
        try Self.brightness(from: try await fetcher.data(from: url(for: coordinate)))
    }

    /// Estimates the Bortle class at a coordinate.
    /// - Parameter coordinate: Where.
    /// - Returns: The estimated class, 1 to 9.
    /// - Throws: As `artificialBrightness(at:)`.
    public func estimatedBortle(at coordinate: Coordinate) async throws -> Int {
        BortleEstimate.bortle(artificialBrightness: try await artificialBrightness(at: coordinate))
    }
}
