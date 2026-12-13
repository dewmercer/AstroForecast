// windows/AstroForecast.Core/OpenMeteo/ForecastCache.cs
//
// Purpose:
//   Stores forecasts on disk, one file per rounded coordinate and weather model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using System.Text.Json.Serialization;
using AstroForecast.Core.Models;
using NodaTime;

namespace AstroForecast.Core.OpenMeteo;

/// <summary>
/// Port of OpenMeteo/ForecastCache.swift: one JSON file per coordinate rounded to 2 places. The file format is this
/// app's own (System.Text.Json writes invariant numbers whatever the PC's culture).
/// </summary>
/// <param name="directory">The folder holding the cache files.</param>
public sealed class ForecastCache(string directory)
{
    /// <summary>Best match keeps the earlier file name; another model adds its identifier.</summary>
    /// <param name="coordinate">The place.</param>
    /// <param name="model">The weather model.</param>
    /// <returns>The cache file's path.</returns>
    private string FilePath(Coordinate coordinate, WeatherModel model)
    {
        var grid = coordinate.ForecastGrid;
        var suffix = model == WeatherModel.BestMatch ? "" : "_" + model.Id();
        return Path.Combine(directory,
            $"forecast_{CoordinateQuery.Format(grid.Latitude)}_{CoordinateQuery.Format(grid.Longitude)}{suffix}.json");
    }

    /// <summary>Reads a cached bundle.</summary>
    /// <param name="coordinate">The place.</param>
    /// <param name="model">The weather model; best match by default.</param>
    /// <returns>The bundle, or null when there is none or it can't be read.</returns>
    public ForecastBundle? Load(Coordinate coordinate, WeatherModel model = WeatherModel.BestMatch)
    {
        try
        {
            var path = FilePath(coordinate, model);
            if (!File.Exists(path)) return null;
            return JsonSerializer.Deserialize<BundleDto>(File.ReadAllBytes(path))?.ToBundle();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException
                                      or NullReferenceException or ArgumentException)
        {
            return null;
        }
    }

    /// <summary>Writes atomically: a temporary file in the same directory, then a replace.</summary>
    /// <param name="bundle">The bundle.</param>
    /// <param name="coordinate">The place.</param>
    /// <param name="model">The weather model; best match by default.</param>
    /// <exception cref="IOException">The folder can't be created or the file written.</exception>
    /// <exception cref="UnauthorizedAccessException">The folder or file isn't writable.</exception>
    public void Save(ForecastBundle bundle, Coordinate coordinate, WeatherModel model = WeatherModel.BestMatch)
    {
        Directory.CreateDirectory(directory);
        var path = FilePath(coordinate, model);
        var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        File.WriteAllBytes(temporary, JsonSerializer.SerializeToUtf8Bytes(BundleDto.From(bundle)));
        File.Move(temporary, path, overwrite: true);
    }

    /// <summary>A bundle as stored on disk: times as Unix seconds, maps as [time, value] pairs.</summary>
    /// <param name="TimeZone">The place's IANA time-zone id.</param>
    /// <param name="Hours">The forecast hours.</param>
    /// <param name="Aerosol">Aerosol optical depth by hour.</param>
    /// <param name="FetchedAt">When the bundle was fetched.</param>
    /// <param name="CloudSpread">
    /// How far the global models disagree on cloud, by hour (<c>ModelSpread</c>); empty when unknown.
    /// </param>
    private sealed record BundleDto(
        [property: JsonPropertyName("timeZone")] string TimeZone,
        [property: JsonPropertyName("hours")] List<HourDto> Hours,
        [property: JsonPropertyName("aerosol")] List<double[]> Aerosol,
        [property: JsonPropertyName("fetchedAt")] double FetchedAt,
        // Absent in files cached before the spread was fetched.
        [property: JsonPropertyName("cloudSpread")] List<double[]>? CloudSpread = null)
    {
        /// <summary>Converts a bundle for storage.</summary>
        /// <param name="b">The bundle.</param>
        /// <returns>Its stored form.</returns>
        public static BundleDto From(ForecastBundle b) => new(
            b.Weather.TimeZone.Id,
            b.Weather.Hours.Select(HourDto.From).ToList(),
            b.Aerosol.OrderBy(p => p.Key).Select(p => new[] { p.Key, p.Value }).ToList(),
            b.FetchedAt,
            b.Spread.OrderBy(p => p.Key).Select(p => new[] { p.Key, p.Value }).ToList());

        /// <summary>Converts back to a bundle.</summary>
        /// <returns>The bundle, or null when the time zone is unknown.</returns>
        public ForecastBundle? ToBundle()
        {
            if (DateTimeZoneProviders.Tzdb.GetZoneOrNull(TimeZone) is not { } zone) return null;
            return new ForecastBundle(
                new WeatherForecast(zone, Hours.Select(h => h.ToHour()).ToList()),
                Aerosol.ToDictionary(pair => pair[0], pair => pair[1]),
                FetchedAt,
                (CloudSpread ?? []).ToDictionary(pair => pair[0], pair => pair[1]));
        }
    }

