package org.davemercer.astroforecast.viewmodels

import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.MoonEvent
import org.davemercer.astroforecast.core.astronomy.MoonEventKind
import org.davemercer.astroforecast.core.astronomy.MoonNight
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.seeing.FactorKind
import org.davemercer.astroforecast.core.seeing.LimitingFactor
import java.math.RoundingMode
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.NumberFormat
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.chrono.IsoChronology
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeFormatterBuilder
import java.time.format.FormatStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.sign

/** The phone's language and region, its 12/24-hour setting, and its time zone. */
data class DisplayContext(val locale: Locale, val is24HourDevice: Boolean, val deviceZone: ZoneId = ZoneId.systemDefault()) {
    private val region get() = locale.country

    /** The region's usual units, as the Mac's "Automatic": mph in the US and UK, °F in the US. */
    val defaultSpeedUnit: SpeedUnit get() = if (region in setOf("US", "LR", "MM", "GB")) SpeedUnit.MilesPerHour else SpeedUnit.KilometersPerHour
    val defaultTemperatureUnit: TemperatureUnit get() = if (region in setOf("US", "LR", "MM")) TemperatureUnit.Fahrenheit else TemperatureUnit.Celsius
}

/**
 * Display formatting for times, nights and units: a port of Formats.cs (the Mac `Formatters`). Times use the chosen
 * clock, or the phone's 12/24-hour setting when none is chosen. Numbers use the locale's marks.
 */
class Formats(private val text: Text, private val display: DisplayContext, private val clock: ClockFormat? = null) {
    private val locale get() = text.locale

    val uses12Hour: Boolean get() = is12Hour(clock, display)

    private fun local(time: Double, zone: ZoneId, pattern: String): String =
        DateTimeFormatter.ofPattern(pattern, locale).format(Instant.ofEpochSecond(floor(time).toLong()).atZone(zone))

    /** Hour and minute with two-digit hours, e.g. "06:00" or "06:00 PM". */
    fun time(time: Double, zone: ZoneId): String = local(time, zone, if (uses12Hour) "hh:mm a" else "HH:mm")

    /** The hour alone, for grid headers, e.g. "18" or "6 PM". */
    fun hour(time: Double, zone: ZoneId): String = local(time, zone, if (uses12Hour) "h a" else "HH")

    /** "18:02–05:41". */
    fun range(interval: Interval, zone: ZoneId): String = text.t("%@–%@", time(interval.start, zone), time(interval.end, zone))

    /** "Best window 01:00–04:00", flagged when the window is only about an hour. */
    fun bestWindow(window: Interval, zone: ZoneId): String =
        if (window.duration < 2 * 3600) text.t("Best window %@ (1\u00A0h only)", range(window, zone)) else text.t("Best window %@", range(window, zone))

    private val monthFirst: Boolean
        get() {
            val pattern = DateTimeFormatterBuilder.getLocalizedDateTimePattern(FormatStyle.MEDIUM, null, IsoChronology.INSTANCE, locale)
            return pattern.indexOf('M') in 0 until pattern.indexOf('d').let { if (it < 0) Int.MAX_VALUE else it }
        }

    private val dayPattern get() = if (monthFirst) "EEE MMM d" else "EEE d MMM"

    /** The evening date, e.g. "Tue 9 Dec", prefixed "Tonight · " for the first night. */
    fun nightTitle(window: NightWindow, isTonight: Boolean): String {
        val date = local(window.start, window.timeZone, dayPattern)
        return if (isTonight) text.t("Tonight · %@", date) else date
    }

    /** A calendar date, e.g. "Mon 14 Dec". */
    fun day(date: LocalDate): String = DateTimeFormatter.ofPattern(dayPattern, locale).format(date)

    /** A date and time, for the offline banner, e.g. "Tue 9 Dec 14:05". */
    fun dateTime(time: Double, zone: ZoneId): String = local(time, zone, dayPattern) + " " + time(time, zone)

    private fun number(value: Double, pattern: String): String =
        DecimalFormat(pattern, DecimalFormatSymbols.getInstance(locale)).apply { roundingMode = RoundingMode.HALF_UP }.format(value + 0.0)

    /** A whole number, rounded half away from zero like the Mac. */
    fun whole(value: Double): String = number(sign(value) * floor(abs(value) + 0.5), "0")

