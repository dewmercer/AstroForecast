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

/** Units, time display, clock, weather model, coordinate format, the Moon option and observing, saved as they change. */
class SettingsViewModel(private val store: AppStore, private val strings: Strings, private val display: DisplayContext) {
    private val automatic = strings["Automatic (region)"]

    val temperatureOptions: List<Option<TemperatureUnit>> =
        listOf(Option<TemperatureUnit>(automatic, null)) + TemperatureUnit.entries.map { Option(Formats.unitName(it), it) }

    val speedOptions: List<Option<SpeedUnit>> = listOf(Option<SpeedUnit>(automatic, null)) +
        listOf(SpeedUnit.KilometersPerHour, SpeedUnit.MetersPerSecond, SpeedUnit.MilesPerHour, SpeedUnit.Knots).map { Option(Formats.unitName(it), it) }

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

    val clockOptions = listOf(
        Option<ClockFormat>(strings["Phone setting"], null),
        Option(strings["12-hour"], ClockFormat.TwelveHour),
        Option(strings["24-hour"], ClockFormat.TwentyFourHour),
    )

    val coordinateOptions = listOf(
        Option(strings["Decimal"], CoordinateFormat.Decimal),
        Option(strings["Degrees, minutes, seconds"], CoordinateFormat.DegreesMinutesSeconds),
    )

    private val settings get() = store.settings.value

    var temperatureUnit: TemperatureUnit?
        get() = settings.temperatureUnit
        set(value) = store.updateSettings { it.copy(temperatureUnit = value) }

    var speedUnit: SpeedUnit?
        get() = settings.speedUnit
        set(value) = store.updateSettings { it.copy(speedUnit = value) }

    var timeDisplay: TimeDisplay
        get() = settings.timeDisplay
        set(value) = store.updateSettings { it.copy(timeDisplay = value) }

    var weatherModel: WeatherModel
        get() = settings.weatherModel
        set(value) = store.updateSettings { it.copy(weatherModel = value) }

    var clock: ClockFormat?
        get() = settings.clock
        set(value) = store.updateSettings { it.copy(clock = value) }

    var coordinateFormat: CoordinateFormat
        get() = settings.coordinateFormat
        set(value) = store.updateSettings { it.copy(coordinateFormat = value) }

    var ignoreMoonForDeepSky: Boolean
        get() = settings.ignoreMoonForDeepSky
        set(value) = store.updateSettings { it.copy(ignoreMoonForDeepSky = value) }

    val nightRating: NightRatingOptions get() = settings.nightRating

    val canAddObservationWindow: Boolean get() = nightRating.windows.size < NightRatingOptions.MAXIMUM_WINDOWS

    /** Adds the next suggested window (19:00–00:00, then 04:00–06:00). */
    fun addObservationWindow() {
        if (!canAddObservationWindow) return
        updateNightRating { it.copy(windows = it.windows + SUGGESTED_WINDOWS[it.windows.size]) }
    }

    fun removeObservationWindow(index: Int) = updateNightRating {
        if (index !in it.windows.indices) it else it.copy(windows = it.windows.filterIndexed { i, _ -> i != index })
    }

    fun setObservationWindow(index: Int, startHour: Int? = null, endHour: Int? = null) = updateNightRating {
        if (index !in it.windows.indices) return@updateNightRating it
        val window = it.windows[index]
        it.copy(windows = it.windows.toMutableList().also { list ->
            list[index] = ObservationWindow(startHour ?: window.startHour, endHour ?: window.endHour)
        })
    }

    var ignoreTwilight: Boolean
        get() = nightRating.ignoreTwilight
        set(value) = updateNightRating { it.copy(ignoreTwilight = value) }

    var consecutiveHours: Int
        get() = nightRating.consecutiveHours
        set(value) = updateNightRating { it.copy(consecutiveHours = value) }

    /** "Window 1", "Window 2". */
    fun windowLabel(index: Int): String = AppleFormat.apply(display.locale, strings["Window %lld"], index + 1)

    /** A window's opening hours (0–23) and closing hours (1–24, 24 reading as midnight), on the app's clock. */
    val startHourOptions: List<Option<Int>> get() = hourOptions(0..23)
    val endHourOptions: List<Option<Int>> get() = hourOptions(1..24)

    private fun hourOptions(hours: IntRange): List<Option<Int>> {
        val formats = Formats(Text(strings, display.locale), display, clock)
        return hours.map { Option(formats.time((it % 24) * 3600.0, java.time.ZoneOffset.UTC), it) }
    }

