// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/AutoBortleTest.kt
//
// Purpose:
//   Tests for automatic Bortle classes in the store and the lookup service: hand-set classes are never replaced,
//   a failed lookup shows one notice and leaves the place as it was, a missing key or a cancelled lookup is silent,
//   and a moving current location is looked up again after 10 km.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import org.davemercer.astroforecast.core.lightpollution.LightPollutionException
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.IOException
import java.util.UUID

// Ported from AutoBortleTests.swift and the PlaceStore/AppSettings tests.
/** Tests for automatic Bortle classes. */
class AutoBortleTest {
    /** London, rounded as the store keeps it. */
    private val london = Coordinate.create(51.51, -0.13)!!

    /**
     * A store with one saved place.
     *
     * @return The store and the saved place's id.
     */
    private fun storeWithPlace(): Pair<AppStore, UUID> {
        val store = AppStore(TestPlaces.directory())
        val place = Place(UUID.randomUUID(), "London", london)
        store.addPlace(place)
        return store to place.id
    }

    /**
     * A service whose lookups are answered by a function.
     *
     * @param store The store.
     * @param lookup The lookup.
     * @return The service.
     */
    private fun service(store: AppStore, lookup: suspend (Coordinate) -> Int) = AutoBortle(store, lookup)

    /** Test: Settings Default To Automatic. */
    @Test fun settingDefaultsToOn() = assertTrue(AppSettings().autoBortle)

    /** Test: Setting A Class By Hand Marks It As Hand Set. */
    @Test fun settingAClassByHandMarksItHandSet() {
        val (store, id) = storeWithPlace()
        store.applyAutomaticBortle(id, 8, london)
        assertTrue(store.saved[0].bortleIsAutomatic)
        store.setBortle(id, 4)
        assertEquals(4, store.saved[0].bortle)
        assertFalse(store.saved[0].bortleIsAutomatic)
        assertNull(store.saved[0].bortlePulledAt)
    }

    /** Test: An Automatic Class Never Replaces A Hand Set One. */
    @Test fun automaticClassNeverReplacesHandSetOne() {
        val (store, id) = storeWithPlace()
        store.setBortle(id, 3)
        store.applyAutomaticBortle(id, 9, london)
        assertEquals(3, store.saved[0].bortle)
    }

    /** Test: A New Fix Keeps The Current Location's Automatic Class. */
    @Test fun newFixKeepsCurrentLocationsAutomaticClass() {
        val store = AppStore(TestPlaces.directory())
        store.updateCurrentLocation(london, "Here")
        val id = store.current!!.id
        store.applyAutomaticBortle(id, 7, london)
        store.updateCurrentLocation(Coordinate.create(51.52, -0.13)!!, "Here")
        assertEquals(7, store.current!!.bortle)
        assertTrue(store.current!!.bortleIsAutomatic)
        assertEquals(london, store.current!!.bortlePulledAt)
    }

    /** Test: A New Place Gets An Automatic Class. */
    @Test fun newPlaceGetsAutomaticClass() = runBlocking {
        val (store, id) = storeWithPlace()
        service(store) { 6 }.update(id)
        assertEquals(6, store.saved[0].bortle)
        assertTrue(store.saved[0].bortleIsAutomatic)
        assertEquals(london, store.saved[0].bortlePulledAt)
    }

    /** Test: Setting Off Does Nothing. */
    @Test fun settingOffDoesNothing() = runBlocking {
        val (store, id) = storeWithPlace()
        store.updateSettings { it.copy(autoBortle = false) }
        var calls = 0
        service(store) { calls++; 6 }.update(id)
        assertEquals(0, calls)
        assertNull(store.saved[0].bortle)
    }

    /** Test: Hand Set Class Is Not Replaced. */
    @Test fun handSetClassIsNotReplaced() = runBlocking {
        val (store, id) = storeWithPlace()
        store.setBortle(id, 2)
        var calls = 0
        service(store) { calls++; 9 }.update(id)
        assertEquals(0, calls)
        assertEquals(2, store.saved[0].bortle)
    }

    /** Test: A Failed Lookup Leaves The Place As It Was And Shows A Notice. */
    @Test fun failureLeavesPlaceUncappedAndSetsNotice() = runBlocking {
        val (store, id) = storeWithPlace()
        val auto = service(store) { throw IOException("offline") }
        auto.update(id)
        assertNull(store.saved[0].bortle)
        assertTrue(auto.failureNotice.value)
        auto.dismissNotice()
        assertFalse(auto.failureNotice.value)
    }

    /** Test: A Run Of Failures Shows One Notice. */
    @Test fun failureSetsNoticeOnceAcrossTwoRefreshes() = runBlocking {
        val (store, id) = storeWithPlace()
        val auto = service(store) { throw IOException("offline") }
        auto.update(id)
        auto.dismissNotice()
        auto.update(id)
        assertFalse(auto.failureNotice.value, "dismissed notice stays dismissed during the same run of failures")
    }

