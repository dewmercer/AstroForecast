// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/SettingsLogViewModels.kt
//
// Purpose:
//   The settings view model, the observing log store and the log view model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.NightRatingOptions
import org.davemercer.astroforecast.core.forecast.ObservationWindow
import org.davemercer.astroforecast.core.log.AccuracyKind
import org.davemercer.astroforecast.core.log.LogAccuracy
import org.davemercer.astroforecast.core.log.LogEntry
import org.davemercer.astroforecast.core.log.ObservingLog
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.UUID
import kotlin.math.abs

// Ports of SettingsViewModel.cs and LogViewModel.cs.

/**
 * Units, time display, clock, weather model, coordinate format, the Moon option and observing, saved as they
 * change.
 *
 * @property store The app's saved state.
 * @property strings The text lookup.
 * @property display The phone's locale, clock and zone.
 */
class SettingsViewModel(private val store: AppStore, private val strings: Strings, private val display: DisplayContext) {
    /** The label for following the region's units. */
    private val automatic = strings["Automatic (region)"]

    /** Temperature units: Automatic, °C, °F. */
    val temperatureOptions: List<Option<TemperatureUnit>> =
        listOf(Option<TemperatureUnit>(automatic, null)) + TemperatureUnit.entries.map { Option(Formats.unitName(it), it) }

    /** Speed units: Automatic, km/h, m/s, mph, knots. */
    val speedOptions: List<Option<SpeedUnit>> = listOf(Option<SpeedUnit>(automatic, null)) +
        listOf(SpeedUnit.KilometersPerHour, SpeedUnit.MetersPerSecond, SpeedUnit.MilesPerHour, SpeedUnit.Knots).map { Option(Formats.unitName(it), it) }

    /** Time display: local or UTC. */
    val timeOptions = listOf(Option(strings["Local"], TimeDisplay.Local), Option(strings["UTC"], TimeDisplay.Utc))

    /** Best match, then the models by name (names are not translated). */
    val weatherModelOptions: List<Option<WeatherModel>> = WeatherModel.entries.map {
        Option(
            when (it) {
                WeatherModel.BestMatch -> strings["Best match"]
                WeatherModel.Ecmwf -> "ECMWF"
                WeatherModel.Gfs -> "GFS (NOAA)"
                WeatherModel.Icon -> "ICON (DWD)"
                WeatherModel.Ukmo -> "UK Met Office"
                WeatherModel.MeteoFrance -> "Météo-France"
                WeatherModel.Gem -> "GEM (Canada)"
            },
            it,
        )
    }

    /** Clock: the phone's setting, 12-hour or 24-hour. */
    val clockOptions = listOf(
        Option<ClockFormat>(strings["Phone setting"], null),
        Option(strings["12-hour"], ClockFormat.TwelveHour),
        Option(strings["24-hour"], ClockFormat.TwentyFourHour),
    )

    /** Coordinate format: decimal or degrees, minutes, seconds. */
    val coordinateOptions = listOf(
        Option(strings["Decimal"], CoordinateFormat.Decimal),
        Option(strings["Degrees, minutes, seconds"], CoordinateFormat.DegreesMinutesSeconds),
    )

    /** The current settings. */
    private val settings get() = store.settings.value

    /** The chosen temperature unit, or null for the region's. */
    var temperatureUnit: TemperatureUnit?
        get() = settings.temperatureUnit
        set(value) = store.updateSettings { it.copy(temperatureUnit = value) }

    /** The chosen speed unit, or null for the region's. */
    var speedUnit: SpeedUnit?
        get() = settings.speedUnit
        set(value) = store.updateSettings { it.copy(speedUnit = value) }

    /** Local or UTC times. */
    var timeDisplay: TimeDisplay
        get() = settings.timeDisplay
        set(value) = store.updateSettings { it.copy(timeDisplay = value) }

    /** The weather model forecasts come from. */
    var weatherModel: WeatherModel
        get() = settings.weatherModel
        set(value) = store.updateSettings { it.copy(weatherModel = value) }

    /** The chosen clock, or null for the phone's. */
    var clock: ClockFormat?
        get() = settings.clock
        set(value) = store.updateSettings { it.copy(clock = value) }

    /** How coordinates are written. */
    var coordinateFormat: CoordinateFormat
        get() = settings.coordinateFormat
        set(value) = store.updateSettings { it.copy(coordinateFormat = value) }

