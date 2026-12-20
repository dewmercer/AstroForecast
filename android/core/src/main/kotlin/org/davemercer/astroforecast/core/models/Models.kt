// android/core/src/main/kotlin/org/davemercer/astroforecast/core/models/Models.kt
//
// Purpose:
//   The shared models: coordinates, places and ratings, with their JSON forms.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.models

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildClassSerialDescriptor
import kotlinx.serialization.descriptors.element
import kotlinx.serialization.encoding.CompositeDecoder
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.encoding.decodeStructure
import kotlinx.serialization.encoding.encodeStructure
import java.util.UUID
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.sqrt

// Ports of Models/{Coordinate,Place,Rating}.swift (via Models.cs). Instants are Unix seconds (Double), mirroring
// Swift's `Date` arithmetic so bisection and stepping give the same values as the Kit.

/**
 * Rounds half away from zero, like Swift's `rounded()` and C#'s `MidpointRounding.AwayFromZero`.
 *
 * @param value The value.
 * @return The value rounded to a whole number, halves away from zero.
 */
internal fun roundAwayFromZero(value: Double): Double = sign(value) * floor(abs(value) + 0.5)

/**
 * A latitude/longitude in degrees, validated like Swift's failable initializer.
 *
 * @property latitude The latitude, degrees.
 * @property longitude The longitude, degrees.
 */
@Serializable(with = CoordinateSerializer::class)
class Coordinate private constructor(val latitude: Double, val longitude: Double) {
    /** The forecast's grid: to the nearest 0.05° (about 5 km), the request and cache key for the weather. */
    val forecastGrid: Coordinate
        get() = Coordinate(roundAwayFromZero(latitude * 20) / 20 + 0.0, roundAwayFromZero(longitude * 20) / 20 + 0.0)

    /**
     * Both components rounded to [places] decimals, half away from zero.
     *
     * @param places The number of decimal places to keep (0 or more).
     * @return The rounded coordinate (rounding never takes a valid coordinate out of range).
     */
    fun rounded(places: Int): Coordinate {
        val scale = 10.0.pow(places)
        return Coordinate(roundAwayFromZero(latitude * scale) / scale + 0.0, roundAwayFromZero(longitude * scale) / scale + 0.0)
    }

    /**
     * The great-circle distance to another coordinate (haversine, Earth radius 6371 km).
     *
     * @param other The other coordinate.
     * @return The distance in kilometres, 0 or more.
     */
    fun distanceKilometres(other: Coordinate): Double {
        val lat1 = Math.toRadians(latitude)
        val lat2 = Math.toRadians(other.latitude)
        val dLat = lat2 - lat1
        val dLon = Math.toRadians(other.longitude - longitude)
        val a = sin(dLat / 2).pow(2) + cos(lat1) * cos(lat2) * sin(dLon / 2).pow(2)
        return 2 * 6371.0 * asin(min(1.0, sqrt(a)))
    }

    /**
     * Equal when both components are equal.
     *
     * @param other The other object.
     * @return True when it is a coordinate with the same latitude and longitude.
     */
    override fun equals(other: Any?): Boolean =
        other is Coordinate && other.latitude == latitude && other.longitude == longitude

    /**
     * A hash of both components.
     *
     * @return The hash.
     */
    override fun hashCode(): Int = 31 * latitude.hashCode() + longitude.hashCode()

    /**
     * The coordinate as text, for debugging.
     *
     * @return "Coordinate(latitude, longitude)".
     */
    override fun toString(): String = "Coordinate($latitude, $longitude)"

    companion object {
        /**
         * Null when out of range (latitude -90...90, longitude -180...180).
         *
         * @param latitude Latitude, degrees (−90 to 90).
         * @param longitude Longitude, degrees (−180 to 180).
         * @return The coordinate, or null when either value is out of range or not finite.
         */
        fun create(latitude: Double, longitude: Double): Coordinate? =
            if (latitude in -90.0..90.0 && longitude in -180.0..180.0) Coordinate(latitude, longitude) else null
    }
}

/** Encodes a coordinate as an object with latitude and longitude. */
object CoordinateSerializer : KSerializer<Coordinate> {
    /** An object with latitude and longitude doubles. */
    override val descriptor: SerialDescriptor = buildClassSerialDescriptor("Coordinate") {
        element<Double>("latitude")
        element<Double>("longitude")
    }

    /**
     * Writes the latitude and longitude.
     *
     * @param encoder The encoder.
     * @param value The coordinate.
     */
    override fun serialize(encoder: Encoder, value: Coordinate) = encoder.encodeStructure(descriptor) {
        encodeDoubleElement(descriptor, 0, value.latitude)
        encodeDoubleElement(descriptor, 1, value.longitude)
    }

