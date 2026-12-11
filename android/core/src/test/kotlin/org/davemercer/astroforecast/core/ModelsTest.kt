package org.davemercer.astroforecast.core

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.util.UUID

// Ported from ModelsTests.cs (ModelsTests.swift).
class ModelsTest {
    @Test
    fun coordinateRejectsOutOfRange() {
        assertNull(Coordinate.create(91.0, 0.0))
        assertNull(Coordinate.create(0.0, -180.5))
    }

    @Test
    fun coordinateRoundsTo1km() =
        assertEquals(Coordinate.create(51.51, -0.13), Coordinate.create(51.50735, -0.12776)!!.rounded(2))

    @Test
    fun coordinateRoundsHalfAwayFromZeroLikeSwift() =
        assertEquals(Coordinate.create(0.13, -0.13), Coordinate.create(0.125, -0.125)!!.rounded(2))

    @Test
    fun forecastGridSnapsToFiveHundredthsWithoutNegativeZero() {
        val grid = Coordinate.create(51.5074, -0.01)!!.forecastGrid
        assertEquals(51.5, grid.latitude)
        assertEquals(0.0, grid.longitude)
        assertEquals("0.0", grid.longitude.toString())
    }

    @Test
    fun coordinateDecodingRejectsOutOfRange() {
        assertEquals(Coordinate.create(51.5, -0.13), Json.decodeFromString<Coordinate>("""{"latitude":51.5,"longitude":-0.13}"""))
        assertThrows<SerializationException> { Json.decodeFromString<Coordinate>("""{"latitude":91,"longitude":0}""") }
        assertThrows<SerializationException> { Json.decodeFromString<Coordinate>("""{"latitude":0,"longitude":-180.5}""") }
    }

    @Test
    fun placeUsesAppleJsonShape() {
        val place = Place(UUID.fromString("00000000-0000-0000-0000-000000000001"), "London", Coordinate.create(51.51, -0.13)!!, bortle = 7)
        val json = Json.encodeToString(Place.serializer(), place)
        assertEquals(
            """{"id":"00000000-0000-0000-0000-000000000001","name":"London","coordinate":{"latitude":51.51,"longitude":-0.13},"isCurrentLocation":false,"bortle":7}""",
            json,
        )
        assertEquals(place, Json.decodeFromString(Place.serializer(), """{"id":"00000000-0000-0000-0000-000000000001","name":"London","coordinate":{"latitude":51.51,"longitude":-0.13},"bortle":7}"""))
    }

    @Test
    fun ratingClamping() {
        assertEquals(Rating.Bad, Rating.clamping(0.2))
        assertEquals(Rating.Good, Rating.clamping(3.5))
        assertEquals(Rating.Excellent, Rating.clamping(9.0))
        assertEquals(Rating.Bad, Rating.Good.shifted(-5))
        assertEquals(Rating.Excellent, Rating.Good.shifted(3))
    }

    @Test
    fun ratingClampingNonFinite() {
        assertEquals(Rating.Bad, Rating.clamping(Double.NaN))
        assertEquals(Rating.Bad, Rating.clamping(Double.POSITIVE_INFINITY))
        assertEquals(Rating.Bad, Rating.clamping(Double.NEGATIVE_INFINITY))
    }
}
