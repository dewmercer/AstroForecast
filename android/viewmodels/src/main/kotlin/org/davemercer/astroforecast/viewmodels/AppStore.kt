// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/AppStore.kt
//
// Purpose:
//   The user's settings and the app store, which keeps places, settings and sent alerts as JSON files.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonPrimitive
import org.davemercer.astroforecast.core.forecast.NightRatingOptions
import org.davemercer.astroforecast.core.lightpollution.AutoBortlePolicy
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.UUIDSerializer
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID

/**
 * Wind and jet-stream speed units.
 *
 * @property key The Apple apps' unit key: "kmh", "mph", "ms" or "kn".
 */
enum class SpeedUnit(internal val key: String) {
    /** km/h. */
    KilometersPerHour("kmh"),
    /** mph. */
    MilesPerHour("mph"),
    /** m/s. */
    MetersPerSecond("ms"),
    /** Knots. */
    Knots("kn"),
}

/**
 * Temperature units.
 *
 * @property key The Apple apps' unit key: "C" or "F".
 */
enum class TemperatureUnit(internal val key: String) {
    /** °C. */
    Celsius("C"),
    /** °F. */
    Fahrenheit("F"),
}

/** How coordinates are shown: 51.51°, -0.13° or 51°30′27″N, 0°07′40″W. */
@Serializable
enum class CoordinateFormat {
    /** Decimal degrees: 51.51°, -0.13°. */
    @SerialName("decimal") Decimal,
    /** Degrees, minutes and seconds: 51°30′27″N, 0°07′40″W. */
    @SerialName("degreesMinutesSeconds") DegreesMinutesSeconds,
}

/** Which zone times are shown in. Nights are always computed in the place's zone. */
@Serializable
enum class TimeDisplay {
    /** The place's own time zone. */
    @SerialName("local") Local,
    /** UTC. */
    @SerialName("utc") Utc,
}

/** A 12- or 24-hour clock for times. Null in the settings follows the phone's setting. */
@Serializable
enum class ClockFormat {
    /** A 12-hour clock. */
    @SerialName("twelveHour") TwelveHour,
    /** A 24-hour clock. */
    @SerialName("twentyFourHour") TwentyFourHour,
}

/**
 * The user's display and alert choices (the Mac `AppSettings`). Null units follow the region ("Automatic").
 *
 * @property temperatureUnit The temperature unit, or null to follow the region.
 * @property speedUnit The wind-speed unit, or null to follow the region.
 * @property coordinateFormat How coordinates are shown.
 * @property timeDisplay Local or UTC times.
 * @property clock The 12- or 24-hour clock, or null to follow the phone.
 * @property weatherModel The Open-Meteo model forecasts come from.
 * @property ignoreMoonForDeepSky Whether deep sky is rated by twilight alone.
 * @property nightRating The observation windows, twilight and consecutive-hours options.
 * @property notificationRule The evening alert's rule.
 * @property selectedPlaceId The place last viewed, or null for the default.
 */
@Serializable
data class AppSettings(
    @Serializable(with = TemperatureKeySerializer::class) val temperatureUnit: TemperatureUnit? = null,
    @Serializable(with = SpeedKeySerializer::class) val speedUnit: SpeedUnit? = null,
    val coordinateFormat: CoordinateFormat = CoordinateFormat.Decimal,
    val timeDisplay: TimeDisplay = TimeDisplay.Local,
    /** Null follows the phone's 12/24-hour setting. */
    val clock: ClockFormat? = null,
    /** The Open-Meteo model forecasts come from; best match fills any other model's gaps. */
    @Serializable(with = WeatherModelSerializer::class) val weatherModel: WeatherModel = WeatherModel.BestMatch,
    /** Rate deep sky by twilight alone, e.g. for narrowband imaging. */
    val ignoreMoonForDeepSky: Boolean = false,
    /** The observation windows, whether twilight counts and the run of hours a night is scored by. */
    val nightRating: NightRatingOptions = NightRatingOptions(),
    val notificationRule: NotificationRule = NotificationRule(),
    /** The place last viewed, so the app reopens on it. Null means the default. */
    @Serializable(with = UUIDSerializer::class) val selectedPlaceId: UUID? = null,
    /** Look up each place's Bortle class on lightpollutionmap.info; on by default. Classes set by hand are never changed. */
    val autoBortle: Boolean = true,
)