    /** Rate deep-sky darkness by the Sun alone, ignoring the Moon. */
    var ignoreMoonForDeepSky: Boolean
        get() = settings.ignoreMoonForDeepSky
        set(value) = store.updateSettings { it.copy(ignoreMoonForDeepSky = value) }

    /** Look up each place's Bortle class automatically (lightpollutionmap.info). */
    var autoBortle: Boolean
        get() = settings.autoBortle
        set(value) = store.updateSettings { it.copy(autoBortle = value) }

    /** Observation windows, twilight and the run of hours nights are rated by. */
    val nightRating: NightRatingOptions get() = settings.nightRating

    /** Whether another window can be added. */
    val canAddObservationWindow: Boolean get() = nightRating.windows.size < NightRatingOptions.MAXIMUM_WINDOWS

    /** Adds the next suggested window (19:00–00:00, then 04:00–06:00). */
    fun addObservationWindow() {
        if (!canAddObservationWindow) return
        updateNightRating { it.copy(windows = it.windows + SUGGESTED_WINDOWS[it.windows.size]) }
    }

    /**
     * Removes a window; an index out of range does nothing.
     *
     * @param index The window's index.
     */
    fun removeObservationWindow(index: Int) = updateNightRating {
        if (index !in it.windows.indices) it else it.copy(windows = it.windows.filterIndexed { i, _ -> i != index })
    }

    /**
     * Changes a window's hours; an index out of range does nothing.
     *
     * @param index The window's index.
     * @param startHour The new opening hour, or null to keep it.
     * @param endHour The new closing hour, or null to keep it.
     */
    fun setObservationWindow(index: Int, startHour: Int? = null, endHour: Int? = null) = updateNightRating {
        if (index !in it.windows.indices) return@updateNightRating it
        val window = it.windows[index]
        it.copy(windows = it.windows.toMutableList().also { list ->
            list[index] = ObservationWindow(startHour ?: window.startHour, endHour ?: window.endHour)
        })
    }

    /** Leave twilight hours out of the scores: the user observes only in full dark. */
    var ignoreTwilight: Boolean
        get() = nightRating.ignoreTwilight
        set(value) = updateNightRating { it.copy(ignoreTwilight = value) }

    /**
     * The run of hours a night is scored by. 1 scores by the best window (`BestWindow.Find`); more scores by the
     * best average over that many consecutive rated hours, and a night without such a run has no score.
     */
    var consecutiveHours: Int
        get() = nightRating.consecutiveHours
        set(value) = updateNightRating { it.copy(consecutiveHours = value) }

    /**
     * "Window 1", "Window 2".
     *
     * @param index The window's index.
     * @return The label.
     */
    fun windowLabel(index: Int): String = AppleFormat.apply(display.locale, strings["Window %lld"], index + 1)

    /** A window's opening hours (0–23) and closing hours (1–24, 24 reading as midnight), on the app's clock. */
    val startHourOptions: List<Option<Int>> get() = hourOptions(0..23)
    /** A window's closing hours: 1–24, 24 reading as midnight. */
    val endHourOptions: List<Option<Int>> get() = hourOptions(1..24)

    /**
     * Hours as choices, labelled on the app's clock.
     *
     * @param hours The hours, where 24 is midnight.
     * @return Each hour's label and value.
     */
    private fun hourOptions(hours: IntRange): List<Option<Int>> {
        val formats = Formats(Text(strings, display.locale), display, clock)
        return hours.map { Option(formats.time((it % 24) * 3600.0, java.time.ZoneOffset.UTC), it) }
    }

    /**
     * Changes the night rating options and saves them.
     *
     * @param change The edit.
     */
    private fun updateNightRating(change: (NightRatingOptions) -> NightRatingOptions) =
        store.updateSettings { it.copy(nightRating = change(it.nightRating).normalized()) }

    /**
     * Puts every setting back to its default: units, time display, clock, coordinates, weather model, the Moon,
     * observing and the evening alert (turned off). Places, the observing log and the place last viewed are kept.
     *
     */
    fun resetToDefaults() = store.updateSettings { AppSettings(selectedPlaceId = it.selectedPlaceId) }

    /** Whether times show on a 12-hour clock: the chosen clock, or the phone's. */
    val uses12HourClock: Boolean get() = Formats.is12Hour(clock, display)

