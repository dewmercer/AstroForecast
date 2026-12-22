// android/core/src/main/kotlin/org/davemercer/astroforecast/core/openmeteo/Decoders.kt
//
// Purpose:
//   Decodes the Open-Meteo forecast, air-quality, model-spread and geocoding responses.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.openmeteo

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.davemercer.astroforecast.core.models.Coordinate
import java.time.DateTimeException
import java.time.ZoneId

// Ports of OpenMeteoDecoder.swift, AirQualityDecoder, ModelSpread and GeocodingDecoder via Decoders.cs.

/**
 * An Open-Meteo failure: an HTTP error, a response that couldn't be decoded, or offline with nothing cached.
 *
 * @param message A message; by default the failure and status.
 * @param cause The underlying exception, or null.
 * @property failure What kind of failure it is.
 * @property statusCode The HTTP status, for an HTTP failure; null otherwise.
 */
class OpenMeteoException(val failure: Failure, val statusCode: Int? = null, message: String? = null, cause: Throwable? = null) :
    Exception(message ?: (statusCode?.let { "$failure $it" } ?: failure.name), cause) {
    /** Why an Open-Meteo request failed. */
    enum class Failure {
        /** The server answered with an error status. */
        Http,
        /** The response couldn't be read. */
        Decoding,
        /** The fetch failed and nothing was cached. */
        OfflineNoCache,
    }

    companion object {
        /**
         * An HTTP failure.
         *
         * @param status The HTTP status code.
         * @return The exception.
         */
        fun http(status: Int) = OpenMeteoException(Failure.Http, status)
        /**
         * A response that wasn't the expected JSON.
         *
         * @param message What was wrong.
         * @param cause The underlying exception, or null.
         * @return The exception.
         */
        fun decoding(message: String, cause: Throwable? = null) = OpenMeteoException(Failure.Decoding, message = message, cause = cause)
    }
}

/** Decodes Open-Meteo forecast responses. */
object OpenMeteoDecoder {
    /**
     * Decodes the column-based hourly block. An hour needs time, temperature, dew point and cloud cover; a level
     * needs all five of its values; the other surface values default to 0 (visibility stays null).
     * With a model other than best match each variable comes twice, suffixed with the model: the model's value is
     * used and best match fills its nulls. Unsuffixed names are read too.
     *
     * @param data The JSON body of one place's forecast response.
     * @param model The model requested; best match by default.
     * @return The forecast. Hours missing a time, temperature, dew point or cloud cover are left out, and a
     *     pressure level is kept only when all of its variables are present.
     */
    fun forecast(data: ByteArray, model: WeatherModel = WeatherModel.BestMatch): WeatherForecast =
        JsonRead.parse(data) { root -> forecast(root.jsonObject, model) }