    /**
     * Reads the latitude and longitude, in either order.
     *
     * @param decoder The decoder.
     * @return The coordinate.
     * @throws SerializationException An unknown element, a missing component, or a value out of range.
     */
    override fun deserialize(decoder: Decoder): Coordinate = decoder.decodeStructure(descriptor) {
        var latitude: Double? = null
        var longitude: Double? = null
        while (true) {
            when (val index = decodeElementIndex(descriptor)) {
                0 -> latitude = decodeDoubleElement(descriptor, 0)
                1 -> longitude = decodeDoubleElement(descriptor, 1)
                CompositeDecoder.DECODE_DONE -> break
                else -> throw SerializationException("Unexpected index $index")
            }
        }
        if (latitude == null || longitude == null) throw SerializationException("Coordinate needs latitude and longitude")
        Coordinate.create(latitude, longitude) ?: throw SerializationException("Coordinate out of range: $latitude, $longitude")
    }
}

/** Encodes a UUID as its string form. */
object UUIDSerializer : KSerializer<UUID> {
    /** A string. */
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("UUID", PrimitiveKind.STRING)
    /**
     * Writes the UUID's string form.
     *
     * @param encoder The encoder.
     * @param value The UUID.
     */
    override fun serialize(encoder: Encoder, value: UUID) = encoder.encodeString(value.toString())
    /**
     * Reads a UUID from its string form.
     *
     * @param decoder The decoder.
     * @return The UUID.
     */
    override fun deserialize(decoder: Decoder): UUID = UUID.fromString(decoder.decodeString())
}

/**
 * A named place to forecast for. Saved places and the current location share this type.
 *
 * @property id The place's stable identity, kept across renames and syncs.
 * @property name The name shown in the place list, e.g. "London".
 * @property coordinate Where the place is.
 * @property isCurrentLocation True for the device's current location rather than a saved place.
 * @property bortle The sky's Bortle class, 1 (darkest) to 9 (inner city), when the user has set it. It caps deep
 *     sky.
 */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class Place(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val name: String,
    val coordinate: Coordinate,
    @EncodeDefault val isCurrentLocation: Boolean = false,
    /** The sky's Bortle class, 1 (darkest) to 9 (inner city), when set. It caps deep sky. */
    val bortle: Int? = null,
    /**
     * True when [bortle] was found automatically (lightpollutionmap.info) rather than set by the user. A class the
     * user set is never replaced automatically.
     */
    val bortleIsAutomatic: Boolean = false,
    /** Where an automatic class was looked up, so a moving current location can be looked up again; null otherwise. */
    val bortlePulledAt: Coordinate? = null,
)

/**
 * Encoded as its number, 1...5, like the Kit's `Rating: Int` raw values.
 *
 * @property value The rating's number, 1–5.
 */
@Serializable(with = RatingSerializer::class)
enum class Rating(val value: Int) {
    /** The ratings, worst to best: Bad (1, not worth setting up), Poor, Fair, Good and Excellent (5). */
    Bad(1), Poor(2), Fair(3), Good(4), Excellent(5);

    /**
     * `rating + n` / `rating - n`, clamped to 1...5.
     *
     * @param by Steps to move; negative to move down.
     * @return The moved rating.
     */
    fun shifted(by: Int): Rating = of(min(5, max(1, value + by)))

    companion object {
        /**
         * The rating with this number.
         *
         * @param value The number, 1–5.
         * @return The rating.
         */
        fun of(value: Int): Rating = entries.first { it.value == value }

        /**
         * Rounds half up and clamps to 1...5; non-finite input gives Bad (`Rating(clamping:)`).
         *
         * @param value A continuous score, nominally 1...5.
         * @return The nearest rating, clamped to 1–5.
         */
        fun clamping(value: Double): Rating {
            if (!value.isFinite()) return Bad
            return of(min(5.0, max(1.0, floor(value + 0.5))).toInt())
        }
    }
}

/** Encodes a rating as its number, 1–5. */
object RatingSerializer : KSerializer<Rating> {
    /** An int. */
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("Rating", PrimitiveKind.INT)
    /**
     * Writes the rating's number.
     *
     * @param encoder The encoder.
     * @param value The rating.
     */
    override fun serialize(encoder: Encoder, value: Rating) = encoder.encodeInt(value.value)
    /**
     * Reads a rating from its number.
     *
     * @param decoder The decoder.
     * @return The rating.
     * @throws SerializationException The number is outside 1–5.
     */
    override fun deserialize(decoder: Decoder): Rating {
        val raw = decoder.decodeInt()
        return Rating.entries.firstOrNull { it.value == raw } ?: throw SerializationException("Rating out of range: $raw")
    }
}

/**
 * Swift's `DateInterval`, in Unix seconds.
 *
 * @property start The span's start, Unix seconds.
 * @property end Its end, Unix seconds.
 */
data class Interval(val start: Double, val end: Double) {
    /** The span's length, seconds. */
    val duration: Double get() = end - start
}
