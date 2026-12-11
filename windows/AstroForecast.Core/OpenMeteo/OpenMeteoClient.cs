using System.Net.Http.Headers;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.OpenMeteo;

/// Fetches a URL's body; throws `OpenMeteoException.Http` on a non-2xx status.
public interface IHttpFetcher
{
    Task<byte[]> GetAsync(string url, CancellationToken cancellationToken);
}

public sealed class HttpClientFetcher : IHttpFetcher
{
    private readonly HttpClient _client;

    public HttpClientFetcher(HttpClient? client = null)
    {
        _client = client ?? new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
        if (_client.DefaultRequestHeaders.UserAgent.Count == 0)
            _client.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("AstroForecast-Windows", "1.0"));
    }

    public async Task<byte[]> GetAsync(string url, CancellationToken cancellationToken)
    {
        using var response = await _client.GetAsync(url, cancellationToken).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw OpenMeteoException.Http((int)response.StatusCode);
        return await response.Content.ReadAsByteArrayAsync(cancellationToken).ConfigureAwait(false);
    }
}

/// Port of OpenMeteo/OpenMeteoClient.swift: a fresh cache is served without fetching; on failure a cached bundle
/// is served flagged `ServedFromCacheAfterError`; air quality failing is never fatal.
public sealed class OpenMeteoClient(IHttpFetcher fetcher, ForecastCache cache, Func<double>? now = null)
{
    /// Cache younger than this is served without fetching.
    public const double FreshnessInterval = 3600;
    /// Cache younger than this is served even when a manual refresh is requested.
    public const double ManualRefreshInterval = 600;

    private readonly Func<double> _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);

    public Task<ForecastResult> ForecastAsync(Coordinate coordinate, bool forceRefresh, CancellationToken cancellationToken) =>
        ForecastAsync(coordinate, WeatherModel.BestMatch, forceRefresh, cancellationToken);

    /// The forecast from `model` (best match filling its gaps), cached per model.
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

    /// How many places one combined request asks for at most.
    public const int PrefetchBatch = 10;

    /// Port of OpenMeteoClient.prefetch: warms the cache for these places, skipping fresh ones and fetching the
    /// rest in one request per endpoint. Best effort: a failure leaves the caches as they were.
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

    /// A combined response's places, each as the bytes of a single-place response; null on any failure.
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

    public async Task<IReadOnlyList<GeocodingResult>> SearchAsync(string query, string languageCode, CancellationToken cancellationToken)
    {
        var data = await fetcher.GetAsync(GeocodingRequest.Url(query, languageCode), cancellationToken).ConfigureAwait(false);
        return GeocodingDecoder.Results(data);
    }

    /// Awaits a task only so its failure is observed, never rethrown.
    private static async Task Observe(Task task)
    {
        try { await task.ConfigureAwait(false); }
        catch (Exception) { /* the weather failure decides the result */ }
    }
}
