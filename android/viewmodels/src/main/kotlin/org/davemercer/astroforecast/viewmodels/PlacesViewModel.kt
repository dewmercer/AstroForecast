// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/PlacesViewModel.kt
//
// Purpose:
//   The places and add-place view models, and the location service they use.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.davemercer.astroforecast.core.input.CoordinateParser
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.openmeteo.GeocodingResult
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import java.util.UUID

// Port of Places.cs.

/** The outcome of reading the phone's location. */
enum class LocationStatus {
    /** A position was found. */
    Found,
    /** Location access is denied. */
    Denied,
    /** No position: location is off or gave no fix. */
    Unavailable,
}

/**
 * One location reading. Latitude and longitude are meaningful only when [status] is Found.
 *
 * @property status Whether a fix was found.
 * @property latitude The latitude, degrees; 0 without a fix.
 * @property longitude The longitude, degrees; 0 without a fix.
 */
data class LocationFix(val status: LocationStatus, val latitude: Double = 0.0, val longitude: Double = 0.0)

/** The phone's location (coarse, from the platform's LocationManager in the app). */
interface LocationService {
    /**
     * Reads a fix, waiting at most 15 seconds for a fresh one before falling back to the last known.
     * seconds).
     *
     * @return The fix, or Denied (no permission) or Unavailable.
     */
    suspend fun locate(): LocationFix
}

/**
 * One choice in a settings list. A null value is "Automatic" or "Not set".
 *
 * @property label The choice's label.
 * @property value The value chosen, or null for "Automatic (region)".
 */
data class Option<T>(val label: String, val value: T?)

/**
 * One place in the places list.
 *
 * @property id The place's id.
 * @property name Its name.
 * @property detail Its coordinates, and its Bortle class when set.
 * @property isCurrentLocation True for the phone's current location.
 * @property canMoveUp Whether it can move up the list.
 * @property canMoveDown Whether it can move down the list.
 * @property bortle The place's Bortle class, or null.
 */
data class PlaceRowViewModel(
    val id: UUID,
    val name: String,
    val detail: String,
    val isCurrentLocation: Boolean,
    val canMoveUp: Boolean,
    val canMoveDown: Boolean,
    val bortle: Int? = null,
) {
    /** The current location can't be renamed, moved or removed. */
    val canEdit: Boolean get() = !isCurrentLocation
}

/**
 * Manage places: the current location (when allowed) and saved places, renamed, reordered and deleted.
 *
 * @property store The app's saved state.
 * @property location The phone's location service.
 * @property strings The text lookup.
 * @property display The phone's locale, clock and zone.
 */
