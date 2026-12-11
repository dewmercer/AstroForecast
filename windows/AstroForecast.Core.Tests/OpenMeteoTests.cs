using System.Globalization;
using System.Text;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;

namespace AstroForecast.Core.Tests;

internal static class Fixtures
{
    public static byte[] Read(string name) => File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "Fixtures", name + ".json"));
}

// Ported from ForecastDecodingTests.swift and AirQualityTests.swift, plus exact-URL checks against the Kit.
public class RequestTests
{
    private const string TromsoForecastUrl =
        "https://api.open-meteo.com/v1/forecast?latitude=69.65&longitude=18.95&timezone=auto&forecast_days=8&timeformat=unixtime&wind_speed_unit=ms&hourly=temperature_2m,dew_point_2m,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,visibility,cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,wind_speed_1000hPa,wind_direction_1000hPa,temperature_1000hPa,relative_humidity_1000hPa,geopotential_height_1000hPa,wind_speed_925hPa,wind_direction_925hPa,temperature_925hPa,relative_humidity_925hPa,geopotential_height_925hPa,wind_speed_850hPa,wind_direction_850hPa,temperature_850hPa,relative_humidity_850hPa,geopotential_height_850hPa,wind_speed_700hPa,wind_direction_700hPa,temperature_700hPa,relative_humidity_700hPa,geopotential_height_700hPa,wind_speed_500hPa,wind_direction_500hPa,temperature_500hPa,relative_humidity_500hPa,geopotential_height_500hPa,wind_speed_300hPa,wind_direction_300hPa,temperature_300hPa,relative_humidity_300hPa,geopotential_height_300hPa,wind_speed_250hPa,wind_direction_250hPa,temperature_250hPa,relative_humidity_250hPa,geopotential_height_250hPa,wind_speed_200hPa,wind_direction_200hPa,temperature_200hPa,relative_humidity_200hPa,geopotential_height_200hPa";

    private const string TromsoAirUrl =
        "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=69.65&longitude=18.95&hourly=aerosol_optical_depth&forecast_days=5&timeformat=unixtime&timezone=auto";

    private static readonly Coordinate Tromso = Coordinate.Create(69.65, 18.96)!.Value;

    [Fact]
    public void UrlsMatchTheKitByteForByte()
    {
        Assert.Equal(TromsoForecastUrl, ForecastRequest.Url(Tromso));
        Assert.Equal(TromsoAirUrl, AirQualityRequest.Url(Tromso));
    }

    [Fact]
    public void OtherModelAlsoAsksForBestMatch()
    {
        Assert.Equal(TromsoForecastUrl, ForecastRequest.Url(Tromso, WeatherModel.BestMatch));
        Assert.Equal(TromsoForecastUrl + "&models=gfs_seamless,best_match", ForecastRequest.Url(Tromso, WeatherModel.Gfs));
    }

    [Fact]
    public void ModelIdsMatchTheKit()
    {
        Assert.Equal(
            ["best_match", "ecmwf_ifs025", "gfs_seamless", "icon_seamless", "ukmo_seamless", "meteofrance_seamless", "gem_seamless"],
            WeatherModels.All.Select(m => m.Id()));
        Assert.Equal(WeatherModel.Icon, WeatherModels.FromId("icon_seamless"));
        Assert.Equal(WeatherModel.BestMatch, WeatherModels.FromId(null));
        Assert.Equal(WeatherModel.BestMatch, WeatherModels.FromId("sundial"));
    }

