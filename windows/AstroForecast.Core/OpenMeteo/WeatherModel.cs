// windows/AstroForecast.Core/OpenMeteo/WeatherModel.cs
//
// Purpose:
//   The weather models a forecast can come from.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

namespace AstroForecast.Core.OpenMeteo;

/// <summary>
/// Port of OpenMeteo/WeatherModel.swift: the Open-Meteo model a forecast comes from. Any model but best match is
/// fetched alongside best match, which fills the variables or hours it lacks.
/// </summary>
public enum WeatherModel
{
    /// <summary>Open-Meteo's best match for the place.</summary>
    BestMatch,
    /// <summary>ECMWF IFS at 0.25°.</summary>
    Ecmwf,
    /// <summary>NOAA GFS (seamless).</summary>
    Gfs,
    /// <summary>DWD ICON (seamless).</summary>
    Icon,
    /// <summary>The UK Met Office's model (seamless).</summary>
    Ukmo,
    /// <summary>Météo-France's model (seamless).</summary>
    MeteoFrance,
    /// <summary>Environment Canada's GEM (seamless).</summary>
    Gem,
}

/// <summary>The weather models' identifiers.</summary>
public static class WeatherModels
{
    /// <summary>Every model, best match first, as listed in settings.</summary>
    public static readonly IReadOnlyList<WeatherModel> All =
        [WeatherModel.BestMatch, WeatherModel.Ecmwf, WeatherModel.Gfs, WeatherModel.Icon, WeatherModel.Ukmo,
         WeatherModel.MeteoFrance, WeatherModel.Gem];

    /// <summary>The Open-Meteo identifier, as the Kit's raw values.</summary>
    /// <param name="model">The model.</param>
    /// <returns>The identifier, e.g. "ecmwf_ifs025".</returns>
    public static string Id(this WeatherModel model) => model switch
    {
        WeatherModel.Ecmwf => "ecmwf_ifs025",
        WeatherModel.Gfs => "gfs_seamless",
        WeatherModel.Icon => "icon_seamless",
        WeatherModel.Ukmo => "ukmo_seamless",
        WeatherModel.MeteoFrance => "meteofrance_seamless",
        WeatherModel.Gem => "gem_seamless",
        _ => "best_match",
    };

    /// <summary>The model with this identifier; best match for null or an unknown one.</summary>
    /// <param name="id">The identifier, or null.</param>
    /// <returns>The model.</returns>
    public static WeatherModel FromId(string? id) => All.FirstOrDefault(m => m.Id() == id, WeatherModel.BestMatch);
}
