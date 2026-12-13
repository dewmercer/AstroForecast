// windows/AstroForecast.Core/OpenMeteo/Requests.cs
//
// Purpose:
//   Builds the Open-Meteo request URLs.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.OpenMeteo;

// Ports of OpenMeteo/{ForecastRequest,AirQuality,Geocoding}.swift request builders. The forecast and air-quality
// URLs are byte-identical to the Kit's (RequestTests pins them).

/// <summary>Builds Open-Meteo forecast API URLs.</summary>
public static class ForecastRequest
{
    /// <summary>The surface variables requested every hour.</summary>
    private static readonly string[] SurfaceVariables =
    [
        "temperature_2m", "dew_point_2m", "relative_humidity_2m",
        "wind_speed_10m", "wind_gusts_10m", "visibility",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
    ];

    /// <summary>The variables requested at every pressure level, as <c>&lt;prefix&gt;_&lt;level&gt;hPa</c>.</summary>
    internal static readonly string[] LevelPrefixes =
        ["wind_speed", "wind_direction", "temperature", "relative_humidity", "geopotential_height"];

    /// <summary>
    /// A model other than best match also asks for best match, to fill its gaps (see OpenMeteoDecoder).
    /// </summary>
    /// <param name="coordinate">The place (sent on the 0.05° forecast grid).</param>
    /// <param name="model">The weather model; best match by default.</param>
    /// <returns>The forecast URL.</returns>
    public static string Url(Coordinate coordinate, WeatherModel model = WeatherModel.BestMatch) => Url([coordinate], model);

    /// <summary>Several places in one request: Open-Meteo answers with an array, in the same order.</summary>
    /// <param name="coordinates">The places (sent on the 0.05° forecast grid).</param>
    /// <param name="model">The weather model; best match by default.</param>
    /// <returns>The forecast URL.</returns>
    public static string Url(IReadOnlyList<Coordinate> coordinates, WeatherModel model = WeatherModel.BestMatch)
    {
        var levelVariables = PressureLevels.All.SelectMany(level => LevelPrefixes.Select(prefix => $"{prefix}_{(int)level}hPa"));
        var url = "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.Items(coordinates)
            + "&timezone=auto&forecast_days=8&timeformat=unixtime&wind_speed_unit=ms&hourly="
            + string.Join(",", SurfaceVariables.Concat(levelVariables));
        return model == WeatherModel.BestMatch ? url : url + $"&models={model.Id()},{WeatherModel.BestMatch.Id()}";
    }
}

/// <summary>Builds Open-Meteo air-quality API URLs.</summary>
public static class AirQualityRequest
{
    /// <summary>The request for one place.</summary>
    /// <param name="coordinate">The place (sent on the 0.05° forecast grid).</param>
    /// <returns>The air-quality URL for five days of hourly aerosol optical depth.</returns>
    public static string Url(Coordinate coordinate) => Url([coordinate]);

    /// <summary>The request for several places at once; Open-Meteo answers with an array in the same order.</summary>
    /// <param name="coordinates">The places (sent on the 0.05° forecast grid).</param>
    /// <returns>The air-quality URL for five days of hourly aerosol optical depth.</returns>
    public static string Url(IReadOnlyList<Coordinate> coordinates) =>
        "https://air-quality-api.open-meteo.com/v1/air-quality?" + CoordinateQuery.Items(coordinates)
        + "&hourly=aerosol_optical_depth&forecast_days=5&timeformat=unixtime&timezone=auto";
}

/// <summary>Port of OpenMeteo/ModelSpread.swift: how far ECMWF, GFS and ICON disagree on cloud, by hour.</summary>
public static class ModelSpread
{
    /// <summary>The models compared: three independent global models, available everywhere.</summary>
    public static readonly WeatherModel[] Models = [WeatherModel.Ecmwf, WeatherModel.Gfs, WeatherModel.Icon];
    /// <summary>A night whose dark hours average at least this many points of spread is low confidence.</summary>
    public const double Disagreement = 40;

    /// <summary>The spread request for one place.</summary>
    /// <param name="coordinate">The place (sent on the 0.05° forecast grid).</param>
    /// <returns>The forecast URL asking for each compared model's hourly cloud cover for eight days.</returns>
    public static string Url(Coordinate coordinate) => Url([coordinate]);

    /// <summary>The spread request for several places at once.</summary>
    /// <param name="coordinates">The places (sent on the 0.05° forecast grid).</param>
    /// <returns>The forecast URL asking for each compared model's hourly cloud cover for eight days.</returns>
    public static string Url(IReadOnlyList<Coordinate> coordinates) =>
        "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.Items(coordinates)
        + "&hourly=cloud_cover&models=" + string.Join(",", Models.Select(m => m.Id()))
        + "&forecast_days=8&timeformat=unixtime&timezone=auto";
}

/// <summary>Builds Open-Meteo geocoding (place search) URLs.</summary>
public static class GeocodingRequest
{
    /// <summary>
    /// Unlike the Kit's URLComponents, <c>&amp;</c>, <c>=</c> and <c>+</c> in the query are escaped too, so they reach
    /// the server as typed.
    /// </summary>
    /// <param name="query">The name typed by the user.</param>
    /// <param name="languageCode">The language for result names, e.g. "en".</param>
    /// <returns>The search URL, asking for up to ten results.</returns>
    public static string Url(string query, string languageCode) =>
        "https://geocoding-api.open-meteo.com/v1/search?name=" + Uri.EscapeDataString(query)
        + "&count=10&language=" + Uri.EscapeDataString(languageCode) + "&format=json";
}

/// <summary>The <c>latitude</c> and <c>longitude</c> query items every request sends.</summary>
internal static class CoordinateQuery
{
    /// <summary>
    /// <c>latitude=…&amp;longitude=…</c> on the forecast grid (0.05°, about 5 km), so a precise location never leaves
    /// the PC. Invariant "F2" avoids comma decimals and scientific notation.
    /// </summary>
    /// <param name="coordinate">The place.</param>
    /// <returns>The query items.</returns>
    public static string Items(Coordinate coordinate) => Items([coordinate]);

    /// <summary>Several places: comma-separated latitudes and longitudes, in order.</summary>
    /// <param name="coordinates">The places (sent on the 0.05° forecast grid).</param>
    /// <returns>The query items, each a comma-separated list on the forecast grid.</returns>
    public static string Items(IReadOnlyList<Coordinate> coordinates)
    {
        var grid = coordinates.Select(c => c.ForecastGrid).ToList();
        return $"latitude={string.Join(",", grid.Select(g => Format(g.Latitude)))}"
            + $"&longitude={string.Join(",", grid.Select(g => Format(g.Longitude)))}";
    }

    /// <summary>A coordinate with two decimals, as the cache file names and requests use.</summary>
    /// <param name="value">The value.</param>
    /// <returns>Invariant "F2" text, e.g. "51.51".</returns>
    public static string Format(double value) => value.ToString("F2", CultureInfo.InvariantCulture);
}