    fun speedValue(metersPerSecond: Double, unit: SpeedUnit) = whole(convert(metersPerSecond, unit))
    fun speed(metersPerSecond: Double, unit: SpeedUnit) = speedValue(metersPerSecond, unit) + " " + unitName(unit)
    fun temperatureValue(celsius: Double, unit: TemperatureUnit) = whole(convert(celsius, unit))

    /** "32°". */
    fun degrees(value: Double) = whole(value) + "°"

    /** A 0–1 fraction as a whole percentage, e.g. "78%" ("78 %" in French). */
    fun percent(fraction: Double): String =
        NumberFormat.getPercentInstance(locale).apply { maximumFractionDigits = 0; roundingMode = RoundingMode.HALF_UP }
            .format(floor(fraction * 100 + 0.5) / 100)

    /** An aerosol optical depth to one decimal place, e.g. "1.2". */
    fun aod(value: Double) = number(value, "0.0")

    /** "≈1.0–1.5″". */
    fun arcseconds(min: Double, max: Double) = text.t("≈%@–%@″", number(min, "0.0"), number(max, "0.0"))

    /** "51.51°, -0.13°" or "51°30′26″N, 0°07′39″W", as the Mac's `Formatters.coordinate`. */
    fun coordinate(coordinate: Coordinate, format: CoordinateFormat): String {
        if (format == CoordinateFormat.Decimal) {
            return text.t("%@°, %@°", number(coordinate.latitude, "0.00"), number(coordinate.longitude, "0.00"))
        }
        return text.t(
            "%@, %@",
            dms(coordinate.latitude, if (coordinate.latitude < 0) text["S"] else text["N"]),
            dms(coordinate.longitude, if (coordinate.longitude < 0) text["W"] else text["E"]),
        )
    }

    /** One component rounded to the nearest second, so 59.6″ carries into the minutes. */
    private fun dms(value: Double, hemisphere: String): String {
        val total = floor(abs(value) * 3600 + 0.5).toLong()
        return text.t("%@°%@′%@″%@", number((total / 3600).toDouble(), "0"), number((total / 60 % 60).toDouble(), "00"), number((total % 60).toDouble(), "00"), hemisphere)
    }

    fun resolve(unit: SpeedUnit?): SpeedUnit = unit ?: display.defaultSpeedUnit
    fun resolve(unit: TemperatureUnit?): TemperatureUnit = unit ?: display.defaultTemperatureUnit

    /** Which zone the times are in: "Times are UTC.", the place's zone when its clock differs from the phone's, or null. */
    fun timeZoneNote(placeZone: ZoneId, timeDisplay: TimeDisplay, now: Double): String? {
        if (timeDisplay == TimeDisplay.Utc) return text["Times are UTC."]
        val instant = Instant.ofEpochSecond(now.toLong())
        if (placeZone.rules.getOffset(instant) == display.deviceZone.rules.getOffset(instant)) return null
        return text.t("Times are the place’s local time (%@).", DateTimeFormatter.ofPattern("zzz", locale).format(instant.atZone(placeZone)))
    }

    companion object {
        /** Whether times show on a 12-hour clock: the chosen clock, else the phone's setting. */
        fun is12Hour(clock: ClockFormat?, display: DisplayContext): Boolean = when (clock) {
            ClockFormat.TwelveHour -> true
            ClockFormat.TwentyFourHour -> false
            null -> !display.is24HourDevice
        }

        fun convert(metersPerSecond: Double, unit: SpeedUnit): Double = when (unit) {
            SpeedUnit.KilometersPerHour -> metersPerSecond * 3.6
            SpeedUnit.MilesPerHour -> metersPerSecond / 0.44704
            SpeedUnit.Knots -> metersPerSecond * 3600 / 1852
            SpeedUnit.MetersPerSecond -> metersPerSecond
        }

        fun convert(celsius: Double, unit: TemperatureUnit): Double = if (unit == TemperatureUnit.Fahrenheit) celsius * 9 / 5 + 32 else celsius

        fun unitName(unit: SpeedUnit) = when (unit) {
            SpeedUnit.KilometersPerHour -> "km/h"
            SpeedUnit.MilesPerHour -> "mph"
            SpeedUnit.Knots -> "kn"
            SpeedUnit.MetersPerSecond -> "m/s"
        }

        fun unitName(unit: TemperatureUnit) = if (unit == TemperatureUnit.Fahrenheit) "°F" else "°C"

        /** A zone by its offset at that moment, as the Apple apps label it: "GMT", "GMT+9", "GMT+5:30", "GMT-3". */
        fun zoneLabel(zone: ZoneId, at: Instant): String {
            val seconds = zone.rules.getOffset(at).totalSeconds
            if (seconds == 0) return "GMT"
            val minutes = abs(seconds) / 60
            val sign = if (seconds < 0) "-" else "+"
            return if (minutes % 60 == 0) "GMT$sign${minutes / 60}" else "GMT$sign${minutes / 60}:%02d".format(minutes % 60)
        }

        /** The zone to show a place's times in. */
        fun displayZone(placeZone: ZoneId, timeDisplay: TimeDisplay): ZoneId = if (timeDisplay == TimeDisplay.Utc) ZoneOffset.UTC else placeZone
    }
}

