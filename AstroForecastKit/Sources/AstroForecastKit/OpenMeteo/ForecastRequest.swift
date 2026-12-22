// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/ForecastRequest.swift
//
// Purpose:
//   Builds the Open-Meteo forecast request: surface and pressure-level variables for eight days, on
//   the 0.05° forecast grid so a precise location never leaves the device.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Builds Open-Meteo forecast API URLs.
public enum ForecastRequest {
    /// The surface variables requested every hour.
    static let surfaceVariables = [
        "temperature_2m", "dew_point_2m", "relative_humidity_2m",
        "wind_speed_10m", "wind_gusts_10m", "visibility",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
    ]
    /// The variables requested at every pressure level, as `<prefix>_<level>hPa`.
    static let levelPrefixes = [
        "wind_speed", "wind_direction", "temperature", "relative_humidity", "geopotential_height",
    ]

    /// `model` other than best match also asks for best match, to fill its gaps (see `OpenMeteoDecoder`).
    /// - Parameters:
    ///   - coordinate: The place (sent on the 0.05° forecast grid).
    ///   - model: The weather model; best match by default.
    /// - Returns: The forecast URL.
    public static func url(for coordinate: Coordinate, model: WeatherModel = .bestMatch) -> URL {
        url(for: [coordinate], model: model)
    }

    /// Several places in one request: Open-Meteo answers with an array, in the same order.
    /// - Parameters:
    ///   - coordinates: The places (sent on the 0.05° forecast grid).
    ///   - model: The weather model; best match by default.
    /// - Returns: The forecast URL.
    public static func url(for coordinates: [Coordinate], model: WeatherModel = .bestMatch) -> URL {
        let levelVariables = PressureLevel.allCases.flatMap { level in
            levelPrefixes.map { "\($0)_\(level.rawValue)hPa" }
        }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = Coordinate.openMeteoQueryItems(coordinates) + [
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "8"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "wind_speed_unit", value: "ms"),
            URLQueryItem(name: "hourly", value: (surfaceVariables + levelVariables).joined(separator: ",")),
        ]
        if model != .bestMatch {
            components.queryItems?.append(
                URLQueryItem(name: "models", value: "\(model.rawValue),\(WeatherModel.bestMatch.rawValue)")
            )
        }
        return components.url!
    }
}

/// Coordinates as Open-Meteo query items.
extension Coordinate {
    /// `latitude` and `longitude` query items on the forecast grid (0.05°, about 5 km), so a precise location
    /// never leaves the device.
    var openMeteoQueryItems: [URLQueryItem] { Self.openMeteoQueryItems([self]) }

    /// Several places: comma-separated latitudes and longitudes, in order.
    /// - Parameter coordinates: The places.
    /// - Returns: The `latitude` and `longitude` query items, each a comma-separated list on the forecast grid.
    static func openMeteoQueryItems(_ coordinates: [Coordinate]) -> [URLQueryItem] {
        let grid = coordinates.map(\.forecastGrid)
        return [
            URLQueryItem(name: "latitude", value: grid.map(\.latitude.openMeteoText).joined(separator: ",")),
            URLQueryItem(name: "longitude", value: grid.map(\.longitude.openMeteoText).joined(separator: ",")),
        ]
    }
}

/// Numbers as Open-Meteo query text.
extension Double {
    /// POSIX `%.2f`: no locale separators or scientific notation.
    var openMeteoText: String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), self) }
}
