// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/NightViewModels.kt
//
// Purpose:
//   The night card, the night detail (scores, hourly grid, What's up) and the share text.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import org.davemercer.astroforecast.core.forecast.Confidence
import org.davemercer.astroforecast.core.forecast.HourForecast
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.seeing.AerosolThresholds
import org.davemercer.astroforecast.core.sky.ActiveShower
import org.davemercer.astroforecast.core.sky.DeepSkyType
import org.davemercer.astroforecast.core.sky.DeepSkyVisibility
import org.davemercer.astroforecast.core.sky.LunarEclipse
import org.davemercer.astroforecast.core.sky.MeteorShower
import org.davemercer.astroforecast.core.sky.Planet
import org.davemercer.astroforecast.core.sky.PlanetVisibility
import org.davemercer.astroforecast.core.sky.SkyCache
import org.davemercer.astroforecast.core.sky.SkyTonight
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.floor

// Ports of NightViewModels.cs and SkyText.cs.

/**
 * Everything a night's text needs: the strings, formats, units and display zone.
 *
 * @property text The text lookup.
 * @property formats The number and time formatters.
 * @property scores The score wording.
 * @property settings The app settings.
 * @property now The current time, Unix seconds.
 */
class NightPresenter(val text: Text, val formats: Formats, val scores: ScoreText, val settings: AppSettings, val now: Double) {
    /** The wind-speed unit in use. */
    val speedUnit: SpeedUnit get() = formats.resolve(settings.speedUnit)
    /** The temperature unit in use. */
    val temperatureUnit: TemperatureUnit get() = formats.resolve(settings.temperatureUnit)

    /**
     * The zone a night's times are shown in: the place's, or UTC.
     *
     * @param night The night.
     * @return The zone.
     */
    fun zone(night: NightForecast): ZoneId = Formats.displayZone(night.window.timeZone, settings.timeDisplay)

    /**
     * One score's line for a night.
     *
     * @param night The night.
     * @param kind Which score.
     * @return The line.
     */
    fun line(night: NightForecast, kind: NightScoreKind): ScoreLineViewModel {
        val score = if (kind == NightScoreKind.Planetary) night.planetary else night.deepSky
        val confidence = if (kind == NightScoreKind.Planetary) night.seeingConfidence else night.confidence
        // An all-Bad night has no window worth suggesting.
        val window = score.window?.takeIf { score.rating > Rating.Bad }?.let { formats.bestWindow(it, zone(night)) }
        return ScoreLineViewModel(
            kind, scores.kindName(kind), score.rating.value, scores.ratingLabel(score.rating), scores.dots(score.rating),
            scores.reason(score.limitingFactor, kind, speedUnit), window, confidence == Confidence.Low,
        )
    }
}

/**
 * One score: "Planetary ●●●●○ Good", its reason and best window, faded when confidence is low.
 *
 * @property kind Which score.
 * @property name The score's name.
 * @property rating The rating, 1–5.
 * @property ratingLabel The rating's word.
 * @property dotsLabel The rating read out, e.g. "4 of 5".
 * @property reason What limits the score.
 * @property bestWindow The best window, or null when the score is Bad.
 * @property isFaded Whether confidence is low.
 */
data class ScoreLineViewModel(
    val kind: NightScoreKind,
    val name: String,
    val rating: Int,
    val ratingLabel: String,
    val dotsLabel: String,
    val reason: String,
    val bestWindow: String?,
    val isFaded: Boolean,
)

/**
 * A night in the list: tonight's card (with the darkness and Moon lines) or a later night's row.
 *
 * @param p Formats the night's text.
 * @property night The night.
 * @property isTonight Whether it is tonight.
 */
