using NodaTime;

namespace AstroForecast.Core.OpenMeteo;

// Port of OpenMeteo/WeatherForecast.swift. Times are Unix seconds.

/// Upper-air levels, in the order the Kit lists them (`PressureLevel.allCases`).
public enum PressureLevel
{
    HPa1000 = 1000,
    HPa925 = 925,
    HPa850 = 850,
    HPa700 = 700,
    HPa500 = 500,
    HPa300 = 300,
    HPa250 = 250,
    HPa200 = 200,
}

public static class PressureLevels
{
    public static readonly IReadOnlyList<PressureLevel> All =
    [
        PressureLevel.HPa1000, PressureLevel.HPa925, PressureLevel.HPa850, PressureLevel.HPa700,
        PressureLevel.HPa500, PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200,
    ];
}

/// One pressure level: wind m/s, direction degrees, temperature °C, humidity %, height metres.
public readonly record struct LevelData(
    double WindSpeed, double WindDirection, double Temperature, double RelativeHumidity, double GeopotentialHeight);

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
    public bool Equals(WeatherHour? other) =>
        other is not null && Time == other.Time && Temperature == other.Temperature && DewPoint == other.DewPoint
        && RelativeHumidity == other.RelativeHumidity && WindSpeed10m == other.WindSpeed10m
        && WindGusts10m == other.WindGusts10m && Visibility == other.Visibility && CloudCover == other.CloudCover
        && CloudCoverLow == other.CloudCoverLow && CloudCoverMid == other.CloudCoverMid
        && CloudCoverHigh == other.CloudCoverHigh && Equality.SameDictionary(Levels, other.Levels);

    public override int GetHashCode() => HashCode.Combine(Time, Temperature, DewPoint, CloudCover, Levels.Count);
}

public sealed record WeatherForecast(DateTimeZone TimeZone, IReadOnlyList<WeatherHour> Hours)
{
    public bool Equals(WeatherForecast? other) =>
        other is not null && TimeZone.Id == other.TimeZone.Id && Hours.SequenceEqual(other.Hours);

    public override int GetHashCode() => HashCode.Combine(TimeZone.Id, Hours.Count);
}

/// A fetched forecast with its aerosol optical depth by hour and when it was fetched.
public sealed record ForecastBundle(WeatherForecast Weather, IReadOnlyDictionary<double, double> Aerosol, double FetchedAt,
    IReadOnlyDictionary<double, double>? CloudSpread = null)
{
    /// How far the global models disagree on cloud, by hour (`ModelSpread`); empty when unknown.
    public IReadOnlyDictionary<double, double> Spread => CloudSpread ?? new Dictionary<double, double>();

    public bool Equals(ForecastBundle? other) =>
        other is not null && FetchedAt == other.FetchedAt && Weather.Equals(other.Weather)
        && Equality.SameDictionary(Aerosol, other.Aerosol) && Equality.SameDictionary(Spread, other.Spread);

    public override int GetHashCode() => HashCode.Combine(FetchedAt, Weather, Aerosol.Count);
}

/// The bundle, and whether it is a cached copy served because fetching failed.
public sealed record ForecastResult(ForecastBundle Bundle, bool ServedFromCacheAfterError);

internal static class Equality
{
    public static bool SameDictionary<TKey, TValue>(IReadOnlyDictionary<TKey, TValue> a, IReadOnlyDictionary<TKey, TValue> b)
        where TKey : notnull =>
        a.Count == b.Count && a.All(pair => b.TryGetValue(pair.Key, out var value) && EqualityComparer<TValue>.Default.Equals(pair.Value, value));
}
