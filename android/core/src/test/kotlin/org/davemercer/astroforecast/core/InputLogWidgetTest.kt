// android/core/src/test/kotlin/org/davemercer/astroforecast/core/InputLogWidgetTest.kt
//
// Purpose:
//   Tests for the coordinate parser, the observing log and the widget logic.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.MoonNight
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.forecast.Confidence
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.input.CoordinateParser
import org.davemercer.astroforecast.core.log.AccuracyKind
import org.davemercer.astroforecast.core.log.LogAccuracy
import org.davemercer.astroforecast.core.log.LogEntry
import org.davemercer.astroforecast.core.log.ObservingLog
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.seeing.LimitingFactor
import org.davemercer.astroforecast.core.widget.NightLink
import org.davemercer.astroforecast.core.widget.WidgetPlace
import org.davemercer.astroforecast.core.widget.WidgetPlaceChoice
import org.davemercer.astroforecast.core.widget.WidgetSchedule
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import org.junit.jupiter.params.provider.ValueSource
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.UUID
import kotlin.math.abs

// Ported from CoordinateParserTests.swift (via ModelsTests.cs).
/** Tests for the coordinate parser. */
class CoordinateParserTest {
    companion object {
        /**
         * Coordinate text the parser accepts, with the latitude and longitude it reads.
         *
         * @return The cases, as (text, latitude, longitude).
         */
        @JvmStatic
        fun accepted() = listOf(
            Arguments.of("51.5074, -0.1278", 51.5074, -0.1278),
            Arguments.of("51.5074 -0.1278", 51.5074, -0.1278),
            Arguments.of("48,8566; 2,3522", 48.8566, 2.3522),
            Arguments.of("48,8566 2,3522", 48.8566, 2.3522),
            Arguments.of("48,8566, 2,3522", 48.8566, 2.3522),
            Arguments.of("33.8688 S, 151.2093 E", -33.8688, 151.2093),
            Arguments.of("33.8688 s, 151.2093 e", -33.8688, 151.2093),
            Arguments.of("N 40° 26.767' W 79° 58.933'", 40.44612, -79.98222),
            Arguments.of("51°30'26\"N 0°7'39\"W", 51.50722, -0.1275),
            Arguments.of("40°26′46″N 79°58′56″W", 40.44611, -79.98222),
            Arguments.of("151.2093 E 33.8688 S", -33.8688, 151.2093),
            Arguments.of("40° 26.767′ N 79° 58.933′ W", 40.44612, -79.98222),
        )
    }

    /**
     * Test: Parses Accepted Forms.
     *
     * @param input The text typed.
     * @param lat The latitude expected.
     * @param lon The longitude expected.
     */
    @ParameterizedTest
    @MethodSource("accepted")
    fun parsesAcceptedForms(input: String, lat: Double, lon: Double) {
        val result = CoordinateParser.parse(input)
        assertNotNull(result, input)
        assertTrue(abs(result!!.latitude - lat) < 1e-4)
        assertTrue(abs(result.longitude - lon) < 1e-4)
    }

    /**
     * Test: Rejects Invalid Input.
     *
     * @param text Text that isn't a valid coordinate.
     */
    @ParameterizedTest
    @ValueSource(strings = ["91, 0", "0, 181", "Paris", "", "51.5", "51°70'N 0°W", "-33 S, 151 E", "151 E, 33 S, 5 N", "51.5.3, 2", "40 N, 50 N"])
    fun rejectsInvalidInput(text: String) = assertNull(CoordinateParser.parse(text))

    /** Review Focus 4: the comma decimals a French or German keyboard types, and DMS with typographic marks. */
    @Test
    fun parsesCommaDecimalAndDms() {
        val comma = CoordinateParser.parse("51,5072 -0,1276")!!
        assertEquals(51.5072, comma.latitude, 1e-9)
        assertEquals(-0.1276, comma.longitude, 1e-9)
        val dms = CoordinateParser.parse("51°30′26″N 0°7′39″W")!!
        assertEquals(51.50722, dms.latitude, 1e-4)
        assertEquals(-0.1275, dms.longitude, 1e-4)
    }
}

// Ported from ObservingLogTests.cs and LogAccuracyTests.swift.
/** Tests for the observing log: its JSON form, merging and the forecast accuracy summary. */
class ObservingLogTest {
    /**
     * An entry.
     *
     * @param id The entry's id; a new one by default.
     * @param day The day of December 2026; 1 by default.
     * @param modified The last edit, Unix seconds; 100 by default.
     * @param notes Free-form notes; empty by default.
     * @return The entry.
     */
    private fun entry(id: UUID = UUID.randomUUID(), day: Int = 1, modified: Double = 100.0, notes: String = "") =
        LogEntry(id, day * 86_400.0, "Home", modified, notes = notes)

