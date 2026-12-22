// android/core/src/main/kotlin/org/davemercer/astroforecast/core/forecast/NightRatingOptions.kt
//
// Purpose:
//   Observation windows and the night rating options: which hours count and how a night is scored from
//   them.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.forecast

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId

// Port of Forecast/NightRatingOptions.swift via NightRatingOptions.cs.

/**
 * A span of the night the user can observe in, in whole local hours of the place. 19 to 24 covers the hours starting
 * 19:00 to 23:00; an end at or before the start runs past midnight (22 to 2 covers 22:00 to 01:00), and an end equal
 * to the start covers the whole day. Hours are clamped: the start to 0–23, the end to 1–24 (24 is midnight).
 *
 * @param startHour The opening hour; clamped to 0–23.
 * @param endHour The closing hour; clamped to 1–24.
 */
@Serializable(with = ObservationWindowSerializer::class)
class ObservationWindow(startHour: Int, endHour: Int) {
    /** The hour the window opens, 0–23. */
    val startHour: Int = startHour.coerceIn(0, 23)
    /** The hour it closes, 1–24 (24 is midnight). */
    val endHour: Int = endHour.coerceIn(1, 24)

    /** How many hours the window covers, 1–24. */
    val length: Int get() = wrapped(endHour - startHour).let { if (it == 0) 24 else it }

    /**
     * Whether the hour starting at [hour] (0–23) lies in the window.
     *
     * @param hour The hour, 0–23.
     * @return True when it is in the window.
     */
    fun contains(hour: Int): Boolean = wrapped(hour - startHour) < length

    /**
     * Equal when both hours are equal.
     *
     * @param other The other object.
     * @return True when it is a window with the same hours.
     */
    override fun equals(other: Any?) = other is ObservationWindow && other.startHour == startHour && other.endHour == endHour
    /**
     * A hash of both hours.
     *
     * @return The hash.
     */
    override fun hashCode() = startHour * 31 + endHour
    /**
     * The window as text, for debugging.
     *
     * @return "ObservationWindow(start, end)".
     */
    override fun toString() = "ObservationWindow($startHour, $endHour)"

    /**
     * Wraps an hour count into 0–23.
     *
     * @param hours Any number of hours.
     * @return The hours wrapped into 0–23.
     */
    private fun wrapped(hours: Int) = ((hours % 24) + 24) % 24
}

/**
 * Stored as `{"startHour": 19, "endHour": 24}`, read through the clamping constructor.
 *
 * @property startHour The opening hour.
 * @property endHour The closing hour.
 */
@Serializable
private class ObservationWindowSurrogate(val startHour: Int, val endHour: Int)

/** Encodes a window as an object with its two hours, through the surrogate. */
internal object ObservationWindowSerializer : kotlinx.serialization.KSerializer<ObservationWindow> {
    /** The surrogate's descriptor. */
    override val descriptor = ObservationWindowSurrogate.serializer().descriptor
    /**
     * Writes the window's hours.
     *
     * @param encoder The encoder.
     * @param value The window.
     */
    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: ObservationWindow) =
        encoder.encodeSerializableValue(ObservationWindowSurrogate.serializer(), ObservationWindowSurrogate(value.startHour, value.endHour))
    /**
     * Reads a window's hours; they are clamped as in the constructor.
     *
     * @param decoder The decoder.
     * @return The window.
     */
    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): ObservationWindow =
        decoder.decodeSerializableValue(ObservationWindowSurrogate.serializer()).let { ObservationWindow(it.startHour, it.endHour) }
}

/**
 * How the user observes, which decides the hours a night's scores are taken from.
 * @property windows the spans of the night to rate, at most [MAXIMUM_WINDOWS]; empty rates the whole night.
 * @property ignoreTwilight leave twilight hours out of the scores: the user observes only in full dark.
 * @property consecutiveHours the run of hours a night is scored by. 1 scores by the best window ([BestWindow.find]);
 * more scores by the best average over that many consecutive rated hours, and a window without such a run has no score.
 */
@Serializable
data class NightRatingOptions(
    val windows: List<ObservationWindow> = emptyList(),
    val ignoreTwilight: Boolean = false,
    val consecutiveHours: Int = 1,
) {
    /**
     * A copy with the windows and hours kept in range.
     *
     * @return The normalized options.
     */
    fun normalized(): NightRatingOptions = copy(
        windows = windows.take(MAXIMUM_WINDOWS),
        consecutiveHours = consecutiveHours.coerceIn(MINIMUM_CONSECUTIVE_HOURS, MAXIMUM_CONSECUTIVE_HOURS),
    )

    /**
     * Whether the hour starting at [time] lies in one of the windows (always, with none).
     *
     * @param time The hour's start.
     * @param zone The place's time zone, which the windows' hours are read in.
     * @return True when the hour is in a window or there are none.
     */
    fun isInWindows(time: Double, zone: ZoneId): Boolean {
        if (windows.isEmpty()) return true
        val hour = hourOf(time, zone)
        return windows.any { it.contains(hour) }
    }

    /**
     * [items] split by window, in window order and keeping their own order; with no windows, all of them as one. An
     * item in two overlapping windows is in both.
     *
     * @param items The items (hours), in order.
     * @param time Reads an item's hour start.
     * @param zone The place's time zone.
     * @return One list per window, or a single list of everything with no windows.
     */
    fun <T> hoursByWindow(items: List<T>, time: (T) -> Double, zone: ZoneId): List<List<T>> {
        if (windows.isEmpty()) return listOf(items)
        val hours = items.map { hourOf(time(it), zone) }
        return windows.map { window -> items.filterIndexed { i, _ -> window.contains(hours[i]) } }
    }

    companion object {
        /** The most observation windows a user can set. */
        const val MAXIMUM_WINDOWS = 2
        /** The fewest consecutive hours a night can be scored by. */
        const val MINIMUM_CONSECUTIVE_HOURS = 1
        /** The most consecutive hours a night can be scored by. */
        const val MAXIMUM_CONSECUTIVE_HOURS = 8
        /** Deep sky is in twilight while the Sun is at or above this altitude, in degrees (astronomical twilight). */
        const val DEEP_SKY_TWILIGHT_ALTITUDE = -18.0
        /** Planets are in twilight while the Sun is at or above this altitude, in degrees (civil twilight). */
        const val PLANETARY_TWILIGHT_ALTITUDE = -6.0

        /**
         * The local hour of day a time falls in.
         *
         * @param time The moment, Unix seconds.
         * @param zone The time zone.
         * @return The hour, 0–23.
         */
        private fun hourOf(time: Double, zone: ZoneId): Int =
            Instant.ofEpochMilli(Math.round(time * 1000)).atZone(zone).hour
    }
}
