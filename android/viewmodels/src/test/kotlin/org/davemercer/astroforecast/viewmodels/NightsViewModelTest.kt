// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/NightsViewModelTest.kt
//
// Purpose:
//   Tests for the nights view model and the night detail.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.openmeteo.ForecastCache
import org.davemercer.astroforecast.core.openmeteo.HttpFetcher
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoDecoder
import org.davemercer.astroforecast.core.sky.ActiveShower
import org.davemercer.astroforecast.core.sky.DeepSkyCatalog
import org.davemercer.astroforecast.core.sky.DeepSkyVisibility
import org.davemercer.astroforecast.core.sky.MeteorShower
import org.davemercer.astroforecast.core.sky.Planet
import org.davemercer.astroforecast.core.sky.PlanetVisibility
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File
import java.io.IOException
import java.net.URI
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.util.Locale
import java.util.UUID
import kotlin.math.floor

/** Answers forecast and air-quality requests from the London fixtures, or fails when offline. */
class FixtureFetcher : HttpFetcher {
    /** Whether requests fail as if offline. */
    var offline = false
    /** How many requests were made. */
    var calls = 0
    /** Every weather forecast request, oldest first. */
    val forecastUrls = mutableListOf<String>()

    /**
     * Answers from the fixtures, recording forecast URLs.
     *
     * @param url The URL.
     * @return The fixture body.
     * @throws IOException Offline is set.
     */
    override suspend fun get(url: String): ByteArray {
        calls++
        val host = URI(url).host
        if (host == "api.open-meteo.com" && "hourly=cloud_cover&" !in url) forecastUrls.add(url)
        if (offline) throw IOException("offline")
        val one = read(if (host == "air-quality-api.open-meteo.com") "air-quality-london" else "forecast-london")
        val places = url.substringAfter("latitude=").substringBefore('&').split(',').size
        if (places == 1) return one
        val element = one.toString(Charsets.UTF_8)
        return ("[" + List(places) { element }.joinToString(",") + "]").toByteArray()
    }

    companion object {
        /**
         * Reads a fixture.
         *
         * @param name The file's name without .json.
         * @return Its bytes.
         */
        fun read(name: String): ByteArray = File(System.getProperty("fixtures.dir"), "$name.json").readBytes()

        /** The first hour of the London fixture. */
        val firstHour: Double get() = OpenMeteoDecoder.forecast(read("forecast-london")).hours[0].time
    }
}

/**
 * A store in a fresh folder, a client over the fixture fetcher, and a nights view model with a settable clock.
 *
 * @param withPlace Whether to save London first; true by default.
 */
class Harness(withPlace: Boolean = true) {
    /** A fresh folder in the temporary folder. */
    val directory: File = java.nio.file.Files.createTempDirectory("AFTest").toFile()
    /** The fixture fetcher. */
    val fetcher = FixtureFetcher()
    /** The current time, Unix seconds. */
    var now = FixtureFetcher.firstHour + 15 * 3600 // 15:00 London on the fixture's first day
    /** The app's saved state. */
    val store = AppStore(directory)
    /** The client under test. */
    val client = OpenMeteoClient(fetcher, ForecastCache(File(directory, "cache"))) { now }
    /** British English, 24-hour, on UTC. */
    val display = DisplayContext(Locale.UK, true, ZoneOffset.UTC)
    /** The nights view model under test. */
    val nights: NightsViewModel

    init {
        if (withPlace) store.addPlace(london)
        nights = NightsViewModel(client, store, SourceStrings, display, CoroutineScope(Dispatchers.Unconfined), Dispatchers.Unconfined) { now }
    }

    /**
     * Loads the selected place and waits for it.
     *
     * @param force Whether to force a refresh; false by default.
     */
    fun load(force: Boolean = false) = runBlocking { nights.load(force).join() }

    companion object {
        /** London, with a fixed id. */
        val london = Place(UUID.fromString("00000000-0000-0000-0000-000000000001"), "London", Coordinate.create(51.51, -0.13)!!)
    }
}

// Ported from ViewModelTests.cs (NightsViewModelTests, NightDetailTests) and NewFeatureTests.cs.
/** Tests for the nights view model: loading, refreshing, failures and selection. */
class NightsViewModelTest {
    /** Test: Shows Unavailable Without Cache. */
    @Test
    fun showsUnavailableWithoutCache() {
        val h = Harness()
        h.fetcher.offline = true
        h.load()
        assertEquals(NightsState.Unavailable, h.nights.state.value)
        assertEquals("You’re offline and there’s no saved forecast for this place yet.", h.nights.errorMessage.value)
        assertTrue(h.nights.nights.value.isEmpty())
    }