enum class NightScoreKind { Planetary, DeepSky }

/** The words behind scores and nights: rating labels, reasons, the darkness and Moon lines. */
class ScoreText(private val text: Text, private val formats: Formats) {
    fun kindName(kind: NightScoreKind) = if (kind == NightScoreKind.Planetary) text["Planetary"] else text["Deep sky"]

    fun ratingLabel(rating: Rating): String = when (rating) {
        Rating.Bad -> text["Bad"]
        Rating.Poor -> text["Poor"]
        Rating.Fair -> text["Fair"]
        Rating.Good -> text["Good"]
        Rating.Excellent -> text["Excellent"]
    }

    /** "4 of 5", for screen readers. */
    fun dots(rating: Rating) = text.t("%lld of 5", rating.value)

    /** The short reason behind a score (`LimitingFactorText`). */
    fun reason(factor: LimitingFactor, kind: NightScoreKind, speedUnit: SpeedUnit): String = when (factor.kind) {
        FactorKind.Cloud -> text.t("Cloud %lld%%", factor.value.toInt())
        FactorKind.Seeing -> text["Turbulent air"]
        FactorKind.JetStream -> text.t("Jet stream %@", formats.speed(factor.value, speedUnit))
        FactorKind.Gusts -> text.t("Gusts %@", formats.speed(factor.value, speedUnit))
        FactorKind.Cooling -> text["Rapid cooling"]
        FactorKind.Transparency -> text["Poor transparency"]
        FactorKind.Haze -> text.t("Smoke/haze (AOD %@)", formats.aod(factor.value))
        FactorKind.Twilight -> text["Twilight"]
        FactorKind.Moon -> text.t("Moon %lld%%", factor.value.toInt())
        FactorKind.LightPollution -> text.t("Light pollution (Bortle %lld)", factor.value.toInt())
        FactorKind.NoObservingWindow -> text["No observing window"]
        FactorKind.None -> if (kind == NightScoreKind.Planetary) text["Clear and steady"] else text["Clear and dark"]
    }

    /** How dark the night gets, e.g. "Dark 18:02–05:41". */
    fun darkness(window: NightWindow, isTonight: Boolean, zone: ZoneId): String {
        val interval = window.darkInterval
        if (interval == null || window.darkness == Darkness.None) return if (isTonight) text["No darkness tonight"] else text["No darkness"]
        val times = formats.range(interval, zone)
        return if (window.darkness == Darkness.Astronomical) text.t("Dark %@", times) else text.t("No full darkness · nautical twilight %@", times)
    }

    /** The whole night's Moon, e.g. "Moon 78% · rises 21:40 · sets 09:12". */
    fun moonDetail(moon: MoonNight, zone: ZoneId): String {
        val illumination = moon.illumination ?: return text["Moon below horizon all night"]
        val percent = formats.percent(illumination)
        if (moon.events.isEmpty()) return text.t("Moon %@ · up all night", percent)
        return text.t("Moon %@ · %@", percent, moon.events.joinToString(" · ") { moonEventText(it, zone) })
    }

    /** Tonight's card: the first rise or set after dusk, or null when the Moon stays down while it is dark. */
    fun moonTonight(moon: MoonNight, dark: Interval?, zone: ZoneId): String? {
        if (dark == null || !moon.isUpDuring(dark)) return null
        val illumination = moon.illumination ?: return null
        val percent = formats.percent(illumination)
        val next = moon.nextEvent(dark.start)
        return if (next != null) text.t("Moon %@ · %@", percent, moonEventText(next, zone)) else text.t("Moon %@ · up all night", percent)
    }

    private fun moonEventText(e: MoonEvent, zone: ZoneId) =
        text.t(if (e.kind == MoonEventKind.Rise) "rises %@" else "sets %@", formats.time(e.time, zone))
}
