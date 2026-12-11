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
