// windows/AstroForecast.Core/OpenMeteo/OpenMeteoClient.cs
//
// Purpose:
//   Fetches forecasts through the cache, with fallbacks when offline, and searches for places.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Net.Http.Headers;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.OpenMeteo;

/// <summary>Fetches a URL's body; throws <c>OpenMeteoException.Http</c> on a non-2xx status.</summary>
public interface IHttpFetcher
{
    /// <summary>Fetches a URL's body.</summary>
    /// <param name="url">The URL.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The response body.</returns>
    Task<byte[]> GetAsync(string url, CancellationToken cancellationToken);
}

/// <summary>Fetches with an HttpClient (30-second timeout) and the app's user agent.</summary>
public sealed class HttpClientFetcher : IHttpFetcher
{
    /// <summary>The client used for every request.</summary>
    private readonly HttpClient _client;

    /// <summary>Creates a fetcher.</summary>
    /// <param name="client">A client to use; a new one by default.</param>
    public HttpClientFetcher(HttpClient? client = null)
    {
        _client = client ?? new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
        if (_client.DefaultRequestHeaders.UserAgent.Count == 0)
            _client.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("AstroForecast-Windows", "1.0"));
    }

    /// <summary>Fetches a URL's body.</summary>
    /// <param name="url">The URL.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The response body.</returns>
    /// <exception cref="OpenMeteoException">The server answered with a non-2xx status.</exception>
    /// <exception cref="HttpRequestException">The network request failed.</exception>
    /// <exception cref="TaskCanceledException">The request timed out or was cancelled.</exception>
    public async Task<byte[]> GetAsync(string url, CancellationToken cancellationToken)
    {
        using var response = await _client.GetAsync(url, cancellationToken).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw OpenMeteoException.Http((int)response.StatusCode);
        return await response.Content.ReadAsByteArrayAsync(cancellationToken).ConfigureAwait(false);
    }
}

/// <summary>
/// Port of OpenMeteo/OpenMeteoClient.swift: a fresh cache is served without fetching; on failure a cached bundle is
/// served flagged <c>ServedFromCacheAfterError</c>; air quality failing is never fatal.
/// </summary>
/// <param name="fetcher">How URLs are fetched.</param>
/// <param name="cache">Where bundles are cached.</param>
/// <param name="now">The current time (replaceable in tests).</param>
public sealed class OpenMeteoClient(IHttpFetcher fetcher, ForecastCache cache, Func<double>? now = null)
{
    /// <summary>Cache younger than this, in seconds, is served without fetching.</summary>
    public const double FreshnessInterval = 3600;
    /// <summary>Cache younger than this, in seconds, is served even when a manual refresh is requested.</summary>
    public const double ManualRefreshInterval = 600;

