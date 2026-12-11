namespace AstroForecast.Core.OpenMeteo;

/// Port of OpenMeteo/WeatherModel.swift: the Open-Meteo model a forecast comes from. Any model but best match is
/// fetched alongside best match, which fills the variables or hours it lacks.
public enum WeatherModel { BestMatch, Ecmwf, Gfs, Icon, Ukmo, MeteoFrance, Gem }

public static class WeatherModels
{
    public static readonly IReadOnlyList<WeatherModel> All =
        [WeatherModel.BestMatch, WeatherModel.Ecmwf, WeatherModel.Gfs, WeatherModel.Icon, WeatherModel.Ukmo,
         WeatherModel.MeteoFrance, WeatherModel.Gem];

    /// The Open-Meteo identifier, as the Kit's raw values.
    public static string Id(this WeatherModel model) => model switch
    {
        WeatherModel.Ecmwf => "ecmwf_ifs025",
        WeatherModel.Gfs => "gfs_seamless",
        WeatherModel.Icon => "icon_seamless",
        WeatherModel.Ukmo => "ukmo_seamless",
        WeatherModel.MeteoFrance => "meteofrance_seamless",
        WeatherModel.Gem => "gem_seamless",
        _ => "best_match",
    };

    /// The model with this identifier; best match for null or an unknown one.
    public static WeatherModel FromId(string? id) => All.FirstOrDefault(m => m.Id() == id, WeatherModel.BestMatch);
}
