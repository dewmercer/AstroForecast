// AstroForecast/Settings/WeatherModelName.swift
//
// Purpose:
//   The display names of the weather models in Settings.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// Display names.
extension WeatherModel {
    /// The model's name in Settings. Only "Best match" is translated; the others are names.
    var name: Text {
        switch self {
        case .bestMatch: Text("Best match", comment: "Weather model: Open-Meteo's choice of model for each place")
        case .ecmwf: Text(verbatim: "ECMWF")
        case .gfs: Text(verbatim: "GFS (NOAA)")
        case .icon: Text(verbatim: "ICON (DWD)")
        case .ukmo: Text(verbatim: "UK Met Office")
        case .meteoFrance: Text(verbatim: "Météo-France")
        case .gem: Text(verbatim: "GEM (Canada)")
        }
    }
}
