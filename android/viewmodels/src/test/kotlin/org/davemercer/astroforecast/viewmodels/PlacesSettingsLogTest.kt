// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/PlacesSettingsLogTest.kt
//
// Purpose:
//   Tests for the places, add-place, settings and log view models.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.runBlocking
import org.davemercer.astroforecast.core.log.AccuracyKind
import org.davemercer.astroforecast.core.log.LogAccuracy
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import org.davemercer.astroforecast.core.widget.WidgetPlace
import org.davemercer.astroforecast.core.widget.WidgetPlaceChoice
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File
import java.time.ZoneOffset
import java.util.Locale
import java.util.UUID

/**
 * A location service that answers with a set fix.
 *
 * @property fix The fix it answers with.
 */
class FakeLocation(var fix: LocationFix) : LocationService {
    /**
     * Answers with `Fix`.
     *
     * @return The fix.
     */
    override suspend fun locate(): LocationFix = fix
}

// Ported from PlacesSettingsTests.cs and NewFeatureTests.cs.
/** Tests for the places, add-place and settings view models. */
class PlacesSettingsTest {
    /** Paris, with a fixed id. */
    private val paris = Place(UUID.fromString("00000000-0000-0000-0000-000000000002"), "Paris", Coordinate.create(48.86, 2.35)!!)
    /** British English, 24-hour, on UTC. */
    private val enGb = DisplayContext(Locale.UK, true, ZoneOffset.UTC)

    /**
     * A places view model over the harness's store, with a fake location.
     *
     * @param h The harness.
     * @param fix The fix it answers with.
     * @return The view model.
     */
    private fun places(h: Harness, fix: LocationFix) = PlacesViewModel(h.store, FakeLocation(fix), SourceStrings, enGb)

    /** Test: Without Location Uses Saved Places. */
    @Test
    fun withoutLocationUsesSavedPlaces() {
        val h = Harness()
        h.store.addPlace(paris)
        h.store.updateCurrentLocation(Coordinate.create(40.71, -74.01)!!, "Current location")
        val places = places(h, LocationFix(LocationStatus.Denied))
        runBlocking { places.refreshLocation() }
        assertNull(h.store.current)
        assertEquals(listOf("London", "Paris"), places.rows.map { it.name })
        assertEquals("London", h.store.selectedPlace?.name)
        assertEquals("Location access is off. You can turn it on in Settings.", places.locationMessage.value)
    }

    /** Test: Keeps The Last Fix When Location Is Unavailable. */
    @Test
    fun keepsTheLastFixWhenLocationIsUnavailable() {
        val h = Harness()
        h.store.updateCurrentLocation(Coordinate.create(40.71, -74.01)!!, "Current location")
        val places = places(h, LocationFix(LocationStatus.Unavailable))
        runBlocking { places.refreshLocation() }
        assertNotNull(h.store.current)
        assertTrue(places.rows[0].isCurrentLocation)
        assertFalse(places.rows[0].canEdit)
        assertNull(places.locationMessage.value)
    }

    /** Test: Refused location without places shows the notice, and Continue adds Rome. */
    @Test
    fun refusedLocationWithoutPlacesAddsRomeOnContinue() {
        val h = Harness(withPlace = false)
        val places = places(h, LocationFix(LocationStatus.Denied))
        assertTrue(places.isSettlingLocation.value)
        assertFalse(places.showsLocationNotice.value)

        runBlocking { places.refreshLocation() }
        assertFalse(places.isSettlingLocation.value)
        assertTrue(places.showsLocationNotice.value)
        assertTrue(h.store.saved.isEmpty())

        val rome = places.continueWithoutLocation()
        assertFalse(places.showsLocationNotice.value)
        assertEquals("Rome, Italy", rome?.name)
        assertEquals(rome?.id, h.store.selectedPlace?.id)
        assertEquals(Coordinate.create(41.89, 12.51), h.store.selectedPlace?.coordinate)

        // The next launch goes straight in.
        places.locationRefused()
        assertFalse(places.showsLocationNotice.value)
    }

    /** Test: Refusing the prompt with places saved still explains, and adds nothing. */
    @Test
    fun refusedLocationWithPlacesAddsNothing() {
        val h = Harness()
        val places = places(h, LocationFix(LocationStatus.Denied))
        places.locationRefused()
        assertFalse(places.showsLocationNotice.value)
        places.locationRefused(justAnswered = true)
        assertTrue(places.showsLocationNotice.value)
        assertNull(places.continueWithoutLocation())
        assertFalse(places.showsLocationNotice.value)
        assertEquals(listOf("London"), h.store.saved.map { it.name })
    }

    /** Test: Allowed location never shows the notice, and takes it down when allowed later. */
    @Test
    fun allowedLocationShowsNoNotice() {
        for (status in listOf(LocationStatus.Found, LocationStatus.Unavailable)) {
            val h = Harness(withPlace = false)
            val places = places(h, LocationFix(status, 51.51, -0.13))
            places.locationRefused(justAnswered = true)
            runBlocking { places.refreshLocation() }
            assertFalse(places.showsLocationNotice.value)
            assertFalse(places.isSettlingLocation.value)
            assertTrue(h.store.saved.isEmpty())
        }
    }