    /// The chosen model's values win, its nulls come from best match (as OpenMeteoDecoder.swift).
    [Fact]
    public void ChosenModelValuesWinAndBestMatchFillsGaps()
    {
        static string Column(string name, string gfs, string best) => $"\"{name}_gfs_seamless\":[{gfs}],\"{name}_best_match\":[{best}]";
        var json = "{\"timezone\":\"Europe/London\",\"hourly\":{\"time\":[1800000000,1800003600],"
            + string.Join(",",
                Column("temperature_2m", "5,null", "4,3"), Column("dew_point_2m", "1,null", "0,0"),
                Column("cloud_cover", "20,null", "90,80"), Column("visibility", "null,null", "24000,30000"),
                Column("wind_speed_250hPa", "40,null", "30,31"), Column("wind_direction_250hPa", "270,null", "260,261"),
                Column("temperature_250hPa", "-50,null", "-51,-52"), Column("relative_humidity_250hPa", "null,null", "40,41"),
                Column("geopotential_height_250hPa", "10400,null", "10390,10391"))
            + "}}";
        var forecast = OpenMeteoDecoder.Forecast(System.Text.Encoding.UTF8.GetBytes(json), WeatherModel.Gfs);
        Assert.Equal(2, forecast.Hours.Count);
        Assert.Equal(5, forecast.Hours[0].Temperature);
        Assert.Equal(20, forecast.Hours[0].CloudCover);
        Assert.Equal(24000, forecast.Hours[0].Visibility);
        Assert.Equal(40, forecast.Hours[0].Levels[PressureLevel.HPa250].WindSpeed);
        Assert.Equal(40, forecast.Hours[0].Levels[PressureLevel.HPa250].RelativeHumidity);
        Assert.Equal(3, forecast.Hours[1].Temperature);
    }

    [Fact]
    public void CoordinatesRoundedToTheForecastGrid()
    {
        var c = Coordinate.Create(51.507412, -0.127758)!.Value;
        Assert.Contains("latitude=51.50&longitude=-0.15", ForecastRequest.Url(c));
        Assert.Contains("latitude=51.50&longitude=-0.15", AirQualityRequest.Url(c));
        Assert.Equal(Coordinate.Create(-33.85, 151.25), Coordinate.Create(-33.874, 151.226)!.Value.ForecastGrid);
        Assert.False(double.IsNegative(Coordinate.Create(51.48, -0.001)!.Value.ForecastGrid.Longitude));
    }

    /// The cache is keyed on the same grid: places a couple of km apart, and either side of 0°, share a file.
    [Fact]
    public void CacheKeyedOnTheForecastGrid()
    {
        var dir = Path.Combine(Path.GetTempPath(), "AFGrid-" + Guid.NewGuid());
        var cache = new ForecastCache(dir);
        var bundle = new ForecastBundle(new WeatherForecast(NodaTime.DateTimeZone.Utc, []), new Dictionary<double, double>(), 1_800_000_000);
        cache.Save(bundle, Coordinate.Create(51.5072, -0.1276)!.Value);
        Assert.NotNull(cache.Load(Coordinate.Create(51.49, -0.14)!.Value));
        cache.Save(bundle, Coordinate.Create(51.4779, 0.001)!.Value);
        Assert.NotNull(cache.Load(Coordinate.Create(51.4779, -0.001)!.Value));
        Assert.Equal(2, Directory.GetFiles(dir).Length);
    }

    [Fact]
    public void TinyCoordinatesAvoidScientificNotationAndNegativeZero()
    {
        var c = Coordinate.Create(0.00001, -0.00001)!.Value;
        var url = ForecastRequest.Url(c);
        Assert.Contains("latitude=0.00&longitude=0.00&", url);
        Assert.DoesNotContain("e-", url.ToLowerInvariant());
    }

    /// Review Focus 4: a comma-decimal culture never leaks into requests or the cache.
    [Fact]
    public void Requests_UseInvariantCulture_UnderFrFR()
    {
        var saved = CultureInfo.CurrentCulture;
        CultureInfo.CurrentCulture = new CultureInfo("fr-FR");
        try
        {
            Assert.Equal(TromsoForecastUrl, ForecastRequest.Url(Tromso));
            var dir = Path.Combine(Path.GetTempPath(), "AFCache-" + Guid.NewGuid());
            var cache = new ForecastCache(dir);
            var bundle = new ForecastBundle(OpenMeteoDecoder.Forecast(Fixtures.Read("forecast-nulls")),
                new Dictionary<double, double> { [3600] = 0.25 }, 1.5);
            cache.Save(bundle, Tromso);
            var file = Directory.GetFiles(dir).Single();
            Assert.EndsWith("forecast_69.65_18.95.json", file);
            Assert.Contains("0.25", File.ReadAllText(file));
            Assert.Equal(bundle, cache.Load(Tromso));
        }
        finally
        {
            CultureInfo.CurrentCulture = saved;
        }
    }