class PlacesViewModel(
    private val store: AppStore,
    private val location: LocationService,
    private val strings: Strings,
    private val display: DisplayContext,
) {
    /** Backs `LocationMessage`. */
    private val _locationMessage = MutableStateFlow<String?>(null)

    /** Why there is no current location, when location access is off. */
    val locationMessage: StateFlow<String?> = _locationMessage.asStateFlow()

    /** Backs `showsLocationNotice`. */
    private val _showsLocationNotice = MutableStateFlow(false)

    /** Whether to show the screen explaining that, with location refused, places have to be added by hand. */
    val showsLocationNotice: StateFlow<Boolean> = _showsLocationNotice.asStateFlow()

    /** Backs `isSettlingLocation`. */
    private val _isSettlingLocation = MutableStateFlow(true)

    /**
     * True from launch until the location is read or known to be refused. Having no place is only temporary then, so
     * the nights screen shows progress rather than "Add a place".
     */
    val isSettlingLocation: StateFlow<Boolean> = _isSettlingLocation.asStateFlow()

    /** The current location first, then the saved places in order. Re-read after [AppStore.changes]. */
    val rows: List<PlaceRowViewModel>
        get() {
            val text = Text(strings, display.locale)
            val formats = Formats(text, display)
            val format = store.settings.value.coordinateFormat
            val saved = store.saved
            val rows = mutableListOf<PlaceRowViewModel>()
            store.current?.let {
                rows.add(PlaceRowViewModel(it.id, it.name, withBortle(formats.coordinate(it.coordinate, format), it, text), true, false, false))
            }
            saved.forEachIndexed { i, place ->
                val detail = withBortle(formats.coordinate(place.coordinate, format), place, text)
                rows.add(PlaceRowViewModel(place.id, place.name, detail, false, i > 0, i < saved.size - 1, place.bortle))
            }
            return rows
        }

    /**
     * A place's detail line with its Bortle class when it has one, marked "(automatic)" when found automatically.
     *
     * @param coordinates The place's formatted coordinates.
     * @param place The place.
     * @param text The text lookup.
     * @return The detail line.
     */
    private fun withBortle(coordinates: String, place: Place, text: Text): String {
        val bortle = place.bortle ?: return coordinates
        val label = if (place.bortleIsAutomatic) text.t("Bortle %lld (automatic)", bortle) else text.t("Bortle %lld", bortle)
        return "$coordinates · $label"
    }

    /**
     * Reads the location: a fix replaces the current location, rounded; denied access removes it; a failed reading
     * keeps the last one.
     *
     * @throws CancellationException When the caller is cancelled.
     */
    suspend fun refreshLocation() {
        val fix = try {
            location.locate()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            LocationFix(LocationStatus.Unavailable)
        }
        _isSettlingLocation.value = false
        if (fix.status != LocationStatus.Denied) _showsLocationNotice.value = false
        val coordinate = Coordinate.create(fix.latitude, fix.longitude)?.rounded(2)
        when {
            fix.status == LocationStatus.Found && coordinate != null -> {
                store.updateCurrentLocation(coordinate, strings["Current location"])
                _locationMessage.value = null
            }
            fix.status == LocationStatus.Denied -> {
                if (store.current != null) store.clearCurrentLocation()
                _locationMessage.value = strings["Location access is off. You can turn it on in Settings."]
                locationRefused()
            }
            else -> _locationMessage.value = null
        }
    }

    /**
     * Call when location access is known to be refused: shows the explanation if there are no places, or if the user
     * has just refused.
     *
     * @param justAnswered True when the permission prompt was just answered.
     */
    fun locationRefused(justAnswered: Boolean = false) {
        if (justAnswered || store.allPlaces.isEmpty()) _showsLocationNotice.value = true
        _isSettlingLocation.value = false
    }

    /**
     * The explanation's Continue button: closes it and, when there are no places, adds Rome, named in the app's
     * language.
     *
     * @return The place added, or null when there were places already.
     */
    fun continueWithoutLocation(): Place? {
        _showsLocationNotice.value = false
        if (store.allPlaces.isNotEmpty()) return null
        return Place(UUID.randomUUID(), strings["Rome, Italy"], DEFAULT_COORDINATE).also(store::addPlace)
    }

    /**
     * Renames a saved place.
     *
     * @param id The place's id.
     * @param name The new name.
     */
    fun rename(id: UUID, name: String) {
        val trimmed = name.trim()
        if (trimmed.isNotEmpty()) store.renamePlace(id, trimmed)
    }

    /** Not set, then the Bortle classes 1–9, each named ("5 · Suburban sky"). */
    val bortleOptions: List<Option<Int>>
        get() = listOf(Option<Int>(strings["Not set"], null)) + (1..9).map { Option(strings[bortleKey(it)], it) }

    /**
     * Sets a saved place's light pollution; it caps the place's deep-sky score.
     *
     * @param id The place's id.
     * @param bortle The class, clamped to 1–9, or null.
     */
    fun setBortle(id: UUID, bortle: Int?) = store.setBortle(id, bortle)

    /**
     * Moves a saved place up one.
     *
     * @param id The place's id.
     */
    fun moveUp(id: UUID) = move(id, -1)
    /**
     * Moves a saved place down one.
     *
     * @param id The place's id.
     */
    fun moveDown(id: UUID) = move(id, +1)

    /**
     * Deleting the place on screen shows the default place (as WidgetPlace's "same as app"); deleting the alert's
     * place clears it from the rule, so the alert follows the current location (else the first saved place).
     *
     * @param id The place's id.
     */
    fun delete(id: UUID) {
        if (store.selectedPlaceId == id) store.selectedPlaceId = null
        if (store.settings.value.notificationRule.placeId == id) {
            store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(placeId = null)) }
        }
        store.deletePlace(id)
    }

    /**
     * Moves a saved place by one.
     *
     * @param id The place's id.
     * @param by -1 to move up, +1 to move down.
     */
    private fun move(id: UUID, by: Int) {
        val index = store.saved.indexOfFirst { it.id == id }
        if (index >= 0) store.movePlace(index, index + by)
    }

    companion object {
        /** Rome, the place added without location access or places: GeoNames' coordinates, rounded to about 1 km. */
        private val DEFAULT_COORDINATE = Coordinate.create(41.89, 12.51)!!

        /**
         * The Apple app's catalog keys for the classes.
         *
         * @param bortle The place's Bortle class, or null.
         * @return The catalog key for the class.
         */
        fun bortleKey(bortle: Int) = when (bortle) {
            1 -> "1 · Excellent dark site"
            2 -> "2 · Typical dark site"
            3 -> "3 · Rural sky"
            4 -> "4 · Rural/suburban transition"
            5 -> "5 · Suburban sky"
            6 -> "6 · Bright suburban sky"
            7 -> "7 · Suburban/urban transition"
            8 -> "8 · City sky"
            else -> "9 · Inner-city sky"
        }
    }
}