/**
 * Places and settings as JSON files in one directory (the app's files directory), saved on every change, as
 * AppStore.cs. Coordinates are rounded to 2 places (about 1 km) before they are stored. A missing or unreadable
 * file starts empty. Thread-safe: the evening check records sent nights from a background worker.
 *
 * @property directory The folder holding places.json, settings.json and sent-nights.json.
 */
class AppStore(private val directory: File) {
    /** The saved places, in the user's order. */
    private var savedPlaces: MutableList<Place> = mutableListOf()
    /** The settings, as a flow the screens collect. */
    private val settingsState: MutableStateFlow<AppSettings>
    /** Counts changes to places or settings. */
    private val changeCount = MutableStateFlow(0L)
    /**
     * The files that exist but couldn't be read: they are never written this session, so defaults in memory can't
     * replace what is on disk. Files that read but don't decode are overwritten as before. Declared before `init`,
     * which fills it.
     */
    private val unreadable: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()

    /** The current-location place, or null. Declared before `init`, which sets it. */
    var current: Place? = null
        @Synchronized get
        private set

    init {
        read("places.json", PlacesFile.serializer())?.let { places ->
            savedPlaces = places.saved.orEmpty().toMutableList()
            current = places.current
        }
        settingsState = MutableStateFlow(read("settings.json", AppSettings.serializer()) ?: AppSettings())
    }

    /** Counts changes to places or settings; collect it to refresh. */
    val changes: StateFlow<Long> = changeCount.asStateFlow()
    /** The user's settings. */
    val settings: StateFlow<AppSettings> = settingsState.asStateFlow()

    /** The saved places, in the user's order. */
    val saved: List<Place> @Synchronized get() = savedPlaces.toList()

    /** The current location first, then the saved places. */
    val allPlaces: List<Place> @Synchronized get() = listOfNotNull(current) + savedPlaces

    /** The place last viewed, so the app reopens on it. null means the default (see `ForecastViewModel`). */
    var selectedPlaceId: UUID?
        get() = settingsState.value.selectedPlaceId
        set(value) = updateSettings { it.copy(selectedPlaceId = value) }

    /** The place being forecast: the selected one, falling back to the current location, else the first saved place. */
    val selectedPlace: Place?
        get() {
            val all = allPlaces
            return all.firstOrNull { it.id == selectedPlaceId } ?: all.firstOrNull()
        }

    /**
     * Adds a saved place.
     *
     * @param place The place; its coordinate is rounded to 2 places.
     */
    @Synchronized
    fun addPlace(place: Place) {
        savedPlaces.add(place.copy(coordinate = place.coordinate.rounded(2)))
        savePlaces()
    }

    /**
     * Renames a saved place; an unknown id does nothing.
     *
     * @param id The place's id.
     * @param name The new name.
     */
    @Synchronized
    fun renamePlace(id: UUID, name: String) = updatePlace(id) { it.copy(name = name) }

    /**
     * Sets (or, with null, clears) a saved place's Bortle class, kept within 1–9.
     *
     * @param id The place's id.
     * @param bortle The class, clamped to 1–9, or null.
     */
    @Synchronized
    fun setBortle(id: UUID, bortle: Int?) =
        updatePlace(id) { it.copy(bortle = bortle?.coerceIn(1, 9), bortleIsAutomatic = false, bortlePulledAt = null) }

    /**
     * The saved place or the current location with an id.
     *
     * @param id The place's id.
     * @return The place, or null when there is none.
     */
    @Synchronized
    fun place(id: UUID): Place? = allPlaces.firstOrNull { it.id == id }

    /**
     * Applies an automatic Bortle lookup to the current location or a saved place. A class the user set is never
     * replaced; a null class clears an automatic one. Does nothing when the place is gone.
     *
     * @param id The place's id.
     * @param bortle The looked-up class (1 to 9, clamped), or null to clear an automatic class.
     * @param pulledAt Where it was looked up.
     */
    @Synchronized
    fun applyAutomaticBortle(id: UUID, bortle: Int?, pulledAt: Coordinate) {
        val clamped = bortle?.coerceIn(1, 9)
        if (current?.id == id) {
            current = AutoBortlePolicy.applying(clamped, pulledAt, current!!)
            savePlaces()
        } else {
            updatePlace(id) { AutoBortlePolicy.applying(clamped, pulledAt, it) }
        }
    }

