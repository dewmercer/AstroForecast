// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/WeatherForecast.swift
//
// Purpose:
//   The decoded weather forecast: each hour's surface weather plus wind, temperature, humidity and
//   height at the standard pressure levels, in the place's time zone.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The pressure levels requested from Open-Meteo, from near the ground (1000 hPa) to the jet stream (200 hPa).
public enum PressureLevel: Int, CaseIterable, Sendable, Codable, CodingKeyRepresentable {
    /// The lower levels: 1000 hPa is near the ground, 700 hPa about 3 km up.
    case hPa1000 = 1000, hPa925 = 925, hPa850 = 850, hPa700 = 700
    /// The upper levels: 500 hPa is about 5.5 km up, 200 hPa about 12 km, near the jet stream.
    case hPa500 = 500, hPa300 = 300, hPa250 = 250, hPa200 = 200
}

/// The weather at one pressure level in one hour.
public struct LevelData: Sendable, Codable, Equatable {
    /// m/s
    public var windSpeed: Double
    /// degrees
    public var windDirection: Double
    /// °C
    public var temperature: Double
    /// %
    public var relativeHumidity: Double
    /// metres
    public var geopotentialHeight: Double

    /// Creates one level's data.
    /// - Parameters:
    ///   - windSpeed: Wind speed in m/s.
    ///   - windDirection: Wind direction in degrees (from).
    ///   - temperature: Temperature in °C.
    ///   - relativeHumidity: Relative humidity in %.
    ///   - geopotentialHeight: The level's height in metres.
    public init(windSpeed: Double, windDirection: Double, temperature: Double,
                relativeHumidity: Double, geopotentialHeight: Double) {
        self.windSpeed = windSpeed
        self.windDirection = windDirection
        self.temperature = temperature
        self.relativeHumidity = relativeHumidity
        self.geopotentialHeight = geopotentialHeight
    }
}

/// One hour of forecast weather.
public struct WeatherHour: Sendable, Codable, Equatable {
    /// The start of the hour.
    public var time: Date
    /// Air temperature at 2 m, °C.
    public var temperature: Double
    /// Dew point at 2 m, °C.
    public var dewPoint: Double
    /// Relative humidity at 2 m, %.
    public var relativeHumidity: Double
    /// Wind speed at 10 m, m/s.
    public var windSpeed10m: Double
    /// Wind gusts at 10 m, m/s.
    public var windGusts10m: Double
    /// Visibility in metres, or nil when the model has none.
    public var visibility: Double?
    /// Total cloud cover, %.
    public var cloudCover: Double
    /// Low cloud cover, %.
    public var cloudCoverLow: Double
    /// Mid cloud cover, %.
    public var cloudCoverMid: Double
    /// High cloud cover, %.
    public var cloudCoverHigh: Double
    /// The data at each pressure level the model provided.
    public var levels: [PressureLevel: LevelData]

    /// Creates an hour.
    /// - Parameters:
    ///   - time: The start of the hour.
    ///   - temperature: Temperature at 2 m, °C.
    ///   - dewPoint: Dew point at 2 m, °C.
    ///   - relativeHumidity: Relative humidity at 2 m, %.
    ///   - windSpeed10m: Wind at 10 m, m/s.
    ///   - windGusts10m: Gusts at 10 m, m/s.
    ///   - visibility: Visibility in metres, or nil.
    ///   - cloudCover: Total cloud, %.
    ///   - cloudCoverLow: Low cloud, %.
    ///   - cloudCoverMid: Mid cloud, %.
    ///   - cloudCoverHigh: High cloud, %.
    ///   - levels: The pressure-level data.
    public init(time: Date, temperature: Double, dewPoint: Double, relativeHumidity: Double,
                windSpeed10m: Double, windGusts10m: Double, visibility: Double?,
                cloudCover: Double, cloudCoverLow: Double, cloudCoverMid: Double,
                cloudCoverHigh: Double, levels: [PressureLevel: LevelData]) {
        self.time = time
        self.temperature = temperature
        self.dewPoint = dewPoint
        self.relativeHumidity = relativeHumidity
        self.windSpeed10m = windSpeed10m
        self.windGusts10m = windGusts10m
        self.visibility = visibility
        self.cloudCover = cloudCover
        self.cloudCoverLow = cloudCoverLow
        self.cloudCoverMid = cloudCoverMid
        self.cloudCoverHigh = cloudCoverHigh
        self.levels = levels
    }
}

/// A place's forecast: its time zone and hours in order.
public struct WeatherForecast: Sendable, Codable, Equatable {
    /// The place's time zone, as Open-Meteo reported it.
    public var timeZone: TimeZone
    /// The forecast hours, earliest first.
    public var hours: [WeatherHour]

    /// Creates a forecast.
    /// - Parameters:
    ///   - timeZone: The place's time zone.
    ///   - hours: The hours, earliest first.
    public init(timeZone: TimeZone, hours: [WeatherHour]) {
        self.timeZone = timeZone
        self.hours = hours
    }
}