    /** Test: A Success Re-Arms The Notice. */
    @Test fun successReArmsTheNotice() = runBlocking {
        val (store, id) = storeWithPlace()
        var fail = true
        val auto = service(store) { if (fail) throw IOException("offline") else 5 }
        auto.update(id)
        auto.dismissNotice()
        fail = false
        auto.update(id)
        val other = Place(UUID.randomUUID(), "Paris", Coordinate.create(48.86, 2.35)!!)
        store.addPlace(other)
        fail = true
        auto.update(other.id)
        assertTrue(auto.failureNotice.value)
    }

    /** Test: A Missing Key Is Silent. */
    @Test fun missingKeyIsSilent() = runBlocking {
        val (store, id) = storeWithPlace()
        val auto = service(store) { throw LightPollutionException(LightPollutionException.Failure.MissingKey) }
        auto.update(id)
        assertFalse(auto.failureNotice.value)
        assertNull(store.saved[0].bortle)
    }

    /** Test: A Cancelled Lookup Is Silent. */
    @Test fun cancelledLookupIsSilent() = runBlocking {
        val (store, id) = storeWithPlace()
        val auto = service(store) { throw CancellationException("cancelled") }
        try { auto.update(id) } catch (e: CancellationException) { /* the caller was cancelled */ }
        assertFalse(auto.failureNotice.value)
    }

    /** Test: A Second Update While One Is In Flight Makes One Request. */
    @Test fun secondUpdateWhileInFlightMakesOneRequest() = runBlocking {
        val (store, id) = storeWithPlace()
        val gate = CompletableDeferred<Int>()
        var calls = 0
        val auto = service(store) { calls++; gate.await() }
        val first = async { auto.update(id) }
        val second = async { auto.update(id) }
        gate.complete(4)
        first.await(); second.await()
        assertEquals(1, calls)
    }

    /** Test: The Current Location Is Looked Up Again At Ten Km. */
    @Test fun currentLocationRelookedUpAtTenKm() = runBlocking {
        val store = AppStore(TestPlaces.directory())
        store.updateCurrentLocation(london, "Here")
        val id = store.current!!.id
        var calls = 0
        val auto = service(store) { calls++; 7 }
        auto.update(id)
        store.updateCurrentLocation(Coordinate.create(51.61, -0.13)!!, "Here")
        auto.update(id)
        assertEquals(2, calls)
    }

    /** Test: The Current Location Is Not Looked Up Again Under Ten Km. */
    @Test fun currentLocationNotRelookedUpUnderTenKm() = runBlocking {
        val store = AppStore(TestPlaces.directory())
        store.updateCurrentLocation(london, "Here")
        val id = store.current!!.id
        var calls = 0
        val auto = service(store) { calls++; 7 }
        auto.update(id)
        store.updateCurrentLocation(Coordinate.create(51.55, -0.13)!!, "Here")
        auto.update(id)
        assertEquals(1, calls)
    }

    /** Test: A Failed Re-Lookup Of A Moved Current Location Clears Its Stale Class. */
    @Test fun failedReLookupClearsStaleClass() = runBlocking {
        val store = AppStore(TestPlaces.directory())
        store.updateCurrentLocation(london, "Here")
        val id = store.current!!.id
        var fail = false
        val auto = service(store) { if (fail) throw IOException("offline") else 7 }
        auto.update(id)
        store.updateCurrentLocation(Coordinate.create(51.7, -0.13)!!, "Here")
        fail = true
        auto.update(id)
        assertNull(store.current!!.bortle)
    }

    /** Test: Update All Looks Up The Current Location And Saved Places. */
    @Test fun updateAllLooksUpEveryPlaceThatNeedsIt() = runBlocking {
        val (store, _) = storeWithPlace()
        store.updateCurrentLocation(Coordinate.create(40.71, -74.01)!!, "Here")
        service(store) { 5 }.updateAll()
        assertEquals(5, store.current!!.bortle)
        assertEquals(5, store.saved[0].bortle)
    }

    /** Test: The Place Row Marks An Automatic Class. */
    @Test fun placeRowMarksAnAutomaticClass() {
        val (store, id) = storeWithPlace()
        val display = DisplayContext(java.util.Locale.UK, true, java.time.ZoneOffset.UTC)
        val places = PlacesViewModel(store, FakeLocation(LocationFix(LocationStatus.Denied)), SourceStrings, display)
        store.applyAutomaticBortle(id, 8, london)
        assertTrue(places.rows.single().detail.endsWith("Bortle 8 (automatic)"), places.rows.single().detail)
        store.setBortle(id, 8)
        assertTrue(places.rows.single().detail.endsWith("Bortle 8"), places.rows.single().detail)
    }
}
