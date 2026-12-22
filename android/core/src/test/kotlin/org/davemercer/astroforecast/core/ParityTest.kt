// android/core/src/test/kotlin/org/davemercer/astroforecast/core/ParityTest.kt
//
// Purpose:
//   Tests that the engine's nights, scores and alert decisions match the Swift Kit for every parity
//   case.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.forecast.TonightSummary
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.notifications.NotificationDecider
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.notifications.ScoreKind
import org.davemercer.astroforecast.core.openmeteo.AirQualityDecoder
import org.davemercer.astroforecast.core.openmeteo.ForecastBundle
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoDecoder
import org.davemercer.astroforecast.core.seeing.ScoringOptions
import org.davemercer.astroforecast.core.seeing.SeeingTerm
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.MethodSource
import java.util.UUID
import kotlin.math.abs

/**
 * The whole engine against the Swift Kit's recorded output (windows/Parity/expected) for every case in cases.json:
 * ratings, windows, factors and decisions exactly; intermediate values within 1e-6.
 */
class ParityTest {
    companion object {
        /** How close the Kotlin and Swift numbers must be. */
        private const val TOLERANCE = 1e-6

        /**
         * The parity cases exported from the Swift Kit.
         *
         * @return The cases.
         */
        @JvmStatic
        fun cases() = ParityFixture.cases()
    }

