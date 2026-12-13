// android/core/src/test/kotlin/org/davemercer/astroforecast/core/ParityFixture.kt
//
// Purpose:
//   Loads the parity fixtures exported from the Swift Kit.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File

/**
 * The Swift exporter's output for one case (windows/Parity/expected/<id>.json); see windows/Parity/README.md.
 *
 * @property id The case's id.
 * @property now The case's "now", Unix seconds.
 * @property nights The expected nights.
 * @property tonight The expected tonight summary, or null.
 * @property decisions The expected alert decisions.
 */
@Serializable
data class ParityExpected(
    val id: String,
    val now: Double,
    val nights: List<ParityNight>,
    val tonight: ParityTonight? = null,
    val decisions: List<ParityDecisionCase>,
)

/** The Swift exporter's output for one case (windows/Parity/expected/<id>.json); see windows/Parity/README.md. */
object ParityFixture {
    /** The JSON format; unknown keys fail, so the fixtures and types stay in step. */
    private val json = Json { ignoreUnknownKeys = false }

    /** The Parity folder copied beside the tests. */
    val directory: File
        get() = File(System.getProperty("parity.dir") ?: error("parity.dir is not set (core/build.gradle.kts)"))

    /**
     * Reads a case's expected output.
     *
     * @param id The case's id.
     * @return The fixture.
     */
    fun load(id: String): ParityExpected =
        json.decodeFromString(ParityExpected.serializer(), File(directory, "expected/$id.json").readText())

    /**
     * Reads the parity cases from cases.json.
     *
     * @return The cases.
     */
    fun cases(): List<ParityCase> =
        json.decodeFromString(ParityCases.serializer(), File(directory, "cases.json").readText()).cases

    /**
     * A recorded Open-Meteo response from Parity/inputs.
     *
     * @param name The file's name without .json.
     * @return Its bytes, or null when there is no such file.
     */
    fun input(name: String): ByteArray? = File(directory, "inputs/$name.json").takeIf { it.exists() }?.readBytes()
}

/**
 * The parity cases file.
 *
 * @property cases The cases.
 */
@Serializable
data class ParityCases(val cases: List<ParityCase>)

/**
 * One parity case: a place, a moment and the scoring options.
 *
 * @property id The case's id.
 * @property inputs Another case whose inputs it reuses, or null.
 * @property name The place's name.
 * @property latitude The latitude, degrees.
 * @property longitude The longitude, degrees.
 * @property placeID The place's id.
 * @property ignoreMoon Rate deep sky by the Sun alone.
 * @property bortle The place's Bortle class, or null.
 * @property now The moment to build at, or null for the input's own.
 */
@Serializable
data class ParityCase(
    val id: String,
    val inputs: String? = null,
    val name: String,
    val latitude: Double,
    val longitude: Double,
    val placeID: String,
    val ignoreMoon: Boolean,
    val bortle: Int? = null,
    val now: Double? = null,
) {
    /** The id the input files are named after. */
    val inputId: String get() = inputs ?: id
    /**
     * The case's id, for test names.
     *
     * @return The id.
     */
    override fun toString(): String = id
}

/**
 * A night as the Swift engine built it.
 *
 * @property eveningDate The evening's year, month and day.
 * @property start The night's start, Unix seconds.
 * @property end Its end, Unix seconds.
 * @property timeZone The IANA time zone id.
 * @property darkness How dark it gets.
 * @property darkInterval When it is dark as [start, end], or null.
 * @property darkHours The top-of-hour instants with the Sun below the horizon.
 * @property planetary The planetary score.
 * @property deepSky The deep-sky score.
 * @property confidence Confidence in the cloud forecast.
 * @property seeingConfidence Confidence in the seeing.
 * @property moonIlluminationAtMidnight The Moon's illumination at midnight, 0...1.
 * @property moon The Moon over the night.
 * @property hours The scored dark hours.
 */
