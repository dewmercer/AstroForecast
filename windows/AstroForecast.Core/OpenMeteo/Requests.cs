using System.Globalization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.OpenMeteo;

// Ports of OpenMeteo/{ForecastRequest,AirQuality,Geocoding}.swift request builders. The forecast and air-quality
// URLs are byte-identical to the Kit's (RequestTests pins them).

public static class ForecastRequest
{
    private static readonly string[] SurfaceVariables =
    [
        "temperature_2m", "dew_point_2m", "relative_humidity_2m",
        "wind_speed_10m", "wind_gusts_10m", "visibility",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
    ];

    internal static readonly string[] LevelPrefixes =
        ["wind_speed", "wind_direction", "temperature", "relative_humidity", "geopotential_height"];

    /// A model other than best match also asks for best match, to fill its gaps (see OpenMeteoDecoder).
    public static string Url(Coordinate coordinate, WeatherModel model = WeatherModel.BestMatch)
    {
        var levelVariables = PressureLevels.All.SelectMany(level => LevelPrefixes.Select(prefix => $"{prefix}_{(int)level}hPa"));
        var url = "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.Items(coordinate)
            + "&timezone=auto&forecast_days=8&timeformat=unixtime&wind_speed_unit=ms&hourly="
            + string.Join(",", SurfaceVariables.Concat(levelVariables));
        return model == WeatherModel.BestMatch ? url : url + $"&models={model.Id()},{WeatherModel.BestMatch.Id()}";
    }
}

public static class AirQualityRequest
{
    public static string Url(Coordinate coordinate) =>
        "https://air-quality-api.open-meteo.com/v1/air-quality?" + CoordinateQuery.Items(coordinate)
        + "&hourly=aerosol_optical_depth&forecast_days=5&timeformat=unixtime&timezone=auto";
}

/// Port of OpenMeteo/ModelSpread.swift: how far ECMWF, GFS and ICON disagree on cloud, by hour.
public static class ModelSpread
{
    public static readonly WeatherModel[] Models = [WeatherModel.Ecmwf, WeatherModel.Gfs, WeatherModel.Icon];
    /// A night whose dark hours average at least this many points of spread is low confidence.
    public const double Disagreement = 40;

    public static string Url(Coordinate coordinate) =>
        "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.Items(coordinate)
        + "&hourly=cloud_cover&models=" + string.Join(",", Models.Select(m => m.Id()))
        + "&forecast_days=8&timeformat=unixtime&timezone=auto";
}

public static class GeocodingRequest
{
    /// Unlike the Kit's URLComponents, `&`, `=` and `+` in the query are escaped too, so they reach the server as typed.
    public static string Url(string query, string languageCode) =>
        "https://geocoding-api.open-meteo.com/v1/search?name=" + Uri.EscapeDataString(query)
        + "&count=10&language=" + Uri.EscapeDataString(languageCode) + "&format=json";
}

internal static class CoordinateQuery
{
    /// `latitude=…&longitude=…`, rounded to 2 places (about 1 km) so a precise location never leaves the PC.
    /// Invariant "F2" avoids comma decimals and scientific notation; `+ 0.0` turns -0.0 into 0.0.
    public static string Items(Coordinate coordinate)
    {
        var rounded = coordinate.Rounded(2);
        return $"latitude={Format(rounded.Latitude + 0.0)}&longitude={Format(rounded.Longitude + 0.0)}";
    }

    public static string Format(double value) => value.ToString("F2", CultureInfo.InvariantCulture);
}