    /** Test: Merge Keeps The Later Edit Of Each Entry. */
    @Test
    fun mergeKeepsTheLaterEditOfEachEntry() {
        val shared = UUID.randomUUID()
        val local = listOf(entry(shared, 2, 100.0, "old"), entry(day = 1, modified = 50.0))
        val remote = listOf(entry(shared, 2, 200.0, "new"), entry(day = 3, modified = 10.0))
        val merged = ObservingLog.merged(local, remote)
        assertEquals(3, merged.size)
        assertEquals("new", merged.first { it.id == shared }.notes)
        assertEquals(merged.map { it.date }.sortedDescending(), merged.map { it.date })
        assertEquals(merged, ObservingLog.merged(remote, local))
    }

    /** The Apple apps' JSON reads, sparse fields included, and round-trips. */
    @Test
    fun readsTheKitsJson() {
        val entries = ObservingLog.decode(
            """[{"id":"11111111-2222-3333-4444-555555555555","date":1800000000,"placeName":"Home","modified":1800000000,"seeing":5}]""",
        )!!
        val entry = entries.single()
        assertEquals("Home", entry.placeName)
        assertEquals(Rating.Excellent, entry.seeing)
        assertEquals("", entry.notes)
        assertEquals(entries, ObservingLog.decode(ObservingLog.encode(entries)))
        assertTrue("\"placeID\"" !in ObservingLog.encode(entries), "nulls are left out, as the Kit writes them")
        assertNull(ObservingLog.decode("not json"))
    }

    /**
     * An entry with these forecast scores and observed ratings.
     *
     * @param planetary The planetary score forecast, or null.
     * @param seeing The seeing observed, or null.
     * @param deepSky The deep-sky score forecast, or null.
     * @param transparency The transparency observed, or null.
     * @return The entry.
     */
    private fun rated(planetary: Rating? = null, seeing: Rating? = null, deepSky: Rating? = null, transparency: Rating? = null) =
        LogEntry(UUID.randomUUID(), 0.0, "Home", 0.0, forecastPlanetary = planetary, forecastDeepSky = deepSky, seeing = seeing, transparency = transparency)

    /** Planetary is compared with the seeing you rated, deep sky with the transparency; only nights with both. */
    @Test
    fun comparesEachScoreWithWhatWasSeen() {
        val accuracy = LogAccuracy.compute(
            listOf(
                rated(Rating.Good, Rating.Good, Rating.Excellent, Rating.Fair),
                rated(Rating.Excellent, Rating.Fair, Rating.Good, Rating.Fair),
                rated(Rating.Fair, Rating.Good),
                rated(Rating.Good),
                rated(seeing = Rating.Poor),
            ),
        )
        assertEquals(listOf(AccuracyKind.Planetary, AccuracyKind.DeepSky), accuracy.map { it.kind })
        val planetary = accuracy[0]
        assertEquals(listOf(3, 1, 2), listOf(planetary.count, planetary.exact, planetary.withinOne))
        assertEquals(1.0 / 3, planetary.bias, 1e-9)
        val deepSky = accuracy[1]
        assertEquals(listOf(2, 0, 1), listOf(deepSky.count, deepSky.exact, deepSky.withinOne))
        assertEquals(1.5, deepSky.bias)
        assertTrue(deepSky.runsHigh && !deepSky.runsLow && !planetary.runsHigh && !planetary.runsLow)
    }

    /** Test: Nothing To Compare Is Empty. */
    @Test
    fun nothingToCompareIsEmpty() =
        assertTrue(LogAccuracy.compute(listOf(rated(Rating.Good), rated(transparency = Rating.Bad))).isEmpty())
}

// Ported from WidgetLogicTests.swift.
/** Tests for the widgets' logic: which place a widget shows, night links and reload times. */
class WidgetLogicTest {
    /** A saved place. */
    private val a = Place(UUID.randomUUID(), "A", Coordinate.create(51.0, 0.0)!!)
    /** Another saved place. */
    private val b = Place(UUID.randomUUID(), "B", Coordinate.create(40.0, 3.0)!!)
    /** The current location. */
    private val here = Place(UUID.randomUUID(), "Here", Coordinate.create(10.0, 10.0)!!, isCurrentLocation = true)

