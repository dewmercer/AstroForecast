// android/core/src/main/kotlin/org/davemercer/astroforecast/core/astronomy/NightCalendar.kt
//
// Purpose:
//   Night windows for a place: dusk to dawn, with astronomical and nautical twilight, and Unix-time
//   helpers.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.astronomy

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToLong

// Port of Astronomy/NightCalendar.swift via NightCalendar.cs, with java.time in place of NodaTime.

/** How dark a night gets. */
enum class Darkness {
    /** The Sun goes below −18°. */
    Astronomical,
    /** The Sun goes below −12° but not −18°. */
    Nautical,
    /** The Sun never goes below −12°. */
    None,
}

/**
 * A noon-to-noon block in the place's time zone, named after its evening.
 *
 * @property eveningDate Year, month and day of the evening, in `timeZone`.
 * @property start Local noon on the evening date.
 * @property end Local noon on the following day.
 * @property timeZone The place's time zone.
 * @property darkness How dark the night gets.
 * @property darkInterval When the Sun is below −18° (`.astronomical`) or −12° (`.nautical`); null for `.none`.
 * @property darkHours Top-of-hour instants in [start, end) when the Sun is below the horizon.
 */
data class NightWindow(
    val eveningDate: LocalDate,
    val start: Double,
    val end: Double,
    val timeZone: ZoneId,
    val darkness: Darkness,
    val darkInterval: Interval?,
    val darkHours: List<Double>,
) {
    /**
     * The midnight inside the night, Unix seconds: the start of the following day, in [timeZone]. Where the clocks go
     * forward at midnight, the first moment of that day.
     */
    val midnight: Double get() = eveningDate.plusDays(1).atStartOfDay(timeZone).toEpochSecond().toDouble()

    /**
     * Whether the night has reached its morning, so it reads "This Morning" rather than "Tonight".
     *
     * @param now The current time, Unix seconds.
     * @return True from [midnight] until the night ends at noon.
     */
    fun isMorning(now: Double): Boolean = midnight <= now && now < end
}

/** Unix seconds ⇄ java.time, to the microsecond (as NodaTime ticks were in C#, finer than any value the Kit produces). */
object UnixTime {
    /**
     * A Unix time as an instant.
     *
     * @param unixSeconds Seconds since 1970.
     * @return The instant, to the nanosecond.
     */
    fun toInstant(unixSeconds: Double): Instant {
        val micros = (unixSeconds * 1_000_000).roundToLong()
        return Instant.ofEpochSecond(Math.floorDiv(micros, 1_000_000L), Math.floorMod(micros, 1_000_000L) * 1000)
    }

    /**
     * A zoned time as Unix seconds.
     *
     * @param zoned The zoned time.
     * @return Seconds since 1970.
     */
    fun toUnix(zoned: ZonedDateTime): Double = toUnix(zoned.toInstant())

    /**
     * An instant as Unix seconds.
     *
     * @param instant The instant.
     * @return Seconds since 1970.
     */
    fun toUnix(instant: Instant): Double = instant.epochSecond + instant.nano / 1e9

    /**
     * A Unix time in a zone.
     *
     * @param unixSeconds Seconds since 1970.
     * @param zone The zone.
     * @return The zoned date and time.
     */
    fun zoned(unixSeconds: Double, zone: ZoneId): ZonedDateTime = toInstant(unixSeconds).atZone(zone)

    /**
     * Whole seconds, for times that are already integral.
     *
     * @param unixSeconds Seconds since 1970.
     * @return The whole seconds, rounded down.
     */
    fun floorSeconds(unixSeconds: Double): Long = floor(unixSeconds).toLong()
}

/** Builds night windows for a place. */
object NightCalendar {
    /** The Sun's altitude below which it is astronomically dark, degrees. */
    private const val ASTRONOMICAL_THRESHOLD = -18.0
    /** The Sun's altitude below which it is nautically dark, degrees. */
    private const val NAUTICAL_THRESHOLD = -12.0
    /** How often the Sun's altitude is sampled, seconds. */
    private const val SAMPLE_STEP = 600.0
    /** How closely each twilight crossing is bisected, seconds. */
    private const val CROSSING_PRECISION = 60.0

