import Foundation

/// The Open-Meteo weather model a forecast comes from. Best match (Open-Meteo's own choice for each place) is
/// the default. Any other model is fetched alongside best match, which fills the variables or hours it lacks
/// (ECMWF, ICON and GEM have no visibility, for example), so every model can be scored.
public enum WeatherModel: String, CaseIterable, Sendable, Codable {
    case bestMatch = "best_match"
    case ecmwf = "ecmwf_ifs025"
    case gfs = "gfs_seamless"
    case icon = "icon_seamless"
    case ukmo = "ukmo_seamless"
    case meteoFrance = "meteofrance_seamless"
    case gem = "gem_seamless"
}
