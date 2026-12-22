// windows/AstroForecast.Core/Models/Models.cs
//
// Purpose:
//   The shared models: coordinates, places, Bortle classes, ratings and intervals.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using System.Text.Json.Serialization;

namespace AstroForecast.Core.Models;

// Ports of Models/{Coordinate,Place,Rating}.swift. Instants are Unix seconds (double), mirroring Swift's
// `Date` arithmetic exactly so bisection and stepping give the same values as the Kit.

/// <summary>A latitude/longitude in degrees, validated like Swift's failable initializer.</summary>
[JsonConverter(typeof(CoordinateJsonConverter))]
public readonly record struct Coordinate
{
    /// <summary>Degrees north of the equator (negative south), -90...90.</summary>
    public double Latitude { get; }
    /// <summary>Degrees east of Greenwich (negative west), -180...180.</summary>
    public double Longitude { get; }

    /// <summary>Creates a coordinate when both components are in range.</summary>
    /// <param name="latitude">Degrees north, -90...90.</param>
    /// <param name="longitude">Degrees east, -180...180.</param>
    private Coordinate(double latitude, double longitude)
    {
        Latitude = latitude;
        Longitude = longitude;
    }

    /// <summary>
    /// Null when out of range (latitude -90...90, longitude -180...180), as <c>Coordinate(latitude:longitude:)</c>.
    /// </summary>
    /// <param name="latitude">Latitude, degrees (−90 to 90).</param>
    /// <param name="longitude">Longitude, degrees (−180 to 180).</param>
    /// <returns>The coordinate, or null when either value is out of range or not finite.</returns>
    public static Coordinate? Create(double latitude, double longitude) =>
        latitude is >= -90 and <= 90 && longitude is >= -180 and <= 180 ? new Coordinate(latitude, longitude) : null;

    /// <summary>
    /// Rounds both components to <c>places</c> decimals, half away from zero like Swift's <c>rounded()</c>. The
    /// forecast's grid: to the nearest 0.05° (about 5 km), the request and cache key for the weather. <c>+ 0.0</c>
    /// turns -0.0 into 0.0, so both sides of 0° share a key.
    /// </summary>
    public Coordinate ForecastGrid => new(
        Math.Round(Latitude * 20, MidpointRounding.AwayFromZero) / 20 + 0.0,
        Math.Round(Longitude * 20, MidpointRounding.AwayFromZero) / 20 + 0.0);

    /// <summary>The great-circle distance to another coordinate (haversine, Earth radius 6371 km).</summary>
    /// <param name="other">The other coordinate.</param>
    /// <returns>The distance in kilometres, 0 or more.</returns>
    public double DistanceKilometres(Coordinate other)
    {
        /// <summary>Degrees to radians.</summary>
        /// <param name="degrees">The angle, degrees.</param>
        /// <returns>The angle, radians.</returns>
        static double Radians(double degrees) => degrees * Math.PI / 180;
        var lat1 = Radians(Latitude);
        var lat2 = Radians(other.Latitude);
        var a = Math.Pow(Math.Sin((lat2 - lat1) / 2), 2)
            + Math.Cos(lat1) * Math.Cos(lat2) * Math.Pow(Math.Sin(Radians(other.Longitude - Longitude) / 2), 2);
        return 2 * 6371.0 * Math.Asin(Math.Min(1, Math.Sqrt(a)));
    }

    /// <summary>Rounds both components to the given number of decimal places.</summary>
    /// <param name="places">The number of decimal places to keep (0 or more).</param>
    /// <returns>The rounded coordinate (rounding never takes a valid coordinate out of range).</returns>
    public Coordinate Rounded(int places)
    {
        var scale = Math.Pow(10, places);
        return new Coordinate(
            Math.Round(Latitude * scale, MidpointRounding.AwayFromZero) / scale,
            Math.Round(Longitude * scale, MidpointRounding.AwayFromZero) / scale);
    }
}