    /** Test: Resolve Same As App. */
    @Test
    fun resolveSameAsApp() {
        assertEquals(b, WidgetPlace.resolve(WidgetPlaceChoice.SameAsApp, here, listOf(a, b), b.id))
        assertEquals(here, WidgetPlace.resolve(WidgetPlaceChoice.SameAsApp, here, listOf(a, b), here.id))
        assertEquals(here, WidgetPlace.resolve(WidgetPlaceChoice.SameAsApp, here, listOf(a, b), null))
        assertEquals(a, WidgetPlace.resolve(WidgetPlaceChoice.SameAsApp, null, listOf(a, b), UUID.randomUUID()))
    }

    /** Review Focus 5: a widget pinned to a place that was then deleted shows what the app shows. */
    @Test
    fun deletedFixedPlaceFallsBackToSameAsApp() {
        assertEquals(b, WidgetPlace.resolve(WidgetPlaceChoice.Saved(b.id), here, listOf(a, b), null))
        assertEquals(a, WidgetPlace.resolve(WidgetPlaceChoice.Saved(UUID.randomUUID()), here, listOf(a, b), a.id))
        assertEquals(a, WidgetPlace.resolve(WidgetPlaceChoice.Saved(UUID.randomUUID()), null, listOf(a, b), null))
    }

    /** Test: Resolve Current Without Fix Uses First Saved. */
    @Test
    fun resolveCurrentWithoutFixUsesFirstSaved() {
        assertEquals(here, WidgetPlace.resolve(WidgetPlaceChoice.CurrentLocation, here, listOf(a), a.id))
        assertEquals(a, WidgetPlace.resolve(WidgetPlaceChoice.CurrentLocation, null, listOf(a, b), b.id))
    }

    /** Test: Resolve No Places Is Null. */
    @Test
    fun resolveNoPlacesIsNull() {
        for (choice in listOf(WidgetPlaceChoice.SameAsApp, WidgetPlaceChoice.CurrentLocation, WidgetPlaceChoice.Saved(UUID.randomUUID()))) {
            assertNull(WidgetPlace.resolve(choice, null, emptyList(), null))
        }
    }

    /**
     * A local date and time in a zone as Unix seconds.
     *
     * @param zone The zone.
     * @param y The year.
     * @param m The month.
     * @param d The day of the month.
     * @param h The hour.
     * @param min The minute; 0 by default.
     * @return Unix seconds.
     */
    private fun local(zone: ZoneId, y: Int, m: Int, d: Int, h: Int, min: Int = 0) =
        LocalDateTime.of(y, m, d, h, min).atZone(zone).toEpochSecond().toDouble()

    /**
     * A night from local noon, with dark hours at these offsets (hours after noon, inclusive).
     *
     * @param zone The zone.
     * @param y The year.
     * @param m The month.
     * @param d The day of the month.
     * @param darkFrom The first dark hour's offset, or null for a night without dark hours.
     * @param darkTo The last dark hour's offset; 0 by default.
     * @return The night.
     */
    private fun night(zone: ZoneId, y: Int, m: Int, d: Int, darkFrom: Int?, darkTo: Int = 0): NightForecast {
        val start = local(zone, y, m, d, 12)
        val end = LocalDateTime.of(y, m, d, 12, 0).plusDays(1).atZone(zone).toEpochSecond().toDouble()
        val window = NightWindow(LocalDate.of(y, m, d), start, end, zone, if (darkFrom == null) Darkness.None else Darkness.Astronomical, null, emptyList())
        val hours = if (darkFrom == null) emptyList() else (darkFrom..darkTo).map { Builders.hour(start + it * 3600.0) }
        val score = NightScore(Rating.Good, null, LimitingFactor.NONE)
        return NightForecast(window, hours, score, score, Confidence.Normal, Confidence.Normal, 0.0, MoonNight(false, emptyList(), null))
    }

    /** London's time zone. */
    private val london = ZoneId.of("Europe/London")
    /** Sydney's time zone. */
    private val sydney = ZoneId.of("Australia/Sydney")

    /** Test: Schedule Hourly Through The Night. */
    @Test
    fun scheduleHourlyThroughTheNight() {
        val n = night(london, 2026, 12, 10, 6, 17)
        val dates = WidgetSchedule.reloadDates(local(london, 2026, 12, 10, 15), n, london)
        val expected = (16..23).map { local(london, 2026, 12, 10, it) } + (0..6).map { local(london, 2026, 12, 11, it) } +
            listOf(local(london, 2026, 12, 11, 9), local(london, 2026, 12, 11, 12))
        assertEquals(expected, dates)
    }

    /** Test: Schedule Three Hourly By Day. */
    @Test
    fun scheduleThreeHourlyByDay() {
        val n = night(london, 2026, 12, 10, 6, 17)
        assertEquals(listOf(local(london, 2026, 12, 10, 9), local(london, 2026, 12, 10, 12)), WidgetSchedule.reloadDates(local(london, 2026, 12, 10, 8), n, london))
    }

