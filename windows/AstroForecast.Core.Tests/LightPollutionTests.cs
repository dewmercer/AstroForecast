// windows/AstroForecast.Core.Tests/LightPollutionTests.cs
//
// Purpose:
//   Tests for the light-pollution client, the brightness-to-Bortle conversion and the automatic Bortle rules:
//   the recorded London and Kielder answers, every band boundary, a missing key, HTTP and decoding failures, the
//   request's URL, when a place needs a lookup and how a result is applied.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using AstroForecast.Core.LightPollution;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;

namespace AstroForecast.Core.Tests;

// Ported from LightPollutionClientTests.swift and AutoBortlePolicyTests.swift.
/// <summary>Tests for the light-pollution client, the Bortle conversion and the automatic Bortle rules.</summary>
public class LightPollutionTests
{
    /// <summary>Records the URLs asked for and answers with a body or a failure.</summary>
    private sealed class StubFetcher : IHttpFetcher
    {
        /// <summary>The body to answer with, or null to throw <c>Failure</c>.</summary>
        private readonly string? _body;
        /// <summary>What to throw when there is no body.</summary>
        private readonly Exception? _failure;
        /// <summary>The URLs fetched, in order.</summary>
        public List<string> Calls { get; } = [];

        /// <summary>Creates a stub.</summary>
        /// <param name="body">The body to answer with.</param>
        /// <param name="failure">What to throw instead.</param>
        public StubFetcher(string? body = null, Exception? failure = null) { _body = body; _failure = failure; }

        /// <summary>Records the URL, then answers with the body or throws the failure.</summary>
        /// <param name="url">The URL.</param>
        /// <param name="cancellationToken">Ignored.</param>
        /// <returns>The body's bytes.</returns>
        /// <exception cref="Exception">The failure this fetcher was made with, when there is one.</exception>
        public Task<byte[]> GetAsync(string url, CancellationToken cancellationToken)
        {
            Calls.Add(url);
            if (_failure is not null) throw _failure;
            return Task.FromResult(System.Text.Encoding.UTF8.GetBytes(_body!));
        }
    }

    /// <summary>London, rounded.</summary>
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;
    /// <summary>Kielder, rounded.</summary>
    private static readonly Coordinate Kielder = Coordinate.Create(55.23, -2.58)!.Value;
    /// <summary>Where the place tests stand.</summary>
    private static readonly Coordinate Here = Coordinate.Create(51.5072, -0.1276)!.Value;

    /// <summary>The artificial brightness that gives a sky brightness.</summary>
    /// <param name="sqm">The sky brightness, magnitudes per square arcsecond.</param>
    /// <returns>The artificial brightness, mcd/m².</returns>
    private static double Artificial(double sqm) => Math.Pow(10, -0.4 * sqm) * 1.08e5 * 1000 - 0.174;

    /// <summary>A test place in London.</summary>
    /// <param name="bortle">Its class.</param>
    /// <param name="automatic">Whether the class was found automatically.</param>
    /// <param name="current">Whether it is the current location.</param>
    /// <param name="pulledAt">Where an automatic class was looked up.</param>
    /// <returns>The place.</returns>
    private static Place PlaceAt(int? bortle = null, bool automatic = false, bool current = false, Coordinate? pulledAt = null) =>
        new(Guid.NewGuid(), "London", Here, current, bortle, automatic, pulledAt);

    /// <summary>Test: London is class nine.</summary>
    [Fact]
    public async Task LondonIsClassNine() =>
        Assert.Equal(9, await new LightPollutionClient("k", new StubFetcher("11.3390111923218")).BortleAsync(London, default));

    /// <summary>Test: Kielder is class three.</summary>
    [Fact]
    public async Task KielderIsClassThree() =>
        Assert.Equal(3, await new LightPollutionClient("k", new StubFetcher("0.0190951488912106")).BortleAsync(Kielder, default));

    /// <summary>Test: Zero brightness is class one.</summary>
    [Fact]
    public void ZeroBrightnessIsClassOne() => Assert.Equal(1, BortleScale.BortleClass(0));