class NightCardViewModel(val night: NightForecast, val isTonight: Boolean, p: NightPresenter) {
    /** The night's id (its window start). */
    val id: Double get() = night.id
    /** Whether the night has dark hours. */
    val hasHours: Boolean get() = night.hours.isNotEmpty()
    /** Whether it is tonight and past midnight, so its title says "This Morning". */
    val isMorning: Boolean = isTonight && night.window.isMorning(p.now)
    /** "Tonight · Tue 9 Dec", "This Morning · Wed 10 Dec" or the date. */
    val title: String = p.formats.nightTitle(night.window, isTonight, p.now)
    /** How dark the night gets. */
    val darknessLine: String = p.scores.darkness(night.window, isTonight, p.zone(night), p.now)
    /** Tonight's Moon line, or null. */
    val moonLine: String? = if (isTonight) p.scores.moonTonight(night.moon, night.window.darkInterval, p.zone(night)) else null
    /** The planetary score. */
    val planetary: ScoreLineViewModel = p.line(night, NightScoreKind.Planetary)
    /** The deep-sky score. */
    val deepSky: ScoreLineViewModel = p.line(night, NightScoreKind.DeepSky)
    /** Whether either score has low confidence. */
    val isLowConfidence: Boolean = night.confidence == Confidence.Low || night.seeingConfidence == Confidence.Low
    /** "Models disagree" or "Low confidence", or null. */
    val lowConfidenceText: String? = when {
        !isLowConfidence -> null
        night.modelsDisagree -> p.text["Models disagree"]
        else -> p.text["Low confidence"]
    }
    /** Shown when the night has no dark hours left, or null. */
    val noHoursText: String? = if (night.hours.isEmpty()) p.text["No dark hours left to forecast"] else null
    /**
     * Which zone the times are in: "Times are UTC." in UTC mode, else the place's zone when it differs from the
     * phone's. Shows nothing when the times are simply the phone's local time.
     */
    val timeZoneNote: String? = if (isTonight) p.formats.timeZoneNote(night.window.timeZone, p.settings.timeDisplay, p.now) else null
}

/** The hourly grid's rows, in the Mac grid's order. */
enum class GridRowKind {
    /** The hour, both scores, cloud (total, low, mid, high), seeing, transparency and haze rows. */
    Hour, Planetary, DeepSky, Cloud, CloudLow, CloudMid, CloudHigh, Seeing, Transparency, Haze,
    /** The jet stream, wind, temperature, dew point, Moon altitude and illumination, and dew-risk rows. */
    JetStream, Wind, Temperature, DewPoint, MoonAltitude, MoonIllumination, Dew,
}

/**
 * One row of the hourly grid.
 *
 * @property kind Which score.
 * @property title The row's label.
 * @property isFaded Whether confidence is low.
 */
data class GridRow(val kind: GridRowKind, val title: String, val isFaded: Boolean)

/**
 * One cell. [rating] (1–5) colours a score; [shade] is a white overlay's opacity (cloud and haze); [isPlaceholder]
 * marks "–"; [isDew] shows the dew symbol; [tooltip] holds the seeing range (spoken by TalkBack too).
 *
 * @property text The cell's text.
 * @property rating The rating, 1–5.
 * @property isHighlighted Whether the hour is in the score's best window.
 * @property shade The white overlay's opacity, 0–1.
 * @property isPlaceholder Whether the cell shows "–" for missing data.
 * @property isDew Whether to show the dew symbol.
 * @property tooltip The seeing range, or null.
 */
data class GridCell(
    val text: String,
    val rating: Int? = null,
    val isHighlighted: Boolean = false,
    val shade: Double = 0.0,
    val isPlaceholder: Boolean = false,
    val isDew: Boolean = false,
    val tooltip: String? = null,
)