    /** Test: Schedule Uses Place Zone. */
    @Test
    fun scheduleUsesPlaceZone() {
        val n = night(sydney, 2026, 12, 10, 9, 16)
        val dates = WidgetSchedule.reloadDates(local(sydney, 2026, 12, 10, 13), n, sydney)
        assertEquals(local(sydney, 2026, 12, 11, 12), dates.last())
        assertTrue(local(sydney, 2026, 12, 10, 19) in dates)
        assertTrue(local(sydney, 2026, 12, 10, 20) in dates)
    }

    /** Test: Schedule Midnight Sun Has No Night Hourly. */
    @Test
    fun scheduleMidnightSunHasNoNightHourly() {
        val oslo = ZoneId.of("Europe/Oslo")
        val n = night(oslo, 2026, 6, 20, null)
        val expected = listOf(18, 21).map { local(oslo, 2026, 6, 20, it) } + listOf(0, 3, 6, 9, 12).map { local(oslo, 2026, 6, 21, it) }
        assertEquals(expected, WidgetSchedule.reloadDates(local(oslo, 2026, 6, 20, 15), n, oslo))
    }

    /** Test: Schedule During The Night Runs To Dawn Then Three Hourly. */
    @Test
    fun scheduleDuringTheNightRunsToDawnThenThreeHourly() {
        val n = night(london, 2026, 12, 10, 6, 17)
        val expected = listOf(3, 4, 5, 6, 9, 12).map { local(london, 2026, 12, 11, it) }
        assertEquals(expected, WidgetSchedule.reloadDates(local(london, 2026, 12, 11, 2, 30), n, london))
    }

    /** Review Focus 1: on the 25-hour night the schedule stays on local hours and ends at local noon. */
    @Test
    fun scheduleAcrossTheOctoberClockChange() {
        val n = night(london, 2026, 10, 24, 6, 18)
        val dates = WidgetSchedule.reloadDates(local(london, 2026, 10, 24, 20), n, london)
        assertEquals(local(london, 2026, 10, 25, 12), dates.last())
        assertEquals(dates.sorted(), dates)
        assertEquals(dates.size, dates.toSet().size)
        // 01:00 happens twice that night: both are reload times, an hour apart.
        val ones = dates.filter { java.time.Instant.ofEpochSecond(it.toLong()).atZone(london).hour == 1 }
        assertEquals(2, ones.size)
    }

    /** Test: Link Round Trips. */
    @Test
    fun linkRoundTrips() {
        val link = NightLink.of(UUID.randomUUID(), local(sydney, 2026, 12, 11, 12), sydney)
        assertEquals(link, NightLink.parse(link.toUri()))
        assertTrue(link.toUri().startsWith("astroforecast://night?"))
        assertTrue(link.toUri().endsWith("date=2026-12-11"))
    }

    /** Review Focus 1: the link names the evening of the 25-hour night, and opens that night. */
    @Test
    fun nightLinkRoundTripsOnDstNight() {
        val n = night(london, 2026, 10, 24, 6, 18)
        val link = NightLink.of(UUID.randomUUID(), n.window.start, london)
        assertEquals(LocalDate.of(2026, 10, 24), link.date)
        assertEquals(link, NightLink.parse(link.toUri()))
        assertTrue(link.matches(n, london))
    }

    /** Test: Link Date In Place Zone. */
    @Test
    fun linkDateInPlaceZone() {
        val link = NightLink.of(UUID.randomUUID(), local(sydney, 2026, 12, 11, 12), sydney)
        assertEquals(11, link.date.dayOfMonth)
        assertEquals(11, NightLink.of(UUID.randomUUID(), local(sydney, 2026, 12, 11, 5), sydney).date.dayOfMonth)
        val n = night(sydney, 2026, 12, 11, 9, 16)
        assertTrue(link.matches(n, sydney))
        assertFalse(NightLink.of(link.placeId, local(sydney, 2026, 12, 12, 12), sydney).matches(n, sydney))
    }

    /** Test: Link Rejects Junk. */
    @Test
    fun linkRejectsJunk() {
        val id = UUID.randomUUID().toString().uppercase()
        for (uri in listOf(
            "https://night?place=$id&date=2026-12-11", "astroforecast://night?date=2026-12-11",
            "astroforecast://night?place=nope&date=2026-12-11", "astroforecast://night?place=$id&date=2026-13-40",
            "astroforecast://night?place=$id&date=2026-02-30", "astroforecast://night?place=$id&date=tomorrow",
            "astroforecast://night?place=$id", "astroforecast://day?place=$id&date=2026-12-11",
        )) assertNull(NightLink.parse(uri), uri)
    }
}