    /// <summary>Test: Each boundary maps to its class.</summary>
    [Fact]
    public void EachBoundaryMapsToItsClass()
    {
        (double Sqm, int Dark)[] edges = [(21.97, 1), (21.89, 2), (21.69, 3), (20.49, 4), (19.50, 5), (18.94, 6), (18.38, 7), (17.80, 8)];
        foreach (var (sqm, dark) in edges)
        {
            Assert.Equal(dark, BortleScale.BortleClass(Artificial(sqm + 0.001)));
            Assert.Equal(dark + 1, BortleScale.BortleClass(Artificial(sqm - 0.001)));
        }
    }

    /// <summary>Test: Odd inputs are clamped.</summary>
    [Fact]
    public void OddInputsAreClamped()
    {
        Assert.Equal(1, BortleScale.BortleClass(-5));
        Assert.Equal(1, BortleScale.BortleClass(double.NaN));
        Assert.Equal(9, BortleScale.BortleClass(1_000_000));
    }

    /// <summary>Test: A missing key throws without requesting.</summary>
    /// <param name="key">The missing key: null or empty.</param>
    [Theory]
    [InlineData(null)]
    [InlineData("")]
    public async Task MissingKeyThrowsWithoutRequesting(string? key)
    {
        var stub = new StubFetcher("1");
        var error = await Assert.ThrowsAsync<LightPollutionException>(() => new LightPollutionClient(key, stub).BortleAsync(London, default));
        Assert.Equal(LightPollutionFailure.MissingKey, error.Failure);
        Assert.Empty(stub.Calls);
    }

    /// <summary>Test: An HTTP error is reported.</summary>
    [Fact]
    public async Task HttpErrorIsReported()
    {
        var client = new LightPollutionClient("k", new StubFetcher(failure: OpenMeteoException.Http(500)));
        var error = await Assert.ThrowsAsync<LightPollutionException>(() => client.BortleAsync(London, default));
        Assert.Equal(LightPollutionFailure.Http, error.Failure);
        Assert.Equal(500, error.StatusCode);
    }

    /// <summary>Test: A non-numeric body is a decoding error.</summary>
    [Fact]
    public async Task NonNumericBodyIsDecodingError()
    {
        var client = new LightPollutionClient("k", new StubFetcher("Invalid or missing authentication. Please request a key for API use."));
        var error = await Assert.ThrowsAsync<LightPollutionException>(() => client.BortleAsync(London, default));
        Assert.Equal(LightPollutionFailure.Decoding, error.Failure);
    }

    /// <summary>Test: A network failure passes through.</summary>
    [Fact]
    public async Task NetworkFailurePassesThrough() =>
        await Assert.ThrowsAsync<HttpRequestException>(() =>
            new LightPollutionClient("k", new StubFetcher(failure: new HttpRequestException("offline"))).BortleAsync(London, default));

    /// <summary>Test: The request uses the rounded coordinate, longitude first.</summary>
    [Fact]
    public async Task RequestUsesRoundedCoordinateLongitudeFirst()
    {
        var stub = new StubFetcher("1");
        await new LightPollutionClient("secret", stub).BortleAsync(Coordinate.Create(51.5072, -0.1276)!.Value, default);
        var url = Assert.Single(stub.Calls);
        Assert.StartsWith("https://www.lightpollutionmap.info/QueryRaster/?", url);
        Assert.Contains("ql=wa_2015", url);
        Assert.Contains("qt=point", url);
        Assert.Contains("qd=-0.13,51.51", url);
        Assert.Contains("key=secret", url);
    }

    /// <summary>Test: The key is not in any error message.</summary>
    [Fact]
    public void KeyIsNotInAnyErrorMessage()
    {
        LightPollutionException[] errors = [new(LightPollutionFailure.MissingKey), new(LightPollutionFailure.Http, 401), new(LightPollutionFailure.Decoding)];
        foreach (var error in errors) Assert.DoesNotContain("secret", error.Message);
    }

    /// <summary>Test: A place without the new fields decodes.</summary>
    [Fact]
    public void DecodesPlaceWithoutNewFields()
    {
        const string json = """{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Paris","coordinate":{"latitude":48.85,"longitude":2.35},"isCurrentLocation":false,"bortle":6}""";
        var place = JsonSerializer.Deserialize<Place>(json)!;
        Assert.Equal(6, place.Bortle);
        Assert.False(place.BortleIsAutomatic);
        Assert.Null(place.BortlePulledAt);
    }