    /** Test: Prefetches The Other Places. */
    @Test
    fun prefetchesTheOtherPlaces() {
        val h = Harness()
        h.store.addPlace(Place(UUID.randomUUID(), "Paris", Coordinate.create(48.86, 2.35)!!))
        h.store.addPlace(Place(UUID.randomUUID(), "Rome", Coordinate.create(41.9, 12.5)!!))
        h.load()
        assertNull(h.nights.prefetch)
        assertFalse(h.fetcher.forecastUrls.any { ',' in it.substringAfter("latitude=").substringBefore('&') })

        h.nights.prefetchesOtherPlaces = true
        h.load(force = true)
        runBlocking { h.nights.prefetch!!.join() }
        assertTrue(h.fetcher.forecastUrls.any { "latitude=48.85,41.90&longitude=2.35,12.50" in it }, h.fetcher.forecastUrls.toString())
    }

    /** Review Focus 3: no location and no saved places is a state of its own, with no network call. */
    @Test
    fun noPlacesGivesNoPlaceState() {
        val h = Harness(withPlace = false)
        h.load()
        assertEquals(NightsState.NoPlace, h.nights.state.value)
        assertEquals(0, h.fetcher.calls)
    }

    /** Test: Marks Stale After Six Hours. */
    @Test
    fun marksStaleAfterSixHours() {
        val h = Harness()
        h.load()
        assertEquals(NightsState.Forecast, h.nights.state.value)
        assertFalse(h.nights.isStale.value)

        h.fetcher.offline = true
        h.now += 2 * 3600
        h.load()
        assertTrue(h.nights.isStale.value)
        assertFalse(h.nights.isDimmed.value)
        assertTrue(h.nights.staleBanner.value!!.startsWith("Offline — showing forecast from "))

        h.now += 4 * 3600 + 1
        h.load()
        assertTrue(h.nights.isStale.value)
        assertTrue(h.nights.isDimmed.value)

        h.fetcher.offline = false
        h.load(force = true)
        assertFalse(h.nights.isStale.value)
        assertFalse(h.nights.isDimmed.value)
        assertNull(h.nights.staleBanner.value)
    }

    /** Review Focus 2: offline with a 7-hour-old cache still shows the nights, with the banner. */
    @Test
    fun offlineShowsCachedForecastWithStaleBanner() {
        val h = Harness()
        h.load()
        h.fetcher.offline = true
        h.now += 7 * 3600
        // A new view model over the same store and cache, as after the app restarts offline.
        val reopened = NightsViewModel(h.client, AppStore(h.directory), SourceStrings, h.display, CoroutineScope(Dispatchers.Unconfined), Dispatchers.Unconfined) { h.now }
        runBlocking { reopened.load().join() }
        assertEquals(NightsState.Forecast, reopened.state.value)
        assertNotNull(reopened.staleBanner.value)
        assertTrue(reopened.isDimmed.value)
        assertTrue(reopened.nights.value.isNotEmpty())
    }

    /** Test: Defaults To Tonight First Night With Dark Hours. */
    @Test
    fun defaultsToTonightFirstNightWithDarkHours() {
        val h = Harness()
        h.load()
        val nights = h.nights.nights.value
        assertEquals(7, nights.size)
        val expected = NightForecast.defaultNight(null, nights.map { it.night })!!
        assertEquals(expected.id, h.nights.selectedNight.value!!.id)
        assertTrue(nights[0].isTonight)
        assertTrue(nights[0].title.startsWith("Tonight · "))
        assertEquals(expected.id, h.nights.detail.value!!.night.id)

        val later = nights[3]
        h.nights.selectNight(later.id)
        assertEquals(later.id, h.nights.detail.value!!.night.id)

        // Reloading the same place keeps the chosen night.
        h.load()
        assertEquals(later.id, h.nights.selectedNight.value!!.id)
    }

