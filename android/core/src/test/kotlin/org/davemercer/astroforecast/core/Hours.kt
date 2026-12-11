package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.openmeteo.LevelData
import org.davemercer.astroforecast.core.openmeteo.PressureLevel
import org.davemercer.astroforecast.core.openmeteo.WeatherHour

/** Ports of the Swift `WeatherHour.fixture` helper and its `var` edits (Hours in ScoringTests.cs). */
object Hours {
    private val heights = linkedMapOf(
        PressureLevel.HPa1000 to 110.0, PressureLevel.HPa925 to 760.0, PressureLevel.HPa850 to 1460.0,
        PressureLevel.HPa700 to 3010.0, PressureLevel.HPa500 to 5570.0, PressureLevel.HPa300 to 9160.0,
        PressureLevel.HPa250 to 10360.0, PressureLevel.HPa200 to 11790.0,
    )

    /** Levels 1000...500 hPa use [shearProfile] wind speed; 300/250/200 hPa use [jet]. All winds share one direction. */
    fun fixture(
        jet: Double,
        shearProfile: Double = 5.0,
        gusts: Double = 2.0,
        levels: Collection<PressureLevel> = PressureLevel.entries,
        temperature: Double = 15.0,
    ): WeatherHour {
        val data = LinkedHashMap<PressureLevel, LevelData>()
        for ((level, height) in heights) {
            if (level !in levels) continue
            val upper = level.hPa <= 300
            data[level] = LevelData(if (upper) jet else shearProfile, 270.0, 15 - 6.5 * height / 1000, 50.0, height)
        }
        return WeatherHour(0.0, temperature, 5.0, 50.0, 2.0, gusts, null, 0.0, 0.0, 0.0, 0.0, data)
    }

    fun plain(
        time: Double,
        temperature: Double = 5.0,
        dewPoint: Double = 0.0,
        wind: Double = 1.0,
        gusts: Double = 2.0,
        visibility: Double? = null,
        cloud: Double = 0.0,
    ) = WeatherHour(time, temperature, dewPoint, 50.0, wind, gusts, visibility, cloud, 0.0, 0.0, 0.0, emptyMap())

    fun WeatherHour.withLevel(level: PressureLevel, change: (LevelData) -> LevelData): WeatherHour {
        val levels = LinkedHashMap(this.levels)
        levels[level]?.let { levels[level] = change(it) }
        return copy(levels = levels)
    }

    fun WeatherHour.withHumidity(rh: Double): WeatherHour =
        listOf(PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500)
            .fold(this) { h, level -> h.withLevel(level) { it.copy(relativeHumidity = rh) } }
}