    /// <summary>The current time (replaceable in tests).</summary>
    private readonly Func<double> _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);

    /// <summary>The best-match forecast; see the overload with a model.</summary>
    /// <param name="coordinate">The place.</param>
    /// <param name="forceRefresh">True for a manual refresh.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The forecast, and whether it is a cached fallback after a failed fetch.</returns>
    /// <exception cref="OpenMeteoException">
    /// The fetch failed with nothing cached: an HTTP or decoding failure, or <c>OfflineNoCache</c> for any other error.
    /// </exception>
    /// <exception cref="OperationCanceledException">The request was cancelled.</exception>
    public Task<ForecastResult> ForecastAsync(Coordinate coordinate, bool forceRefresh, CancellationToken cancellationToken) =>
        ForecastAsync(coordinate, WeatherModel.BestMatch, forceRefresh, cancellationToken);

    /// <summary>The forecast from <c>model</c> (best match filling its gaps), cached per model.</summary>
    /// <param name="coordinate">The place.</param>
    /// <param name="model">The weather model.</param>
    /// <param name="forceRefresh">True for a manual refresh.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The forecast, and whether it is a cached fallback after a failed fetch.</returns>
    /// <exception cref="OpenMeteoException">
    /// The fetch failed with nothing cached: an HTTP or decoding failure, or <c>OfflineNoCache</c> for any other error.
    /// </exception>
    /// <exception cref="OperationCanceledException">The request was cancelled.</exception>
    public async Task<ForecastResult> ForecastAsync(
        Coordinate coordinate, WeatherModel model, bool forceRefresh, CancellationToken cancellationToken)
    {
        var cached = cache.Load(coordinate, model);
        if (cached is not null)
        {
            var age = _now() - cached.FetchedAt;
            var limit = forceRefresh ? ManualRefreshInterval : FreshnessInterval;
            if (age >= 0 && age < limit) return new ForecastResult(cached, false);
        }

        var weatherTask = fetcher.GetAsync(ForecastRequest.Url(coordinate, model), cancellationToken);
        var aerosolTask = fetcher.GetAsync(AirQualityRequest.Url(coordinate), cancellationToken);
        var spreadTask = fetcher.GetAsync(ModelSpread.Url(coordinate), cancellationToken);

        WeatherForecast weather;
        try
        {
            weather = OpenMeteoDecoder.Forecast(await weatherTask.ConfigureAwait(false), model);
        }
        catch (Exception error) when (!cancellationToken.IsCancellationRequested)
        {
            await Observe(aerosolTask).ConfigureAwait(false);
            await Observe(spreadTask).ConfigureAwait(false);
            if (cached is not null) return new ForecastResult(cached, true);
            throw error is OpenMeteoException { Failure: OpenMeteoFailure.Http or OpenMeteoFailure.Decoding } known
                ? known
                : new OpenMeteoException(OpenMeteoFailure.OfflineNoCache, inner: error);
        }

        IReadOnlyDictionary<double, double> aerosol;
        try
        {
            aerosol = AirQualityDecoder.AerosolOpticalDepth(await aerosolTask.ConfigureAwait(false));
        }
        catch (Exception) when (!cancellationToken.IsCancellationRequested)
        {
            aerosol = new Dictionary<double, double>();
        }

        IReadOnlyDictionary<double, double> spread;
        try
        {
            spread = ModelSpreadDecoder.CloudSpread(await spreadTask.ConfigureAwait(false));
        }
        catch (Exception) when (!cancellationToken.IsCancellationRequested)
        {
            spread = new Dictionary<double, double>();
        }

        var bundle = new ForecastBundle(weather, aerosol, _now(), spread);
        try
        {
            cache.Save(bundle, coordinate, model);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // A cache that cannot be written only costs a refetch next time.
        }
        return new ForecastResult(bundle, false);
    }

    /// <summary>How many places one combined request asks for at most.</summary>
    public const int PrefetchBatch = 10;

    /// <summary>
    /// Port of OpenMeteoClient.prefetch: warms the cache for these places, skipping fresh ones and fetching the rest in
    /// one request per endpoint. Best effort: a failure leaves the caches as they were.
    /// </summary>
    /// <param name="coordinates">The places (sent on the 0.05° forecast grid).</param>
    /// <param name="model">The weather model.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    public async Task PrefetchAsync(IReadOnlyList<Coordinate> coordinates, WeatherModel model, CancellationToken cancellationToken)
    {
        var seen = new HashSet<Coordinate>();
        var stale = coordinates.Where(c =>
        {
            if (!seen.Add(c.ForecastGrid)) return false;
            if (cache.Load(c, model) is not { } cached) return true;
            var age = _now() - cached.FetchedAt;
            return !(age >= 0 && age < FreshnessInterval);
        }).ToList();
        if (stale.Count == 1)
        {
            try { await ForecastAsync(stale[0], model, false, cancellationToken).ConfigureAwait(false); }
            catch (Exception) when (!cancellationToken.IsCancellationRequested) { }
            return;
        }
        foreach (var batch in stale.Chunk(PrefetchBatch))
            await FetchTogether(batch, model, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Fetches several places in one request per endpoint and caches each place's bundle. Best effort: a place whose
    /// weather fails to decode is skipped, and missing aerosols or spread leave those parts empty.
    /// </summary>
    /// <param name="coordinates">The places (at most <c>prefetchBatch</c>).</param>
    /// <param name="model">The weather model.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    private async Task FetchTogether(IReadOnlyList<Coordinate> coordinates, WeatherModel model, CancellationToken cancellationToken)
    {
        var weatherTask = Parts(ForecastRequest.Url(coordinates, model), coordinates.Count, cancellationToken);
        var aerosolTask = Parts(AirQualityRequest.Url(coordinates), coordinates.Count, cancellationToken);
        var spreadTask = Parts(ModelSpread.Url(coordinates), coordinates.Count, cancellationToken);
        var (weather, aerosol, spread) = (await weatherTask.ConfigureAwait(false), await aerosolTask.ConfigureAwait(false),
            await spreadTask.ConfigureAwait(false));
        if (weather is null) return;
        var fetchedAt = _now();
        for (var i = 0; i < coordinates.Count; i++)
        {
            try
            {
                var forecast = OpenMeteoDecoder.Forecast(weather[i], model);
                IReadOnlyDictionary<double, double> aod = new Dictionary<double, double>(), cloud = new Dictionary<double, double>();
                try { if (aerosol is not null) aod = AirQualityDecoder.AerosolOpticalDepth(aerosol[i]); } catch (Exception) { }
                try { if (spread is not null) cloud = ModelSpreadDecoder.CloudSpread(spread[i]); } catch (Exception) { }
                cache.Save(new ForecastBundle(forecast, aod, fetchedAt, cloud), coordinates[i], model);
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                // That place refetches when it is shown.
            }
        }
    }

    /// <summary>
    /// A combined response's places, each as the bytes of a single-place response; null on any failure.
    /// </summary>
    /// <param name="url">The combined request's URL.</param>
    /// <param name="count">The number of places requested.</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>One single-place response body per place, or null on any failure.</returns>
    private async Task<byte[][]?> Parts(string url, int count, CancellationToken cancellationToken)
    {
        try
        {
            var data = await fetcher.GetAsync(url, cancellationToken).ConfigureAwait(false);
            using var document = System.Text.Json.JsonDocument.Parse(data);
            if (document.RootElement.ValueKind != System.Text.Json.JsonValueKind.Array
                || document.RootElement.GetArrayLength() != count) return null;
            return document.RootElement.EnumerateArray()
                .Select(e => System.Text.Encoding.UTF8.GetBytes(e.GetRawText())).ToArray();
        }
        catch (Exception) when (!cancellationToken.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>Searches places by name.</summary>
    /// <param name="query">The name typed by the user.</param>
    /// <param name="languageCode">The language for result names, e.g. "en".</param>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The places found, in Open-Meteo's order.</returns>
    /// <exception cref="OpenMeteoException">The server returned an error, or the response could not be decoded.</exception>
    /// <exception cref="HttpRequestException">The network request failed.</exception>
    public async Task<IReadOnlyList<GeocodingResult>> SearchAsync(string query, string languageCode, CancellationToken cancellationToken)
    {
        var data = await fetcher.GetAsync(GeocodingRequest.Url(query, languageCode), cancellationToken).ConfigureAwait(false);
        return GeocodingDecoder.Results(data);
    }

    /// <summary>Awaits a task only so its failure is observed, never rethrown.</summary>
    /// <param name="task">The background task.</param>
    private static async Task Observe(Task task)
    {
        try { await task.ConfigureAwait(false); }
        catch (Exception) { /* the weather failure decides the result */ }
    }
}
