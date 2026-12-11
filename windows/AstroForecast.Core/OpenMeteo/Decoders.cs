using System.Text.Json;
using AstroForecast.Core.Models;
using NodaTime;

namespace AstroForecast.Core.OpenMeteo;

// Ports of OpenMeteoDecoder.swift, AirQualityDecoder and GeocodingDecoder.

public enum OpenMeteoFailure { Http, Decoding, OfflineNoCache }

public sealed class OpenMeteoException : Exception
{
    public OpenMeteoFailure Failure { get; }
    public int? StatusCode { get; }

    public OpenMeteoException(OpenMeteoFailure failure, int? statusCode = null, string? message = null, Exception? inner = null)
        : base(message ?? (statusCode is { } s ? $"{failure} {s}" : failure.ToString()), inner)
    {
        Failure = failure;
        StatusCode = statusCode;
    }

    public static OpenMeteoException Http(int status) => new(OpenMeteoFailure.Http, status);
    public static OpenMeteoException Decoding(string message, Exception? inner = null) =>
        new(OpenMeteoFailure.Decoding, message: message, inner: inner);
}

public static class OpenMeteoDecoder
{
    /// Decodes the column-based hourly block. An hour needs time, temperature, dew point and cloud cover; a level
    /// needs all five of its values; the other surface values default to 0 (visibility stays null).
    /// With a model other than best match each variable comes twice, suffixed with the model: the model's value is
    /// used and best match fills its nulls. Unsuffixed names are read too.
    public static WeatherForecast Forecast(byte[] data, WeatherModel model = WeatherModel.BestMatch)
    {
        return Json.Parse(data, root =>
        {
            var zoneId = root.GetProperty("timezone").GetString() ?? throw new JsonException("timezone");
            var zone = DateTimeZoneProviders.Tzdb.GetZoneOrNull(zoneId)
                ?? throw OpenMeteoException.Decoding($"Unknown time zone {zoneId}");
            var columns = new Dictionary<string, double?[]>();
            foreach (var column in root.GetProperty("hourly").EnumerateObject())
                columns[column.Name] = column.Value.EnumerateArray().Select(Json.NullableDouble).ToArray();

            string[] Names(string name) => model == WeatherModel.BestMatch
                ? [$"{name}_best_match", name]
                : [$"{name}_{model.Id()}", $"{name}_best_match", name];

            double? Value(string name, int index)
            {
                foreach (var candidate in Names(name))
                    if (columns.TryGetValue(candidate, out var array) && index < array.Length && array[index] is { } value)
                        return value;
                return null;
            }

            var hours = new List<WeatherHour>();
            var times = columns.GetValueOrDefault("time") ?? [];
            for (var index = 0; index < times.Length; index++)
            {
                if (times[index] is not { } time
                    || Value("temperature_2m", index) is not { } temperature
                    || Value("dew_point_2m", index) is not { } dewPoint
                    || Value("cloud_cover", index) is not { } cloudCover)
                    continue;

                var levels = new Dictionary<PressureLevel, LevelData>();
                foreach (var level in PressureLevels.All)
                {
                    var suffix = $"{(int)level}hPa";
                    if (Value($"wind_speed_{suffix}", index) is { } windSpeed
                        && Value($"wind_direction_{suffix}", index) is { } windDirection
                        && Value($"temperature_{suffix}", index) is { } levelTemperature
                        && Value($"relative_humidity_{suffix}", index) is { } humidity
                        && Value($"geopotential_height_{suffix}", index) is { } height)
                        levels[level] = new LevelData(windSpeed, windDirection, levelTemperature, humidity, height);
                }

                hours.Add(new WeatherHour(
                    time, temperature, dewPoint,
                    Value("relative_humidity_2m", index) ?? 0,
                    Value("wind_speed_10m", index) ?? 0,
                    Value("wind_gusts_10m", index) ?? 0,
                    Value("visibility", index),
                    cloudCover,
                    Value("cloud_cover_low", index) ?? 0,
                    Value("cloud_cover_mid", index) ?? 0,
                    Value("cloud_cover_high", index) ?? 0,
                    levels));
            }
            return new WeatherForecast(zone, hours);
        });
    }
}

