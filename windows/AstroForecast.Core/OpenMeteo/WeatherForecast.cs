// windows/AstroForecast.Core/OpenMeteo/WeatherForecast.cs
//
// Purpose:
//   The decoded weather forecast: hours, pressure levels and the forecast bundle.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using NodaTime;

namespace AstroForecast.Core.OpenMeteo;

// Port of OpenMeteo/WeatherForecast.swift. Times are Unix seconds.

/// <summary>Upper-air levels, in the order the Kit lists them (<c>PressureLevel.allCases</c>).</summary>
public enum PressureLevel
{
    /// <summary>1000 hPa, near the ground.</summary>
    HPa1000 = 1000,
    /// <summary>925 hPa.</summary>
    HPa925 = 925,
    /// <summary>850 hPa.</summary>
    HPa850 = 850,
    /// <summary>700 hPa.</summary>
    HPa700 = 700,
    /// <summary>500 hPa.</summary>
    HPa500 = 500,
    /// <summary>300 hPa.</summary>
    HPa300 = 300,
    /// <summary>250 hPa.</summary>
    HPa250 = 250,
    /// <summary>200 hPa, the jet stream.</summary>
    HPa200 = 200,
}

/// <summary>The pressure levels in the Kit's order.</summary>
public static class PressureLevels
{
    /// <summary>Every level, from 1000 hPa up to 200 hPa.</summary>
    public static readonly IReadOnlyList<PressureLevel> All =
    [
        PressureLevel.HPa1000, PressureLevel.HPa925, PressureLevel.HPa850, PressureLevel.HPa700,
        PressureLevel.HPa500, PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200,
    ];
}

/// <summary>One pressure level: wind m/s, direction degrees, temperature °C, humidity %, height metres.</summary>
/// <param name="WindSpeed">Wind speed, m/s.</param>
/// <param name="WindDirection">Wind direction, degrees.</param>
/// <param name="Temperature">Temperature, °C.</param>
/// <param name="RelativeHumidity">Relative humidity, %.</param>
/// <param name="GeopotentialHeight">Geopotential height, metres.</param>
public readonly record struct LevelData(
    double WindSpeed, double WindDirection, double Temperature, double RelativeHumidity, double GeopotentialHeight);

/// <summary>One hour of forecast weather.</summary>
/// <param name="Time">The start of the hour.</param>
/// <param name="Temperature">Air temperature at 2 m, °C.</param>
/// <param name="DewPoint">Dew point at 2 m, °C.</param>
/// <param name="RelativeHumidity">Relative humidity at 2 m, %.</param>
/// <param name="WindSpeed10m">Wind speed at 10 m, m/s.</param>
/// <param name="WindGusts10m">Wind gusts at 10 m, m/s.</param>
/// <param name="Visibility">Visibility in metres, or null when the model has none.</param>
/// <param name="CloudCover">Total cloud cover, %.</param>
/// <param name="CloudCoverLow">Low cloud cover, %.</param>
/// <param name="CloudCoverMid">Mid cloud cover, %.</param>
/// <param name="CloudCoverHigh">High cloud cover, %.</param>
/// <param name="Levels">The data at each pressure level the model provided.</param>
public sealed record WeatherHour(
    double Time,
    double Temperature,
    double DewPoint,
    double RelativeHumidity,
    double WindSpeed10m,
    double WindGusts10m,
    double? Visibility,
    double CloudCover,
    double CloudCoverLow,
    double CloudCoverMid,
    double CloudCoverHigh,
    IReadOnlyDictionary<PressureLevel, LevelData> Levels)
{
    /// <inheritdoc/>
    public bool Equals(WeatherHour? other) =>
        other is not null && Time == other.Time && Temperature == other.Temperature && DewPoint == other.DewPoint
        && RelativeHumidity == other.RelativeHumidity && WindSpeed10m == other.WindSpeed10m
        && WindGusts10m == other.WindGusts10m && Visibility == other.Visibility && CloudCover == other.CloudCover
        && CloudCoverLow == other.CloudCoverLow && CloudCoverMid == other.CloudCoverMid
        && CloudCoverHigh == other.CloudCoverHigh && Equality.SameDictionary(Levels, other.Levels);

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(Time, Temperature, DewPoint, CloudCover, Levels.Count);
}

/// <summary>A place's forecast: its time zone and hours in order.</summary>
/// <param name="TimeZone">The place's time zone, as Open-Meteo reported it.</param>
/// <param name="Hours">The forecast hours, earliest first.</param>
public sealed record WeatherForecast(DateTimeZone TimeZone, IReadOnlyList<WeatherHour> Hours)
{
    /// <inheritdoc/>
    public bool Equals(WeatherForecast? other) =>
        other is not null && TimeZone.Id == other.TimeZone.Id && Hours.SequenceEqual(other.Hours);

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(TimeZone.Id, Hours.Count);
}

/// <summary>A fetched forecast with its aerosol optical depth by hour and when it was fetched.</summary>
/// <param name="Weather">The weather forecast.</param>
/// <param name="Aerosol">Aerosol optical depth by hour.</param>
/// <param name="FetchedAt">When the bundle was fetched.</param>
/// <param name="CloudSpread">
/// How far the global models disagree on cloud, by hour (<c>ModelSpread</c>); empty when unknown.
/// </param>
public sealed record ForecastBundle(WeatherForecast Weather, IReadOnlyDictionary<double, double> Aerosol, double FetchedAt,
    IReadOnlyDictionary<double, double>? CloudSpread = null)
{
    /// <summary>
    /// How far the global models disagree on cloud, by hour (<c>ModelSpread</c>); empty when unknown.
    /// </summary>
    public IReadOnlyDictionary<double, double> Spread => CloudSpread ?? new Dictionary<double, double>();

    /// <inheritdoc/>
    public bool Equals(ForecastBundle? other) =>
        other is not null && FetchedAt == other.FetchedAt && Weather.Equals(other.Weather)
        && Equality.SameDictionary(Aerosol, other.Aerosol) && Equality.SameDictionary(Spread, other.Spread);

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(FetchedAt, Weather, Aerosol.Count);
}

/// <summary>The bundle, and whether it is a cached copy served because fetching failed.</summary>
/// <param name="Bundle">The forecast.</param>
/// <param name="ServedFromCacheAfterError">
/// True when the network failed and the cached bundle was served instead.
/// </param>
public sealed record ForecastResult(ForecastBundle Bundle, bool ServedFromCacheAfterError);

/// <summary>Equality helpers for the records' value comparison.</summary>
internal static class Equality
{
    /// <summary>Whether two dictionaries hold the same keys and values.</summary>
    /// <param name="a">One dictionary.</param>
    /// <param name="b">The other.</param>
    /// <returns>True when they are equal.</returns>
    public static bool SameDictionary<TKey, TValue>(IReadOnlyDictionary<TKey, TValue> a, IReadOnlyDictionary<TKey, TValue> b)
        where TKey : notnull =>
        a.Count == b.Count && a.All(pair => b.TryGetValue(pair.Key, out var value) && EqualityComparer<TValue>.Default.Equals(pair.Value, value));
}