    /**
     * Moves a saved place; an index out of range does nothing.
     *
     * @param from The place's index now.
     * @param to The index to move it to.
     */
    @Synchronized
    fun movePlace(from: Int, to: Int) {
        if (from !in savedPlaces.indices) return
        val place = savedPlaces.removeAt(from)
        savedPlaces.add(to.coerceIn(0, savedPlaces.size), place)
        savePlaces()
    }

    /**
     * Deletes a saved place. An evening alert set for it falls back to the current location.
     *
     * @param id The place's id.
     */
    @Synchronized
    fun deletePlace(id: UUID) {
        savedPlaces.removeAll { it.id == id }
        savePlaces()
    }

    /**
     * The saved place within about 1 km of [coordinate].
     *
     * @param coordinate The place.
     * @return The place, or null.
     */
    @Synchronized
    fun savedPlaceNear(coordinate: Coordinate): Place? = savedPlaces.firstOrNull { it.coordinate.rounded(2) == coordinate.rounded(2) }

    /**
     * Keeps the same id, so a selection survives a new fix.
     *
     * @param coordinate The device's location.
     * @param name Its name.
     */
    @Synchronized
    fun updateCurrentLocation(coordinate: Coordinate, name: String) {
        val moved = current
        current = moved?.copy(name = name, coordinate = coordinate.rounded(2), isCurrentLocation = true)
            ?: Place(UUID.randomUUID(), name, coordinate.rounded(2), isCurrentLocation = true)
        savePlaces()
    }

    /** Forgets the current location. */
    @Synchronized
    fun clearCurrentLocation() {
        current = null
        savePlaces()
    }

    /**
     * Changes the settings and saves them; an edit that changes nothing does nothing.
     *
     * @param change The edit.
     */
    @Synchronized
    fun updateSettings(change: (AppSettings) -> AppSettings) {
        val updated = change(settingsState.value)
        if (updated == settingsState.value) return
        settingsState.value = updated
        write("settings.json", AppSettings.serializer(), updated)
        changeCount.value++
    }

    /**
     * Nights already alerted, oldest first (the latest 14). Kept in their own file and read fresh each time, because
     * the background evening check records them while the app may be open and writing settings.json.
     */
    val sentNightKeys: List<String> @Synchronized get() = read("sent-nights.json", KEYS) ?: emptyList()

    /**
     * Remembers a sent alert, keeping the latest `SentKeyLimit`.
     *
     * @param nightKey The alert's key.
     */
    @Synchronized
    fun recordSent(nightKey: String) {
        val keys = sentNightKeys
        if (nightKey in keys) return
        write("sent-nights.json", KEYS, (keys + nightKey).takeLast(SENT_KEY_LIMIT))
    }

    /**
     * Forgets every sent alert, so a changed rule can alert tonight.
     *
     */
    @Synchronized
    fun clearSentNightKeys() = write("sent-nights.json", KEYS, emptyList())

    /**
     * Applies an edit to a saved place and saves; an unknown id does nothing.
     *
     * @param id The place's id.
     * @param change The edit.
     */
    private fun updatePlace(id: UUID, change: (Place) -> Place) {
        val index = savedPlaces.indexOfFirst { it.id == id }
        if (index < 0) return
        savedPlaces[index] = change(savedPlaces[index])
        savePlaces()
    }

    /** Saves the places and raises `Changed`. */
    private fun savePlaces() {
        write("places.json", PlacesFile.serializer(), PlacesFile(savedPlaces.toList(), current))
        changeCount.value++
    }

    /**
     * Reads a JSON file in the folder.
     *
     * @param name The file's name.
     * @param serializer Reads the file's JSON.
     * @return Its contents, or null when it is missing or can't be read.
     */
    private fun <T> read(name: String, serializer: KSerializer<T>): T? = try {
        val file = File(directory, name)
        if (!file.exists()) {
            null
        } else {
            val text = try {
                file.readText().also { unreadable.remove(name) }
            } catch (e: IOException) {
                unreadable.add(name)
                null
            }
            text?.let { JSON.decodeFromString(serializer, it) }
        }
    } catch (e: RuntimeException) {
        // SerializationException, IllegalArgumentException: a corrupt or foreign file starts empty.
        null
    }