/**
 * One hour's column. [twilightShade] is the blue tint's opacity: 0.22 while the Sun is above −12°, 0.11 above −18°.
 * [isInWindows] is false for an hour outside the observation windows (dimmed); [showsWindowBar] marks the hours in them
 * when any are set. [isScored] marks an hour a night score was computed from (framed); [framedBefore] and [framedAfter]
 * say whether the neighbouring column is framed too, so one frame runs around each run of them.
 *
 * @property time The hour's start, Unix seconds.
 * @property twilightShade The twilight tint's opacity.
 * @property cells The column's cells, one per row.
 * @property isInWindows Whether the hour is in an observation window.
 * @property showsWindowBar Whether to draw the window bar.
 * @property isScored Whether a score was computed from the hour.
 * @property framedBefore Whether the hour before is framed (so this one has no leading edge).
 * @property framedAfter Whether the hour after is framed (so this one has no trailing edge).
 * @property accessibilityValue What a screen reader adds for the hour, or null.
 */
data class GridColumn(
    val time: Double,
    val twilightShade: Double,
    val cells: List<GridCell>,
    val isInWindows: Boolean = true,
    val showsWindowBar: Boolean = false,
    val isScored: Boolean = false,
    val framedBefore: Boolean = false,
    val framedAfter: Boolean = false,
    val accessibilityValue: String? = null,
)

/**
 * The night detail: header lines, both scores in full, the hourly grid and its legend, What's up and share text.
 *
 * @param isTonight Whether it is tonight.
 * @param p Formats the night's text.
 * @param place The night's place, for What's up; null leaves it empty.
 * @param skyCache Caches each night's What's up; the shared cache by default.
 * @property night The night.
 */
class NightDetailViewModel(val night: NightForecast, isTonight: Boolean, p: NightPresenter, place: Place? = null, skyCache: SkyCache = SkyCache.shared) {
    /** The zone the night's times are shown in: the place's, or UTC. */
    private val zone = p.zone(night)

    /** "What's up": an eclipse, the planets, the meteor showers and deep-sky objects; empty without a place. */
    val skyHeading: String? = place?.let { p.text["What's up"] }
    /** "What's up" lines, empty without a place. */
    val sky: List<SkyLine> = place?.let {
        SkyText(p.text, p.formats).lines(skyCache.sky(night.window, it.coordinate), night.window.eveningDate, zone)
    } ?: emptyList()

