using System.Text.Json;
using System.Text.Json.Serialization;

namespace AstroForecast.Core.Models;

// Ports of Models/{Coordinate,Place,Rating}.swift. Instants are Unix seconds (double), mirroring Swift's
// `Date` arithmetic exactly so bisection and stepping give the same values as the Kit.

/// A latitude/longitude in degrees, validated like Swift's failable initializer.
[JsonConverter(typeof(CoordinateJsonConverter))]
public readonly record struct Coordinate
{
    public double Latitude { get; }
    public double Longitude { get; }

    private Coordinate(double latitude, double longitude)
    {
        Latitude = latitude;
        Longitude = longitude;
    }

    /// Null when out of range (latitude -90...90, longitude -180...180), as `Coordinate(latitude:longitude:)`.
    public static Coordinate? Create(double latitude, double longitude) =>
        latitude is >= -90 and <= 90 && longitude is >= -180 and <= 180 ? new Coordinate(latitude, longitude) : null;

    /// Rounds both components to `places` decimals, half away from zero like Swift's `rounded()`.
    /// The forecast's grid: to the nearest 0.05° (about 5 km), the request and cache key for the weather.
    /// `+ 0.0` turns -0.0 into 0.0, so both sides of 0° share a key.
    public Coordinate ForecastGrid => new(
        Math.Round(Latitude * 20, MidpointRounding.AwayFromZero) / 20 + 0.0,
        Math.Round(Longitude * 20, MidpointRounding.AwayFromZero) / 20 + 0.0);

    public Coordinate Rounded(int places)
    {
        var scale = Math.Pow(10, places);
        return new Coordinate(
            Math.Round(Latitude * scale, MidpointRounding.AwayFromZero) / scale,
            Math.Round(Longitude * scale, MidpointRounding.AwayFromZero) / scale);
    }
}

public sealed class CoordinateJsonConverter : JsonConverter<Coordinate>
{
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

    public override void Write(Utf8JsonWriter writer, Coordinate value, JsonSerializerOptions options)
    {
        writer.WriteStartObject();
        writer.WriteNumber("latitude", value.Latitude);
        writer.WriteNumber("longitude", value.Longitude);
        writer.WriteEndObject();
    }
}

public sealed record Place(
    [property: JsonPropertyName("id")] Guid Id,
    [property: JsonPropertyName("name")] string Name,
    [property: JsonPropertyName("coordinate")] Coordinate Coordinate,
    [property: JsonPropertyName("isCurrentLocation")] bool IsCurrentLocation = false,
    /// The sky's Bortle class, 1 (darkest) to 9 (inner city), when set. It caps deep sky.
    [property: JsonPropertyName("bortle")] int? Bortle = null);

public enum Rating
{
    Bad = 1,
    Poor = 2,
    Fair = 3,
    Good = 4,
    Excellent = 5,
}

public static class RatingMath
{
    /// Rounds half up and clamps to 1...5; non-finite input gives Bad (`Rating(clamping:)`).
    public static Rating Clamping(double value)
    {
        if (!double.IsFinite(value)) return Rating.Bad;
        var rounded = Math.Floor(value + 0.5);
        return (Rating)(int)Math.Min(5, Math.Max(1, rounded));
    }

    /// `rating + n` / `rating - n`, clamped to 1...5.
    public static Rating Shifted(this Rating rating, int by) => (Rating)Math.Min(5, Math.Max(1, (int)rating + by));
}

/// Swift's `DateInterval`, in Unix seconds.
public readonly record struct Interval(double Start, double End)
{
    public double Duration => End - Start;
}
