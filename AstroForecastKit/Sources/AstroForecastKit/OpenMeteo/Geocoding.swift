// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/Geocoding.swift
//
// Purpose:
//   Place search: builds the Open-Meteo geocoding request for a typed name and decodes its results
//   into places with valid coordinates.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// One place found by a name search.
public struct GeocodingResult: Sendable, Equatable, Identifiable {
    /// Open-Meteo's (GeoNames) id for the place.
    public let id: Int
    /// The place's name, e.g. "London".
    public let name: String
    /// Its first-level administrative area (state, county), when known.
    public let admin1: String?
    /// Its country, when known.
    public let country: String?
    /// Where it is.
    public let coordinate: Coordinate

    /// Creates a result.
    /// - Parameters:
    ///   - id: The place's id.
    ///   - name: Its name.
    ///   - admin1: Its administrative area, or nil.
    ///   - country: Its country, or nil.
    ///   - coordinate: Where it is.
    public init(id: Int, name: String, admin1: String?, country: String?, coordinate: Coordinate) {
        self.id = id
        self.name = name
        self.admin1 = admin1
        self.country = country
        self.coordinate = coordinate
    }

    /// "name, admin1, country", skipping missing parts.
    public var displayName: String {
        [name, admin1, country].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Builds Open-Meteo geocoding (place search) URLs.
public enum GeocodingRequest {
    /// The search request.
    /// - Parameters:
    ///   - query: The name typed by the user.
    ///   - languageCode: The language for result names, e.g. "en".
    /// - Returns: The search URL, asking for up to ten results.
    public static func url(query: String, languageCode: String) -> URL {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "10"),
            URLQueryItem(name: "language", value: languageCode),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url!
    }
}

/// Decodes Open-Meteo geocoding responses.
public enum GeocodingDecoder {
    /// Decodes search results. A missing `results` key yields `[]`; entries
    /// lacking a valid coordinate are skipped.
    /// - Parameter data: The JSON body of the search response.
    /// - Returns: The results in Open-Meteo's order.
    /// - Throws: `DecodingError` when the body isn't the expected JSON.
    public static func results(from data: Data) throws -> [GeocodingResult] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.results ?? []).compactMap { raw in
            guard let latitude = raw.latitude, let longitude = raw.longitude,
                  let coordinate = Coordinate(latitude: latitude, longitude: longitude)
            else { return nil }
            return GeocodingResult(id: raw.id, name: raw.name, admin1: raw.admin1,
                                   country: raw.country, coordinate: coordinate)
        }
    }

    /// The response: a list of results, absent when nothing matched.
    private struct Response: Decodable {
        /// The matches, or nil when there are none.
        let results: [Raw]?
    }

    /// One result as Open-Meteo sends it.
    private struct Raw: Decodable {
        /// The place's id.
        let id: Int
        /// Its name.
        let name: String
        /// Its administrative area, or nil.
        let admin1: String?
        /// Its country, or nil.
        let country: String?
        /// Its latitude, degrees (-90 to 90), or nil.
        let latitude: Double?
        /// Its longitude, degrees (-180 to 180), or nil.
        let longitude: Double?
    }
}