    /** The night as text, for sharing. */
    val shareText: String? = place?.let { ForecastShareText.text(night, isTonight, it.name, p) }
    /** "Tonight · Tue 9 Dec", "This Morning · Wed 10 Dec" or the date. */
    val title: String = p.formats.nightTitle(night.window, isTonight, p.now)
    /** How dark the night gets. */
    val darknessLine: String = p.scores.darkness(night.window, isTonight, zone, p.now)
    /** The night's Moon line. */
    val moonLine: String = p.scores.moonDetail(night.moon, zone)
    /** The planetary score. */
    val planetary: ScoreLineViewModel = p.line(night, NightScoreKind.Planetary)
    /** The deep-sky score. */
    val deepSky: ScoreLineViewModel = p.line(night, NightScoreKind.DeepSky)
    /** Why the night has low confidence, or null. */
    val lowConfidenceText: String? = night.cloudSpread.let { spread ->
        when {
            night.modelsDisagree && spread != null ->
                p.text.t("The weather models disagree on cloud: %lld points apart on average.", floor(spread + 0.5).toLong())
            night.confidence == Confidence.Low || night.seeingConfidence == Confidence.Low -> p.text["Low confidence"]
            else -> null
        }
    }
    /**
     * Which zone the times are in: "Times are UTC." in UTC mode, else the place's zone when it differs from the
     * phone's. Shows nothing when the times are simply the phone's local time.
     */
    val timeZoneNote: String? = p.formats.timeZoneNote(night.window.timeZone, p.settings.timeDisplay, p.now)
    /** The grid's rows, faded where confidence is low. */
    val rows: List<GridRow> = rowsFor(p.text, p.speedUnit, p.temperatureUnit).map { it.copy(isFaded = fades(it.kind, night)) }
    /** Whether the user has set observation windows, which the grid then marks. */
    val hasObservationWindows: Boolean = p.settings.nightRating.windows.isNotEmpty()
    /** The grid's columns, one per dark hour. */
    val columns: List<GridColumn> = run {
        val rating = p.settings.nightRating
        val scored = night.hours.map { isScored(it, night) }
        night.hours.mapIndexed { i, hour ->
            val inWindows = rating.isInWindows(hour.time, night.window.timeZone)
            column(hour, night, zone, p).copy(
                isInWindows = inWindows,
                showsWindowBar = hasObservationWindows && inWindows,
                isScored = scored[i],
                framedBefore = i > 0 && scored[i - 1],
                framedAfter = i < scored.size - 1 && scored[i + 1],
                accessibilityValue = when {
                    scored[i] -> p.text["Used for the score"]
                    hasObservationWindows && !inWindows -> p.text["Outside your observation windows"]
                    else -> null
                },
            )
        }
    }
    /** Explains the window bar and dimming, when windows are set. */
    val windowLegend: String? = if (hasObservationWindows) {
        p.text["The bar marks your observation windows. Dimmed hours are outside them and don’t count toward the scores."]
    } else {
        null
    }
    /** Shown when twilight is ignored. */
    val twilightLegend: String? = if (p.settings.nightRating.ignoreTwilight) p.text["Twilight hours don’t count toward the scores."] else null
    /** What the grid's colours, frames, bars and symbols mean. */
    val legend: List<String> = listOf(
        p.text["Framed columns are the hours the scores were computed from; each score’s own hours are highlighted. Shaded columns are twilight."],
        p.text["Seeing is a forecast estimate. Tap a seeing value for its likely range in arcseconds."],
    )
    /** Explains the dew symbol, when any hour has dew risk. */
    val dewLegend: String? = if (night.hours.any { it.dewRisk }) {
        p.text["Dew likely on optics: air near its dew point with light wind. Use a dew heater or shield."]
    } else {
        null
    }