    /// <summary>Test: The new fields round-trip.</summary>
    [Fact]
    public void RoundTripsNewFields()
    {
        var original = PlaceAt(5, automatic: true, current: true, pulledAt: Here);
        Assert.Equal(original, JsonSerializer.Deserialize<Place>(JsonSerializer.Serialize(original)));
    }

    /// <summary>Test: London to Paris is about 344 km.</summary>
    [Fact]
    public void DistanceLondonToParisIsAbout344Km()
    {
        var paris = Coordinate.Create(48.8566, 2.3522)!.Value;
        Assert.InRange(Here.DistanceKilometres(paris), 342.1, 345.1);
        Assert.Equal(0, Here.DistanceKilometres(Here));
    }

    /// <summary>Test: With the setting off no place needs a lookup.</summary>
    [Fact]
    public void SettingOffNeverNeedsLookup()
    {
        Assert.False(AutoBortlePolicy.NeedsLookup(PlaceAt(), false));
        Assert.False(AutoBortlePolicy.NeedsLookup(PlaceAt(current: true), false));
    }

    /// <summary>Test: A hand-set class never needs a lookup.</summary>
    [Fact]
    public void HandSetClassNeverNeedsLookup()
    {
        Assert.False(AutoBortlePolicy.NeedsLookup(PlaceAt(4), true));
        Assert.False(AutoBortlePolicy.NeedsLookup(PlaceAt(4, current: true), true));
    }

    /// <summary>Test: A place with no class needs a lookup.</summary>
    [Fact]
    public void NewPlaceWithoutClassNeedsLookup() => Assert.True(AutoBortlePolicy.NeedsLookup(PlaceAt(), true));

    /// <summary>Test: A saved place with an automatic class does not.</summary>
    [Fact]
    public void SavedPlaceWithAutomaticClassDoesNot() =>
        Assert.False(AutoBortlePolicy.NeedsLookup(PlaceAt(7, automatic: true, pulledAt: Here), true));

    /// <summary>Test: A current location under ten km from its lookup does not.</summary>
    [Fact]
    public void CurrentLocationUnderTenKmDoesNot()
    {
        var nine = Coordinate.Create(51.5072 + 9.9 / 111.19, -0.1276)!.Value;
        Assert.False(AutoBortlePolicy.NeedsLookup(new Place(Guid.NewGuid(), "Here", nine, true, 7, true, Here), true));
    }

    /// <summary>Test: A current location ten km from its lookup does.</summary>
    [Fact]
    public void CurrentLocationAtTenKmDoes()
    {
        var ten = Coordinate.Create(51.5072 + 10.0 / 111.19, -0.1276)!.Value;
        Assert.True(AutoBortlePolicy.NeedsLookup(new Place(Guid.NewGuid(), "Here", ten, true, 7, true, Here), true));
    }

    /// <summary>Test: A current location with no pull point does.</summary>
    [Fact]
    public void CurrentLocationWithoutPullPointDoes() =>
        Assert.True(AutoBortlePolicy.NeedsLookup(PlaceAt(7, automatic: true, current: true), true));

    /// <summary>Test: Applying never replaces a hand-set class.</summary>
    [Fact]
    public void ApplyingNeverReplacesHandSetClass()
    {
        var result = AutoBortlePolicy.Applying(9, Here, PlaceAt(3));
        Assert.Equal(3, result.Bortle);
        Assert.False(result.BortleIsAutomatic);
    }

    /// <summary>Test: Applying sets the automatic class and pull point.</summary>
    [Fact]
    public void ApplyingSetsAutomaticClassAndPullPoint()
    {
        var result = AutoBortlePolicy.Applying(8, Here, PlaceAt());
        Assert.Equal(8, result.Bortle);
        Assert.True(result.BortleIsAutomatic);
        Assert.Equal(Here, result.BortlePulledAt);
    }

    /// <summary>Test: Applying null clears an automatic class.</summary>
    [Fact]
    public void ApplyingNullClearsAutomaticClass()
    {
        var result = AutoBortlePolicy.Applying(null, Here, PlaceAt(8, automatic: true, pulledAt: Here));
        Assert.Null(result.Bortle);
        Assert.False(result.BortleIsAutomatic);
        Assert.Null(result.BortlePulledAt);
    }
}