    /// <summary>An hour as stored on disk.</summary>
    /// <param name="Time">The start of the hour.</param>
    /// <param name="Temperature">Air temperature at 2 m, °C.</param>
    /// <param name="DewPoint">Dew point at 2 m, °C.</param>
    /// <param name="RelativeHumidity">Relative humidity at 2 m, %.</param>
    /// <param name="WindSpeed10m">Wind at 10 m, m/s.</param>
    /// <param name="WindGusts10m">Gusts at 10 m, m/s.</param>
    /// <param name="Visibility">Visibility in metres, or null.</param>
    /// <param name="CloudCover">Total cloud, %.</param>
    /// <param name="CloudCoverLow">Low cloud, %.</param>
    /// <param name="CloudCoverMid">Mid cloud, %.</param>
    /// <param name="CloudCoverHigh">High cloud, %.</param>
    /// <param name="Levels">The pressure-level data.</param>
    private sealed record HourDto(
        [property: JsonPropertyName("time")] double Time,
        [property: JsonPropertyName("temperature")] double Temperature,
        [property: JsonPropertyName("dewPoint")] double DewPoint,
        [property: JsonPropertyName("relativeHumidity")] double RelativeHumidity,
        [property: JsonPropertyName("windSpeed10m")] double WindSpeed10m,
        [property: JsonPropertyName("windGusts10m")] double WindGusts10m,
        [property: JsonPropertyName("visibility")] double? Visibility,
        [property: JsonPropertyName("cloudCover")] double CloudCover,
        [property: JsonPropertyName("cloudCoverLow")] double CloudCoverLow,
        [property: JsonPropertyName("cloudCoverMid")] double CloudCoverMid,
        [property: JsonPropertyName("cloudCoverHigh")] double CloudCoverHigh,
        [property: JsonPropertyName("levels")] List<LevelDto> Levels)
    {
        /// <summary>Converts an hour for storage.</summary>
        /// <param name="h">The hour.</param>
        /// <returns>Its stored form.</returns>
        public static HourDto From(WeatherHour h) => new(
            h.Time, h.Temperature, h.DewPoint, h.RelativeHumidity, h.WindSpeed10m, h.WindGusts10m, h.Visibility,
            h.CloudCover, h.CloudCoverLow, h.CloudCoverMid, h.CloudCoverHigh,
            h.Levels.OrderByDescending(p => (int)p.Key).Select(p => new LevelDto((int)p.Key, p.Value.WindSpeed,
                p.Value.WindDirection, p.Value.Temperature, p.Value.RelativeHumidity, p.Value.GeopotentialHeight)).ToList());

        /// <summary>Converts back to an hour.</summary>
        /// <returns>The hour.</returns>
        public WeatherHour ToHour() => new(
            Time, Temperature, DewPoint, RelativeHumidity, WindSpeed10m, WindGusts10m, Visibility,
            CloudCover, CloudCoverLow, CloudCoverMid, CloudCoverHigh,
            Levels.Where(l => Enum.IsDefined(typeof(PressureLevel), l.Level)).ToDictionary(
                l => (PressureLevel)l.Level,
                l => new LevelData(l.WindSpeed, l.WindDirection, l.Temperature, l.RelativeHumidity, l.GeopotentialHeight)));
    }

    /// <summary>A pressure level's data as stored on disk.</summary>
    /// <param name="Level">The level, hPa.</param>
    /// <param name="WindSpeed">Wind speed in m/s.</param>
    /// <param name="WindDirection">Wind direction in degrees (from).</param>
    /// <param name="Temperature">Temperature in °C.</param>
    /// <param name="RelativeHumidity">Relative humidity in %.</param>
    /// <param name="GeopotentialHeight">The level's height in metres.</param>
    private sealed record LevelDto(
        [property: JsonPropertyName("level")] int Level,
        [property: JsonPropertyName("windSpeed")] double WindSpeed,
        [property: JsonPropertyName("windDirection")] double WindDirection,
        [property: JsonPropertyName("temperature")] double Temperature,
        [property: JsonPropertyName("relativeHumidity")] double RelativeHumidity,
        [property: JsonPropertyName("geopotentialHeight")] double GeopotentialHeight);
}
