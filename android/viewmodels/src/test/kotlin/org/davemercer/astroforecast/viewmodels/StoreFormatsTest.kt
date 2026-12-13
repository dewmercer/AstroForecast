// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/StoreFormatsTest.kt
//
// Purpose:
//   Tests for the app store and the formats.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.notifications.ScoreKind
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File
import java.nio.file.Files
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale
import java.util.UUID

/** Places and folders the view model tests share. */
object TestPlaces {
    /** London. */
    val london = Place(UUID.fromString("11111111-1111-1111-1111-111111111111"), "London", Coordinate.create(51.5072, -0.1276)!!)
    /**
     * A fresh folder in the temporary folder.
     *
     * @return The folder.
     */
    fun directory(): File = Files.createTempDirectory("AFStore").toFile()
}

// Ported from ViewModelTests.cs (AppStoreTests) and PlacesSettingsTests.cs.
/** Tests for the app store: places, settings, sent alerts and their files. */
class AppStoreTest {
    /** Test: Round Trips Places And Selection. */
    @Test
    fun roundTripsPlacesAndSelection() {
        val directory = TestPlaces.directory()
        val store = AppStore(directory)
        val paris = Place(UUID.randomUUID(), "Paris", Coordinate.create(48.856613, 2.352222)!!)
        store.addPlace(TestPlaces.london)
        store.addPlace(paris)
        store.updateCurrentLocation(Coordinate.create(40.712776, -74.005974)!!, "New York")
        store.selectedPlaceId = paris.id
        val rule = NotificationRule(true, paris.id, ScoreKind.DeepSky, Rating.Excellent, 19, 30)
        store.updateSettings { it.copy(speedUnit = SpeedUnit.Knots, timeDisplay = TimeDisplay.Utc, ignoreMoonForDeepSky = true, notificationRule = rule) }

        val reopened = AppStore(directory)
        assertEquals(listOf("London", "Paris"), reopened.saved.map { it.name })
        assertEquals(Coordinate.create(48.86, 2.35), reopened.saved[1].coordinate)
        assertEquals(paris.id, reopened.saved[1].id)
        assertEquals("New York", reopened.current!!.name)
        assertTrue(reopened.current!!.isCurrentLocation)
        assertEquals(Coordinate.create(40.71, -74.01), reopened.current!!.coordinate)
        assertEquals(paris.id, reopened.selectedPlaceId)
        assertEquals(SpeedUnit.Knots, reopened.settings.value.speedUnit)
        assertNull(reopened.settings.value.temperatureUnit)
        assertEquals(TimeDisplay.Utc, reopened.settings.value.timeDisplay)
        assertTrue(reopened.settings.value.ignoreMoonForDeepSky)
        assertEquals(rule, reopened.settings.value.notificationRule)

        reopened.deletePlace(paris.id)
        assertEquals(listOf("London"), AppStore(directory).saved.map { it.name })
    }

    /** Test: Starts Empty On AMissing Or Corrupt File. */
    @Test
    fun startsEmptyOnAMissingOrCorruptFile() {
        val directory = TestPlaces.directory()
        File(directory, "places.json").writeText("{ not json")
        File(directory, "settings.json").writeText("""{"timeDisplay":"mars"}""")
        val store = AppStore(directory)
        assertTrue(store.saved.isEmpty())
        assertNull(store.current)
        assertEquals(AppSettings(), store.settings.value)
    }

    /** Review Focus 3: no fix and no saved places means nothing to forecast, not a crash. */
    @Test
    fun emptyStoreHasNoSelectedPlace() {
        val store = AppStore(TestPlaces.directory())
        assertNull(store.selectedPlace)
        assertTrue(store.allPlaces.isEmpty())
        store.selectedPlaceId = UUID.randomUUID()
        assertNull(store.selectedPlace)
    }

    /** Test: Writes Invariant Numbers Under AFrench Locale. */
    @Test
    fun writesInvariantNumbersUnderAFrenchLocale() {
        val saved = Locale.getDefault()
        Locale.setDefault(Locale.FRANCE)
        try {
            val directory = TestPlaces.directory()
            AppStore(directory).addPlace(TestPlaces.london)
            assertTrue("51.51" in File(directory, "places.json").readText())
            assertEquals(51.51, AppStore(directory).saved[0].coordinate.latitude)
        } finally {
            Locale.setDefault(saved)
        }
    }