    /**
     * Decodes the column-based hourly block. An hour needs time, temperature, dew point and cloud cover; a level
     * needs all five of its values; the other surface values default to 0 (visibility stays null). With a model
     * other than best match each variable comes twice, suffixed with the model: the model's value is used and
     * best match fills its nulls. Unsuffixed names are read too.
     *
     * @param root The parsed response.
     * @param model The model requested; best match by default.
     * @return The forecast. Hours missing a time, temperature, dew point or cloud cover are left out, and a
     *     pressure level is kept only when all of its variables are present.
     * @throws OpenMeteoException When the response names an unknown time zone.
     */
    internal fun forecast(root: JsonObject, model: WeatherModel): WeatherForecast {
        val zoneId = root.getValue("timezone").jsonPrimitive.content
        val zone = try {
            ZoneId.of(zoneId)
        } catch (e: DateTimeException) {
            throw OpenMeteoException.decoding("Unknown time zone $zoneId", e)
        }
        val columns = root.getValue("hourly").jsonObject.mapValues { (_, v) -> v.jsonArray.map(JsonRead::nullableDouble) }

        /**
         * The column names a variable may have, the chosen model's first.
         *
         * @param name The variable.
         * @return The names, in the order to try them.
         */
        fun names(name: String) =
            if (model == WeatherModel.BestMatch) listOf("${name}_best_match", name)
            else listOf("${name}_${model.id}", "${name}_best_match", name)

        /**
         * A variable's value in one hour, from the first column that has it.
         *
         * @param name The variable.
         * @param index The hour's index, 0 or more.
         * @return The value, or null when no column has one.
         */
        fun value(name: String, index: Int): Double? {
            for (candidate in names(name)) {
                val array = columns[candidate] ?: continue
                if (index < array.size) array[index]?.let { return it }
            }
            return null
        }

        val hours = mutableListOf<WeatherHour>()
        val times = columns["time"] ?: emptyList()
        for (index in times.indices) {
            val time = times[index] ?: continue
            val temperature = value("temperature_2m", index) ?: continue
            val dewPoint = value("dew_point_2m", index) ?: continue
            val cloudCover = value("cloud_cover", index) ?: continue

            val levels = LinkedHashMap<PressureLevel, LevelData>()
            for (level in PressureLevel.entries) {
                val suffix = "${level.hPa}hPa"
                val windSpeed = value("wind_speed_$suffix", index) ?: continue
                val windDirection = value("wind_direction_$suffix", index) ?: continue
                val levelTemperature = value("temperature_$suffix", index) ?: continue
                val humidity = value("relative_humidity_$suffix", index) ?: continue
                val height = value("geopotential_height_$suffix", index) ?: continue
                levels[level] = LevelData(windSpeed, windDirection, levelTemperature, humidity, height)
            }

            hours.add(
                WeatherHour(
                    time, temperature, dewPoint,
                    value("relative_humidity_2m", index) ?: 0.0,
                    value("wind_speed_10m", index) ?: 0.0,
                    value("wind_gusts_10m", index) ?: 0.0,
                    value("visibility", index),
                    cloudCover,
                    value("cloud_cover_low", index) ?: 0.0,
                    value("cloud_cover_mid", index) ?: 0.0,
                    value("cloud_cover_high", index) ?: 0.0,
                    levels,
                ),
            )
        }
        return WeatherForecast(zone, hours)
    }
}

/** Decodes Open-Meteo air-quality responses. */
object AirQualityDecoder {
    /**
     * Aerosol optical depth keyed by hour (Unix seconds). Hours with a null value are omitted.
     *
     * @param data The JSON body of one place's air-quality response.
     * @return Aerosol optical depth by the start of each hour.
     */
    fun aerosolOpticalDepth(data: ByteArray): Map<Double, Double> =
        JsonRead.parse(data) { root -> aerosolOpticalDepth(root.jsonObject) }

    /**
     * Aerosol optical depth keyed by hour (Unix seconds). Hours with a null value are omitted.
     *
     * @param root The parsed response.
     * @return Aerosol optical depth by the start of each hour.
     */
    internal fun aerosolOpticalDepth(root: JsonObject): Map<Double, Double> {
        val hourly = root.getValue("hourly").jsonObject
        val times = hourly.getValue("time").jsonArray.map { it.jsonPrimitive.double }
        val values = hourly.getValue("aerosol_optical_depth").jsonArray.map(JsonRead::nullableDouble)
        val result = LinkedHashMap<Double, Double>()
        for (i in 0 until minOf(times.size, values.size)) values[i]?.let { result[times[i]] = it }
        return result
    }
}

/** Port of OpenMeteo/ModelSpread.swift: how far ECMWF, GFS and ICON disagree on cloud, by hour. */
object ModelSpread {
    /** The models compared: three independent global models, available everywhere. */
    val MODELS = listOf(WeatherModel.Ecmwf, WeatherModel.Gfs, WeatherModel.Icon)

    /** A night whose dark hours average at least this many points of spread is low confidence. */
    const val DISAGREEMENT = 40.0

    /**
     * The spread request for one place.
     *
     * @param coordinate The place (sent on the 0.05° forecast grid).
     * @return The forecast URL asking for each compared model's hourly cloud cover for eight days.
     */
    fun url(coordinate: Coordinate): String = url(listOf(coordinate))

    /**
     * The spread request for one place.
     *
     * @param coordinates The places.
     * @return The forecast URL asking for each compared model's hourly cloud cover for eight days.
     */
    fun url(coordinates: List<Coordinate>): String =
        "https://api.open-meteo.com/v1/forecast?" + CoordinateQuery.items(coordinates) +
            "&hourly=cloud_cover&models=" + MODELS.joinToString(",") { it.id } +
            "&forecast_days=8&timeformat=unixtime&timezone=auto"

