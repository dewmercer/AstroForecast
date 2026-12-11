package org.davemercer.astroforecast.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File

/** The Swift exporter's output for one case (windows/Parity/expected/<id>.json); see windows/Parity/README.md. */
@Serializable
data class ParityExpected(
    val id: String,
    val now: Double,
    val nights: List<ParityNight>,
    val tonight: ParityTonight? = null,
    val decisions: List<ParityDecisionCase>,
)

object ParityFixture {
    private val json = Json { ignoreUnknownKeys = false }

    val directory: File
        get() = File(System.getProperty("parity.dir") ?: error("parity.dir is not set (core/build.gradle.kts)"))

    fun load(id: String): ParityExpected =
        json.decodeFromString(ParityExpected.serializer(), File(directory, "expected/$id.json").readText())

    fun cases(): List<ParityCase> =
        json.decodeFromString(ParityCases.serializer(), File(directory, "cases.json").readText()).cases

    fun input(name: String): ByteArray? = File(directory, "inputs/$name.json").takeIf { it.exists() }?.readBytes()
}

@Serializable
data class ParityCases(val cases: List<ParityCase>)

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
    val inputId: String get() = inputs ?: id
    override fun toString(): String = id
}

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

@Serializable
data class ParityNightScore(val rating: Int, val window: List<Double>? = null, val factor: String)

@Serializable
data class ParityMoon(val isUpAtStart: Boolean, val events: List<ParityMoonEvent>, val illumination: Double? = null)

@Serializable
data class ParityMoonEvent(val kind: String, val time: Double)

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

@Serializable
data class ParityScore(val rating: Int, val factor: String)

@Serializable
data class ParityTonight(val nightStart: Double, val nextNightStarts: List<Double>, val timeZone: String)

@Serializable
data class ParityDecisionCase(val scoreKind: String, val threshold: Int, val decision: ParityDecision? = null)

@Serializable
data class ParityDecision(val kind: String, val rating: Int, val window: List<Double>, val nightKey: String)