    companion object {
        /**
         * The grid's rows, labelled in the chosen units.
         *
         * @param text The text lookup.
         * @param speed The wind-speed unit.
         * @param temperature The temperature unit.
         * @return The rows, in order.
         */
        fun rowsFor(text: Text, speed: SpeedUnit, temperature: TemperatureUnit): List<GridRow> {
            val s = Formats.unitName(speed)
            val t = Formats.unitName(temperature)
            return listOf(
                GridRow(GridRowKind.Hour, "", false),
                GridRow(GridRowKind.Planetary, text["Planetary"], false),
                GridRow(GridRowKind.DeepSky, text["Deep sky"], false),
                GridRow(GridRowKind.Cloud, text["Cloud"], false),
                GridRow(GridRowKind.CloudLow, text["Low cloud"], false),
                GridRow(GridRowKind.CloudMid, text["Mid cloud"], false),
                GridRow(GridRowKind.CloudHigh, text["High cloud"], false),
                GridRow(GridRowKind.Seeing, text["Seeing"], false),
                GridRow(GridRowKind.Transparency, text["Transparency"], false),
                GridRow(GridRowKind.Haze, text["Haze (AOD)"], false),
                GridRow(GridRowKind.JetStream, text.t("Jet (%@)", s), false),
                GridRow(GridRowKind.Wind, text.t("Wind (%@)", s), false),
                GridRow(GridRowKind.Temperature, text.t("Temp (%@)", t), false),
                GridRow(GridRowKind.DewPoint, text.t("Dew point (%@)", t), false),
                GridRow(GridRowKind.MoonAltitude, text["Moon alt."], false),
                GridRow(GridRowKind.MoonIllumination, text["Moon lit"], false),
                GridRow(GridRowKind.Dew, text["Dew on optics"], false),
            )
        }

        /**
         * Seeing-driven rows fade with seeing confidence; everything else with the night's confidence.
         *
         * @param kind Which score.
         * @param night The night.
         * @return True when the row's confidence is low.
         */
        private fun fades(kind: GridRowKind, night: NightForecast): Boolean = when (kind) {
            GridRowKind.Hour -> false
            GridRowKind.Planetary, GridRowKind.Seeing, GridRowKind.JetStream -> night.seeingConfidence == Confidence.Low
            else -> night.confidence == Confidence.Low
        }

        /**
         * Whether the hour is one a night score was computed from: in either score's window (its highlighted
         * cells).
         *
         * @param hour The hour.
         * @param night The night.
         * @return True when it was scored.
         */
        private fun isScored(hour: HourForecast, night: NightForecast): Boolean {
            /**
             * Whether the hour is in a score's best window, on a night better than Bad.
             *
             * @param score One of the night's scores.
             * @return True when it is.
             */
            fun inWindow(score: org.davemercer.astroforecast.core.forecast.NightScore) =
                score.rating > Rating.Bad && score.window?.let { hour.time >= it.start && hour.time < it.end } == true
            return inWindow(night.planetary) || inWindow(night.deepSky)
        }

        /**
         * One hour's column: its cells in row order and the twilight tint (the caller adds the window and frame
         * marks).
         *
         * @param hour The hour.
         * @param night The night.
         * @param zone The zone times are shown in.
         * @param p The presenter.
         * @return The column.
         */
        private fun column(hour: HourForecast, night: NightForecast, zone: ZoneId, p: NightPresenter): GridColumn {
            val f = p.formats
            /**
             * Whether the hour is in a score's best window, on a night better than Bad.
             *
             * @param score One of the night's scores.
             * @return True when it is.
             */
            fun inWindow(score: NightScore): Boolean {
                val w = score.window ?: return false
                return score.rating > Rating.Bad && hour.time >= w.start && hour.time < w.end
            }
            /**
             * A cell with a rating.
             *
             * @param rating The rating.
             * @param highlighted True inside the best window; false by default.
             * @param tooltip Its tooltip, or null.
             * @return The cell.
             */
            fun ratingCell(rating: Rating, highlighted: Boolean = false, tooltip: String? = null) =
                GridCell(rating.value.toString(), rating.value, highlighted, tooltip = tooltip)
            /**
             * A cell with a cloud percentage, shaded by how cloudy it is.
             *
             * @param percent The cloud cover, percent (0 to 100).
             * @return The cell.
             */
            fun cloudCell(percent: Double) = GridCell(f.percent(percent / 100), shade = 0.32 * percent.coerceIn(0.0, 100.0) / 100)
            /**
             * A cell with a number, or a dash without one.
             *
             * @param text The formatted number, or null.
             * @return The cell.
             */
            fun number(text: String?) = if (text == null) GridCell("–", isPlaceholder = true) else GridCell(text)

            val w = hour.weather
            val aod = hour.aerosolOpticalDepth
            val jet = hour.seeing.jetStreamSpeed
            val cells = listOf(
                GridCell(f.hour(hour.time, zone)),
                ratingCell(hour.planetary.rating, inWindow(night.planetary)),
                ratingCell(hour.deepSky.rating, inWindow(night.deepSky)),
                cloudCell(w.cloudCover),
                cloudCell(w.cloudCoverLow),
                cloudCell(w.cloudCoverMid),
                cloudCell(w.cloudCoverHigh),
                ratingCell(hour.seeing.rating, tooltip = f.arcseconds(hour.seeing.arcsecondsMin, hour.seeing.arcsecondsMax)),
                ratingCell(hour.transparency),
                if (aod != null) GridCell(f.aod(aod), shade = hazeShade(aod)) else GridCell("–", isPlaceholder = true),
                number(jet?.let { f.speedValue(it, p.speedUnit) }),
                number(f.speedValue(w.windSpeed10m, p.speedUnit)),
                number(f.temperatureValue(w.temperature, p.temperatureUnit)),
                number(f.temperatureValue(w.dewPoint, p.temperatureUnit)),
                number(if (hour.moonAltitude > 0) f.degrees(hour.moonAltitude) else null),
                number(if (hour.moonAltitude > 0) f.percent(hour.moonIllumination) else null),
                GridCell("", isDew = hour.dewRisk),
            )
            val shade = if (hour.sunAltitude >= -12) 0.22 else if (hour.sunAltitude >= -18) 0.11 else 0.0
            return GridColumn(hour.time, shade, cells)
        }

        /**
         * The haze cell's shade, judged on the displayed AOD as the caps are: none below the deep-sky Poor cap, the
         * cloud rows' half-shade at it and their full shade from the Bad cap.
         *
         * @param aod The aerosol optical depth.
         * @return The opacity: 0, 0.16 or 0.32.
         */
        fun hazeShade(aod: Double): Double {
            val shown = AerosolThresholds.displayed(aod)
            if (shown < AerosolThresholds.DEEP_SKY_POOR) return 0.0
            return if (shown >= AerosolThresholds.DEEP_SKY_BAD) 0.32 else 0.16
        }
    }
}

