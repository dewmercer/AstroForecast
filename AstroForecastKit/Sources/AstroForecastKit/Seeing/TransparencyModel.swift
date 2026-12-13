// AstroForecastKit/Sources/AstroForecastKit/Seeing/TransparencyModel.swift
//
// Purpose:
//   The sky-transparency model: rates how clear the air is from humidity aloft, high cloud, aerosol
//   optical depth and surface visibility.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// v1 heuristic sky-transparency model: humidity, high cloud, aerosols and visibility.
public enum TransparencyModel {
    /// The pressure levels whose relative humidity is averaged (about 1.5, 3 and 5.5 km up).
    private static let humidityLevels: [PressureLevel] = [.hPa850, .hPa700, .hPa500]

    /// Rates the hour's transparency by starting at 5 and subtracting penalties.
    /// - Parameters:
    ///   - hour: The hour's weather: humidity aloft, high cloud (%) and visibility (m).
    ///   - aerosolOpticalDepth: Aerosol optical depth at 550 nm, or nil when not available.
    /// - Returns: The transparency rating.
    public static func rating(_ hour: WeatherHour, aerosolOpticalDepth: Double?) -> Rating {
        var penalty = 0.0
        let humidities = humidityLevels.compactMap { hour.levels[$0]?.relativeHumidity }
        if !humidities.isEmpty {
            let meanRH = humidities.reduce(0, +) / Double(humidities.count)
            penalty += clamp((meanRH - 40) / 25, 0, 2)
        }
        penalty += clamp(hour.cloudCoverHigh / 40, 0, 1.5)
        if let aod = aerosolOpticalDepth { penalty += clamp((aod - 0.1) / 0.15, 0, 1.5) }
        if (hour.visibility ?? .infinity) < 10_000 { penalty += 0.5 }
        return Rating(clamping: 5 - penalty)
    }

    /// Limits a value to a range.
    /// - Parameters:
    ///   - x: The value.
    ///   - lo: The lowest result.
    ///   - hi: The highest result.
    /// - Returns: `x` clamped to `lo...hi`.
    private static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, x))
    }
}