    /**
     * Each hour's spread (highest model's cloud cover minus the lowest's), for hours at least two models cover.
     *
     * @param data The JSON body of one place's spread response.
     * @return The spread in percentage points by the start of each hour (Unix seconds).
     */
    fun cloudSpread(data: ByteArray): Map<Double, Double> = JsonRead.parse(data) { root -> cloudSpread(root.jsonObject) }

    /**
     * Each hour's spread (highest model's cloud cover minus the lowest's), for hours at least two models
     * cover.
     *
     * @param root The parsed response.
     * @return The spread in percentage points by the start of each hour (Unix seconds).
     */
    internal fun cloudSpread(root: JsonObject): Map<Double, Double> {
        val hourly = root.getValue("hourly").jsonObject
        val times = hourly.getValue("time").jsonArray.map(JsonRead::nullableDouble)
        val columns = MODELS.mapNotNull { m -> hourly["cloud_cover_${m.id}"]?.jsonArray?.map(JsonRead::nullableDouble) }
        val result = LinkedHashMap<Double, Double>()
        for (i in times.indices) {
            val time = times[i] ?: continue
            val values = columns.mapNotNull { c -> if (i < c.size) c[i] else null }
            if (values.size >= 2) result[time] = values.max() - values.min()
        }
        return result
    }
}

/**
 * One place found by a name search.
 *
 * @property id Open-Meteo's (GeoNames) id for the place.
 * @property name The place's name, e.g. "London".
 * @property admin1 Its first-level administrative area (state, county), when known.
 * @property country Its country, when known.
 * @property coordinate Where it is.
 */
data class GeocodingResult(val id: Int, val name: String, val admin1: String?, val country: String?, val coordinate: Coordinate) {
    /** "name, admin1, country", skipping missing parts. */
    val displayName: String get() = listOfNotNull(name, admin1, country).joinToString(", ")
}

/** Decodes Open-Meteo geocoding responses. */
object GeocodingDecoder {
    /**
     * A missing `results` key yields an empty list; entries lacking a valid coordinate are skipped.
     *
     * @param data The JSON body of the search response.
     * @return The results in Open-Meteo's order.
     */
    fun results(data: ByteArray): List<GeocodingResult> = JsonRead.parse(data) { root ->
        val results = root.jsonObject["results"]
        if (results == null || results is JsonNull) return@parse emptyList()
        results.jsonArray.mapNotNull { raw ->
            val o = raw.jsonObject
            val latitude = o["latitude"]?.let(JsonRead::nullableDouble)
            val longitude = o["longitude"]?.let(JsonRead::nullableDouble)
            val c = if (latitude != null && longitude != null) Coordinate.create(latitude, longitude) else null
            c?.let {
                GeocodingResult(
                    o.getValue("id").jsonPrimitive.int,
                    o.getValue("name").jsonPrimitive.content,
                    o["admin1"]?.takeIf { v -> v !is JsonNull }?.jsonPrimitive?.content,
                    o["country"]?.takeIf { v -> v !is JsonNull }?.jsonPrimitive?.content,
                    it,
                )
            }
        }
    }
}

/** JSON helpers for the decoders. */
internal object JsonRead {
    /** The JSON parser, with default settings. */
    private val json = Json

    /**
     * Parses [data] and runs [read], turning any malformed or missing content into a decoding failure.
     *
     * @param data The response body.
     * @param read Reads the parsed document's root.
     * @return What [read] returns.
     * @throws OpenMeteoException When the body isn't the JSON expected, or [read] throws one.
     */
    fun <T> parse(data: ByteArray, read: (JsonElement) -> T): T {
        try {
            return read(json.parseToJsonElement(data.toString(Charsets.UTF_8)))
        } catch (e: OpenMeteoException) {
            throw e
        } catch (e: RuntimeException) {
            // SerializationException, NoSuchElementException (getValue), IllegalArgumentException (wrong JSON kind).
            throw OpenMeteoException.decoding("Malformed Open-Meteo response", e)
        }
    }

    /**
     * A number, or null when the element is null.
     *
     * @param element The element.
     * @return Its value, or null.
     */
    fun nullableDouble(element: JsonElement): Double? = if (element is JsonNull) null else element.jsonPrimitive.double
}
