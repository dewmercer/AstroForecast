// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/WeatherModel.swift
//
// Purpose:
//   The Open-Meteo weather models the user can choose between, keyed by Open-Meteo's model ids.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The Open-Meteo weather model a forecast comes from. Best match (Open-Meteo's own choice for each place) is
/// the default. Any other model is fetched alongside best match, which fills the variables or hours it lacks
/// (ECMWF, ICON and GEM have no visibility, for example), so every model can be scored.
public enum WeatherModel: String, CaseIterable, Sendable, Codable {
    /// Open-Meteo's best model for each place.
    case bestMatch = "best_match"
    /// ECMWF IFS at 0.25°.
    case ecmwf = "ecmwf_ifs025"
    /// NOAA GFS (seamless).
    case gfs = "gfs_seamless"
    /// DWD ICON (seamless).
    case icon = "icon_seamless"
    /// UK Met Office (seamless).
    case ukmo = "ukmo_seamless"
    /// Météo-France (seamless).
    case meteoFrance = "meteofrance_seamless"
    /// Environment Canada GEM (seamless).
    case gem = "gem_seamless"
}