    /** The unit in use: the chosen one, or the region's. */
    val effectiveSpeedUnit: SpeedUnit get() = speedUnit ?: display.defaultSpeedUnit
    /** The temperature unit in use: the chosen one, or the region's. */
    val effectiveTemperatureUnit: TemperatureUnit get() = temperatureUnit ?: display.defaultTemperatureUnit

    private companion object {
        /** New windows: the evening, then the hours before dawn. */
        val SUGGESTED_WINDOWS = listOf(ObservationWindow(19, 24), ObservationWindow(4, 6))
    }
}

/**
 * The observing log, kept on the phone in `observing-log.json` beside the places and settings, in the Apple apps'
 * format (they sync theirs through iCloud).
 *
 * @param directory The folder holding observing-log.json.
 * @property now The current time, Unix seconds (replaceable in tests).
 */
class LogStore(directory: File, private val now: () -> Double = { System.currentTimeMillis() / 1000.0 }) {
    /** The log file. */
    private val file = File(directory, "observing-log.json")
    /**
     * True when the log file exists but couldn't be read at startup: it is then never written, so an empty log in
     * memory can't replace the entries on disk. (A file that reads but can't be decoded starts empty, as before.)
     */
    private var readFailed = false
    /** The entries, newest first. */
    private val _entries = MutableStateFlow(ObservingLog.sorted(read()))

    /** Newest observation first. */
    val entriesFlow: StateFlow<List<LogEntry>> = _entries.asStateFlow()
    /** Newest observation first. */
    val entries: List<LogEntry> get() = _entries.value

    /**
     * Adds or replaces an entry, stamped with the time of the edit.
     *
     * @param entry The entry.
     */
    @Synchronized
    fun save(entry: LogEntry) {
        _entries.value = ObservingLog.sorted(_entries.value.filter { it.id != entry.id } + entry.copy(modified = now()))
        persist()
    }

    /**
     * Deletes an entry; an unknown id does nothing.
     *
     * @param id The entry's id.
     */
    @Synchronized
    fun delete(id: UUID) {
        _entries.value = _entries.value.filter { it.id != id }
        persist()
    }

    /**
     * Reads the log file, noting in [readFailed] when it exists but can't be read.
     *
     * @return The entries; empty when there is no file, it can't be read, or it can't be decoded.
     */
    private fun read(): List<LogEntry> {
        if (!file.exists()) return emptyList()
        val text = try {
            file.readText()
        } catch (e: IOException) {
            readFailed = true
            return emptyList()
        }
        return runCatching { ObservingLog.decode(text) }.getOrNull().orEmpty()
    }