    /** Test: Current Location Is Rounded Before Storage. */
    @Test
    fun currentLocationIsRoundedBeforeStorage() {
        val directory = TestPlaces.directory()
        val store = AppStore(directory)
        store.updateCurrentLocation(Coordinate.create(51.50723, -0.12764)!!, "Here")
        val id = store.current!!.id
        val json = File(directory, "places.json").readText()
        assertTrue("51.51" in json && "-0.13" in json, json)
        assertFalse("51.507" in json, json)
        store.updateCurrentLocation(Coordinate.create(51.6, -0.2)!!, "Moved")
        assertEquals(id, store.current!!.id, "a new fix keeps the id, so the selection survives")
        store.clearCurrentLocation()
        assertNull(AppStore(directory).current)
    }

    /** Test: Renames Reorders And Clamps Bortle. */
    @Test
    fun renamesReordersAndClampsBortle() {
        val store = AppStore(TestPlaces.directory())
        val a = Place(UUID.randomUUID(), "A", Coordinate.create(1.0, 1.0)!!)
        val b = Place(UUID.randomUUID(), "B", Coordinate.create(2.0, 2.0)!!)
        val c = Place(UUID.randomUUID(), "C", Coordinate.create(3.0, 3.0)!!)
        listOf(a, b, c).forEach(store::addPlace)
        store.movePlace(2, 0)
        assertEquals(listOf("C", "A", "B"), store.saved.map { it.name })
        store.renamePlace(a.id, "Garden")
        store.setBortle(b.id, 12)
        assertEquals("Garden", store.saved[1].name)
        assertEquals(9, store.saved[2].bortle)
        store.setBortle(b.id, null)
        assertNull(store.saved[2].bortle)
        assertEquals(store.saved[0], store.savedPlaceNear(Coordinate.create(3.001, 2.999)!!))
    }

    /** Test: Selected Place Falls Back After Delete. */
    @Test
    fun selectedPlaceFallsBackAfterDelete() {
        val store = AppStore(TestPlaces.directory())
        val paris = Place(UUID.randomUUID(), "Paris", Coordinate.create(48.85, 2.35)!!)
        store.addPlace(TestPlaces.london)
        store.addPlace(paris)
        store.selectedPlaceId = paris.id
        assertEquals("Paris", store.selectedPlace!!.name)
        store.deletePlace(paris.id)
        assertEquals("London", store.selectedPlace!!.name)
    }

    /** Test: Settings Changes Count Once And Use The Apple Unit Keys. */
    @Test
    fun settingsChangesCountOnceAndUseTheAppleUnitKeys() {
        val directory = TestPlaces.directory()
        val store = AppStore(directory)
        val before = store.changes.value
        store.updateSettings { it.copy(timeDisplay = TimeDisplay.Utc) }
        store.updateSettings { it.copy(timeDisplay = TimeDisplay.Utc) }
        store.updateSettings { it.copy(speedUnit = SpeedUnit.Knots, temperatureUnit = TemperatureUnit.Fahrenheit) }
        store.updateSettings { it.copy(clock = ClockFormat.TwentyFourHour, weatherModel = WeatherModel.Ukmo, coordinateFormat = CoordinateFormat.DegreesMinutesSeconds) }
        assertEquals(before + 3, store.changes.value)
        val json = File(directory, "settings.json").readText()
        assertTrue("\"speedUnit\":\"kn\"" in json.replace(" ", ""), json)
        assertTrue("\"temperatureUnit\":\"F\"" in json.replace(" ", ""), json)
        val reloaded = AppStore(directory).settings.value
        assertEquals(ClockFormat.TwentyFourHour, reloaded.clock)
        assertEquals(WeatherModel.Ukmo, reloaded.weatherModel)
        assertEquals(CoordinateFormat.DegreesMinutesSeconds, reloaded.coordinateFormat)
    }