/** What a "What's up" line is about, which picks its icon. */
enum class SkyLineKind {
    /** A lunar eclipse. */
    Eclipse,
    /** A planet. */
    Planet,
    /** A meteor shower. */
    Shower,
    /** A deep-sky object. */
    DeepSky,
    /** Nothing is up. */
    Nothing,
}

/**
 * A line of the "What's up" section.
 *
 * @property kind What the line is about.
 * @property text The line's text.
 */
data class SkyLine(val kind: SkyLineKind, val text: String)

/**
 * The lines of a night's "What's up" section.
 *
 * @property text The text lookup.
 * @property formats The number and time formatters.
 */
class SkyText(private val text: Text, private val formats: Formats) {
    /**
     * An eclipse first, then the planets in the order they are highest (or a line saying none is up), then
     * showers.
     *
     * @param sky The night's sky.
     * @param evening The night's evening date.
     * @param zone The zone times are shown in.
     * @return The lines, in display order.
     */
    fun lines(sky: SkyTonight, evening: LocalDate, zone: ZoneId): List<SkyLine> {
        val lines = mutableListOf<SkyLine>()
        sky.lunarEclipse?.let { lines.add(SkyLine(SkyLineKind.Eclipse, eclipse(it, zone))) }
        if (sky.planets.isEmpty()) lines.add(SkyLine(SkyLineKind.Nothing, text["No planets well up in the dark hours"]))
        sky.planets.mapTo(lines) { SkyLine(SkyLineKind.Planet, planet(it, zone)) }
        sky.showers.mapTo(lines) { SkyLine(SkyLineKind.Shower, shower(it, evening)) }
        sky.deepSky.mapTo(lines) { SkyLine(SkyLineKind.DeepSky, deepSky(it, zone)) }
        return lines
    }

    /**
     * "M31 · galaxy · highest 80° at 19:40".
     *
     * @param visible The object's visibility.
     * @param zone The zone times are shown in.
     * @return The line.
     */
    fun deepSky(visible: DeepSkyVisibility, zone: ZoneId) = text.t(
        "%@ · %@ · highest %@ at %@", visible.obj.id, text[name(visible.obj.type)],
        formats.degrees(visible.highestAltitude), formats.time(visible.highestAt, zone),
    )

    /**
     * "Jupiter · up 21:10–06:20 · highest 52° at 04:40".
     *
     * @param planet The planet's visibility.
     * @param zone The zone times are shown in.
     * @return The line.
     */
    fun planet(planet: PlanetVisibility, zone: ZoneId) = text.t(
        "%@ · up %@ · highest %@ at %@", text[name(planet.planet)], formats.range(planet.visible, zone),
        formats.degrees(planet.highestAltitude), formats.time(planet.highestAt, zone),
    )

