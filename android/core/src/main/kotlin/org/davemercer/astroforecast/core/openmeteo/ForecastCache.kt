package org.davemercer.astroforecast.core.openmeteo

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.davemercer.astroforecast.core.models.Coordinate
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.ZoneId
import java.util.UUID

/**
 * Port of OpenMeteo/ForecastCache.swift via ForecastCache.cs: one JSON file per forecast-grid coordinate and model.
 * The file format is the Windows port's (kotlinx.serialization writes locale-independent numbers).
 */
class ForecastCache(private val directory: File) {
    private val json = Json { ignoreUnknownKeys = true }

    /** Best match keeps the plain file name; another model adds its identifier. */
    private fun file(coordinate: Coordinate, model: WeatherModel): File {
        val grid = coordinate.forecastGrid
        val suffix = if (model == WeatherModel.BestMatch) "" else "_" + model.id
        return File(directory, "forecast_${CoordinateQuery.format(grid.latitude)}_${CoordinateQuery.format(grid.longitude)}$suffix.json")
    }

    /** The cached bundle, or null when there is none or it can't be read. */
    fun load(coordinate: Coordinate, model: WeatherModel = WeatherModel.BestMatch): ForecastBundle? = try {
        val f = file(coordinate, model)
        if (!f.exists()) null else json.decodeFromString(BundleDto.serializer(), f.readText()).toBundle()
    } catch (e: IOException) {
        null
    } catch (e: RuntimeException) {
        // SerializationException, an unknown zone (DateTimeException), or any other malformed content.
        null
    }

    /** Writes atomically: a temporary file in the same directory, then a replace. */
    fun save(bundle: ForecastBundle, coordinate: Coordinate, model: WeatherModel = WeatherModel.BestMatch) {
        directory.mkdirs()
        val target = file(coordinate, model)
        val temporary = File(directory, target.name + "." + UUID.randomUUID().toString().replace("-", "") + ".tmp")
        temporary.writeText(json.encodeToString(BundleDto.serializer(), BundleDto.from(bundle)))
        Files.move(temporary.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
    }

    @Serializable
    private data class BundleDto(
        val timeZone: String,
        val hours: List<HourDto>,
        val aerosol: List<List<Double>>,
        val fetchedAt: Double,
        // Absent in files cached before the spread was fetched.
        val cloudSpread: List<List<Double>>? = null,
    ) {
        fun toBundle() = ForecastBundle(
            WeatherForecast(ZoneId.of(timeZone), hours.map { it.toHour() }),
            aerosol.associate { it[0] to it[1] },
            fetchedAt,
            (cloudSpread ?: emptyList()).associate { it[0] to it[1] },
        )

        companion object {
            fun from(b: ForecastBundle) = BundleDto(
                b.weather.timeZone.id,
                b.weather.hours.map(HourDto::from),
                b.aerosol.entries.sortedBy { it.key }.map { listOf(it.key, it.value) },
                b.fetchedAt,
                b.cloudSpread.entries.sortedBy { it.key }.map { listOf(it.key, it.value) },
            )
        }
    }

    @Serializable
    private data class HourDto(
        val time: Double,
        val temperature: Double,
        val dewPoint: Double,
        val relativeHumidity: Double,
        val windSpeed10m: Double,
        val windGusts10m: Double,
        val visibility: Double? = null,
        val cloudCover: Double,
        val cloudCoverLow: Double,
        val cloudCoverMid: Double,
        val cloudCoverHigh: Double,
        val levels: List<LevelDto>,
    ) {
        fun toHour() = WeatherHour(
            time, temperature, dewPoint, relativeHumidity, windSpeed10m, windGusts10m, visibility,
            cloudCover, cloudCoverLow, cloudCoverMid, cloudCoverHigh,
            levels.mapNotNull { l -> PressureLevel.of(l.level)?.let { it to LevelData(l.windSpeed, l.windDirection, l.temperature, l.relativeHumidity, l.geopotentialHeight) } }
                .toMap(LinkedHashMap()),
        )

        companion object {
            fun from(h: WeatherHour) = HourDto(
                h.time, h.temperature, h.dewPoint, h.relativeHumidity, h.windSpeed10m, h.windGusts10m, h.visibility,
                h.cloudCover, h.cloudCoverLow, h.cloudCoverMid, h.cloudCoverHigh,
                h.levels.entries.sortedByDescending { it.key.hPa }.map { (level, d) ->
                    LevelDto(level.hPa, d.windSpeed, d.windDirection, d.temperature, d.relativeHumidity, d.geopotentialHeight)
                },
            )
        }
    }

    @Serializable
    private data class LevelDto(
        val level: Int,
        val windSpeed: Double,
        val windDirection: Double,
        val temperature: Double,
        val relativeHumidity: Double,
        val geopotentialHeight: Double,
    )
}