    /** Test: Sent Night Keys Keep The Latest Fourteen. */
    @Test
    fun sentNightKeysKeepTheLatestFourteen() {
        val directory = TestPlaces.directory()
        val store = AppStore(directory)
        (1..16).forEach { store.recordSent("K$it") }
        store.recordSent("K16")
        assertEquals((3..16).map { "K$it" }, AppStore(directory).sentNightKeys)
        store.clearSentNightKeys()
        assertTrue(store.sentNightKeys.isEmpty())
    }
}

/** Tests for the formats: times, dates, units and coordinates in each locale. */
class FormatsTest {
    /**
     * Formats for a locale and clock.
     *
     * @param locale The locale.
     * @param is24 Whether the phone is on a 24-hour clock; true by default.
     * @param clock The chosen clock, or null to follow the phone.
     * @return The formats.
     */
    private fun formats(locale: Locale, is24: Boolean = true, clock: ClockFormat? = null) =
        Formats(Text(SourceStrings, locale), DisplayContext(locale, is24, ZoneOffset.UTC), clock)

    /** 18:00 UTC on 10 December 2025. */
    private val sixPm = 1_765_389_600.0 // 2025-12-10 18:00 UTC
    /** UTC. */
    private val utc = ZoneId.of("UTC")

    /** Test: Apple Format Fills Specifiers. */
    @Test
    fun appleFormatFillsSpecifiers() {
        assertEquals("Cloud 80%", AppleFormat.apply(Locale.UK, "Cloud %lld%%", 80))
        assertEquals("Moon 78% · rises 21:40", AppleFormat.apply(Locale.UK, "Moon %@ · %@", "78%", "rises 21:40"))
        assertEquals("b a", AppleFormat.apply(Locale.UK, "%2\$@ %1\$@", "a", "b"))
        // The generated Android resources hold Java specifiers: the same helper fills them.
        assertEquals("b de a", AppleFormat.apply(Locale.FRANCE, "%2\$s de %1\$s", "a", "b"))
        assertEquals("Nuages 80 %", AppleFormat.apply(Locale.FRANCE, "Nuages %d %%", 80))
    }

    /** Test: Resource Names Match The Generator. */
    @Test
    fun resourceNamesMatchTheGenerator() {
        assertEquals("s_0e91610117029a62", StringKey.name("Refresh"))
        assertEquals("s_ca31a603705d00e5", StringKey.name("Cloud %lld%%"))
    }

    /** Test: Coordinates Format As Degrees Minutes Seconds. */
    @Test
    fun coordinatesFormatAsDegreesMinutesSeconds() {
        val f = formats(Locale.UK)
        val london = Coordinate.create(51.5072, -0.1276)!!
        assertEquals("51°30′26″N, 0°07′39″W", f.coordinate(london, CoordinateFormat.DegreesMinutesSeconds))
        assertEquals("51.51°, -0.13°", f.coordinate(london, CoordinateFormat.Decimal))
    }

    /** Review Focus 4: a comma-decimal locale formats with commas but never parses or stores them. */
    @Test
    fun germanLocaleUsesCommaDecimals() {
        val f = formats(Locale.GERMANY)
        assertEquals("51,51°, -0,13°", f.coordinate(Coordinate.create(51.5072, -0.1276)!!, CoordinateFormat.Decimal))
        assertEquals("1,2", f.aod(1.23))
        assertEquals("≈1,0–1,5″", f.arcseconds(1.0, 1.5))
        assertEquals("4", f.temperatureValue(3.5, TemperatureUnit.Celsius))
        assertEquals("-4", f.temperatureValue(-3.5, TemperatureUnit.Celsius))
    }

    /** Test: Twelve Hour Clock In Us Locale. */
    @Test
    fun twelveHourClockInUsLocale() {
        assertEquals("06:00 PM", formats(Locale.US, is24 = false).time(sixPm, utc))
        assertEquals("6 PM", formats(Locale.US, is24 = false).hour(sixPm, utc))
        assertEquals("18:00", formats(Locale.US, is24 = false, clock = ClockFormat.TwentyFourHour).time(sixPm, utc))
        assertEquals("18", formats(Locale.US, is24 = false, clock = ClockFormat.TwentyFourHour).hour(sixPm, utc))
        assertEquals("18:00", formats(Locale.UK).time(sixPm, utc))
        assertEquals("06:00 pm", formats(Locale.UK, clock = ClockFormat.TwelveHour).time(sixPm, utc).lowercase())
    }

