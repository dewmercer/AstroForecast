using System.Text.Json;
using System.Text.Json.Serialization;
using AstroForecast.Core.Models;
using NodaTime;

namespace AstroForecast.Core.OpenMeteo;

/// Port of OpenMeteo/ForecastCache.swift: one JSON file per coordinate rounded to 2 places. The file format is
/// this app's own (System.Text.Json writes invariant numbers whatever the PC's culture).
public sealed class ForecastCache(string directory)
{
    /// Best match keeps the earlier file name; another model adds its identifier.
    private string FilePath(Coordinate coordinate, WeatherModel model)
    {
        var rounded = coordinate.Rounded(2);
        var suffix = model == WeatherModel.BestMatch ? "" : "_" + model.Id();
        return Path.Combine(directory,
            $"forecast_{CoordinateQuery.Format(rounded.Latitude)}_{CoordinateQuery.Format(rounded.Longitude)}{suffix}.json");
    }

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

    /// Writes atomically: a temporary file in the same directory, then a replace.
    public void Save(ForecastBundle bundle, Coordinate coordinate, WeatherModel model = WeatherModel.BestMatch)
    {
        Directory.CreateDirectory(directory);
        var path = FilePath(coordinate, model);
        var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        File.WriteAllBytes(temporary, JsonSerializer.SerializeToUtf8Bytes(BundleDto.From(bundle)));
        File.Move(temporary, path, overwrite: true);
    }

    private sealed record BundleDto(
        [property: JsonPropertyName("timeZone")] string TimeZone,
        [property: JsonPropertyName("hours")] List<HourDto> Hours,
        [property: JsonPropertyName("aerosol")] List<double[]> Aerosol,
        [property: JsonPropertyName("fetchedAt")] double FetchedAt,
        // Absent in files cached before the spread was fetched.
        [property: JsonPropertyName("cloudSpread")] List<double[]>? CloudSpread = null)
    {
        public static BundleDto From(ForecastBundle b) => new(
            b.Weather.TimeZone.Id,
            b.Weather.Hours.Select(HourDto.From).ToList(),
            b.Aerosol.OrderBy(p => p.Key).Select(p => new[] { p.Key, p.Value }).ToList(),
            b.FetchedAt,
            b.Spread.OrderBy(p => p.Key).Select(p => new[] { p.Key, p.Value }).ToList());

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
        public static HourDto From(WeatherHour h) => new(
            h.Time, h.Temperature, h.DewPoint, h.RelativeHumidity, h.WindSpeed10m, h.WindGusts10m, h.Visibility,
            h.CloudCover, h.CloudCoverLow, h.CloudCoverMid, h.CloudCoverHigh,
            h.Levels.OrderByDescending(p => (int)p.Key).Select(p => new LevelDto((int)p.Key, p.Value.WindSpeed,
                p.Value.WindDirection, p.Value.Temperature, p.Value.RelativeHumidity, p.Value.GeopotentialHeight)).ToList());

        public WeatherHour ToHour() => new(
            Time, Temperature, DewPoint, RelativeHumidity, WindSpeed10m, WindGusts10m, Visibility,
            CloudCover, CloudCoverLow, CloudCoverMid, CloudCoverHigh,
            Levels.Where(l => Enum.IsDefined(typeof(PressureLevel), l.Level)).ToDictionary(
                l => (PressureLevel)l.Level,
                l => new LevelData(l.WindSpeed, l.WindDirection, l.Temperature, l.RelativeHumidity, l.GeopotentialHeight)));
    }

    private sealed record LevelDto(
        [property: JsonPropertyName("level")] int Level,
        [property: JsonPropertyName("windSpeed")] double WindSpeed,
        [property: JsonPropertyName("windDirection")] double WindDirection,
        [property: JsonPropertyName("temperature")] double Temperature,
        [property: JsonPropertyName("relativeHumidity")] double RelativeHumidity,
        [property: JsonPropertyName("geopotentialHeight")] double GeopotentialHeight);
}
