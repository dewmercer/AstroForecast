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

/** Everything a night's text needs: the strings, formats, units and display zone. */
class NightPresenter(val text: Text, val formats: Formats, val scores: ScoreText, val settings: AppSettings, val now: Double) {
    val speedUnit: SpeedUnit get() = formats.resolve(settings.speedUnit)
    val temperatureUnit: TemperatureUnit get() = formats.resolve(settings.temperatureUnit)

    fun zone(night: NightForecast): ZoneId = Formats.displayZone(night.window.timeZone, settings.timeDisplay)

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

/** One score: "Planetary ●●●●○ Good", its reason and best window, faded when confidence is low. */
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

/** A night in the list: tonight's card (with the darkness and Moon lines) or a later night's row. */
class NightCardViewModel(val night: NightForecast, val isTonight: Boolean, p: NightPresenter) {
    val id: Double get() = night.id
    val hasHours: Boolean get() = night.hours.isNotEmpty()
    val title: String = p.formats.nightTitle(night.window, isTonight)
    val darknessLine: String = p.scores.darkness(night.window, isTonight, p.zone(night))
    val moonLine: String? = if (isTonight) p.scores.moonTonight(night.moon, night.window.darkInterval, p.zone(night)) else null
    val planetary: ScoreLineViewModel = p.line(night, NightScoreKind.Planetary)
    val deepSky: ScoreLineViewModel = p.line(night, NightScoreKind.DeepSky)
    val isLowConfidence: Boolean = night.confidence == Confidence.Low || night.seeingConfidence == Confidence.Low
    val lowConfidenceText: String? = when {
        !isLowConfidence -> null
        night.modelsDisagree -> p.text["Models disagree"]
        else -> p.text["Low confidence"]
    }
    val noHoursText: String? = if (night.hours.isEmpty()) p.text["No dark hours left to forecast"] else null
    val timeZoneNote: String? = if (isTonight) p.formats.timeZoneNote(night.window.timeZone, p.settings.timeDisplay, p.now) else null
}

/** The hourly grid's rows, in the Mac grid's order. */
enum class GridRowKind {
    Hour, Planetary, DeepSky, Cloud, CloudLow, CloudMid, CloudHigh, Seeing, Transparency, Haze,
    JetStream, Wind, Temperature, DewPoint, MoonAltitude, MoonIllumination, Dew,
}

data class GridRow(val kind: GridRowKind, val title: String, val isFaded: Boolean)

/**
 * One cell. [rating] (1–5) colours a score; [shade] is a white overlay's opacity (cloud and haze); [isPlaceholder]
 * marks "–"; [isDew] shows the dew symbol; [tooltip] holds the seeing range (spoken by TalkBack too).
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

/** The night detail: header lines, both scores in full, the hourly grid and its legend, What's up and share text. */
class NightDetailViewModel(val night: NightForecast, isTonight: Boolean, p: NightPresenter, place: Place? = null, skyCache: SkyCache = SkyCache.shared) {
    private val zone = p.zone(night)

    /** "What's up": an eclipse, the planets, the meteor showers and deep-sky objects; empty without a place. */
    val skyHeading: String? = place?.let { p.text["What's up"] }
    val sky: List<SkyLine> = place?.let {
        SkyText(p.text, p.formats).lines(skyCache.sky(night.window, it.coordinate), night.window.eveningDate, zone)
    } ?: emptyList()

    /** The night as text, for sharing. */
    val shareText: String? = place?.let { ForecastShareText.text(night, isTonight, it.name, p) }
    val title: String = p.formats.nightTitle(night.window, isTonight)
    val darknessLine: String = p.scores.darkness(night.window, isTonight, zone)
    val moonLine: String = p.scores.moonDetail(night.moon, zone)
    val planetary: ScoreLineViewModel = p.line(night, NightScoreKind.Planetary)
    val deepSky: ScoreLineViewModel = p.line(night, NightScoreKind.DeepSky)
    val lowConfidenceText: String? = night.cloudSpread.let { spread ->
        when {
            night.modelsDisagree && spread != null ->
                p.text.t("The weather models disagree on cloud: %lld points apart on average.", floor(spread + 0.5).toLong())
            night.confidence == Confidence.Low || night.seeingConfidence == Confidence.Low -> p.text["Low confidence"]
            else -> null
        }
    }
    val timeZoneNote: String? = p.formats.timeZoneNote(night.window.timeZone, p.settings.timeDisplay, p.now)
    val rows: List<GridRow> = rowsFor(p.text, p.speedUnit, p.temperatureUnit).map { it.copy(isFaded = fades(it.kind, night)) }
    val hasObservationWindows: Boolean = p.settings.nightRating.windows.isNotEmpty()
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
    val legend: List<String> = listOf(
        p.text["Framed columns are the hours the scores were computed from; each score’s own hours are highlighted. Shaded columns are twilight."],
        p.text["Seeing is a forecast estimate. Tap a seeing value for its likely range in arcseconds."],
    )
    val dewLegend: String? = if (night.hours.any { it.dewRisk }) {
        p.text["Dew likely on optics: air near its dew point with light wind. Use a dew heater or shield."]
    } else {
        null
    }

