// android/core/src/main/kotlin/org/davemercer/astroforecast/core/sky/SkyTonight.kt
//
// Purpose:
//   What's up on a night (planets, deep-sky objects, meteor showers and eclipses) and its cache.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.sky

import org.davemercer.astroforecast.core.astronomy.AstroMath
import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.Lunar
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Port of Sky/SkyTonight.swift via SkyTonight.cs. Times are Unix seconds.

/**
 * A planet that is well up during a night's dark hours.
 *
 * @property planet The planet.
 * @property visible When it is at least `SkyTonight.minimumAltitude` up within the dark hours.
 * @property highestAltitude Its highest altitude in the dark hours, degrees.
 * @property highestAt When it is highest.
 */
data class PlanetVisibility(val planet: Planet, val visible: Interval, val highestAltitude: Double, val highestAt: Double)

/**
 * A deep-sky object that climbs well up during a night's dark hours.
 *
 * @property obj The object.
 * @property highestAltitude Its highest altitude in the dark hours, degrees.
 * @property highestAt When it is highest.
 */
data class DeepSkyVisibility(val obj: DeepSkyObject, val highestAltitude: Double, val highestAt: Double)

/**
 * What's up on a night: planets, deep-sky objects, meteor showers and a lunar eclipse.
 *
 * @property planets The planets at least `minimumAltitude` up during the dark span, with when each is highest.
 * @property showers The active showers whose radiant climbs well up.
 * @property lunarEclipse A lunar eclipse visible that night, or null.
 * @property deepSky The deep-sky objects well up in the dark hours, with when each is highest.
 */