    /**
     * Atomic: a temporary file in the same directory, then a replace. A failed write keeps the old file, and a file
     * that couldn't be read at startup is left alone.
     *
     * @param name The file's name.
     * @param serializer Writes the value as JSON.
     * @param value What to write.
     */
    private fun <T> write(name: String, serializer: KSerializer<T>, value: T) {
        if (name in unreadable) return
        try {
            directory.mkdirs()
            val target = File(directory, name)
            val temporary = File(directory, "$name.${UUID.randomUUID().toString().replace("-", "")}.tmp")
            temporary.writeText(JSON.encodeToString(serializer, value))
            Files.move(temporary.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
        } catch (e: IOException) {
            // Nothing to do: the change stays in memory for this session.
        }
    }

    /**
     * The places file: the saved places and the current location.
     *
     * @property saved The saved places.
     * @property current The current-location place, or null.
     */
    @Serializable
    private data class PlacesFile(val saved: List<Place>? = null, val current: Place? = null)

    companion object {
        /** How many sent-alert keys are kept (two weeks of nights). */
        private const val SENT_KEY_LIMIT = 14
        /** Reads and writes the sent-alert keys. */
        private val KEYS = ListSerializer(String.serializer())
        /** How the files are written and read: camel case, the Apple apps' unit keys, enums as strings. */
        internal val JSON = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
            prettyPrint = true
        }
    }
}

/**
 * Units as the Apple apps' `UnitKeys` ("C", "F", "kmh", "ms", "mph", "kn"). An unknown key reads as Automatic.
 *
 * @param name The serial name.
 * @property keys Each key's unit.
 * @property keyOf A unit's key.
 */
@OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
internal abstract class UnitKeySerializer<T : Any>(name: String, private val keys: Map<String, T>, private val keyOf: (T) -> String) : KSerializer<T?> {
    /** A string. */
    override val descriptor = PrimitiveSerialDescriptor(name, PrimitiveKind.STRING)

    /**
     * Reads a unit key; anything else reads as null (Automatic).
     *
     * @param decoder The decoder (JSON only).
     * @return The unit, or null.
     */
    override fun deserialize(decoder: Decoder): T? {
        val element = (decoder as JsonDecoder).decodeJsonElement()
        return (element as? JsonPrimitive)?.takeIf { it.isString }?.content?.let { keys[it] }
    }

    /**
     * Writes the unit's key, or null for Automatic.
     *
     * @param encoder The encoder.
     * @param value The unit, or null.
     */
    override fun serialize(encoder: Encoder, value: T?) {
        if (value == null) encoder.encodeNull() else encoder.encodeString(keyOf(value))
    }
}

/** Temperature units by their keys. */
internal object TemperatureKeySerializer : UnitKeySerializer<TemperatureUnit>(
    "TemperatureUnit", TemperatureUnit.entries.associateBy { it.key }, { it.key },
)

/** Speed units by their keys. */
internal object SpeedKeySerializer : UnitKeySerializer<SpeedUnit>("SpeedUnit", SpeedUnit.entries.associateBy { it.key }, { it.key })

/** The model by its camel-case name, as the Windows settings file ("bestMatch", "gfs"); unknown reads as best match. */
internal object WeatherModelSerializer : KSerializer<WeatherModel> {
    /** A string. */
    override val descriptor = PrimitiveSerialDescriptor("WeatherModel", PrimitiveKind.STRING)
    /**
     * A model's camel-case name.
     *
     * @param model The weather model.
     * @return The name, e.g. "bestMatch".
     */
    private fun nameOf(model: WeatherModel) = model.name.replaceFirstChar { it.lowercase() }
    /**
     * Reads a model by its name; an unknown name reads as best match.
     *
     * @param decoder The decoder.
     * @return The model.
     */
    override fun deserialize(decoder: Decoder): WeatherModel {
        val name = decoder.decodeString()
        return WeatherModel.entries.firstOrNull { nameOf(it) == name } ?: WeatherModel.BestMatch
    }
    /**
     * Writes the model's name.
     *
     * @param encoder The encoder.
     * @param value The model.
     */
    override fun serialize(encoder: Encoder, value: WeatherModel) = encoder.encodeString(nameOf(value))
}
