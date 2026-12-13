// windows/AstroForecast.Core.Tests/ModelsTests.cs
//
// Purpose:
//   Tests for coordinates, coordinate parsing and the shared models.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using AstroForecast.Core.Input;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Tests;

// Ported from CoordinateParserTests.swift and ModelsTests.swift.
/// <summary>Tests for Coordinate parser.</summary>
public class CoordinateParserTests
{
    /// <summary>Coordinate text the parser accepts, with the latitude and longitude it reads.</summary>
    public static TheoryData<string, double, double> Accepted => new()
    {
        { "51.5074, -0.1278", 51.5074, -0.1278 },
        { "51.5074 -0.1278", 51.5074, -0.1278 },
        { "48,8566; 2,3522", 48.8566, 2.3522 },
        { "48,8566 2,3522", 48.8566, 2.3522 },
        { "48,8566, 2,3522", 48.8566, 2.3522 },
        { "33.8688 S, 151.2093 E", -33.8688, 151.2093 },
        { "33.8688 s, 151.2093 e", -33.8688, 151.2093 },
        { "N 40° 26.767' W 79° 58.933'", 40.44612, -79.98222 },
        { "51°30'26\"N 0°7'39\"W", 51.50722, -0.1275 },
        { "40°26′46″N 79°58′56″W", 40.44611, -79.98222 },
        { "151.2093 E 33.8688 S", -33.8688, 151.2093 },
        { "51.5074, -0.1278", 51.5074, -0.1278 },
        { "40° 26.767′ N 79° 58.933′ W", 40.44612, -79.98222 },
    };

    /// <summary>Coordinate text the parser rejects.</summary>
    public static TheoryData<string> Rejected => new()
    {
        "91, 0", "0, 181", "Paris", "", "51.5", "51°70'N 0°W",
        "-33 S, 151 E", "151 E, 33 S, 5 N", "51.5.3, 2", "40 N, 50 N",
    };

    /// <summary>Test: Parses accepted forms.</summary>
    /// <param name="input">The text typed.</param>
    /// <param name="lat">The latitude expected.</param>
    /// <param name="lon">The longitude expected.</param>
    [Theory, MemberData(nameof(Accepted))]
    public void ParsesAcceptedForms(string input, double lat, double lon)
    {
        var result = CoordinateParser.Parse(input);
        Assert.NotNull(result);
        Assert.True(Math.Abs(result!.Value.Latitude - lat) < 1e-4);
        Assert.True(Math.Abs(result.Value.Longitude - lon) < 1e-4);
    }

    /// <summary>Test: Rejects invalid input.</summary>
    /// <param name="text">The text typed.</param>
    [Theory, MemberData(nameof(Rejected))]
    public void RejectsInvalidInput(string text) => Assert.Null(CoordinateParser.Parse(text));
}

/// <summary>Tests for Models.</summary>
public class ModelsTests
{
    /// <summary>Test: Coordinate rejects out of range.</summary>
    [Fact]
    public void CoordinateRejectsOutOfRange()
    {
        Assert.Null(Coordinate.Create(91, 0));
        Assert.Null(Coordinate.Create(0, -180.5));
    }

    /// <summary>Test: Coordinate rounds to1km.</summary>
    [Fact]
    public void CoordinateRoundsTo1km() =>
        Assert.Equal(Coordinate.Create(51.51, -0.13), Coordinate.Create(51.50735, -0.12776)!.Value.Rounded(2));

    /// <summary>Test: Coordinate rounds half away from zero like swift.</summary>
    [Fact]
    public void CoordinateRoundsHalfAwayFromZeroLikeSwift() =>
        Assert.Equal(Coordinate.Create(0.13, -0.13), Coordinate.Create(0.125, -0.125)!.Value.Rounded(2));

    /// <summary>Test: Coordinate decoding rejects out of range.</summary>
    [Fact]
    public void CoordinateDecodingRejectsOutOfRange()
    {
        Assert.Equal(Coordinate.Create(51.5, -0.13),
            JsonSerializer.Deserialize<Coordinate>("""{"latitude":51.5,"longitude":-0.13}"""));
        Assert.Throws<JsonException>(() => JsonSerializer.Deserialize<Coordinate>("""{"latitude":91,"longitude":0}"""));
        Assert.Throws<JsonException>(() => JsonSerializer.Deserialize<Coordinate>("""{"latitude":0,"longitude":-180.5}"""));
    }

    /// <summary>Test: Rating clamping.</summary>
    [Fact]
    public void RatingClamping()
    {
        Assert.Equal(Rating.Bad, RatingMath.Clamping(0.2));
        Assert.Equal(Rating.Good, RatingMath.Clamping(3.5));
        Assert.Equal(Rating.Excellent, RatingMath.Clamping(9));
        Assert.Equal(Rating.Bad, Rating.Good.Shifted(-5));
        Assert.Equal(Rating.Excellent, Rating.Good.Shifted(3));
    }

    /// <summary>Test: Rating clamping non finite.</summary>
    [Fact]
    public void RatingClampingNonFinite()
    {
        Assert.Equal(Rating.Bad, RatingMath.Clamping(double.NaN));
        Assert.Equal(Rating.Bad, RatingMath.Clamping(double.PositiveInfinity));
        Assert.Equal(Rating.Bad, RatingMath.Clamping(double.NegativeInfinity));
    }
}
