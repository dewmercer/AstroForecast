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

enum class LocationStatus { Found, Denied, Unavailable }

/** One location reading. Latitude and longitude are meaningful only when [status] is Found. */
data class LocationFix(val status: LocationStatus, val latitude: Double = 0.0, val longitude: Double = 0.0)

/** The phone's location (coarse, from the platform's LocationManager in the app). */
interface LocationService {
    suspend fun locate(): LocationFix
}

/** One choice in a settings list. A null value is "Automatic" or "Not set". */
data class Option<T>(val label: String, val value: T?)

/** One place in the places list. */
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

/** Manage places: the current location (when allowed) and saved places, renamed, reordered and deleted. */
class PlacesViewModel(
    private val store: AppStore,
    private val location: LocationService,
    private val strings: Strings,
    private val display: DisplayContext,
) {
    private val _locationMessage = MutableStateFlow<String?>(null)

    /** Why there is no current location, when location access is off. */
    val locationMessage: StateFlow<String?> = _locationMessage.asStateFlow()

    /** The current location first, then the saved places in order. Re-read after [AppStore.changes]. */
    val rows: List<PlaceRowViewModel>
        get() {
            val text = Text(strings, display.locale)
            val formats = Formats(text, display)
            val format = store.settings.value.coordinateFormat
            val saved = store.saved
            val rows = mutableListOf<PlaceRowViewModel>()
            store.current?.let { rows.add(PlaceRowViewModel(it.id, it.name, formats.coordinate(it.coordinate, format), true, false, false)) }
            saved.forEachIndexed { i, place ->
                var detail = formats.coordinate(place.coordinate, format)
                place.bortle?.let { detail += " · " + text.t("Bortle %lld", it) }
                rows.add(PlaceRowViewModel(place.id, place.name, detail, false, i > 0, i < saved.size - 1, place.bortle))
            }
            return rows
        }

    /**
     * Reads the location: a fix replaces the current location, rounded; denied access removes it; a failed reading
     * keeps the last one.
     */
    suspend fun refreshLocation() {
        val fix = try {
            location.locate()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            LocationFix(LocationStatus.Unavailable)
        }
        val coordinate = Coordinate.create(fix.latitude, fix.longitude)?.rounded(2)
        when {
            fix.status == LocationStatus.Found && coordinate != null -> {
                store.updateCurrentLocation(coordinate, strings["Current location"])
                _locationMessage.value = null
            }
            fix.status == LocationStatus.Denied -> {
                if (store.current != null) store.clearCurrentLocation()
                _locationMessage.value = strings["Location access is off. You can turn it on in Settings."]
            }
            else -> _locationMessage.value = null
        }
    }

    fun rename(id: UUID, name: String) {
        val trimmed = name.trim()
        if (trimmed.isNotEmpty()) store.renamePlace(id, trimmed)
    }

    /** Not set, then the Bortle classes 1–9, each named ("5 · Suburban sky"). */
    val bortleOptions: List<Option<Int>>
        get() = listOf(Option<Int>(strings["Not set"], null)) + (1..9).map { Option(strings[bortleKey(it)], it) }

    /** Sets a saved place's light pollution; it caps the place's deep-sky score. */
    fun setBortle(id: UUID, bortle: Int?) = store.setBortle(id, bortle)

    fun moveUp(id: UUID) = move(id, -1)
    fun moveDown(id: UUID) = move(id, +1)

    /**
     * Deleting the place on screen shows the default place (as WidgetPlace's "same as app"); deleting the alert's
     * place clears it from the rule, so the alert follows the current location (else the first saved place).
     */
    fun delete(id: UUID) {
        if (store.selectedPlaceId == id) store.selectedPlaceId = null
        if (store.settings.value.notificationRule.placeId == id) {
            store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(placeId = null)) }
        }
        store.deletePlace(id)
    }

    private fun move(id: UUID, by: Int) {
        val index = store.saved.indexOfFirst { it.id == id }
        if (index >= 0) store.movePlace(index, index + by)
    }

    companion object {
        /** The Apple app's catalog keys for the classes. */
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
 */
class AddPlaceViewModel(
    private val client: OpenMeteoClient,
    private val strings: Strings,
    private val display: DisplayContext,
    private val store: AppStore,
    private val debounceMillis: Long = 300,
) {
    var query: String = ""

    private val _results = MutableStateFlow<List<GeocodingResult>>(emptyList())
    private val _parsed = MutableStateFlow<Coordinate?>(null)
    private val _outOfRange = MutableStateFlow(false)
    private val _isSearching = MutableStateFlow(false)
    private val _searchFailed = MutableStateFlow(false)

    val results: StateFlow<List<GeocodingResult>> = _results.asStateFlow()
    /** The query read as coordinates, when it is one. */
    val parsedCoordinate: StateFlow<Coordinate?> = _parsed.asStateFlow()
    /** The query looks like coordinates but isn't a valid pair. */
    val coordinatesOutOfRange: StateFlow<Boolean> = _outOfRange.asStateFlow()
    val isSearching: StateFlow<Boolean> = _isSearching.asStateFlow()
    val searchFailed: StateFlow<Boolean> = _searchFailed.asStateFlow()

    /** Re-reads the query: coordinates at once, otherwise a search after the debounce. */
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

    fun placeFrom(result: GeocodingResult) = Place(UUID.randomUUID(), result.displayName, result.coordinate)

    /** A place at typed coordinates, named after them when the name is blank. */
    fun placeFrom(coordinate: Coordinate, name: String): Place {
        val trimmed = name.trim()
        val formats = Formats(Text(strings, display.locale), display)
        return Place(UUID.randomUUID(), trimmed.ifEmpty { formats.coordinate(coordinate, store.settings.value.coordinateFormat) }, coordinate)
    }

    /** Saves the place and shows it. */
    fun add(place: Place) {
        store.addPlace(place)
        store.selectedPlaceId = place.id
    }

    companion object {
        private const val MINIMUM_QUERY_LENGTH = 2
        private const val ALLOWED = "0123456789.,;:+-−°'\"′″NSEWnsew"
        private val NUMBER = Regex("""\d+(?:[.,]\d+)?""")

        /** Digits, signs, separators, degree marks and compass letters only, with at least two numbers. */
        private fun looksLikeCoordinates(text: String): Boolean =
            text.all { it.isWhitespace() || it in ALLOWED } && NUMBER.findAll(text).count() >= 2
    }
}
