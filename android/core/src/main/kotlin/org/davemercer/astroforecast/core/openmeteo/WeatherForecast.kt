package org.davemercer.astroforecast.core.openmeteo

import java.time.ZoneId

// Ports of OpenMeteo/{WeatherModel,WeatherForecast}.swift via WeatherModel.cs and WeatherForecast.cs. Times are Unix seconds.

/**
 * The Open-Meteo model a forecast comes from. Any model but best match is fetched alongside best match, which fills
 * the variables or hours it lacks. Declared in the Kit's order (`WeatherModel.allCases`).
 */
enum class WeatherModel(val id: String) {
    BestMatch("best_match"),
    Ecmwf("ecmwf_ifs025"),
    Gfs("gfs_seamless"),
    Icon("icon_seamless"),
    Ukmo("ukmo_seamless"),
    MeteoFrance("meteofrance_seamless"),
    Gem("gem_seamless");

    companion object {
        /** The model with this identifier; best match for null or an unknown one. */
        fun fromId(id: String?): WeatherModel = entries.firstOrNull { it.id == id } ?: BestMatch
    }
}

/** Upper-air levels, in the order the Kit lists them (`PressureLevel.allCases`). */
enum class PressureLevel(val hPa: Int) {
    HPa1000(1000), HPa925(925), HPa850(850), HPa700(700), HPa500(500), HPa300(300), HPa250(250), HPa200(200);

    companion object {
        fun of(hPa: Int): PressureLevel? = entries.firstOrNull { it.hPa == hPa }
    }
}

/** One pressure level: wind m/s, direction degrees, temperature °C, humidity %, height metres. */
data class LevelData(
    val windSpeed: Double,
    val windDirection: Double,
    val temperature: Double,
    val relativeHumidity: Double,
    val geopotentialHeight: Double,
)

data class WeatherHour(
    val time: Double,
    val temperature: Double,
    val dewPoint: Double,
    val relativeHumidity: Double,
    val windSpeed10m: Double,
    val windGusts10m: Double,
    val visibility: Double?,
    val cloudCover: Double,
    val cloudCoverLow: Double,
    val cloudCoverMid: Double,
    val cloudCoverHigh: Double,
    val levels: Map<PressureLevel, LevelData>,
)

data class WeatherForecast(val timeZone: ZoneId, val hours: List<WeatherHour>)

/** A fetched forecast with its aerosol optical depth by hour and when it was fetched. */
data class ForecastBundle(
    val weather: WeatherForecast,
    val aerosol: Map<Double, Double>,
    val fetchedAt: Double,
    /** How far the global models disagree on cloud, by hour ([ModelSpread]); empty when unknown. */
    val cloudSpread: Map<Double, Double> = emptyMap(),
)

/** The bundle, and whether it is a cached copy served because fetching failed. */
data class ForecastResult(val bundle: ForecastBundle, val servedFromCacheAfterError: Boolean)