    /**
     * "Geminids · peak Mon 14 Dec · up to 150 an hour", or "peak tonight" on the night of the peak.
     *
     * @param active The active shower.
     * @param evening The night's evening date.
     * @return The line.
     */
    fun shower(active: ActiveShower, evening: LocalDate): String = if (active.peak == evening) {
        text.t("%@ · peak tonight · up to %lld an hour", text[name(active.shower)], active.shower.zenithalHourlyRate)
    } else {
        text.t("%@ · peak %@ · up to %lld an hour", text[name(active.shower)], formats.day(active.peak), active.shower.zenithalHourlyRate)
    }

    /**
     * "Total lunar eclipse · 17:27–20:56 · totality 18:31–19:53", or "Partial lunar eclipse · 17:27–20:56".
     *
     * @param eclipse The eclipse.
     * @param zone The zone times are shown in.
     * @return The line.
     */
    fun eclipse(eclipse: LunarEclipse, zone: ZoneId): String {
        val totality = eclipse.totality
        return if (totality != null) {
            text.t("Total lunar eclipse · %@ · totality %@", formats.range(eclipse.partialPhase, zone), formats.range(totality, zone))
        } else {
            text.t("Partial lunar eclipse · %@", formats.range(eclipse.partialPhase, zone))
        }
    }

    companion object {
        /**
         * A deep-sky kind's catalog key, as the Apple app's, in lower case.
         *
         * @param type The kind of object.
         * @return The key, e.g. "globular cluster".
         */
        fun name(type: DeepSkyType) = when (type) {
            DeepSkyType.Galaxy -> "galaxy"
            DeepSkyType.GlobularCluster -> "globular cluster"
            DeepSkyType.OpenCluster -> "open cluster"
            DeepSkyType.Nebula -> "nebula"
            DeepSkyType.PlanetaryNebula -> "planetary nebula"
            DeepSkyType.SupernovaRemnant -> "supernova remnant"
        }

        /**
         * A planet's catalog key: its English name.
         *
         * @param planet The planet.
         * @return The key, e.g. "Jupiter".
         */
        fun name(planet: Planet) = planet.name

        /**
         * A meteor shower's catalog key: its English name, spaced.
         *
         * @param shower The shower.
         * @return The key, e.g. "Eta Aquariids".
         */
        fun name(shower: MeteorShower) = when (shower) {
            MeteorShower.EtaAquariids -> "Eta Aquariids"
            MeteorShower.SouthernDeltaAquariids -> "Southern Delta Aquariids"
            else -> shower.name
        }
    }
}

/**
 * The night as text, as the Apple app shares it: "Tonight · Thu 10 Dec · London", a line per score (rating with
 * best window, or the reason), then "Astro Forecast · Weather data by Open-Meteo.com".
 */
object ForecastShareText {
    /**
     * The shared text for a night.
     *
     * @param night The night.
     * @param isTonight Whether it is tonight.
     * @param placeName The place's name.
     * @param p The presenter that words the scores.
     * @return The lines, joined by newlines.
     */
    fun text(night: NightForecast, isTonight: Boolean, placeName: String, p: NightPresenter): String {
        val lines = mutableListOf(p.formats.nightTitle(night.window, isTonight, p.now) + " · " + placeName)
        if (night.hours.isEmpty()) {
            lines.add(p.text["No dark hours left to forecast"])
        } else {
            for (kind in listOf(NightScoreKind.Planetary, NightScoreKind.DeepSky)) {
                val line = p.line(night, kind)
                lines.add(p.text.t("%@: %@", line.name, line.ratingLabel) + " · " + (line.bestWindow ?: line.reason))
            }
        }
        lines.add("Astro Forecast · " + p.text["Weather data by Open-Meteo.com"])
        return lines.joinToString("\n")
    }
}