    private fun updateNightRating(change: (NightRatingOptions) -> NightRatingOptions) =
        store.updateSettings { it.copy(nightRating = change(it.nightRating).normalized()) }

    /**
     * Puts every setting back to its default: units, time display, clock, coordinates, weather model, the Moon,
     * observing and the evening alert (turned off). Places, the observing log and the place last viewed are kept.
     */
    fun resetToDefaults() = store.updateSettings { AppSettings(selectedPlaceId = it.selectedPlaceId) }

    /** Whether times show on a 12-hour clock: the chosen clock, or the phone's. */
    val uses12HourClock: Boolean get() = Formats.is12Hour(clock, display)

    /** The unit in use: the chosen one, or the region's. */
    val effectiveSpeedUnit: SpeedUnit get() = speedUnit ?: display.defaultSpeedUnit
    val effectiveTemperatureUnit: TemperatureUnit get() = temperatureUnit ?: display.defaultTemperatureUnit

    private companion object {
        /** New windows: the evening, then the hours before dawn. */
        val SUGGESTED_WINDOWS = listOf(ObservationWindow(19, 24), ObservationWindow(4, 6))
    }
}

/**
 * The observing log, kept on the phone in `observing-log.json` beside the places and settings, in the Apple apps'
 * format (they sync theirs through iCloud).
 */
class LogStore(directory: File, private val now: () -> Double = { System.currentTimeMillis() / 1000.0 }) {
    private val file = File(directory, "observing-log.json")
    private val _entries = MutableStateFlow(
        ObservingLog.sorted(if (file.exists()) runCatching { ObservingLog.decode(file.readText()) }.getOrNull().orEmpty() else emptyList()),
    )

    /** Newest observation first. */
    val entriesFlow: StateFlow<List<LogEntry>> = _entries.asStateFlow()
    val entries: List<LogEntry> get() = _entries.value

    /** Adds or replaces an entry, stamped with the time of the edit. */
    @Synchronized
    fun save(entry: LogEntry) {
        _entries.value = ObservingLog.sorted(_entries.value.filter { it.id != entry.id } + entry.copy(modified = now()))
        persist()
    }

    @Synchronized
    fun delete(id: UUID) {
        _entries.value = _entries.value.filter { it.id != id }
        persist()
    }

    private fun persist() {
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

/** A log entry in the list: when and where, the sky as seen and as forecast, and the targets. */
data class LogRowViewModel(val id: UUID, val date: String, val place: String, val seen: String?, val forecast: String?, val targets: String?)

/** The log screen: rows, a draft for the night on screen, the rating choices for the editor, and the accuracy summary. */
class LogViewModel(
    private val log: LogStore,
    private val strings: Strings,
    private val settings: () -> AppSettings,
    private val display: DisplayContext,
) {
    private fun text() = Text(strings, display.locale)

    val ratingOptions: List<Option<Rating>> = run {
        val text = text()
        val scores = ScoreText(text, Formats(text, display))
        listOf(Option<Rating>(strings["Not rated"], null)) +
            listOf(Rating.Excellent, Rating.Good, Rating.Fair, Rating.Poor, Rating.Bad).map { Option(scores.ratingLabel(it), it) }
    }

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

    val accuracy: List<List<String>> get() = LogAccuracy.compute(log.entries).map { accuracyLines(it, text()) }

    fun entry(id: UUID): LogEntry? = log.entries.firstOrNull { it.id == id }
    fun save(entry: LogEntry) = log.save(entry)
    fun delete(id: UUID) = log.delete(id)

    private fun seen(entry: LogEntry, text: Text, scores: ScoreText): String? {
        val parts = listOfNotNull(
            entry.seeing?.let { text.t("Seeing: %@", scores.ratingLabel(it)) },
            entry.transparency?.let { text.t("Transparency: %@", scores.ratingLabel(it)) },
        )
        return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ")
    }

    private fun forecast(entry: LogEntry, text: Text, scores: ScoreText): String? {
        val planetary = entry.forecastPlanetary ?: return null
        val deepSky = entry.forecastDeepSky ?: return null
        return text.t("Forecast: Planetary %@ · Deep sky %@", scores.ratingLabel(planetary), scores.ratingLabel(deepSky))
    }

    companion object {
        /** Per score: its title, "6 of 9 nights within one step" and, when the forecast leans one way, how far. */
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

        /** A new entry for the night on screen: at the start of its dark hours (else now), at its place, with its forecast. */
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