public static class AirQualityDecoder
{
    /// Aerosol optical depth keyed by hour (Unix seconds). Hours with a null value are omitted.
    public static IReadOnlyDictionary<double, double> AerosolOpticalDepth(byte[] data) =>
        Json.Parse(data, root =>
        {
            var hourly = root.GetProperty("hourly");
            var times = hourly.GetProperty("time").EnumerateArray().Select(t => t.GetDouble()).ToList();
            var values = hourly.GetProperty("aerosol_optical_depth").EnumerateArray().Select(Json.NullableDouble).ToList();
            var result = new Dictionary<double, double>();
            for (var i = 0; i < Math.Min(times.Count, values.Count); i++)
                if (values[i] is { } value) result[times[i]] = value;
            return (IReadOnlyDictionary<double, double>)result;
        });
}

public static class ModelSpreadDecoder
{
    /// Each hour's spread (highest model's cloud cover minus the lowest's), for hours at least two models cover.
    public static IReadOnlyDictionary<double, double> CloudSpread(byte[] data) =>
        Json.Parse(data, root =>
        {
            var hourly = root.GetProperty("hourly");
            var times = hourly.GetProperty("time").EnumerateArray().Select(Json.NullableDouble).ToList();
            var columns = ModelSpread.Models
                .Select(m => hourly.TryGetProperty("cloud_cover_" + m.Id(), out var c)
                    ? c.EnumerateArray().Select(Json.NullableDouble).ToList() : null)
                .Where(c => c is not null).ToList();
            var result = new Dictionary<double, double>();
            for (var i = 0; i < times.Count; i++)
            {
                if (times[i] is not { } time) continue;
                var values = columns.Select(c => i < c!.Count ? c[i] : null).OfType<double>().ToList();
                if (values.Count >= 2) result[time] = values.Max() - values.Min();
            }
            return (IReadOnlyDictionary<double, double>)result;
        });
}

public sealed record GeocodingResult(int Id, string Name, string? Admin1, string? Country, Coordinate Coordinate)
{
    /// "name, admin1, country", skipping missing parts.
    public string DisplayName => string.Join(", ", new[] { Name, Admin1, Country }.Where(part => part is not null));
}

public static class GeocodingDecoder
{
    /// A missing `results` key yields an empty list; entries lacking a valid coordinate are skipped.
    public static IReadOnlyList<GeocodingResult> Results(byte[] data) =>
        Json.Parse(data, root =>
        {
            if (!root.TryGetProperty("results", out var results) || results.ValueKind == JsonValueKind.Null)
                return (IReadOnlyList<GeocodingResult>)[];
            var list = new List<GeocodingResult>();
            foreach (var raw in results.EnumerateArray())
            {
                var id = raw.GetProperty("id").GetInt32();
                var name = raw.GetProperty("name").GetString() ?? throw new JsonException("name");
                var latitude = Json.OptionalDouble(raw, "latitude");
                var longitude = Json.OptionalDouble(raw, "longitude");
                if (latitude is null || longitude is null || Coordinate.Create(latitude.Value, longitude.Value) is not { } c)
                    continue;
                list.Add(new GeocodingResult(id, name, Json.OptionalString(raw, "admin1"), Json.OptionalString(raw, "country"), c));
            }
            return list;
        });
}

internal static class Json
{
    /// Parses `data` and runs `read`, turning any malformed or missing content into a decoding failure.
    public static T Parse<T>(byte[] data, Func<JsonElement, T> read)
    {
        try
        {
            using var document = JsonDocument.Parse(data);
            return read(document.RootElement);
        }
        catch (OpenMeteoException)
        {
            throw;
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException or FormatException)
        {
            throw OpenMeteoException.Decoding("Malformed Open-Meteo response", e);
        }
    }

    public static double? NullableDouble(JsonElement element) =>
        element.ValueKind == JsonValueKind.Null ? null : element.GetDouble();

    public static double? OptionalDouble(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) ? NullableDouble(value) : null;

    public static string? OptionalString(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind != JsonValueKind.Null ? value.GetString() : null;
}