    [Fact]
    public void DecodesLondonFixture()
    {
        var forecast = OpenMeteoDecoder.Forecast(Fixtures.Read("forecast-london"));
        Assert.Equal("Europe/London", forecast.TimeZone.Id);
        Assert.True(forecast.Hours.Count >= 180);
        Assert.Equal(8, forecast.Hours[0].Levels.Count);
        for (var i = 1; i < forecast.Hours.Count; i++) Assert.True(forecast.Hours[i - 1].Time < forecast.Hours[i].Time);
    }

    [Fact]
    public void DropsHoursWithNullCoreValues() =>
        Assert.Equal(2, OpenMeteoDecoder.Forecast(Fixtures.Read("forecast-nulls")).Hours.Count);

    [Fact]
    public void OmitsLevelWithNulls()
    {
        var last = OpenMeteoDecoder.Forecast(Fixtures.Read("forecast-nulls")).Hours[^1];
        Assert.False(last.Levels.ContainsKey(PressureLevel.HPa250));
        Assert.True(last.Levels.ContainsKey(PressureLevel.HPa200));
    }

    [Fact]
    public void UnknownTimeZoneFails() =>
        Assert.Throws<OpenMeteoException>(() => OpenMeteoDecoder.Forecast(
            Encoding.UTF8.GetBytes("""{"timezone":"Mars/Olympus","hourly":{"time":[]}}""")));

    [Fact]
    public void AirQualityUrlHasRequiredParameters()
    {
        var url = AirQualityRequest.Url(Coordinate.Create(51.51, -0.13)!.Value);
        Assert.StartsWith("https://air-quality-api.open-meteo.com/", url);
        Assert.Contains("hourly=aerosol_optical_depth", url);
    }

    [Fact]
    public void DecodesAod()
    {
        var aod = AirQualityDecoder.AerosolOpticalDepth(Fixtures.Read("air-quality-london"));
        Assert.NotEmpty(aod);
        Assert.All(aod.Values, v => Assert.True(v >= 0));
    }

    [Fact]
    public void AodSkipsNulls()
    {
        var aod = AirQualityDecoder.AerosolOpticalDepth(Encoding.UTF8.GetBytes(
            """{"hourly":{"time":[0,3600,7200],"aerosol_optical_depth":[0.1,null,0.3]}}"""));
        Assert.Equal(2, aod.Count);
        Assert.False(aod.ContainsKey(3600));
    }
}

// Ported from GeocodingTests.swift.
public class GeocodingTests
{
    [Fact]
    public void GeocodingParisFrench()
    {
        var first = GeocodingDecoder.Results(Fixtures.Read("geocoding-paris-fr"))[0];
        Assert.Equal("France", first.Country);
        Assert.Contains("Paris", first.DisplayName);
    }

    [Fact]
    public void GeocodingEmptyIsEmptyArray() => Assert.Empty(GeocodingDecoder.Results(Fixtures.Read("geocoding-empty")));

    [Fact]
    public void GeocodingUrlEncodesQuery()
    {
        var url = GeocodingRequest.Url("São Paulo", "pt");
        Assert.Equal("https://geocoding-api.open-meteo.com/v1/search?name=S%C3%A3o%20Paulo&count=10&language=pt&format=json", url);
    }

    [Fact]
    public void GeocodingUrlEscapesQuerySeparators() =>
        Assert.Contains("name=A%26B%3DC", GeocodingRequest.Url("A&B=C", "en"));

    [Fact]
    public void DisplayNameSkipsNulls() =>
        Assert.Equal("X, Y", new GeocodingResult(1, "X", null, "Y", Coordinate.Create(0, 0)!.Value).DisplayName);