/// <summary>Reads and writes a coordinate as <c>{"latitude": …, "longitude": …}</c>, as the Kit's JSON does.</summary>
public sealed class CoordinateJsonConverter : JsonConverter<Coordinate>
{
    /// <inheritdoc/>
    /// <exception cref="JsonException">The JSON isn't an object with a valid latitude and longitude.</exception>
    public override Coordinate Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        double? latitude = null, longitude = null;
        if (reader.TokenType != JsonTokenType.StartObject) throw new JsonException("Coordinate must be an object");
        while (reader.Read() && reader.TokenType != JsonTokenType.EndObject)
        {
            var name = reader.GetString();
            reader.Read();
            switch (name)
            {
                case "latitude": latitude = reader.GetDouble(); break;
                case "longitude": longitude = reader.GetDouble(); break;
                default: reader.Skip(); break;
            }
        }
        if (latitude is null || longitude is null) throw new JsonException("Coordinate needs latitude and longitude");
        return Coordinate.Create(latitude.Value, longitude.Value)
            ?? throw new JsonException($"Coordinate out of range: {latitude}, {longitude}");
    }

    /// <inheritdoc/>
    public override void Write(Utf8JsonWriter writer, Coordinate value, JsonSerializerOptions options)
    {
        writer.WriteStartObject();
        writer.WriteNumber("latitude", value.Latitude);
        writer.WriteNumber("longitude", value.Longitude);
        writer.WriteEndObject();
    }
}

/// <summary>A named place to forecast for. Saved places and the current location share this type.</summary>
/// <param name="Id">The place's stable identity, kept across renames and syncs.</param>
/// <param name="Name">The name shown in the place list, e.g. "London".</param>
/// <param name="Coordinate">Where the place is.</param>
/// <param name="IsCurrentLocation">True for the device's current location rather than a saved place.</param>
/// <param name="Bortle">
/// The sky's Bortle class, 1 (darkest) to 9 (inner city), when the user has set it. It caps deep sky.
/// </param>
/// <param name="BortleIsAutomatic">True when Bortle was found automatically rather than set by the user.</param>
/// <param name="BortlePulledAt">Where an automatic class was looked up, or null.</param>
public sealed record Place(
    [property: JsonPropertyName("id")] Guid Id,
    [property: JsonPropertyName("name")] string Name,
    [property: JsonPropertyName("coordinate")] Coordinate Coordinate,
    [property: JsonPropertyName("isCurrentLocation")] bool IsCurrentLocation = false,
    /// The sky's Bortle class, 1 (darkest) to 9 (inner city), when set. It caps deep sky.
    [property: JsonPropertyName("bortle")] int? Bortle = null,
    /// True when Bortle was found automatically (lightpollutionmap.info) rather than set by the user. A class the
    /// user set is never replaced automatically.
    [property: JsonPropertyName("bortleIsAutomatic")] bool BortleIsAutomatic = false,
    /// Where an automatic class was looked up, so a moving current location can be looked up again; null otherwise.
    [property: JsonPropertyName("bortlePulledAt")] Coordinate? BortlePulledAt = null);

/// <summary>A rating from 1 (bad) to 5 (excellent), ordered so that better ratings compare greater.</summary>
public enum Rating
{
    /// <summary>1: not worth setting up.</summary>
    Bad = 1,
    /// <summary>2.</summary>
    Poor = 2,
    /// <summary>3.</summary>
    Fair = 3,
    /// <summary>4.</summary>
    Good = 4,
    /// <summary>5: the best conditions.</summary>
    Excellent = 5,
}

/// <summary>Arithmetic on ratings.</summary>
public static class RatingMath
{
    /// <summary>Rounds half up and clamps to 1...5; non-finite input gives Bad (<c>Rating(clamping:)</c>).</summary>
    /// <param name="value">A continuous score, nominally 1...5.</param>
    /// <returns>The nearest rating, clamped to 1–5.</returns>
    public static Rating Clamping(double value)
    {
        if (!double.IsFinite(value)) return Rating.Bad;
        var rounded = Math.Floor(value + 0.5);
        return (Rating)(int)Math.Min(5, Math.Max(1, rounded));
    }

    /// <summary><c>rating + n</c> / <c>rating - n</c>, clamped to 1...5.</summary>
    /// <param name="rating">The rating.</param>
    /// <param name="by">Steps to move; negative to move down.</param>
    /// <returns>The moved rating.</returns>
    public static Rating Shifted(this Rating rating, int by) => (Rating)Math.Min(5, Math.Max(1, (int)rating + by));
}

/// <summary>Swift's <c>DateInterval</c>, in Unix seconds.</summary>
/// <param name="Start">The span's start, Unix seconds.</param>
/// <param name="End">Its end, Unix seconds.</param>
public readonly record struct Interval(double Start, double End)
{
    /// <summary>The span's length, seconds.</summary>
    public double Duration => End - Start;
}