    /**
     * An open screen's first night turns from "Tonight" to "This Morning", with the morning's date, at midnight at the
     * place; the nights after it keep their dates and the chosen night stays chosen.
     */
    @Test
    fun saysThisMorningFromMidnight() {
        val h = Harness()
        h.load()
        val window = h.nights.nights.value[0].night.window
        val day = java.time.format.DateTimeFormatter.ofPattern("EEE d MMM", Locale.UK)
        val evening = window.eveningDate.format(day)
        val morning = window.eveningDate.plusDays(1).format(day)
        val second = h.nights.nights.value[1].title
        val chosen = h.nights.nights.value[2].id
        h.nights.selectNight(chosen)

        h.now = window.midnight - 1
        h.nights.updateForTime()
        assertEquals("Tonight · $evening", h.nights.nights.value[0].title)

        h.now = window.midnight
        h.nights.updateForTime()
        assertEquals("This Morning · $morning", h.nights.nights.value[0].title)
        assertEquals(second, h.nights.nights.value[1].title)
        assertEquals(chosen, h.nights.selectedNight.value!!.id)

        h.nights.selectNight(h.nights.nights.value[0].id)
        val detail = h.nights.detail.value!!
        assertEquals("This Morning · $morning", detail.title)
        assertTrue(detail.shareText!!.startsWith("This Morning · $morning · London"))
    }

    /** Test: Opens ANight From ALink. */
    @Test
    fun opensANightFromALink() {
        val h = Harness()
        h.load()
        val target = h.nights.nights.value.filter { it.hasHours }[2]
        val other = Harness(withPlace = true)
        runBlocking { other.nights.openNight(Harness.london.id, target.night.window.eveningDate).join() }
        assertEquals(target.night.window.eveningDate, other.nights.selectedNight.value!!.night.window.eveningDate)
        // An unknown place shows the default night of the selected place.
        runBlocking { other.nights.openNight(UUID.randomUUID(), target.night.window.eveningDate).join() }
        assertEquals(NightsState.Forecast, other.nights.state.value)
    }

    /** Test: Night Cards Show Scores Reasons And Windows. */
    @Test
    fun nightCardsShowScoresReasonsAndWindows() {
        val h = Harness()
        h.load()
        val tonight = h.nights.nights.value[0]
        assertEquals("Planetary", tonight.planetary.name)
        assertEquals("Deep sky", tonight.deepSky.name)
        assertTrue(tonight.planetary.rating in 1..5)
        assertTrue(tonight.planetary.reason.isNotEmpty())
        assertTrue(Regex("^(Dark|No full darkness|No darkness)").containsMatchIn(tonight.darknessLine))
        assertEquals(tonight.night.planetary.rating > Rating.Bad && tonight.night.planetary.window != null, tonight.planetary.bestWindow != null)
        assertTrue(h.nights.nights.value[4].isLowConfidence)
        assertEquals("Low confidence", h.nights.nights.value[4].lowConfidenceText)
    }

    /** Test: Bortle Caps The Shown Nights On Rebuild. */
    @Test
    fun bortleCapsTheShownNightsOnRebuild() {
        val h = Harness()
        h.load()
        val calls = h.fetcher.calls
        h.store.setBortle(Harness.london.id, 9)
        h.nights.rebuild()
        assertTrue(h.nights.nights.value.filter { it.hasHours }.all { it.night.deepSky.rating <= Rating.Poor })
        assertEquals(calls, h.fetcher.calls)
    }
}

/** Tests for the night detail: header lines, the hourly grid and What's up. */
class NightDetailTest {
    /** The Mac grid's rows, in order (NightDetailView.rows). */
    private val macRows = listOf(
        GridRowKind.Hour, GridRowKind.Planetary, GridRowKind.DeepSky, GridRowKind.Cloud, GridRowKind.CloudLow,
        GridRowKind.CloudMid, GridRowKind.CloudHigh, GridRowKind.Seeing, GridRowKind.Transparency, GridRowKind.Haze,
        GridRowKind.JetStream, GridRowKind.Wind, GridRowKind.Temperature, GridRowKind.DewPoint,
        GridRowKind.MoonAltitude, GridRowKind.MoonIllumination, GridRowKind.Dew,
    )