    [Fact]
    public void SkipsResultsWithBadCoordinates()
    {
        var results = GeocodingDecoder.Results(Encoding.UTF8.GetBytes(
            """{"results":[{"id":1,"name":"A"},{"id":2,"name":"B","latitude":95,"longitude":0},{"id":3,"name":"C","latitude":1,"longitude":2}]}"""));
        Assert.Equal(new[] { 3 }, results.Select(r => r.Id));
    }
}

// Ported from OpenMeteoClientTests.swift.
public class OpenMeteoClientTests
{
    /// Three models' cloud cover for two hours: 10/30/70 (spread 60), then 50/50/null (0).
    private const string Spread = """
        {"timezone":"Europe/London","hourly":{"time":[1765497600,1765501200],
         "cloud_cover_ecmwf_ifs025":[10,50],"cloud_cover_gfs_seamless":[30,50],"cloud_cover_icon_seamless":[70,null]}}
        """;

    [Fact]
    public async Task CloudSpreadIsFetchedAndCached()
    {
        var h = new Harness();
        var result = await h.Client.ForecastAsync(h.London, false, CancellationToken.None);
        var url = h.Fetcher.Calls.Single(c => c.Contains("hourly=cloud_cover&"));
        Assert.Contains("models=ecmwf_ifs025,gfs_seamless,icon_seamless", url);
        Assert.Equal(new Dictionary<double, double> { [1765497600] = 60, [1765501200] = 0 }, result.Bundle.Spread);
        Assert.Equal(result.Bundle.Spread, h.Cache.Load(h.London)!.Spread);
    }

    private sealed class StubFetcher : IHttpFetcher
    {
        private readonly object _lock = new();
        private readonly List<string> _calls = new();
        public Exception? FailAll;
        public bool FailAirQuality;
        public bool GarbageForecast;

        public IReadOnlyList<string> Calls { get { lock (_lock) return _calls.ToList(); } }

        public async Task<byte[]> GetAsync(string url, CancellationToken cancellationToken)
        {
            lock (_lock) _calls.Add(url);
            if (FailAll is not null) throw FailAll;
            var one = await Answer(url);
            // Several places in one request: Open-Meteo answers with an array, one element per place.
            var places = url.Contains("latitude=") ? url.Split("latitude=")[1].Split('&')[0].Split(',').Length : 1;
            if (places == 1) return one;
            var element = Encoding.UTF8.GetString(one);
            return Encoding.UTF8.GetBytes("[" + string.Join(",", Enumerable.Repeat(element, places)) + "]");
        }

        private Task<byte[]> Answer(string url)
        {
            var host = new Uri(url).Host;
            if (url.Contains("hourly=cloud_cover&")) return Task.FromResult(Encoding.UTF8.GetBytes(Spread));
            return host switch
            {
                "api.open-meteo.com" => Task.FromResult(GarbageForecast ? "not json"u8.ToArray() : Fixtures.Read("forecast-london")),
                "air-quality-api.open-meteo.com" => FailAirQuality
                    ? Task.FromException<byte[]>(OpenMeteoException.Http(500))
                    : Task.FromResult(Fixtures.Read("air-quality-london")),
                "geocoding-api.open-meteo.com" => Task.FromResult(Fixtures.Read("geocoding-paris-fr")),
                _ => Task.FromException<byte[]>(new HttpRequestException("bad url")),
            };
        }
    }

    private sealed class Harness
    {
        public readonly StubFetcher Fetcher = new();
        public double Now = 1_800_000_000;
        public readonly ForecastCache Cache = new(Path.Combine(Path.GetTempPath(), "AFCache-" + Guid.NewGuid()));
        public readonly OpenMeteoClient Client;
        public readonly Coordinate London = Coordinate.Create(51.5074, -0.1278)!.Value;

