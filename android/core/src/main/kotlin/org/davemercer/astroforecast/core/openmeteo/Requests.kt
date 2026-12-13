// android/core/src/main/kotlin/org/davemercer/astroforecast/core/openmeteo/Requests.kt
//
// Purpose:
//   Builds the Open-Meteo forecast, air-quality and geocoding request URLs.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.openmeteo

import org.davemercer.astroforecast.core.models.Coordinate
import java.util.Locale

// Ports of OpenMeteo/{ForecastRequest,AirQuality,Geocoding,ModelSpread}.swift request builders via Requests.cs.
// The forecast and air-quality URLs are byte-identical to the Kit's (RequestTest pins them).

/** Builds Open-Meteo forecast API URLs. */
object ForecastRequest {
    /** The surface variables asked for. */
    private val SURFACE_VARIABLES = listOf(
        "temperature_2m", "dew_point_2m", "relative_humidity_2m",
        "wind_speed_10m", "wind_gusts_10m", "visibility",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
    )

    /** The variables asked for at each pressure level, as name prefixes. */
    internal val LEVEL_PREFIXES = listOf("wind_speed", "wind_direction", "temperature", "relative_humidity", "geopotential_height")

    /**
     * A model other than best match also asks for best match, to fill its gaps (see [OpenMeteoDecoder]).
     *
     * @param coordinate The place (sent on the 0.05° forecast grid).
     * @param model The weather model; best match by default.
     * @return The forecast URL.
     */
    fun url(coordinate: Coordinate, model: WeatherModel = WeatherModel.BestMatch): String = url(listOf(coordinate), model)

    /**
     * Several places in one request: Open-Meteo answers with an array, in the same order.
     *
     * @param coordinates The places.
     * @param model The weather model; best match by default.
     * @return The forecast URL.
     */
    fun url(coordinates: List<Coordinate>, model: WeatherModel = WeatherModel.BestMatch): String {
        val levelVariables = PressureLevel.entries.flatMap { level -> LEVEL_PREFIXES.map { "${it}_${level.hPa}hPa" } }
        val url = "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.items(coordinates) +
            "&timezone=auto&forecast_days=8&timeformat=unixtime&wind_speed_unit=ms&hourly=" +
            (SURFACE_VARIABLES + levelVariables).joinToString(",")
        return if (model == WeatherModel.BestMatch) url else "$url&models=${model.id},${WeatherModel.BestMatch.id}"
    }
}

/** Builds Open-Meteo air-quality API URLs. */
object AirQualityRequest {
    /**
     * The request for one place.
     *
     * @param coordinate The place (sent on the 0.05° forecast grid).
     * @return The air-quality URL for five days of hourly aerosol optical depth.
     */
    fun url(coordinate: Coordinate): String = url(listOf(coordinate))

    /**
     * The request for one place.
     *
     * @param coordinates The places.
     * @return The air-quality URL for five days of hourly aerosol optical depth.
     */
    fun url(coordinates: List<Coordinate>): String =
        "https://air-quality-api.open-meteo.com/v1/air-quality?" + CoordinateQuery.items(coordinates) +
            "&hourly=aerosol_optical_depth&forecast_days=5&timeformat=unixtime&timezone=auto"
}

/** Builds Open-Meteo geocoding (place search) URLs. */
object GeocodingRequest {
    /**
     * `&`, `=` and `+` in the query are escaped too, so they reach the server as typed (as the C# port).
     *
     * @param query The name typed by the user.
     * @param languageCode The language for result names, e.g. "en".
     * @return The search URL, asking for up to ten results.
     */
    fun url(query: String, languageCode: String): String =
        "https://geocoding-api.open-meteo.com/v1/search?name=" + escapeDataString(query) +
            "&count=10&language=" + escapeDataString(languageCode) + "&format=json"

    /**
     * RFC 3986 percent-encoding of everything but the unreserved characters, like .NET's `Uri.EscapeDataString`.
     *
     * @param text The text to encode.
     * @return The encoded text.
     */
    internal fun escapeDataString(text: String): String = buildString {
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            val c = byte.toInt() and 0xFF
            val ch = c.toChar()
            if (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch == '-' || ch == '_' || ch == '.' || ch == '~') {
                append(ch)
            } else {
                append('%').append("0123456789ABCDEF"[c shr 4]).append("0123456789ABCDEF"[c and 0xF])
            }
        }
    }
}

/** The `latitude` and `longitude` query items every request sends. */
internal object CoordinateQuery {
    /**
     * `latitude=…&longitude=…` on the forecast grid (0.05°, about 5 km), so a precise location never leaves the
     * phone.
     *
     * @param coordinates The places.
     * @return The query items.
     */
    fun items(coordinates: List<Coordinate>): String {
        val grid = coordinates.map { it.forecastGrid }
        return "latitude=" + grid.joinToString(",") { format(it.latitude) } +
            "&longitude=" + grid.joinToString(",") { format(it.longitude) }
    }

    /**
     * Two decimals with a dot whatever the device locale, never scientific notation.
     *
     * @param value The value.
     * @return Invariant "F2" text, e.g. "51.51".
     */
    fun format(value: Double): String = String.format(Locale.ROOT, "%.2f", value + 0.0)
}
