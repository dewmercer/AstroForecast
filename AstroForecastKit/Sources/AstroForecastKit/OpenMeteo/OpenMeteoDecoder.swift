// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/OpenMeteoDecoder.swift
//
// Purpose:
//   Decodes an Open-Meteo forecast response into a WeatherForecast. With a chosen model, its values
//   come first and best match fills the gaps.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Decodes Open-Meteo forecast responses.
public enum OpenMeteoDecoder {
    /// Why a response that parsed as JSON still couldn't be used.
    public enum DecodingFailure: Error, Equatable {
        /// The response named a time zone the system doesn't know.
        case unknownTimeZone(String)
    }

    /// With a `model` other than best match, the response holds each variable twice, suffixed with the model
    /// ("cloud_cover_gfs_seamless", "cloud_cover_best_match"): the model's value is used, and best match fills
    /// its nulls. Unsuffixed names are read too, so a single-model response decodes the same way.
    /// - Parameters:
    ///   - data: The JSON body of one place's forecast response.
    ///   - model: The model requested; best match by default.
    /// - Returns: The forecast. Hours missing a time, temperature, dew point or cloud cover are left out, and a
    ///   pressure level is kept only when all of its variables are present.
    /// - Throws: `DecodingError` when the body isn't the expected JSON, or `DecodingFailure.unknownTimeZone`.
    public static func forecast(from data: Data, model: WeatherModel = .bestMatch) throws -> WeatherForecast {
        var response = try JSONDecoder().decode(Response.self, from: data)
        response.hourly.model = model
        guard let timeZone = TimeZone(identifier: response.timezone) else {
            throw DecodingFailure.unknownTimeZone(response.timezone)
        }
        let columns = response.hourly
        let times = columns.values(for: "time")
        var hours: [WeatherHour] = []
        for (index, rawTime) in times.enumerated() {
            guard let rawTime,
                  let temperature = columns.value("temperature_2m", at: index),
                  let dewPoint = columns.value("dew_point_2m", at: index),
                  let cloudCover = columns.value("cloud_cover", at: index)
            else { continue }

            var levels: [PressureLevel: LevelData] = [:]
            for level in PressureLevel.allCases {
                let suffix = "\(level.rawValue)hPa"
                if let windSpeed = columns.value("wind_speed_\(suffix)", at: index),
                   let windDirection = columns.value("wind_direction_\(suffix)", at: index),
                   let levelTemperature = columns.value("temperature_\(suffix)", at: index),
                   let humidity = columns.value("relative_humidity_\(suffix)", at: index),
                   let height = columns.value("geopotential_height_\(suffix)", at: index) {
                    levels[level] = LevelData(
                        windSpeed: windSpeed, windDirection: windDirection,
                        temperature: levelTemperature, relativeHumidity: humidity,
                        geopotentialHeight: height)
                }
            }

            hours.append(WeatherHour(
                time: Date(timeIntervalSince1970: rawTime),
                temperature: temperature,
                dewPoint: dewPoint,
                relativeHumidity: columns.value("relative_humidity_2m", at: index) ?? 0,
                windSpeed10m: columns.value("wind_speed_10m", at: index) ?? 0,
                windGusts10m: columns.value("wind_gusts_10m", at: index) ?? 0,
                visibility: columns.value("visibility", at: index),
                cloudCover: cloudCover,
                cloudCoverLow: columns.value("cloud_cover_low", at: index) ?? 0,
                cloudCoverMid: columns.value("cloud_cover_mid", at: index) ?? 0,
                cloudCoverHigh: columns.value("cloud_cover_high", at: index) ?? 0,
                levels: levels))
        }
        return WeatherForecast(timeZone: timeZone, hours: hours)
    }

    /// The parts of the response the app reads.
    private struct Response: Decodable {
        /// The place's IANA time zone, e.g. "Europe/London".
        let timezone: String
        /// The hourly columns.
        var hourly: Columns
    }

    /// The hourly block: parallel arrays keyed by variable name.
    private struct Columns: Decodable {
        /// A coding key for any column name.
        private struct Key: CodingKey {
            /// The column name.
            let stringValue: String
            /// Columns are never keyed by number.
            var intValue: Int? { nil }
            /// Creates a key for a column name.
            /// - Parameter stringValue: The column name.
            init(stringValue: String) { self.stringValue = stringValue }
            /// Columns are never keyed by number.
            /// - Parameter intValue: Ignored.
            /// - Returns: Always nil.
            init?(intValue: Int) { nil }
        }

        /// Every column by name, with nulls where a value is missing.
        private var arrays: [String: [Double?]] = [:]
        /// The model whose values come first; see `forecast(from:model:)`.
        var model: WeatherModel = .bestMatch

        /// Reads every column of the hourly block.
        /// - Parameter decoder: The decoder.
        /// - Throws: `DecodingError` when a column isn't an array of numbers and nulls.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            for key in container.allKeys {
                arrays[key.stringValue] = try container.decode([Double?].self, forKey: key)
            }
        }

        /// A whole column.
        /// - Parameter name: The column name.
        /// - Returns: The column, or an empty array when there is none.
        func values(for name: String) -> [Double?] { arrays[name] ?? [] }

        /// The first non-null value of `name` from the chosen model, then best match, then an unsuffixed column.
        /// - Parameters:
        ///   - name: The variable name, e.g. "cloud_cover".
        ///   - index: The hour's index.
        /// - Returns: The value, or nil when no column has one for that hour.
        func value(_ name: String, at index: Int) -> Double? {
            var names = ["\(name)_\(WeatherModel.bestMatch.rawValue)", name]
            if model != .bestMatch { names.insert("\(name)_\(model.rawValue)", at: 0) }
            for name in names {
                if let array = arrays[name], array.indices.contains(index), let value = array[index] { return value }
            }
            return nil
        }
    }
}