    /** Test: Location Is Rounded Before Use. */
    @Test
    fun locationIsRoundedBeforeUse() {
        val h = Harness(withPlace = false)
        val places = places(h, LocationFix(LocationStatus.Found, 51.507351, -0.127758))
        runBlocking { places.refreshLocation() }
        assertEquals(Coordinate.create(51.51, -0.13), h.store.current?.coordinate)
        assertEquals("Current location", h.store.current?.name)
        assertFalse("51.5073" in File(h.directory, "places.json").readText())
    }

    /** Test: Delete Selected Falls Back. */
    @Test
    fun deleteSelectedFallsBack() {
        val h = Harness()
        h.store.addPlace(paris)
        h.store.selectedPlaceId = paris.id
        places(h, LocationFix(LocationStatus.Denied)).delete(paris.id)
        assertEquals(WidgetPlace.resolve(WidgetPlaceChoice.SameAsApp, h.store.current, h.store.saved, h.store.selectedPlaceId), h.store.selectedPlace)
        assertEquals("London", h.store.selectedPlace?.name)
        assertNull(h.store.selectedPlaceId)
    }

    /** Review Focus 5: deleting the alert's place clears it from the rule, which then follows the current location. */
    @Test
    fun deletingAlertPlaceClearsRulePlace() {
        val h = Harness()
        h.store.addPlace(paris)
        h.store.updateSettings { it.copy(notificationRule = NotificationRule(enabled = true, placeId = paris.id)) }
        places(h, LocationFix(LocationStatus.Denied)).delete(paris.id)
        assertNull(AppStore(h.directory).settings.value.notificationRule.placeId)
        assertTrue(AppStore(h.directory).settings.value.notificationRule.enabled)
        // Deleting another place leaves the rule alone.
        h.store.addPlace(paris)
        h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(placeId = Harness.london.id)) }
        places(h, LocationFix(LocationStatus.Denied)).delete(paris.id)
        assertEquals(Harness.london.id, h.store.settings.value.notificationRule.placeId)
    }

    /** Test: Renames And Reorders. */
    @Test
    fun renamesAndReorders() {
        val h = Harness()
        h.store.addPlace(paris)
        val places = places(h, LocationFix(LocationStatus.Denied))
        places.rename(paris.id, "  Paris Observatory  ")
        places.rename(paris.id, "   ")
        places.moveUp(paris.id)
        assertEquals(listOf("Paris Observatory", "London"), places.rows.map { it.name })
        assertEquals("51.51°, -0.13°", places.rows[1].detail)
        assertFalse(places.rows[0].canMoveUp)
        assertTrue(places.rows[0].canMoveDown)
    }

    /** Test: Bortle Options And Row Detail. */
    @Test
    fun bortleOptionsAndRowDetail() {
        val h = Harness()
        val places = places(h, LocationFix(LocationStatus.Denied))
        assertEquals(10, places.bortleOptions.size)
        assertNull(places.bortleOptions[0].value)
        assertEquals("5 · Suburban sky", places.bortleOptions[5].label)
        places.setBortle(Harness.london.id, 9)
        assertEquals(9, AppStore(h.directory).saved[0].bortle)
        assertTrue(places.rows.first { it.id == Harness.london.id }.detail.endsWith(" · Bortle 9"))
    }

    /** Test: Coordinate Entry Accepts Locale Decimal. */
    @Test
    fun coordinateEntryAcceptsLocaleDecimal() {
        val h = Harness(withPlace = false)
        val fr = DisplayContext(Locale.FRANCE, true, ZoneOffset.UTC)
        val add = AddPlaceViewModel(h.client, SourceStrings, fr, h.store, debounceMillis = 0)
        runBlocking {
            add.query = "48,85 2,35"
            add.update()
            assertEquals(Coordinate.create(48.85, 2.35), add.parsedCoordinate.value)
            assertEquals(0, h.fetcher.calls)
            add.query = "48,85; 2,35"
            add.update()
            assertEquals(Coordinate.create(48.85, 2.35), add.parsedCoordinate.value)
            assertEquals("48,85°, 2,35°", add.placeFrom(add.parsedCoordinate.value!!, "  ").name)
            add.query = "95 200"
            add.update()
            assertNull(add.parsedCoordinate.value)
            assertTrue(add.coordinatesOutOfRange.value)
        }
    }

    /** Test: Search Finds Places And Adding Selects Them. */
    @Test
    fun searchFindsPlacesAndAddingSelectsThem() {
        val h = Harness(withPlace = false)
        val add = AddPlaceViewModel(h.client, SourceStrings, enGb, h.store, debounceMillis = 0)
        runBlocking {
            add.query = "Paris"
            add.update()
        }
        // The fixture fetcher answers every request with the forecast: no "results", so an empty list.
        assertTrue(add.results.value.isEmpty())
        assertFalse(add.searchFailed.value)
        val place = add.placeFrom(Coordinate.create(48.85, 2.35)!!, "Paris")
        add.add(place)
        assertEquals(place.id, h.store.selectedPlaceId)
    }

    /** Test: Settings Save And Offer Localized Options. */
    @Test
    fun settingsSaveAndOfferLocalizedOptions() {
        val h = Harness()
        val us = SettingsViewModel(h.store, SourceStrings, DisplayContext(Locale.US, false))
        assertNull(us.clock)
        assertTrue(us.uses12HourClock)
        assertEquals("Phone setting", us.clockOptions[0].label)
        assertNull(us.clockOptions[0].value)
        assertEquals(SpeedUnit.MilesPerHour, us.effectiveSpeedUnit)
        assertEquals(TemperatureUnit.Fahrenheit, us.effectiveTemperatureUnit)
        assertEquals("Automatic (region)", us.speedOptions[0].label)
        assertEquals(
            listOf("Best match", "ECMWF", "GFS (NOAA)", "ICON (DWD)", "UK Met Office", "Météo-France", "GEM (Canada)"),
            us.weatherModelOptions.map { it.label },
        )
        us.clock = ClockFormat.TwentyFourHour
        us.weatherModel = WeatherModel.Ukmo
        us.speedUnit = SpeedUnit.Knots
        us.ignoreMoonForDeepSky = true
        assertFalse(us.uses12HourClock)
        val reloaded = AppStore(h.directory).settings.value
        assertEquals(ClockFormat.TwentyFourHour, reloaded.clock)
        assertEquals(WeatherModel.Ukmo, reloaded.weatherModel)
        assertEquals(SpeedUnit.Knots, reloaded.speedUnit)
        assertTrue(reloaded.ignoreMoonForDeepSky)
        assertEquals(SpeedUnit.Knots, us.effectiveSpeedUnit)
    }
}

