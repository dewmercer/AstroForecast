// AstroForecastKit/Sources/AstroForecastKit/Seeing/DewModel.swift
//
// Purpose:
//   The dew-on-optics rule: whether an hour's air is close enough to its dew point, with light enough
//   wind, for dew to form on a telescope.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Decides whether dew is likely to form on optics in a given hour.
public enum DewModel {
    /// Dew is likely when the air is near saturation and there is little wind.
    /// - Parameter hour: The hour's weather (temperature and dew point in °C, wind at 10 m in m/s).
    /// - Returns: True when the temperature is within 2.5 °C of the dew point and the wind is under 3 m/s.
    public static func isRisk(_ hour: WeatherHour) -> Bool {
        hour.temperature - hour.dewPoint <= 2.5 && hour.windSpeed10m < 3
    }
}