@Serializable
data class ParityNight(
    val eveningDate: String,
    val start: Double,
    val end: Double,
    val timeZone: String,
    val darkness: String,
    val darkInterval: List<Double>? = null,
    val darkHours: List<Double>,
    val planetary: ParityNightScore,
    val deepSky: ParityNightScore,
    val confidence: String,
    val seeingConfidence: String,
    val moonIlluminationAtMidnight: Double,
    val moon: ParityMoon,
    val hours: List<ParityHour>,
)

/**
 * A night score as the Swift engine computed it.
 *
 * @property rating The rating, 1–5.
 * @property window Its window as [start, end], or null.
 * @property factor What limits it.
 */
@Serializable
data class ParityNightScore(val rating: Int, val window: List<Double>? = null, val factor: String)

/**
 * The Moon over a night.
 *
 * @property isUpAtStart Whether the Moon is up at the window's start.
 * @property events The rises and sets, in order.
 * @property illumination The mean illuminated fraction while up, or null.
 */
@Serializable
data class ParityMoon(val isUpAtStart: Boolean, val events: List<ParityMoonEvent>, val illumination: Double? = null)

/**
 * A moonrise or moonset.
 *
 * @property kind "rise" or "set".
 * @property time When, Unix seconds.
 */
@Serializable
data class ParityMoonEvent(val kind: String, val time: Double)

/**
 * An hour as the Swift engine scored it.
 *
 * @property time The hour's start, Unix seconds.
 * @property seeing Its seeing.
 * @property transparency Its transparency.
 * @property dewRisk Whether dew is likely.
 * @property sunAltitude The Sun's altitude in degrees.
 * @property moonAltitude The Moon's altitude, degrees.
 * @property moonIllumination The Moon's illuminated fraction, 0...1.
 * @property planetary The planetary score.
 * @property deepSky The deep-sky score.
 * @property aerosolOpticalDepth The AOD, or null when unknown.
 */
@Serializable
data class ParityHour(
    val time: Double,
    val seeing: ParitySeeing,
    val transparency: Int,
    val dewRisk: Boolean,
    val sunAltitude: Double,
    val moonAltitude: Double,
    val moonIllumination: Double,
    val planetary: ParityScore,
    val deepSky: ParityScore,
    val aerosolOpticalDepth: Double? = null,
)

/**
 * A seeing estimate as the Swift engine made it.
 *
 * @property rating The rating, 1–5.
 * @property arcsecondsMin The best seeing, arcseconds.
 * @property arcsecondsMax The worst seeing, arcseconds.
 * @property jetStreamSpeed The strongest upper-level wind in m/s, or null without upper-air data.
 * @property maxShear The largest weighted shear in m/s per km, or null.
 * @property largestPenalty The term costing the most, or null when none costs anything.
 * @property windGusts The 10 m gusts in m/s, or null.
 */
@Serializable
data class ParitySeeing(
    val rating: Int,
    val arcsecondsMin: Double,
    val arcsecondsMax: Double,
    val jetStreamSpeed: Double? = null,
    val maxShear: Double? = null,
    val largestPenalty: String? = null,
    val windGusts: Double? = null,
)

/**
 * An hour's score as the Swift engine computed it.
 *
 * @property rating The rating, 1–5.
 * @property factor What limits it.
 */
@Serializable
data class ParityScore(val rating: Int, val factor: String)

/**
 * Tonight's summary as the Swift engine made it.
 *
 * @property nightStart Tonight's start.
 * @property nextNightStarts The starts of the nights after it.
 * @property timeZone The IANA time zone id.
 */
@Serializable
data class ParityTonight(val nightStart: Double, val nextNightStarts: List<Double>, val timeZone: String)

/**
 * An alert decision for one rule.
 *
 * @property scoreKind The score watched.
 * @property threshold The lowest rating worth an alert.
 * @property decision The decision, or null for no alert.
 */
@Serializable
data class ParityDecisionCase(val scoreKind: String, val threshold: Int, val decision: ParityDecision? = null)

/**
 * An alert as the Swift engine decided it.
 *
 * @property kind The score it is for.
 * @property rating The rating, 1–5.
 * @property window Its window as [start, end].
 * @property nightKey The once-only key.
 */
@Serializable
data class ParityDecision(val kind: String, val rating: Int, val window: List<Double>, val nightKey: String)