/** Tests for the log view model: saving, editing, deleting and the accuracy summary. */
class LogViewModelTest {
    /** Test: Saves Edits And Deletes On The Phone. */
    @Test
    fun savesEditsAndDeletesOnThePhone() {
        val h = Harness()
        var now = 1_800_000_000.0
        val store = LogStore(h.directory) { now }
        val log = LogViewModel(store, SourceStrings, { h.store.settings.value }, DisplayContext(Locale.UK, true, ZoneOffset.UTC))
        val entry = LogViewModel.draft(null, Harness.london, now).copy(
            seeing = Rating.Good, transparency = Rating.Fair, forecastPlanetary = Rating.Good, forecastDeepSky = Rating.Poor, targets = "M42",
        )
        log.save(entry)
        val row = log.rows.single()
        assertEquals("London", row.place)
        assertEquals("Seeing: Good · Transparency: Fair", row.seen)
        assertEquals("Forecast: Planetary Good · Deep sky Poor", row.forecast)
        assertEquals("M42", row.targets)
        assertEquals(1, LogStore(h.directory).entries.size)
        assertEquals(now, LogStore(h.directory).entries[0].modified)

        now += 60
        log.save(entry.copy(notes = "Steady"))
        assertEquals("Steady", LogStore(h.directory).entries.single().notes)
        assertEquals(now, LogStore(h.directory).entries.single().modified)

        log.delete(entry.id)
        assertTrue(log.rows.isEmpty())
        assertTrue(LogStore(h.directory).entries.isEmpty())
    }

    /** Test: Draft Takes The Night On Screen. */
    @Test
    fun draftTakesTheNightOnScreen() {
        val h = Harness()
        h.load()
        val night = h.nights.detail.value!!.night
        val draft = LogViewModel.draft(night, Harness.london, h.now)
        assertEquals(night.window.darkInterval?.start ?: night.window.darkHours.first(), draft.date)
        assertEquals(night.planetary.rating, draft.forecastPlanetary)
        assertEquals(night.deepSky.rating, draft.forecastDeepSky)
        assertEquals(Harness.london.id, draft.placeId)
    }

    /** Test: Accuracy Lines Match The Apple Wording. */
    @Test
    fun accuracyLinesMatchTheAppleWording() {
        val text = Text(SourceStrings, Locale.UK)
        assertEquals(
            listOf("Deep sky vs your transparency", "6 of 9 nights within one step", "The forecast ran high by 0.8 steps on average."),
            LogViewModel.accuracyLines(LogAccuracy(AccuracyKind.DeepSky, 9, 3, 6, 0.84), text),
        )
        assertEquals(
            "The forecast ran low by 1.5 steps on average.",
            LogViewModel.accuracyLines(LogAccuracy(AccuracyKind.Planetary, 4, 1, 2, -1.5), text).last(),
        )
        assertEquals(2, LogViewModel.accuracyLines(LogAccuracy(AccuracyKind.Planetary, 2, 2, 2, 0.0), text).size)
    }
}