        public Harness() => Client = new OpenMeteoClient(Fetcher, Cache, () => Now);
        public void Advance(double minutes) => Now += minutes * 60;
        public Task<ForecastResult> Forecast(bool force = false) => Client.ForecastAsync(London, force, CancellationToken.None);
    }

    /// Port of prefetchFetchesSeveralPlacesInOneRequest: one request per endpoint for the places not fresh.
    [Fact]
    public async Task PrefetchFetchesSeveralPlacesInOneRequest()
    {
        var h = new Harness();
        await h.Forecast();
        var paris = Coordinate.Create(48.8566, 2.3522)!.Value;
        var oxford = Coordinate.Create(51.752, -1.2577)!.Value;
        await h.Client.PrefetchAsync([h.London, paris, oxford, Coordinate.Create(51.76, -1.26)!.Value], WeatherModel.BestMatch,
            CancellationToken.None);
        Assert.Equal(6, h.Fetcher.Calls.Count);
        Assert.All(h.Fetcher.Calls.Skip(3), c => Assert.Contains("latitude=48.85,51.75&longitude=2.35,-1.25", c));
        Assert.NotNull(h.Cache.Load(paris));
        Assert.NotNull(h.Cache.Load(oxford));
        await h.Client.ForecastAsync(paris, false, CancellationToken.None);
        await h.Client.PrefetchAsync([paris, oxford], WeatherModel.BestMatch, CancellationToken.None);
        Assert.Equal(6, h.Fetcher.Calls.Count);
    }

    [Fact]
    public async Task PrefetchOfOnePlaceAndFailures()
    {
        var h = new Harness();
        await h.Client.PrefetchAsync([h.London], WeatherModel.BestMatch, CancellationToken.None);
        Assert.Equal(3, h.Fetcher.Calls.Count);
        Assert.NotNull(h.Cache.Load(h.London));
        h.Fetcher.FailAll = new HttpRequestException("offline");
        var paris = Coordinate.Create(48.8566, 2.3522)!.Value;
        await h.Client.PrefetchAsync([paris, Coordinate.Create(40.4168, -3.7038)!.Value], WeatherModel.BestMatch, CancellationToken.None);
        Assert.Null(h.Cache.Load(paris));
    }

    [Fact]
    public async Task ModelsAreFetchedAndCachedSeparately()
    {
        var h = new Harness();
        await h.Client.ForecastAsync(h.London, WeatherModel.BestMatch, false, CancellationToken.None);
        Assert.Equal(3, h.Fetcher.Calls.Count);
        var gfs = await h.Client.ForecastAsync(h.London, WeatherModel.Gfs, false, CancellationToken.None);
        Assert.Equal(6, h.Fetcher.Calls.Count);
        Assert.Contains("models=gfs_seamless", h.Fetcher.Calls.Last(c => c.Contains("api.open-meteo.com/v1/forecast") && !c.Contains("hourly=cloud_cover&")));
        Assert.Equal(gfs.Bundle, h.Cache.Load(h.London, WeatherModel.Gfs));
        await h.Client.ForecastAsync(h.London, WeatherModel.BestMatch, false, CancellationToken.None);
        Assert.Equal(6, h.Fetcher.Calls.Count);
        Assert.NotNull(h.Cache.Load(h.London));
    }

    [Fact]
    public async Task FirstFetchPopulatesCache()
    {
        var h = new Harness();
        var result = await h.Forecast();
        Assert.Equal(3, h.Fetcher.Calls.Count);
        Assert.False(result.ServedFromCacheAfterError);
        Assert.NotEmpty(result.Bundle.Aerosol);
        Assert.Equal(result.Bundle, h.Cache.Load(h.London));
    }

    [Fact]
    public async Task FreshCacheSkipsNetwork()
    {
        var h = new Harness();
        await h.Forecast();
        h.Advance(30);
        var result = await h.Forecast();
        Assert.Equal(3, h.Fetcher.Calls.Count);
        Assert.False(result.ServedFromCacheAfterError);
    }

