// android/core/src/test/kotlin/org/davemercer/astroforecast/core/Hours.kt
//
// Purpose:
//   Test helpers that build weather hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.openmeteo.LevelData
import org.davemercer.astroforecast.core.openmeteo.PressureLevel
import org.davemercer.astroforecast.core.openmeteo.WeatherHour

/** Ports of the Swift `WeatherHour.fixture` helper and its `var` edits (Hours in ScoringTests.cs). */
object Hours {
    /** Each pressure level's height, metres. */
    private val heights = linkedMapOf(
        PressureLevel.HPa1000 to 110.0, PressureLevel.HPa925 to 760.0, PressureLevel.HPa850 to 1460.0,
        PressureLevel.HPa700 to 3010.0, PressureLevel.HPa500 to 5570.0, PressureLevel.HPa300 to 9160.0,
        PressureLevel.HPa250 to 10360.0, PressureLevel.HPa200 to 11790.0,
    )

    /**
     * Levels 1000...500 hPa use [shearProfile] wind speed; 300/250/200 hPa use [jet]. All winds share one
     * direction.
     *
     * @param jet The wind speed at 300 hPa and above, m/s.
     * @param shearProfile The wind speed below 300 hPa, m/s; 5 by default.
     * @param gusts The 10 m gusts, m/s; 2 by default.
     * @param levels The levels to include; all by default.
     * @param temperature The 2 m temperature, °C; 15 by default.
     * @return The hour.
     */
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

    /**
     * An hour without pressure levels.
     *
     * @param time The hour's start, Unix seconds.
     * @param temperature The 2 m temperature, °C; 5 by default.
     * @param dewPoint The dew point, °C; 0 by default.
     * @param wind The 10 m wind, m/s; 1 by default.
     * @param gusts The 10 m gusts, m/s; 2 by default.
     * @param visibility The visibility in metres, or null.
     * @param cloud The total cloud cover, %; 0 by default.
     * @return The hour.
     */
    fun plain(
        time: Double,
        temperature: Double = 5.0,
        dewPoint: Double = 0.0,
        wind: Double = 1.0,
        gusts: Double = 2.0,
        visibility: Double? = null,
        cloud: Double = 0.0,
    ) = WeatherHour(time, temperature, dewPoint, 50.0, wind, gusts, visibility, cloud, 0.0, 0.0, 0.0, emptyMap())

    /**
     * The hour with one pressure level changed.
     *
     * @param level The level.
     * @param change The change to its data.
     * @return The changed hour (unchanged when the level is missing).
     */
    fun WeatherHour.withLevel(level: PressureLevel, change: (LevelData) -> LevelData): WeatherHour {
        val levels = LinkedHashMap(this.levels)
        levels[level]?.let { levels[level] = change(it) }
        return copy(levels = levels)
    }

    /**
     * The hour with this relative humidity at 850, 700 and 500 hPa.
     *
     * @param rh The relative humidity, %.
     * @return The changed hour.
     */
    fun WeatherHour.withHumidity(rh: Double): WeatherHour =
        listOf(PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500)
            .fold(this) { h, level -> h.withLevel(level) { it.copy(relativeHumidity = rh) } }
}
