// windows/AstroForecast.Core/LightPollution/LightPollutionClient.cs
//
// Purpose:
//   Looks up a place's Bortle class from lightpollutionmap.info's raster query (the World Atlas 2015 artificial
//   sky brightness at a point). Port of LightPollution/LightPollutionClient.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using System.Text;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;

namespace AstroForecast.Core.LightPollution;

/// <summary>The kinds of lookup failure: no key, a non-2xx status, or a body that wasn't a number.</summary>
public enum LightPollutionFailure
{
    /// <summary>The build has no API key.</summary>
    MissingKey,
    /// <summary>The server answered with a non-2xx status.</summary>
    Http,
    /// <summary>The body wasn't a number (a rejected key answers with text).</summary>
    Decoding,
}

/// <summary>Why a lookup failed. The message never contains the API key.</summary>
public sealed class LightPollutionException : Exception
{
    /// <summary>What kind of failure it is.</summary>
    public LightPollutionFailure Failure { get; }
    /// <summary>The HTTP status, for an HTTP failure; null otherwise.</summary>
    public int? StatusCode { get; }

    /// <summary>Creates a failure.</summary>
    /// <param name="failure">What kind of failure it is.</param>
    /// <param name="statusCode">The HTTP status, for an HTTP failure.</param>
    public LightPollutionException(LightPollutionFailure failure, int? statusCode = null)
        : base(statusCode is { } s ? $"{failure} {s}" : failure.ToString())
    {
        Failure = failure;
        StatusCode = statusCode;
    }
}

/// <summary>Looks up Bortle classes.</summary>
/// <param name="apiKey">
/// The lightpollutionmap.info key, or null or empty when the build has none (lookups then fail with
/// <c>MissingKey</c> without any request).
/// </param>
/// <param name="fetcher">How URLs are fetched.</param>
public sealed class LightPollutionClient(string? apiKey, IHttpFetcher fetcher)
{
    /// <summary>The Bortle class at a coordinate, rounded to two decimals (about 1 km) for the request.</summary>
    /// <param name="coordinate">Where to look up.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The class, 1 (darkest) to 9.</returns>
    /// <exception cref="LightPollutionException">No key, an HTTP failure, or a body that isn't a number.</exception>
    /// <exception cref="HttpRequestException">The network request failed.</exception>
    public async Task<int> BortleAsync(Coordinate coordinate, CancellationToken cancellationToken)
    {
        if (string.IsNullOrEmpty(apiKey)) throw new LightPollutionException(LightPollutionFailure.MissingKey);
        var point = coordinate.Rounded(2);
        var qd = string.Create(CultureInfo.InvariantCulture, $"{point.Longitude},{point.Latitude}");
        var url = $"https://www.lightpollutionmap.info/QueryRaster/?ql=wa_2015&qt=point&qd={qd}&key={Uri.EscapeDataString(apiKey)}";
        byte[] body;
        try
        {
            body = await fetcher.GetAsync(url, cancellationToken).ConfigureAwait(false);
        }
        catch (OpenMeteoException e) when (e.Failure == OpenMeteoFailure.Http)
        {
            throw new LightPollutionException(LightPollutionFailure.Http, e.StatusCode);
        }
        if (!double.TryParse(Encoding.UTF8.GetString(body).Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out var brightness)
            || !double.IsFinite(brightness))
            throw new LightPollutionException(LightPollutionFailure.Decoding);
        return BortleScale.BortleClass(brightness);
    }
}