    [Fact]
    public async Task StaleCacheRefetches()
    {
        var h = new Harness();
        var first = await h.Forecast();
        h.Advance(61);
        var second = await h.Forecast();
        Assert.Equal(6, h.Fetcher.Calls.Count);
        Assert.True(second.Bundle.FetchedAt > first.Bundle.FetchedAt);
    }

    [Fact]
    public async Task ForceRefreshThrottled()
    {
        var h = new Harness();
        await h.Forecast();
        h.Advance(5);
        await h.Forecast(force: true);
        Assert.Equal(3, h.Fetcher.Calls.Count);
        h.Advance(6);
        await h.Forecast(force: true);
        Assert.Equal(6, h.Fetcher.Calls.Count);
    }

    [Fact]
    public async Task AirQualityFailureIsNonFatal()
    {
        var h = new Harness();
        h.Fetcher.FailAirQuality = true;
        var result = await h.Forecast();
        Assert.Empty(result.Bundle.Aerosol);
        Assert.False(result.ServedFromCacheAfterError);
    }

    /// Review Focus 2: offline with a cache serves the cache, flagged.
    [Fact]
    public async Task Client_ReturnsCacheWhenOffline()
    {
        var h = new Harness();
        var first = await h.Forecast();
        h.Advance(120);
        h.Fetcher.FailAll = new HttpRequestException("offline");
        var result = await h.Forecast();
        Assert.True(result.ServedFromCacheAfterError);
        Assert.Equal(first.Bundle, result.Bundle);
    }

    [Fact]
    public async Task OfflineWithoutCacheThrows()
    {
        var h = new Harness();
        h.Fetcher.FailAll = new HttpRequestException("offline");
        var error = await Assert.ThrowsAsync<OpenMeteoException>(() => h.Forecast());
        Assert.Equal(OpenMeteoFailure.OfflineNoCache, error.Failure);
    }

    [Fact]
    public async Task HttpErrorWithoutCacheThrowsHttp()
    {
        var h = new Harness();
        h.Fetcher.FailAll = OpenMeteoException.Http(503);
        var error = await Assert.ThrowsAsync<OpenMeteoException>(() => h.Forecast());
        Assert.Equal(OpenMeteoFailure.Http, error.Failure);
        Assert.Equal(503, error.StatusCode);
    }

    [Fact]
    public async Task DecodingFailureWithoutCacheThrowsDecoding()
    {
        var h = new Harness();
        h.Fetcher.GarbageForecast = true;
        var error = await Assert.ThrowsAsync<OpenMeteoException>(() => h.Forecast());
        Assert.Equal(OpenMeteoFailure.Decoding, error.Failure);
    }

    [Fact]
    public async Task DecodingFailureWithCacheServesCache()
    {
        var h = new Harness();
        await h.Forecast();
        h.Advance(120);
        h.Fetcher.GarbageForecast = true;
        Assert.True((await h.Forecast()).ServedFromCacheAfterError);
    }

    [Fact]
    public async Task CacheKeyedOnTwoPlaceRounding()
    {
        var h = new Harness();
        await h.Forecast();
        Assert.NotNull(h.Cache.Load(Coordinate.Create(51.5051, -0.1260)!.Value));
        Assert.Null(h.Cache.Load(Coordinate.Create(48.85, 2.35)!.Value));
    }

    [Fact]
    public async Task SearchReturnsResultsAndHitsGeocodingHost()
    {
        var h = new Harness();
        var results = await h.Client.SearchAsync("Paris", "fr", CancellationToken.None);
        Assert.NotEmpty(results);
        Assert.Equal("geocoding-api.open-meteo.com", new Uri(h.Fetcher.Calls[0]).Host);
    }

    [Fact]
    public async Task SearchPropagatesErrors()
    {
        var h = new Harness();
        h.Fetcher.FailAll = OpenMeteoException.Http(503);
        var error = await Assert.ThrowsAsync<OpenMeteoException>(() => h.Client.SearchAsync("Paris", "fr", CancellationToken.None));
        Assert.Equal(503, error.StatusCode);
    }
}
