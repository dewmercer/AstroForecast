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
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sign

// Ports of Models/{Coordinate,Place,Rating}.swift (via Models.cs). Instants are Unix seconds (Double), mirroring
// Swift's `Date` arithmetic so bisection and stepping give the same values as the Kit.

/** Rounds half away from zero, like Swift's `rounded()` and C#'s `MidpointRounding.AwayFromZero`. */
internal fun roundAwayFromZero(value: Double): Double = sign(value) * floor(abs(value) + 0.5)

/** A latitude/longitude in degrees, validated like Swift's failable initializer. */
@Serializable(with = CoordinateSerializer::class)
class Coordinate private constructor(val latitude: Double, val longitude: Double) {
    /** The forecast's grid: to the nearest 0.05° (about 5 km), the request and cache key for the weather. */
    val forecastGrid: Coordinate
        get() = Coordinate(roundAwayFromZero(latitude * 20) / 20 + 0.0, roundAwayFromZero(longitude * 20) / 20 + 0.0)

    /** Both components rounded to [places] decimals, half away from zero. */
    fun rounded(places: Int): Coordinate {
        val scale = 10.0.pow(places)
        return Coordinate(roundAwayFromZero(latitude * scale) / scale + 0.0, roundAwayFromZero(longitude * scale) / scale + 0.0)
    }

    override fun equals(other: Any?): Boolean =
        other is Coordinate && other.latitude == latitude && other.longitude == longitude

    override fun hashCode(): Int = 31 * latitude.hashCode() + longitude.hashCode()

    override fun toString(): String = "Coordinate($latitude, $longitude)"

    companion object {
        /** Null when out of range (latitude -90...90, longitude -180...180). */
        fun create(latitude: Double, longitude: Double): Coordinate? =
            if (latitude in -90.0..90.0 && longitude in -180.0..180.0) Coordinate(latitude, longitude) else null
    }
}

object CoordinateSerializer : KSerializer<Coordinate> {
    override val descriptor: SerialDescriptor = buildClassSerialDescriptor("Coordinate") {
        element<Double>("latitude")
        element<Double>("longitude")
    }

    override fun serialize(encoder: Encoder, value: Coordinate) = encoder.encodeStructure(descriptor) {
        encodeDoubleElement(descriptor, 0, value.latitude)
        encodeDoubleElement(descriptor, 1, value.longitude)
    }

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

object UUIDSerializer : KSerializer<UUID> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("UUID", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: UUID) = encoder.encodeString(value.toString())
    override fun deserialize(decoder: Decoder): UUID = UUID.fromString(decoder.decodeString())
}

@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class Place(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val name: String,
    val coordinate: Coordinate,
    @EncodeDefault val isCurrentLocation: Boolean = false,
    /** The sky's Bortle class, 1 (darkest) to 9 (inner city), when set. It caps deep sky. */
    val bortle: Int? = null,
)

/** Encoded as its number, 1...5, like the Kit's `Rating: Int` raw values. */
@Serializable(with = RatingSerializer::class)
enum class Rating(val value: Int) {
    Bad(1), Poor(2), Fair(3), Good(4), Excellent(5);

    /** `rating + n` / `rating - n`, clamped to 1...5. */
    fun shifted(by: Int): Rating = of(min(5, max(1, value + by)))

    companion object {
        fun of(value: Int): Rating = entries.first { it.value == value }

        /** Rounds half up and clamps to 1...5; non-finite input gives Bad (`Rating(clamping:)`). */
        fun clamping(value: Double): Rating {
            if (!value.isFinite()) return Bad
            return of(min(5.0, max(1.0, floor(value + 0.5))).toInt())
        }
    }
}

object RatingSerializer : KSerializer<Rating> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("Rating", PrimitiveKind.INT)
    override fun serialize(encoder: Encoder, value: Rating) = encoder.encodeInt(value.value)
    override fun deserialize(decoder: Decoder): Rating {
        val raw = decoder.decodeInt()
        return Rating.entries.firstOrNull { it.value == raw } ?: throw SerializationException("Rating out of range: $raw")
    }
}

/** Swift's `DateInterval`, in Unix seconds. */
data class Interval(val start: Double, val end: Double) {
    val duration: Double get() = end - start
}
