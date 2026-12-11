package org.davemercer.astroforecast.core.openmeteo

import org.davemercer.astroforecast.core.models.Coordinate
import java.util.Locale

// Ports of OpenMeteo/{ForecastRequest,AirQuality,Geocoding,ModelSpread}.swift request builders via Requests.cs.
// The forecast and air-quality URLs are byte-identical to the Kit's (RequestTest pins them).

object ForecastRequest {
    private val SURFACE_VARIABLES = listOf(
        "temperature_2m", "dew_point_2m", "relative_humidity_2m",
        "wind_speed_10m", "wind_gusts_10m", "visibility",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
    )

    internal val LEVEL_PREFIXES = listOf("wind_speed", "wind_direction", "temperature", "relative_humidity", "geopotential_height")

    /** A model other than best match also asks for best match, to fill its gaps (see [OpenMeteoDecoder]). */
    fun url(coordinate: Coordinate, model: WeatherModel = WeatherModel.BestMatch): String = url(listOf(coordinate), model)

    /** Several places in one request: Open-Meteo answers with an array, in the same order. */
    fun url(coordinates: List<Coordinate>, model: WeatherModel = WeatherModel.BestMatch): String {
        val levelVariables = PressureLevel.entries.flatMap { level -> LEVEL_PREFIXES.map { "${it}_${level.hPa}hPa" } }
        val url = "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.items(coordinates) +
            "&timezone=auto&forecast_days=8&timeformat=unixtime&wind_speed_unit=ms&hourly=" +
            (SURFACE_VARIABLES + levelVariables).joinToString(",")
        return if (model == WeatherModel.BestMatch) url else "$url&models=${model.id},${WeatherModel.BestMatch.id}"
    }
}

object AirQualityRequest {
    fun url(coordinate: Coordinate): String = url(listOf(coordinate))

    fun url(coordinates: List<Coordinate>): String =
        "https://air-quality-api.open-meteo.com/v1/air-quality?" + CoordinateQuery.items(coordinates) +
            "&hourly=aerosol_optical_depth&forecast_days=5&timeformat=unixtime&timezone=auto"
}

object GeocodingRequest {
    /** `&`, `=` and `+` in the query are escaped too, so they reach the server as typed (as the C# port). */
    fun url(query: String, languageCode: String): String =
        "https://geocoding-api.open-meteo.com/v1/search?name=" + escapeDataString(query) +
            "&count=10&language=" + escapeDataString(languageCode) + "&format=json"

    /** RFC 3986 percent-encoding of everything but the unreserved characters, like .NET's `Uri.EscapeDataString`. */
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

internal object CoordinateQuery {
    /** `latitude=…&longitude=…` on the forecast grid (0.05°, about 5 km), so a precise location never leaves the phone. */
    fun items(coordinates: List<Coordinate>): String {
        val grid = coordinates.map { it.forecastGrid }
        return "latitude=" + grid.joinToString(",") { format(it.latitude) } +
            "&longitude=" + grid.joinToString(",") { format(it.longitude) }
    }

    /** Two decimals with a dot whatever the device locale, never scientific notation. */
    fun format(value: Double): String = String.format(Locale.ROOT, "%.2f", value + 0.0)
}
