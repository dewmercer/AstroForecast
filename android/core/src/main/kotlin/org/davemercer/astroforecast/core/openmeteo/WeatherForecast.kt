// android/core/src/main/kotlin/org/davemercer/astroforecast/core/openmeteo/WeatherForecast.kt
//
// Purpose:
//   The weather forecast's types: models, pressure levels, hours and bundles.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.openmeteo

import java.time.ZoneId

// Ports of OpenMeteo/{WeatherModel,WeatherForecast}.swift via WeatherModel.cs and WeatherForecast.cs. Times are Unix seconds.

/**
 * The Open-Meteo model a forecast comes from. Any model but best match is fetched alongside best match, which fills
 * the variables or hours it lacks. Declared in the Kit's order (`WeatherModel.allCases`).
 *
 * @property id The model's Open-Meteo identifier, e.g. "ecmwf_ifs025".
 */
enum class WeatherModel(val id: String) {
    /** Open-Meteo's best match for the place. */
    BestMatch("best_match"),
    /** ECMWF IFS (0.25°). */
    Ecmwf("ecmwf_ifs025"),
    /** NOAA GFS. */
    Gfs("gfs_seamless"),
    /** DWD ICON. */
    Icon("icon_seamless"),
    /** The UK Met Office. */
    Ukmo("ukmo_seamless"),
    /** Météo-France. */
    MeteoFrance("meteofrance_seamless"),
    /** Environment Canada GEM. */
    Gem("gem_seamless");

    companion object {
        /**
         * The model with this identifier; best match for null or an unknown one.
         *
         * @param id The identifier, or null.
         * @return The model.
         */
        fun fromId(id: String?): WeatherModel = entries.firstOrNull { it.id == id } ?: BestMatch
    }
}

/**
 * Upper-air levels, in the order the Kit lists them (`PressureLevel.allCases`).
 *
 * @property hPa The level's pressure, hectopascals.
 */
enum class PressureLevel(val hPa: Int) {
    /** The levels, from 1000 hPa near the ground up to 200 hPa near the jet stream. */
    HPa1000(1000), HPa925(925), HPa850(850), HPa700(700), HPa500(500), HPa300(300), HPa250(250), HPa200(200);

    companion object {
        /**
         * The level at this pressure.
         *
         * @param hPa The pressure, hectopascals.
         * @return The level, or null when there is none.
         */
        fun of(hPa: Int): PressureLevel? = entries.firstOrNull { it.hPa == hPa }
    }
}

/**
 * One pressure level: wind m/s, direction degrees, temperature °C, humidity %, height metres.
 *
 * @property windSpeed Wind speed, m/s.
 * @property windDirection Wind direction, degrees.
 * @property temperature Temperature, °C.
 * @property relativeHumidity Relative humidity, %.
 * @property geopotentialHeight Geopotential height, metres.
 */
data class LevelData(
    val windSpeed: Double,
    val windDirection: Double,
    val temperature: Double,
    val relativeHumidity: Double,
    val geopotentialHeight: Double,
)

/**
 * One hour of forecast weather.
 *
 * @property time The start of the hour.
 * @property temperature Air temperature at 2 m, °C.
 * @property dewPoint Dew point at 2 m, °C.
 * @property relativeHumidity Relative humidity at 2 m, %.
 * @property windSpeed10m Wind speed at 10 m, m/s.
 * @property windGusts10m Wind gusts at 10 m, m/s.
 * @property visibility Visibility in metres, or null when the model has none.
 * @property cloudCover Total cloud cover, %.
 * @property cloudCoverLow Low cloud cover, %.
 * @property cloudCoverMid Mid cloud cover, %.
 * @property cloudCoverHigh High cloud cover, %.
 * @property levels The data at each pressure level the model provided.
 */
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

/**
 * A place's forecast: its time zone and hours in order.
 *
 * @property timeZone The place's time zone, as Open-Meteo reported it.
 * @property hours The forecast hours, earliest first.
 */
data class WeatherForecast(val timeZone: ZoneId, val hours: List<WeatherHour>)

/**
 * A fetched forecast with its aerosol optical depth by hour and when it was fetched.
 *
 * @property weather The weather forecast.
 * @property aerosol Aerosol optical depth by hour.
 * @property fetchedAt When the bundle was fetched.
 * @property cloudSpread How far the global models disagree on cloud, by hour (`ModelSpread`); empty when
 *     unknown.
 */
data class ForecastBundle(
    val weather: WeatherForecast,
    val aerosol: Map<Double, Double>,
    val fetchedAt: Double,
    /** How far the global models disagree on cloud, by hour ([ModelSpread]); empty when unknown. */
    val cloudSpread: Map<Double, Double> = emptyMap(),
)

/**
 * The bundle, and whether it is a cached copy served because fetching failed.
 *
 * @property bundle The forecast.
 * @property servedFromCacheAfterError True when the network failed and the cached bundle was served instead.
 */
data class ForecastResult(val bundle: ForecastBundle, val servedFromCacheAfterError: Boolean)
