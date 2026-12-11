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
    data object SameAsApp : WidgetPlaceChoice()
    data object CurrentLocation : WidgetPlaceChoice()
    data class Saved(val id: UUID) : WidgetPlaceChoice()
}

object WidgetPlace {
    /** Resolves a widget's place choice; null only when there are no places at all. */
    fun resolve(choice: WidgetPlaceChoice, current: Place?, saved: List<Place>, appSelected: UUID?): Place? = when (choice) {
        WidgetPlaceChoice.SameAsApp -> sameAsApp(current, saved, appSelected)
        WidgetPlaceChoice.CurrentLocation -> current ?: saved.firstOrNull()
        is WidgetPlaceChoice.Saved -> saved.firstOrNull { it.id == choice.id } ?: sameAsApp(current, saved, appSelected)
    }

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
 */
data class NightLink(val placeId: UUID, val date: LocalDate) {
    fun toUri(): String = "astroforecast://night?place=${placeId.toString().uppercase()}&date=$date"

    fun matches(night: NightForecast, timeZone: ZoneId): Boolean = date == dayOf(night.window.start, timeZone)

    companion object {
        private val DATE = Regex("""\d{4}-\d{2}-\d{2}""")
        private val ID = Regex("""[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}""")

        fun of(placeId: UUID, nightStart: Double, timeZone: ZoneId) = NightLink(placeId, dayOf(nightStart, timeZone))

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

        private fun dayOf(instant: Double, zone: ZoneId): LocalDate = Instant.ofEpochSecond(instant.toLong()).atZone(zone).toLocalDate()
    }
}

object WidgetSchedule {
    /**
     * When the widget should reload: after [now], up to and including the next local noon. On the hour from
     * dusk - 2 h until dawn (the night's dark hours), every 3 h on the hour otherwise.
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

    private fun seconds(time: ZonedDateTime) = time.toEpochSecond().toDouble()
}