data class SkyTonight(
    val planets: List<PlanetVisibility>,
    val showers: List<ActiveShower>,
    val lunarEclipse: LunarEclipse?,
    /** The brightest catalogue objects well up while it is dark, in the order they are highest. */
    val deepSky: List<DeepSkyVisibility> = emptyList(),
) {
    companion object {
        /** Lower than this altitude in degrees, a planet is lost in murk and buildings. */
        const val MINIMUM_ALTITUDE = 10.0
        /** The lowest altitude, in degrees, for faint, extended objects, which need more height. */
        const val DEEP_SKY_MINIMUM_ALTITUDE = 30.0
        /** How many deep-sky objects a night lists at most: the brightest. */
        const val DEEP_SKY_LIMIT = 10

        /**
         * Works out what's up on a night.
         *
         * @param window The night.
         * @param coordinate The place.
         * @return The night's sky.
         */
        fun compute(window: NightWindow, coordinate: Coordinate): SkyTonight = SkyTonight(
            planetsUp(window, coordinate),
            MeteorShowers.active(window.eveningDate).filter { 90 - abs(coordinate.latitude - it.shower.radiantDeclination) >= 20 },
            eclipse(window, coordinate),
            deepSkyUp(window, coordinate),
        )

        /**
         * Sample times across a span, every 10 minutes, including its start and end.
         *
         * @param span The span.
         * @return The sample times, Unix seconds.
         */
        private fun samples(span: Interval): List<Double> {
            val result = mutableListOf<Double>()
            var offset = 0.0
            while (offset <= span.duration) {
                result.add(span.start + offset)
                offset += 600
            }
            result.add(span.end)
            return result
        }

        /**
         * The catalogue's objects well up during the dark hours, highest first.
         *
         * @param window The night.
         * @param coordinate The place.
         * @return Each object up, with its highest altitude and when.
         */
        private fun deepSkyUp(window: NightWindow, coordinate: Coordinate): List<DeepSkyVisibility> {
            if (window.darkness == Darkness.None) return emptyList()
            val span = darkSpan(window) ?: return emptyList()
            val times = samples(span)
            val visible = mutableListOf<DeepSkyVisibility>()
            for (obj in DeepSkyCatalog.OBJECTS) {
                // maxBy keeps the first of equal maxima, as LINQ's MaxBy.
                val highest = times.map { it to AstroMath.horizontal(obj.position, it, coordinate) }.maxBy { it.second }
                if (highest.second >= DEEP_SKY_MINIMUM_ALTITUDE) visible.add(DeepSkyVisibility(obj, highest.second, highest.first))
            }
            return visible.sortedBy { it.obj.magnitude }.take(DEEP_SKY_LIMIT)
                .sortedWith(compareBy<DeepSkyVisibility> { it.highestAt }.thenBy { it.obj.id })
        }

        /**
         * The span planets are looked for in: the dark interval, or on a night without one, the hours the Sun is
         * down.
         *
         * @param window The night.
         * @return The span, or null when there is none.
         */
        private fun darkSpan(window: NightWindow): Interval? {
            val dark = window.darkInterval
            if (dark != null && window.darkness != Darkness.None) return dark
            if (window.darkHours.size < 2) return null
            return Interval(window.darkHours.first(), window.darkHours.last())
        }

        /**
         * The planets well up during the dark hours, highest first.
         *
         * @param window The night.
         * @param coordinate The place.
         * @return Each planet up, with its highest altitude and when.
         */
        private fun planetsUp(window: NightWindow, coordinate: Coordinate): List<PlanetVisibility> {
            val span = darkSpan(window) ?: return emptyList()
            val times = samples(span)
            val result = mutableListOf<PlanetVisibility>()
            for (planet in Planet.entries) {
                val altitudes = times.map { it to Planets.altitude(planet, it, coordinate) }
                val up = altitudes.filter { it.second >= MINIMUM_ALTITUDE }
                if (up.isEmpty()) continue
                val highest = altitudes.maxBy { it.second }
                result.add(PlanetVisibility(planet, Interval(up.first().first, up.last().first), highest.second, highest.first))
            }
            return result.sortedBy { it.highestAt }
        }

        /**
         * A partial or total eclipse in the night's window while the Moon is above the place's horizon.
         *
         * @param window The night.
         * @param coordinate The place.
         * @return The eclipse, or null.
         */
        private fun eclipse(window: NightWindow, coordinate: Coordinate): LunarEclipse? {
            for (eclipse in LunarEclipses.inRange(window.start - 6 * 3600, window.end + 6 * 3600)) {
                val start = max(eclipse.partialStart, window.start)
                val end = min(eclipse.partialEnd, window.end)
                if (start > end) continue
                var t = start
                while (t <= end) {
                    if (Lunar.altitude(t, coordinate) > 0) return eclipse
                    t += 300
                }
            }
            return null
        }
    }
}

/**
 * Port of Sky/SkyCache.swift: each night's "What's up" for a place, computed once; keeps the most recent nights.
 *
 * @param capacity The most nights kept.
 * @property compute Computes a night's sky on a miss.
 */
class SkyCache(capacity: Int = 32, private val compute: (NightWindow, Coordinate) -> SkyTonight = SkyTonight::compute) {
    /** The most nights kept, at least 1. */
    private val capacity = max(1, capacity)
    /** The cached nights, oldest first, keyed by the night window and coordinate. */
    private val entries = LinkedHashMap<List<Double>, SkyTonight>()

    /**
     * The night's sky, from the cache or computed and cached.
     *
     * @param window The night.
     * @param coordinate The place.
     * @return What's up that night.
     */
    fun sky(window: NightWindow, coordinate: Coordinate): SkyTonight {
        val key = listOf(window.start, window.end, coordinate.latitude, coordinate.longitude)
        synchronized(entries) { entries[key]?.let { return it } }
        val sky = compute(window, coordinate)
        synchronized(entries) {
            if (key !in entries) {
                entries[key] = sky
                while (entries.size > capacity) entries.remove(entries.keys.first())
            }
        }
        return sky
    }

    companion object {
        /** The cache the app's views share. */
        val shared = SkyCache()
    }
}