    /**
     * [count] consecutive nights, the first being the noon-to-noon block containing [now].
     *
     * @param now The current time.
     * @param count How many nights (a negative count gives none).
     * @param timeZone The place's time zone.
     * @param coordinate The place.
     * @return The windows, earliest first.
     */
    fun nights(now: Double, count: Int, timeZone: ZoneId, coordinate: Coordinate): List<NightWindow> {
        val firstNoon = noonStartingBlock(now, timeZone)
        // atZone resolves a gap by moving forward and an overlap to the earlier offset, as NodaTime's InZoneLeniently.
        val boundaries = (0..max(count, 0)).map { day -> UnixTime.toUnix(firstNoon.plusDays(day.toLong()).atZone(timeZone)) }
        return (1 until boundaries.size).map { i -> night(boundaries[i - 1], boundaries[i], timeZone, coordinate) }
    }

    /**
     * Local noon of the day [now] falls in, or of the previous day if [now] is before noon.
     *
     * @param now The current time.
     * @param timeZone The place's time zone.
     * @return The block's start.
     */
    private fun noonStartingBlock(now: Double, timeZone: ZoneId): LocalDateTime {
        val local = UnixTime.zoned(now, timeZone).toLocalDateTime()
        val noon = local.toLocalDate().atTime(LocalTime.NOON)
        return if (now < UnixTime.toUnix(noon.atZone(timeZone))) noon.minusDays(1) else noon
    }

    /**
     * Builds one night window: samples the Sun, classifies the darkness and finds the dark span and hours.
     *
     * @param start The window's start (local noon).
     * @param end Its end (the next local noon).
     * @param timeZone The place's time zone.
     * @param coordinate The place.
     * @return The window.
     */
    private fun night(start: Double, end: Double, timeZone: ZoneId, coordinate: Coordinate): NightWindow {
        /**
         * The Sun's altitude at the place.
         *
         * @param time The time, Unix seconds.
         * @return The altitude, degrees (-90 to 90).
         */
        fun altitude(time: Double) = Solar.altitude(time, coordinate)
        val samples = mutableListOf<Pair<Double, Double>>()
        var t = start
        while (t < end) {
            samples.add(t to altitude(t))
            t += SAMPLE_STEP
        }
        val lowest = samples.minOfOrNull { it.second } ?: 0.0

        val (darkness, threshold) = when {
            lowest < ASTRONOMICAL_THRESHOLD -> Darkness.Astronomical to ASTRONOMICAL_THRESHOLD
            lowest < NAUTICAL_THRESHOLD -> Darkness.Nautical to NAUTICAL_THRESHOLD
            else -> Darkness.None to null
        }

        val darkHours = mutableListOf<Double>()
        t = start
        while (t < end) {
            if (altitude(t) < 0) darkHours.add(t)
            t += 3600
        }

        return NightWindow(
            UnixTime.zoned(start, timeZone).toLocalDate(),
            start,
            end,
            timeZone,
            darkness,
            threshold?.let { darkInterval(it, samples, end, ::altitude) },
            darkHours,
        )
    }

    /**
     * From the first to the last sample below [threshold], each edge refined by bisection; an edge stays at
     * the window boundary when the Sun is already below the threshold there.
     *
     * @param threshold The Sun altitude that counts as dark, degrees.
     * @param samples The sampled instants and Sun altitudes, in order.
     * @param end The window's end.
     * @param altitude Computes the Sun's altitude at an instant.
     * @return The dark span, or null when no sample is below the threshold.
     */
    private fun darkInterval(
        threshold: Double,
        samples: List<Pair<Double, Double>>,
        end: Double,
        altitude: (Double) -> Double,
    ): Interval? {
        val first = samples.indexOfFirst { it.second < threshold }
        val last = samples.indexOfLast { it.second < threshold }
        if (first < 0 || last < 0) return null
        val isDark = { time: Double -> altitude(time) < threshold }

        val darkStart = if (first == 0) samples[0].first else crossing(samples[first - 1].first, samples[first].first, isDark)
        val darkEnd = if (last == samples.size - 1) end else crossing(samples[last + 1].first, samples[last].first, isDark)
        return Interval(darkStart, darkEnd)
    }

    /**
     * Bisects until within [CROSSING_PRECISION], returning the dark side.
     *
     * @param light An instant before the crossing (not dark).
     * @param dark An instant after it (dark).
     * @param isDark Tests whether an instant is dark.
     * @return The crossing, on the dark side.
     */
    private fun crossing(light: Double, dark: Double, isDark: (Double) -> Boolean): Double {
        var l = light
        var d = dark
        while (abs(d - l) > CROSSING_PRECISION) {
            val middle = (l + d) / 2
            if (isDark(middle)) d = middle else l = middle
        }
        return d
    }
}
