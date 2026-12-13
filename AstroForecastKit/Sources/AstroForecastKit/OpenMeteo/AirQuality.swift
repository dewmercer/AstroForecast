// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/AirQuality.swift
//
// Purpose:
//   Builds the Open-Meteo air-quality request for aerosol optical depth and decodes its hourly answer,
//   which feeds the transparency model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Builds Open-Meteo air-quality API URLs.
public enum AirQualityRequest {
    /// The request for one place.
    /// - Parameter coordinate: The place (sent on the 0.05° forecast grid).
    /// - Returns: The air-quality URL for five days of hourly aerosol optical depth.
    public static func url(for coordinate: Coordinate) -> URL { url(for: [coordinate]) }

    /// The request for several places at once; Open-Meteo answers with an array in the same order.
    /// - Parameter coordinates: The places (sent on the 0.05° forecast grid).
    /// - Returns: The air-quality URL for five days of hourly aerosol optical depth.
    public static func url(for coordinates: [Coordinate]) -> URL {
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        components.queryItems = Coordinate.openMeteoQueryItems(coordinates) + [
            URLQueryItem(name: "hourly", value: "aerosol_optical_depth"),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return components.url!
    }
}

/// Decodes Open-Meteo air-quality responses.
public enum AirQualityDecoder {
    /// Aerosol optical depth keyed by hour. Hours with a null value are omitted.
    /// - Parameter data: The JSON body of one place's air-quality response.
    /// - Returns: Aerosol optical depth by the start of each hour.
    /// - Throws: `DecodingError` when the body isn't the expected JSON.
    public static func aerosolOpticalDepth(from data: Data) throws -> [Date: Double] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        var result: [Date: Double] = [:]
        for (time, value) in zip(response.hourly.time, response.hourly.aerosolOpticalDepth) {
            if let value {
                result[Date(timeIntervalSince1970: time)] = value
            }
        }
        return result
    }

    /// The parts of the response the app reads.
    private struct Response: Decodable {
        /// The hourly columns: Unix times and aerosol optical depth (null where unknown).
        struct Hourly: Decodable {
            /// Each hour's start, in Unix seconds.
            let time: [TimeInterval]
            /// Each hour's aerosol optical depth, or nil.
            let aerosolOpticalDepth: [Double?]

            /// Maps the snake_case JSON keys.
            enum CodingKeys: String, CodingKey {
                case time
                case aerosolOpticalDepth = "aerosol_optical_depth"
            }
        }
        /// The hourly block.
        let hourly: Hourly
    }
}