    companion object {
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

        /** Seeing-driven rows fade with seeing confidence; everything else with the night's confidence. */
        private fun fades(kind: GridRowKind, night: NightForecast): Boolean = when (kind) {
            GridRowKind.Hour -> false
            GridRowKind.Planetary, GridRowKind.Seeing, GridRowKind.JetStream -> night.seeingConfidence == Confidence.Low
            else -> night.confidence == Confidence.Low
        }

        /** Whether the hour is one a night score was computed from: in either score's window (its highlighted cells). */
        private fun isScored(hour: HourForecast, night: NightForecast): Boolean {
            fun inWindow(score: org.davemercer.astroforecast.core.forecast.NightScore) =
                score.rating > Rating.Bad && score.window?.let { hour.time >= it.start && hour.time < it.end } == true
            return inWindow(night.planetary) || inWindow(night.deepSky)
        }

        private fun column(hour: HourForecast, night: NightForecast, zone: ZoneId, p: NightPresenter): GridColumn {
            val f = p.formats
            fun inWindow(score: NightScore): Boolean {
                val w = score.window ?: return false
                return score.rating > Rating.Bad && hour.time >= w.start && hour.time < w.end
            }
            fun ratingCell(rating: Rating, highlighted: Boolean = false, tooltip: String? = null) =
                GridCell(rating.value.toString(), rating.value, highlighted, tooltip = tooltip)
            fun cloudCell(percent: Double) = GridCell(f.percent(percent / 100), shade = 0.32 * percent.coerceIn(0.0, 100.0) / 100)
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
         */
        fun hazeShade(aod: Double): Double {
            val shown = AerosolThresholds.displayed(aod)
            if (shown < AerosolThresholds.DEEP_SKY_POOR) return 0.0
            return if (shown >= AerosolThresholds.DEEP_SKY_BAD) 0.32 else 0.16
        }
    }
}

enum class SkyLineKind { Eclipse, Planet, Shower, DeepSky, Nothing }

/** A line of the "What's up" section. */
data class SkyLine(val kind: SkyLineKind, val text: String)

class SkyText(private val text: Text, private val formats: Formats) {
    /** An eclipse first, then the planets in the order they are highest (or a line saying none is up), then showers. */
    fun lines(sky: SkyTonight, evening: LocalDate, zone: ZoneId): List<SkyLine> {
        val lines = mutableListOf<SkyLine>()
        sky.lunarEclipse?.let { lines.add(SkyLine(SkyLineKind.Eclipse, eclipse(it, zone))) }
        if (sky.planets.isEmpty()) lines.add(SkyLine(SkyLineKind.Nothing, text["No planets well up in the dark hours"]))
        sky.planets.mapTo(lines) { SkyLine(SkyLineKind.Planet, planet(it, zone)) }
        sky.showers.mapTo(lines) { SkyLine(SkyLineKind.Shower, shower(it, evening)) }
        sky.deepSky.mapTo(lines) { SkyLine(SkyLineKind.DeepSky, deepSky(it, zone)) }
        return lines
    }

    /** "M31 · galaxy · highest 80° at 19:40". */
    fun deepSky(visible: DeepSkyVisibility, zone: ZoneId) = text.t(
        "%@ · %@ · highest %@ at %@", visible.obj.id, text[name(visible.obj.type)],
        formats.degrees(visible.highestAltitude), formats.time(visible.highestAt, zone),
    )

    /** "Jupiter · up 21:10–06:20 · highest 52° at 04:40". */
    fun planet(planet: PlanetVisibility, zone: ZoneId) = text.t(
        "%@ · up %@ · highest %@ at %@", text[name(planet.planet)], formats.range(planet.visible, zone),
        formats.degrees(planet.highestAltitude), formats.time(planet.highestAt, zone),
    )

    /** "Geminids · peak Mon 14 Dec · up to 150 an hour", or "peak tonight" on the night of the peak. */
    fun shower(active: ActiveShower, evening: LocalDate): String = if (active.peak == evening) {
        text.t("%@ · peak tonight · up to %lld an hour", text[name(active.shower)], active.shower.zenithalHourlyRate)
    } else {
        text.t("%@ · peak %@ · up to %lld an hour", text[name(active.shower)], formats.day(active.peak), active.shower.zenithalHourlyRate)
    }

    /** "Total lunar eclipse · 17:27–20:56 · totality 18:31–19:53", or "Partial lunar eclipse · 17:27–20:56". */
    fun eclipse(eclipse: LunarEclipse, zone: ZoneId): String {
        val totality = eclipse.totality
        return if (totality != null) {
            text.t("Total lunar eclipse · %@ · totality %@", formats.range(eclipse.partialPhase, zone), formats.range(totality, zone))
        } else {
            text.t("Partial lunar eclipse · %@", formats.range(eclipse.partialPhase, zone))
        }
    }

    companion object {
        /** The catalog keys, as the Apple app's. */
        fun name(type: DeepSkyType) = when (type) {
            DeepSkyType.Galaxy -> "galaxy"
            DeepSkyType.GlobularCluster -> "globular cluster"
            DeepSkyType.OpenCluster -> "open cluster"
            DeepSkyType.Nebula -> "nebula"
            DeepSkyType.PlanetaryNebula -> "planetary nebula"
            DeepSkyType.SupernovaRemnant -> "supernova remnant"
        }

        fun name(planet: Planet) = planet.name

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
    fun text(night: NightForecast, isTonight: Boolean, placeName: String, p: NightPresenter): String {
        val lines = mutableListOf(p.formats.nightTitle(night.window, isTonight) + " · " + placeName)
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