    /** Test: Rows Match Mac Grid. */
    @Test
    fun rowsMatchMacGrid() {
        val h = Harness()
        h.store.updateSettings { it.copy(speedUnit = SpeedUnit.KilometersPerHour, temperatureUnit = TemperatureUnit.Celsius) }
        h.load()
        val detail = h.nights.detail.value!!
        assertEquals(macRows, detail.rows.map { it.kind })
        assertEquals(
            listOf(
                "", "Planetary", "Deep sky", "Cloud", "Low cloud", "Mid cloud", "High cloud", "Seeing", "Transparency",
                "Haze (AOD)", "Jet (km/h)", "Wind (km/h)", "Temp (°C)", "Dew point (°C)", "Moon alt.", "Moon lit", "Dew on optics",
            ),
            detail.rows.map { it.title },
        )
        assertEquals(detail.night.hours.size, detail.columns.size)
        val hour = detail.night.hours[0]
        val column = detail.columns[0]
        assertEquals(macRows.size, column.cells.size)
        assertEquals(hour.planetary.rating.value.toString(), column.cells[1].text)
        assertEquals(hour.planetary.rating.value, column.cells[1].rating)
        assertEquals("${floor(hour.weather.cloudCover + 0.5).toInt()}%", column.cells[3].text)
        assertEquals(floor(hour.weather.windSpeed10m * 3.6 + 0.5).toInt().toString(), column.cells[11].text)
        assertTrue(column.cells[7].tooltip!!.startsWith("≈"))
        assertTrue(detail.columns.all { it.cells.size == macRows.size })

        val window = detail.night.planetary.window!!
        detail.columns.forEachIndexed { i, c ->
            val t = detail.night.hours[i].time
            assertEquals(detail.night.planetary.rating > Rating.Bad && t >= window.start && t < window.end, c.cells[1].isHighlighted)
        }
    }

    /** Test: Uses Miles Per Hour And Fahrenheit When Chosen. */
    @Test
    fun usesMilesPerHourAndFahrenheitWhenChosen() {
        val h = Harness()
        h.store.updateSettings { it.copy(speedUnit = SpeedUnit.MilesPerHour, temperatureUnit = TemperatureUnit.Fahrenheit) }
        h.load()
        val rows = h.nights.detail.value!!.rows.map { it.title }
        assertTrue("Wind (mph)" in rows)
        assertTrue("Temp (°F)" in rows)
    }

    /** The share text follows the Apple app's: title and place, a line per score, then the source. */
    @Test
    fun shareTextMatchesApple() {
        val h = Harness()
        h.load()
        val detail = h.nights.detail.value!!
        assertEquals("What's up", detail.skyHeading)
        assertTrue(detail.sky.isNotEmpty())
        assertTrue(detail.sky.filter { it.kind == SkyLineKind.Planet }.all { " · up " in it.text })
        val lines = detail.shareText!!.split('\n')
        assertEquals(detail.title + " · London", lines[0])
        assertTrue(lines[1].startsWith("Planetary: "))
        assertTrue(lines[2].startsWith("Deep sky: "))
        assertEquals("Astro Forecast · Weather data by Open-Meteo.com", lines.last())
    }

    /**
     * A UTC date and time as Unix seconds.
     *
     * @param year The year.
     * @param month The month.
     * @param day The day of the month.
     * @param hour The hour; 0 by default.
     * @return Unix seconds.
     */
    private fun utc(year: Int, month: Int, day: Int, hour: Int = 0) = LocalDateTime.of(year, month, day, hour, 0).toEpochSecond(ZoneOffset.UTC).toDouble()

    /** Test: Sky Text Matches The Apple Wording. */
    @Test
    fun skyTextMatchesTheAppleWording() {
        val text = Text(SourceStrings, Locale.UK)
        val sky = SkyText(text, Formats(text, DisplayContext(Locale.UK, true, ZoneOffset.UTC)))
        val geminids = ActiveShower(MeteorShower.Geminids, LocalDate.of(2026, 12, 14))
        assertEquals("Geminids · peak Mon 14 Dec · up to 150 an hour", sky.shower(geminids, LocalDate.of(2026, 12, 10)))
        assertEquals("Geminids · peak tonight · up to 150 an hour", sky.shower(geminids, LocalDate.of(2026, 12, 14)))
        val jupiter = PlanetVisibility(Planet.Jupiter, Interval(utc(2026, 12, 10, 21), utc(2026, 12, 11, 6)), 51.6, utc(2026, 12, 11, 4))
        assertEquals("Jupiter · up 21:00–06:00 · highest 52° at 04:00", sky.planet(jupiter, ZoneOffset.UTC))
        val andromeda = DeepSkyVisibility(DeepSkyCatalog.OBJECTS.first { it.id == "M31" }, 79.6, utc(2026, 12, 10, 19))
        assertEquals("M31 · galaxy · highest 80° at 19:00", sky.deepSky(andromeda, ZoneOffset.UTC))
        assertEquals("Southern Delta Aquariids", SkyText.name(MeteorShower.SouthernDeltaAquariids))
    }
}
