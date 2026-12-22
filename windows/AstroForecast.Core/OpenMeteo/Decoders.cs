// windows/AstroForecast.Core/OpenMeteo/Decoders.cs
//
// Purpose:
//   Decodes Open-Meteo forecast, air-quality, cloud spread and geocoding responses.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using AstroForecast.Core.Models;
using NodaTime;

namespace AstroForecast.Core.OpenMeteo;

// Ports of OpenMeteoDecoder.swift, AirQualityDecoder and GeocodingDecoder.

/// <summary>Why an Open-Meteo request failed.</summary>
public enum OpenMeteoFailure
{
    /// <summary>The server answered with an error status.</summary>
    Http,
    /// <summary>The response couldn't be read.</summary>
    Decoding,
    /// <summary>The fetch failed and nothing was cached.</summary>
    OfflineNoCache,
}

/// <summary>An Open-Meteo failure: an HTTP error, a response that couldn't be decoded, or offline with nothing cached.</summary>
public sealed class OpenMeteoException : Exception
{
    /// <summary>Which kind of failure.</summary>
    public OpenMeteoFailure Failure { get; }
    /// <summary>The HTTP status, for an HTTP failure.</summary>
    public int? StatusCode { get; }

    /// <summary>Creates a failure.</summary>
    /// <param name="failure">Which kind of failure.</param>
    /// <param name="statusCode">The HTTP status, for an HTTP failure; null otherwise.</param>
    /// <param name="message">A message; by default the failure and status.</param>
    /// <param name="inner">The underlying exception, or null.</param>
    public OpenMeteoException(OpenMeteoFailure failure, int? statusCode = null, string? message = null, Exception? inner = null)
        : base(message ?? (statusCode is { } s ? $"{failure} {s}" : failure.ToString()), inner)
    {
        Failure = failure;
        StatusCode = statusCode;
    }

    /// <summary>An HTTP failure.</summary>
    /// <param name="status">The HTTP status code.</param>
    /// <returns>The exception.</returns>
    public static OpenMeteoException Http(int status) => new(OpenMeteoFailure.Http, status);
    /// <summary>A response that wasn't the expected JSON.</summary>
    /// <param name="message">What was wrong.</param>
    /// <param name="inner">The underlying exception, or null.</param>
    /// <returns>The exception.</returns>
    public static OpenMeteoException Decoding(string message, Exception? inner = null) =>
        new(OpenMeteoFailure.Decoding, message: message, inner: inner);
}

/// <summary>Decodes Open-Meteo forecast responses.</summary>
public static class OpenMeteoDecoder
{
    /// <summary>
    /// Decodes the column-based hourly block. An hour needs time, temperature, dew point and cloud cover; a level needs
    /// all five of its values; the other surface values default to 0 (visibility stays null). With a model other than
    /// best match each variable comes twice, suffixed with the model: the model's value is used and best match fills
    /// its nulls. Unsuffixed names are read too.
    /// </summary>
    /// <param name="data">The JSON body of one place's forecast response.</param>
    /// <param name="model">The model requested; best match by default.</param>
    /// <returns>
    /// The forecast. Hours missing a time, temperature, dew point or cloud cover are left out, and a pressure level is
    /// kept only when all of its variables are present.
    /// </returns>
    /// <exception cref="OpenMeteoException">
    /// A decoding failure when the body isn't the expected JSON or names an unknown time zone.
    /// </exception>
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

            /// <summary>The column names a variable may have, the chosen model's first.</summary>
            /// <param name="name">The variable.</param>
            /// <returns>The names, in the order to try them.</returns>
            string[] Names(string name) => model == WeatherModel.BestMatch
                ? [$"{name}_best_match", name]
                : [$"{name}_{model.Id()}", $"{name}_best_match", name];

            /// <summary>A variable's value in one hour, from the first column that has it.</summary>
            /// <param name="name">The variable.</param>
            /// <param name="index">The hour's index, 0 or more.</param>
            /// <returns>The value, or null when no column has one.</returns>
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

/// <summary>Decodes Open-Meteo air-quality responses.</summary>
public static class AirQualityDecoder
{
    /// <summary>Aerosol optical depth keyed by hour (Unix seconds). Hours with a null value are omitted.</summary>
    /// <param name="data">The JSON body of one place's air-quality response.</param>
    /// <returns>Aerosol optical depth by the start of each hour.</returns>
    /// <exception cref="OpenMeteoException">A decoding failure when the body isn't the expected JSON.</exception>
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

/// <summary>Decodes the models' cloud spread response (see <c>ModelSpread</c>).</summary>
public static class ModelSpreadDecoder
{
    /// <summary>
    /// Each hour's spread (highest model's cloud cover minus the lowest's), for hours at least two models cover.
    /// </summary>
    /// <param name="data">The JSON body of one place's spread response.</param>
    /// <returns>The spread in percentage points by the start of each hour (Unix seconds).</returns>
    /// <exception cref="OpenMeteoException">A decoding failure when the body isn't the expected JSON.</exception>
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

/// <summary>One place found by a name search.</summary>
/// <param name="Id">Open-Meteo's (GeoNames) id for the place.</param>
/// <param name="Name">The place's name, e.g. "London".</param>
/// <param name="Admin1">Its first-level administrative area (state, county), when known.</param>
/// <param name="Country">Its country, when known.</param>
/// <param name="Coordinate">Where it is.</param>
public sealed record GeocodingResult(int Id, string Name, string? Admin1, string? Country, Coordinate Coordinate)
{
    /// <summary>"name, admin1, country", skipping missing parts.</summary>
    public string DisplayName => string.Join(", ", new[] { Name, Admin1, Country }.Where(part => part is not null));
}

/// <summary>Decodes Open-Meteo geocoding responses.</summary>
public static class GeocodingDecoder
{
    /// <summary>
    /// A missing <c>results</c> key yields an empty list; entries lacking a valid coordinate are skipped.
    /// </summary>
    /// <param name="data">The JSON body of the search response.</param>
    /// <returns>The results in Open-Meteo's order.</returns>
    /// <exception cref="OpenMeteoException">A decoding failure when the body isn't the expected JSON.</exception>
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

/// <summary>JSON helpers for the decoders.</summary>
internal static class Json
{
    /// <summary>
    /// Parses <c>data</c> and runs <c>read</c>, turning any malformed or missing content into a decoding failure.
    /// </summary>
    /// <param name="data">The response body.</param>
    /// <param name="read">Reads the parsed document's root.</param>
    /// <returns>What <c>read</c> returns.</returns>
    /// <exception cref="OpenMeteoException">The body is malformed or lacks what <c>read</c> needs (a decoding failure), or <c>read</c> threw one itself.</exception>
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

    /// <summary>A number, or null when the element is null.</summary>
    /// <param name="element">The element.</param>
    /// <returns>Its value, or null.</returns>
    public static double? NullableDouble(JsonElement element) =>
        element.ValueKind == JsonValueKind.Null ? null : element.GetDouble();

    /// <summary>An optional numeric property.</summary>
    /// <param name="element">The object.</param>
    /// <param name="name">The property's name.</param>
    /// <returns>Its value, or null when it is missing or null.</returns>
    public static double? OptionalDouble(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) ? NullableDouble(value) : null;

    /// <summary>An optional string property.</summary>
    /// <param name="element">The object.</param>
    /// <param name="name">The property's name.</param>
    /// <returns>Its value, or null when it is missing or null.</returns>
    public static string? OptionalString(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind != JsonValueKind.Null ? value.GetString() : null;
}