    /**
     * Test: Engine Matches Swift.
     *
     * @param c The parity case.
     */
    @ParameterizedTest
    @MethodSource("cases")
    fun engineMatchesSwift(c: ParityCase) {
        val expected = ParityFixture.load(c.id)
        val weather = OpenMeteoDecoder.forecast(ParityFixture.input(c.inputId + "-forecast")!!)
        val aerosol = ParityFixture.input(c.inputId + "-air")?.let(AirQualityDecoder::aerosolOpticalDepth) ?: emptyMap()
        val place = Place(UUID.fromString(c.placeID), c.name, Coordinate.create(c.latitude, c.longitude)!!)
        val now = expected.now
        val nights = ForecastBuilder.build(ForecastBundle(weather, aerosol, now), place.coordinate, now, options = ScoringOptions(c.ignoreMoon, c.bortle))

        val mismatches = mutableListOf<String>()
        /**
         * Records a mismatch unless the values are equal.
         *
         * @param where The night or hour compared.
         * @param field The field compared.
         * @param swift The Swift engine's value.
         * @param kotlin The Kotlin engine's value.
         */
        fun check(where: String, field: String, swift: Any?, kotlin: Any?) {
            if (swift != kotlin) mismatches.add("${c.id} $where $field: Swift $swift, Kotlin $kotlin")
        }
        /**
         * Records a mismatch unless the values agree within the tolerance or are both null.
         *
         * @param where The night or hour compared.
         * @param field The field compared.
         * @param swift The Swift engine's value.
         * @param kotlin The Kotlin engine's value.
         */
        fun near(where: String, field: String, swift: Double?, kotlin: Double?) {
            val same = if (swift == null) kotlin == null else kotlin != null && abs(swift - kotlin) <= TOLERANCE
            if (!same) mismatches.add("${c.id} $where $field: Swift $swift, Kotlin $kotlin")
        }

        check("", "night count", expected.nights.size, nights.size)
        for (i in 0 until minOf(expected.nights.size, nights.size)) {
            val s = expected.nights[i]
            val n = nights[i]
            val where = "night ${s.eveningDate}"
            check(where, "eveningDate", s.eveningDate, n.window.eveningDate.toString())
            check(where, "start", s.start, n.window.start)
            check(where, "planetary", show(s.planetary), show(n.planetary))
            check(where, "deepSky", show(s.deepSky), show(n.deepSky))
            check(where, "confidence", s.confidence, n.confidence.name.lowercase())
            check(where, "seeingConfidence", s.seeingConfidence, n.seeingConfidence.name.lowercase())
            near(where, "moonIlluminationAtMidnight", s.moonIlluminationAtMidnight, n.moonIlluminationAtMidnight)
            check(where, "hour count", s.hours.size, n.hours.size)
            for (j in 0 until minOf(s.hours.size, n.hours.size)) {
                val sh = s.hours[j]
                val nh = n.hours[j]
                val at = "$where hour ${sh.time}"
                check(at, "time", sh.time, nh.time)
                check(at, "seeing.rating", sh.seeing.rating, nh.seeing.rating.value)
                check(at, "seeing.arcseconds", sh.seeing.arcsecondsMin to sh.seeing.arcsecondsMax, nh.seeing.arcsecondsMin to nh.seeing.arcsecondsMax)
                near(at, "seeing.jetStreamSpeed", sh.seeing.jetStreamSpeed, nh.seeing.jetStreamSpeed)
                near(at, "seeing.maxShear", sh.seeing.maxShear, nh.seeing.maxShear)
                check(at, "seeing.largestPenalty", sh.seeing.largestPenalty, term(nh.seeing.largestPenalty))
                near(at, "seeing.windGusts", sh.seeing.windGusts, nh.seeing.windGusts)
                check(at, "transparency", sh.transparency, nh.transparency.value)
                check(at, "dewRisk", sh.dewRisk, nh.dewRisk)
                near(at, "sunAltitude", sh.sunAltitude, nh.sunAltitude)
                near(at, "moonAltitude", sh.moonAltitude, nh.moonAltitude)
                near(at, "moonIllumination", sh.moonIllumination, nh.moonIllumination)
                check(at, "planetary", "${sh.planetary.rating} ${sh.planetary.factor}", "${nh.planetary.rating.value} ${nh.planetary.limitingFactor.parityString}")
                check(at, "deepSky", "${sh.deepSky.rating} ${sh.deepSky.factor}", "${nh.deepSky.rating.value} ${nh.deepSky.limitingFactor.parityString}")
                near(at, "aerosolOpticalDepth", sh.aerosolOpticalDepth, nh.aerosolOpticalDepth)
            }
        }

        val summary = TonightSummary.make(place, nights, now, false, now)
        check("tonight", "present", expected.tonight != null, summary != null)
        val t = expected.tonight
        if (t != null && summary != null) {
            check("tonight", "nightStart", t.nightStart, summary.night.window.start)
            check("tonight", "nextNightStarts", t.nextNightStarts, summary.nextNights.map { it.window.start })
            check("tonight", "timeZone", t.timeZone, summary.timeZone.id)
            for (d in expected.decisions) {
                val kind = ScoreKind.entries.first { it.name.equals(d.scoreKind, ignoreCase = true) }
                val rule = NotificationRule(true, place.id, kind, Rating.of(d.threshold))
                val decision = NotificationDecider.decide(summary.night, place.id, rule, emptySet())
                val x = d.decision
                val swift = if (x != null) "${x.kind} ${x.rating} ${x.window[0]}-${x.window[1]} ${x.nightKey}" else "none"
                val kotlin = if (decision != null) {
                    "${camel(decision.kind)} ${decision.rating.value} ${decision.window.start}-${decision.window.end} ${decision.nightKey}"
                } else {
                    "none"
                }
                check("decision ${d.scoreKind}≥${d.threshold}", "decision", swift, kotlin)
            }
        }

        assertTrue(mismatches.isEmpty(), mismatches.take(20).joinToString("\n"))
    }

    /**
     * A score kind as the Swift exporter writes it.
     *
     * @param kind The kind.
     * @return Its camel-case name.
     */
    private fun camel(kind: ScoreKind) = kind.name.replaceFirstChar { it.lowercaseChar() }

    /**
     * A seeing term as the Swift exporter writes it.
     *
     * @param term The term, or null.
     * @return Its camel-case name, or null.
     */
    private fun term(term: SeeingTerm?): String? = term?.name?.replaceFirstChar { it.lowercaseChar() }

    /**
     * A score from the fixture as text, for comparison messages.
     *
     * @param s The expected score.
     * @return "rating start-end factor".
     */
    private fun show(s: ParityNightScore) = "${s.rating} ${s.window?.let { "${it[0]}-${it[1]}" } ?: "-"} ${s.factor}"

    /**
     * A score from the engine as text, for comparison messages.
     *
     * @param s The computed score.
     * @return "rating start-end factor".
     */
    private fun show(s: NightScore) = "${s.rating.value} ${s.window?.let { "${it.start}-${it.end}" } ?: "-"} ${s.limitingFactor.parityString}"
}