    /** Writes the log through a temporary file; does nothing when the file couldn't be read at startup. */
    private fun persist() {
        if (readFailed) return
        try {
            file.parentFile?.mkdirs()
            val temporary = File(file.parentFile, file.name + ".tmp")
            temporary.writeText(ObservingLog.encode(_entries.value))
            Files.move(temporary.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
        } catch (e: IOException) {
            // The entry stays in memory for this session.
        }
    }
}

/**
 * A log entry in the list: when and where, the sky as seen and as forecast, and the targets.
 *
 * @property id The entry's id.
 * @property date When it was observed, as text.
 * @property place The place's name.
 * @property seen The seeing and transparency as seen, or null.
 * @property forecast The forecast's ratings, or null.
 * @property targets What was observed.
 */
data class LogRowViewModel(val id: UUID, val date: String, val place: String, val seen: String?, val forecast: String?, val targets: String?)

/**
 * The log screen: rows, a draft for the night on screen, the rating choices for the editor, and the accuracy
 * summary.
 *
 * @property log The observing log.
 * @property strings The text lookup.
 * @property settings Reads the current settings.
 * @property display The phone's locale, clock and zone.
 */
class LogViewModel(
    private val log: LogStore,
    private val strings: Strings,
    private val settings: () -> AppSettings,
    private val display: DisplayContext,
) {
    /**
     * The text lookup in the display locale.
     *
     * @return The lookup.
     */
    private fun text() = Text(strings, display.locale)

    /** The editor's rating choices: Not rated, then Excellent to Bad. */
    val ratingOptions: List<Option<Rating>> = run {
        val text = text()
        val scores = ScoreText(text, Formats(text, display))
        listOf(Option<Rating>(strings["Not rated"], null)) +
            listOf(Rating.Excellent, Rating.Good, Rating.Fair, Rating.Poor, Rating.Bad).map { Option(scores.ratingLabel(it), it) }
    }

    /** The log's entries, newest first. */
    val rows: List<LogRowViewModel>
        get() {
            val text = text()
            val formats = Formats(text, display, settings().clock)
            val scores = ScoreText(text, formats)
            return log.entries.map { e ->
                LogRowViewModel(
                    e.id, formats.dateTime(e.date, display.deviceZone), e.placeName, seen(e, text, scores), forecast(e, text, scores),
                    e.targets.ifEmpty { null },
                )
            }
        }

    /** "Forecast vs what you saw". */
    val accuracyHeading: String get() = strings["Forecast vs what you saw"]

    /** Per score: its title, "6 of 9 nights within one step" and, when the forecast leans one way, how far. */
    val accuracy: List<List<String>> get() = LogAccuracy.compute(log.entries).map { accuracyLines(it, text()) }

    /**
     * The entry with this id.
     *
     * @param id The entry's id.
     * @return The entry, or null.
     */
    fun entry(id: UUID): LogEntry? = log.entries.firstOrNull { it.id == id }
    /**
     * Adds or replaces an entry, stamped with the time of the edit.
     *
     * @param entry The entry.
     */
    fun save(entry: LogEntry) = log.save(entry)
    /**
     * Deletes an entry; an unknown id does nothing.
     *
     * @param id The entry's id.
     */
    fun delete(id: UUID) = log.delete(id)

    /**
     * The sky as seen, e.g. "Seeing: Good · Transparency: Fair".
     *
     * @param entry The entry.
     * @param text The text lookup.
     * @param scores The score wording, for the ratings.
     * @return The line, or null when neither is rated.
     */
    private fun seen(entry: LogEntry, text: Text, scores: ScoreText): String? {
        val parts = listOfNotNull(
            entry.seeing?.let { text.t("Seeing: %@", scores.ratingLabel(it)) },
            entry.transparency?.let { text.t("Transparency: %@", scores.ratingLabel(it)) },
        )
        return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ")
    }

    /**
     * The forecast logged with the entry.
     *
     * @param entry The entry.
     * @param text The text lookup.
     * @param scores The score wording, for the ratings.
     * @return The line, or null when it wasn't forecast.
     */
    private fun forecast(entry: LogEntry, text: Text, scores: ScoreText): String? {
        val planetary = entry.forecastPlanetary ?: return null
        val deepSky = entry.forecastDeepSky ?: return null
        return text.t("Forecast: Planetary %@ · Deep sky %@", scores.ratingLabel(planetary), scores.ratingLabel(deepSky))
    }

    companion object {
        /**
         * Per score: its title, "6 of 9 nights within one step" and, when the forecast leans one way, how far.
         *
         * @param accuracy One score's accuracy.
         * @param text The text lookup.
         * @return The title, the nights within one step and, when it leans one way, how far.
         */
        fun accuracyLines(accuracy: LogAccuracy, text: Text): List<String> {
            val lines = mutableListOf(
                if (accuracy.kind == AccuracyKind.Planetary) text["Planetary vs your seeing"] else text["Deep sky vs your transparency"],
                text.t("%lld of %lld nights within one step", accuracy.withinOne, accuracy.count),
            )
            val steps = DecimalFormat("0.0", DecimalFormatSymbols.getInstance(text.locale)).format(abs(accuracy.bias))
            if (accuracy.runsHigh) {
                lines.add(text.t("The forecast ran high by %@ steps on average.", steps))
            } else if (accuracy.runsLow) {
                lines.add(text.t("The forecast ran low by %@ steps on average.", steps))
            }
            return lines
        }

        /**
         * A new entry for the night on screen: at the start of its dark hours (else now), at its place, with its
         * forecast.
         *
         * @param night The night on screen, or null.
         * @param place Its place, or null.
         * @param now The current time.
         * @return The draft entry.
         */
        fun draft(night: NightForecast?, place: Place?, now: Double): LogEntry {
            val start = night?.window?.darkInterval?.start ?: night?.window?.darkHours?.firstOrNull() ?: now
            val hasHours = night != null && night.hours.isNotEmpty()
            return LogEntry(
                UUID.randomUUID(), start, place?.name ?: "", now, place?.id,
                if (hasHours) night.planetary.rating else null,
                if (hasHours) night.deepSky.rating else null,
            )
        }
    }
}