/**
 * Add a place by name search (Open-Meteo geocoding, debounced) or typed coordinates. The screen calls [update]
 * from a coroutine restarted on every query change, so a newer query cancels an older search.
 *
 * @property client The Open-Meteo client, for geocoding.
 * @property strings The text lookup.
 * @property display The phone's locale, clock and zone.
 * @property store The app's saved state.
 * @property debounceMillis How long typing pauses before a search, milliseconds.
 */
class AddPlaceViewModel(
    private val client: OpenMeteoClient,
    private val strings: Strings,
    private val display: DisplayContext,
    private val store: AppStore,
    private val debounceMillis: Long = 300,
) {
    /** The text typed. */
    var query: String = ""

    /** The search results. */
    private val _results = MutableStateFlow<List<GeocodingResult>>(emptyList())
    /** Backs `parsedCoordinate`. */
    private val _parsed = MutableStateFlow<Coordinate?>(null)
    /** Backs `coordinatesOutOfRange`. */
    private val _outOfRange = MutableStateFlow(false)
    /** Backs `isSearching`. */
    private val _isSearching = MutableStateFlow(false)
    /** Backs `searchFailed`. */
    private val _searchFailed = MutableStateFlow(false)

    /** The search results. */
    val results: StateFlow<List<GeocodingResult>> = _results.asStateFlow()
    /** The query read as coordinates, when it is one. */
    val parsedCoordinate: StateFlow<Coordinate?> = _parsed.asStateFlow()
    /** The query looks like coordinates but isn't a valid pair. */
    val coordinatesOutOfRange: StateFlow<Boolean> = _outOfRange.asStateFlow()
    /** True while a search is running. */
    val isSearching: StateFlow<Boolean> = _isSearching.asStateFlow()
    /** True when the last search failed (offline or a bad response). */
    val searchFailed: StateFlow<Boolean> = _searchFailed.asStateFlow()

    /**
     * Re-reads the query: coordinates at once, otherwise a search after the debounce.
     *
     * @throws CancellationException When the caller is cancelled.
     */
    suspend fun update() {
        val current = query.trim()
        _searchFailed.value = false
        _outOfRange.value = false
        _parsed.value = CoordinateParser.parse(current)
        if (_parsed.value != null || current.length < MINIMUM_QUERY_LENGTH) {
            _results.value = emptyList()
            _isSearching.value = false
            _outOfRange.value = _parsed.value == null && looksLikeCoordinates(current)
            return
        }
        _isSearching.value = true
        try {
            if (debounceMillis > 0) delay(debounceMillis)
            val found = client.search(current, display.locale.language)
            _results.value = found
            _outOfRange.value = found.isEmpty() && looksLikeCoordinates(current)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            _results.value = emptyList()
            _searchFailed.value = true
        } finally {
            _isSearching.value = false
        }
    }

    /**
     * A place from a search result, named by its display name.
     *
     * @param result The search result.
     * @return The place, with a new id.
     */
    fun placeFrom(result: GeocodingResult) = Place(UUID.randomUUID(), result.displayName, result.coordinate)

    /**
     * A place at typed coordinates, named after them when the name is blank.
     *
     * @param coordinate The coordinates.
     * @param name The name typed; may be blank.
     * @return The place.
     */
    fun placeFrom(coordinate: Coordinate, name: String): Place {
        val trimmed = name.trim()
        val formats = Formats(Text(strings, display.locale), display)
        return Place(UUID.randomUUID(), trimmed.ifEmpty { formats.coordinate(coordinate, store.settings.value.coordinateFormat) }, coordinate)
    }

    /**
     * Saves the place and shows it.
     *
     * @param place The place picked.
     */
    fun add(place: Place) {
        store.addPlace(place)
        store.selectedPlaceId = place.id
    }

    companion object {
        /** The shortest query searched for, in characters. */
        private const val MINIMUM_QUERY_LENGTH = 2
        /** The characters typed coordinates may contain. */
        private const val ALLOWED = "0123456789.,;:+-−°'\"′″NSEWnsew"
        /** A number, with a point or comma for decimals. */
        private val NUMBER = Regex("""\d+(?:[.,]\d+)?""")

        /**
         * Digits, signs, separators, degree marks and compass letters only, with at least two numbers.
         *
         * @param text The text typed.
         * @return True when it looks like coordinates.
         */
        private fun looksLikeCoordinates(text: String): Boolean =
            text.all { it.isWhitespace() || it in ALLOWED } && NUMBER.findAll(text).count() >= 2
    }
}
