// android/core/src/main/kotlin/org/davemercer/astroforecast/core/widget/Widget.kt
//
// Purpose:
//   Widget logic shared with the app: which place a widget shows, night links and reload times.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.widget

import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.models.Place
import java.net.URI
import java.net.URISyntaxException
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import java.util.UUID

// Ports of Widget/WidgetPlace.swift, NightLink.swift and WidgetSchedule.swift.

/** Which place a widget shows. */
sealed class WidgetPlaceChoice {
    /** The place selected in the app. */
    data object SameAsApp : WidgetPlaceChoice()
    /** The device's current location. */
    data object CurrentLocation : WidgetPlaceChoice()
    /**
     * A saved place, by id.
     *
     * @property id The place's id.
     */
    data class Saved(val id: UUID) : WidgetPlaceChoice()
}

/** Resolves a widget's place choice to a place. */
object WidgetPlace {
    /**
     * Resolves a widget's place choice; null only when there are no places at all.
     *
     * @param choice The widget's choice.
     * @param current The current-location place, or null.
     * @param saved The saved places.
     * @param appSelected The id of the place selected in the app, or null.
     * @return The place to show; a missing saved place falls back to the app's.
     */
    fun resolve(choice: WidgetPlaceChoice, current: Place?, saved: List<Place>, appSelected: UUID?): Place? = when (choice) {
        WidgetPlaceChoice.SameAsApp -> sameAsApp(current, saved, appSelected)
        WidgetPlaceChoice.CurrentLocation -> current ?: saved.firstOrNull()
        is WidgetPlaceChoice.Saved -> saved.firstOrNull { it.id == choice.id } ?: sameAsApp(current, saved, appSelected)
    }

    /**
     * The app's selected place, else the current location, else the first saved place.
     *
     * @param current The current-location place, or null.
     * @param saved The saved places.
     * @param appSelected The app's selected id, or null.
     * @return The place, or null when there are none.
     */
    private fun sameAsApp(current: Place?, saved: List<Place>, appSelected: UUID?): Place? {
        if (appSelected != null) {
            if (current != null && current.id == appSelected) return current
            saved.firstOrNull { it.id == appSelected }?.let { return it }
        }
        return current ?: saved.firstOrNull()
    }
}

/**
 * A deep link to one night at one place: `astroforecast://night?place=<uuid>&date=yyyy-MM-dd`. The date is the
 * night's evening date in the place's time zone.
 *
 * @property placeId The place's id.
 * @property date The night's evening date.
 */
data class NightLink(val placeId: UUID, val date: LocalDate) {
    /**
     * The link as a URI, the place id in upper case as the Apple apps write it.
     *
     * @return "astroforecast://night?place=…&date=…".
     */
    fun toUri(): String = "astroforecast://night?place=${placeId.toString().uppercase()}&date=$date"

    /**
     * Whether a night is the one linked to: its start falls on the link's date in the zone.
     *
     * @param night The night.
     * @param timeZone The place's time zone.
     * @return True when it is.
     */
    fun matches(night: NightForecast, timeZone: ZoneId): Boolean = date == dayOf(night.window.start, timeZone)

    companion object {
        /** An ISO date, yyyy-MM-dd. */
        private val DATE = Regex("""\d{4}-\d{2}-\d{2}""")
        /** A UUID in its usual hyphenated form. */
        private val ID = Regex("""[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}""")

        /**
         * The link to the night starting at [nightStart].
         *
         * @param placeId The place's id.
         * @param nightStart The night's start, Unix seconds.
         * @param timeZone The place's time zone.
         * @return The link.
         */
        fun of(placeId: UUID, nightStart: Double, timeZone: ZoneId) = NightLink(placeId, dayOf(nightStart, timeZone))

        /**
         * Parses a link, rejecting another scheme or host, a missing or malformed place or date, and impossible
         * dates.
         *
         * @param uri The link's text.
         * @return The place and date, or null when the link isn't a valid night link.
         */
        fun parse(uri: String): NightLink? {
            val parsed = try {
                URI(uri)
            } catch (e: URISyntaxException) {
                return null
            }
            if (parsed.scheme != "astroforecast" || parsed.host != "night") return null
            val items = (parsed.rawQuery ?: return null).split('&').mapNotNull {
                val pair = it.split('=', limit = 2)
                if (pair.size == 2) pair[0] to pair[1] else null
            }
            val place = items.firstOrNull { it.first == "place" }?.second ?: return null
            val date = items.firstOrNull { it.first == "date" }?.second ?: return null
            if (!ID.matches(place) || !DATE.matches(date)) return null
            return try {
                // LocalDate.parse rejects impossible dates such as 2026-02-30.
                NightLink(UUID.fromString(place), LocalDate.parse(date))
            } catch (e: DateTimeException) {
                null
            }
        }

        /**
         * The local date of a moment in a zone.
         *
         * @param instant The moment, Unix seconds.
         * @param zone The zone.
         * @return The date.
         */
        private fun dayOf(instant: Double, zone: ZoneId): LocalDate = Instant.ofEpochSecond(instant.toLong()).atZone(zone).toLocalDate()
    }
}

/** When the widgets should reload during a night. */
object WidgetSchedule {
    /**
     * When the widget should reload: after [now], up to and including the next local noon. On the hour from
     * dusk - 2 h until dawn (the night's dark hours), every 3 h on the hour otherwise.
     *
     * @param now The current time, Unix seconds.
     * @param night The night shown.
     * @param timeZone The place's time zone.
     * @return The reload times, Unix seconds, in order.
     */
    fun reloadDates(now: Double, night: NightForecast, timeZone: ZoneId): List<Double> {
        val nowZoned = Instant.ofEpochMilli((now * 1000).toLong()).atZone(timeZone)
        var noon = nowZoned.toLocalDate().atTime(12, 0).atZone(timeZone)
        if (!noon.isAfter(nowZoned)) noon = nowZoned.toLocalDate().plusDays(1).atTime(12, 0).atZone(timeZone)
        val firstHour = nowZoned.truncatedTo(ChronoUnit.HOURS).plusHours(1)

        val dusk = night.hours.firstOrNull()?.time
        val last = night.hours.lastOrNull()?.time
        val band = if (dusk != null && last != null) {
            val start = Instant.ofEpochSecond((dusk - 7200).toLong()).atZone(timeZone).truncatedTo(ChronoUnit.HOURS)
            seconds(start)..(last + 3600)
        } else {
            null
        }

        val dates = sortedSetOf(seconds(noon))
        var time: ZonedDateTime = firstHour
        while (time.isBefore(noon)) {
            val t = seconds(time)
            if (band?.contains(t) == true || time.hour % 3 == 0) dates.add(t)
            time = time.plusHours(1)
        }
        return dates.filter { it > now }
    }

    /**
     * A zoned time as Unix seconds.
     *
     * @param time The zoned time.
     * @return Unix seconds.
     */
    private fun seconds(time: ZonedDateTime) = time.toEpochSecond().toDouble()
}