    /** Test: Units Follow The Region Unless Chosen. */
    @Test
    fun unitsFollowTheRegionUnlessChosen() {
        assertEquals(SpeedUnit.MilesPerHour, DisplayContext(Locale.US, false).defaultSpeedUnit)
        assertEquals(TemperatureUnit.Fahrenheit, DisplayContext(Locale.US, false).defaultTemperatureUnit)
        assertEquals(SpeedUnit.MilesPerHour, DisplayContext(Locale.UK, true).defaultSpeedUnit)
        assertEquals(TemperatureUnit.Celsius, DisplayContext(Locale.UK, true).defaultTemperatureUnit)
        assertEquals(SpeedUnit.KilometersPerHour, DisplayContext(Locale.FRANCE, true).defaultSpeedUnit)
        val f = formats(Locale.UK)
        assertEquals(SpeedUnit.Knots, f.resolve(SpeedUnit.Knots))
        assertEquals("19 kn", f.speed(10.0, SpeedUnit.Knots))
        assertEquals("36 km/h", f.speed(10.0, SpeedUnit.KilometersPerHour))
        assertEquals("50", f.temperatureValue(10.0, TemperatureUnit.Fahrenheit))
    }

    /** Test: Dates Follow The Locales Order. */
    @Test
    fun datesFollowTheLocalesOrder() {
        val evening = java.time.LocalDate.of(2026, 12, 15)
        assertEquals("Tue 15 Dec", formats(Locale.UK).day(evening))
        assertEquals("Tue Dec 15", formats(Locale.US).day(evening))
    }

    /** Test: Zone Labels And Notes. */
    @Test
    fun zoneLabelsAndNotes() {
        val at = java.time.Instant.parse("2026-12-10T12:00:00Z")
        assertEquals("GMT", Formats.zoneLabel(ZoneId.of("Europe/London"), at))
        assertEquals("GMT+9", Formats.zoneLabel(ZoneId.of("Asia/Tokyo"), at))
        assertEquals("GMT+5:30", Formats.zoneLabel(ZoneId.of("Asia/Kolkata"), at))
        assertEquals("GMT-3", Formats.zoneLabel(ZoneId.of("America/Sao_Paulo"), at))
        val f = formats(Locale.UK)
        val now = at.epochSecond.toDouble()
        assertEquals("Times are UTC.", f.timeZoneNote(ZoneId.of("Asia/Tokyo"), TimeDisplay.Utc, now))
        assertNull(f.timeZoneNote(ZoneId.of("Europe/London"), TimeDisplay.Local, now))
        assertTrue(f.timeZoneNote(ZoneId.of("Asia/Tokyo"), TimeDisplay.Local, now)!!.startsWith("Times are the place’s local time ("))
    }

    /** Test: Score Text Names Ratings And Reasons. */
    @Test
    fun scoreTextNamesRatingsAndReasons() {
        val f = formats(Locale.UK)
        val s = ScoreText(Text(SourceStrings, Locale.UK), f)
        assertEquals("Excellent", s.ratingLabel(Rating.Excellent))
        assertEquals("4 of 5", s.dots(Rating.Good))
        assertEquals("Cloud 80%", s.reason(org.davemercer.astroforecast.core.seeing.LimitingFactor.cloud(80), NightScoreKind.DeepSky, SpeedUnit.MilesPerHour))
        assertEquals("Clear and dark", s.reason(org.davemercer.astroforecast.core.seeing.LimitingFactor.NONE, NightScoreKind.DeepSky, SpeedUnit.MilesPerHour))
        assertEquals("Clear and steady", s.reason(org.davemercer.astroforecast.core.seeing.LimitingFactor.NONE, NightScoreKind.Planetary, SpeedUnit.MilesPerHour))
    }
}
