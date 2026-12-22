// android/core/src/test/kotlin/org/davemercer/astroforecast/core/LightPollutionTest.kt
//
// Purpose:
//   Tests for the light-pollution client, the brightness-to-Bortle conversion and the automatic Bortle rules:
//   the recorded London and Kielder answers, every band boundary, a missing key, HTTP and decoding failures, the
//   request's URL, when a place needs a lookup and how a result is applied.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.davemercer.astroforecast.core.lightpollution.AutoBortlePolicy
import org.davemercer.astroforecast.core.lightpollution.BortleScale
import org.davemercer.astroforecast.core.lightpollution.LightPollutionClient
import org.davemercer.astroforecast.core.lightpollution.LightPollutionException
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.openmeteo.HttpFetcher
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoException
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.io.IOException
import java.util.UUID
import kotlin.math.abs
import kotlin.math.pow

// Ported from LightPollutionClientTests.swift and AutoBortlePolicyTests.swift.
/** Tests for the light-pollution client, the Bortle conversion and the automatic Bortle rules. */
class LightPollutionTest {
    /**
     * A fetcher that records the URLs asked for and answers with a body or a failure.
     *
     * @property body The body to answer with, or null to throw [failure].
     * @property failure What to throw when there is no body.
     */
    private class StubFetcher(private val body: String? = null, private val failure: Exception? = null) : HttpFetcher {
        /** The URLs fetched, in order. */
        val calls = mutableListOf<String>()

        /**
         * Records the URL, then answers with the body or throws the failure.
         *
         * @param url The URL.
         * @return The body's bytes.
         * @throws Throwable The failure this fetcher was made with, when there is one.
         */
        override suspend fun get(url: String): ByteArray {
            calls.add(url)
            failure?.let { throw it }
            return body!!.toByteArray()
        }
    }

    /** Central London, to two decimal places. */
    private val london = Coordinate.create(51.51, -0.13)!!
    /** Kielder, in Northumberland: a dark-sky place. */
    private val kielder = Coordinate.create(55.23, -2.58)!!

    /**
     * The artificial brightness that gives a sky brightness.
     *
     * @param sqm The sky brightness, magnitudes per square arcsecond.
     * @return The artificial brightness, mcd/m².
     */
    private fun artificial(sqm: Double) = 10.0.pow(-0.4 * sqm) * 1.08e5 * 1000 - 0.174

    /**
     * The client's answer for a place.
     *
     * @param client The client.
     * @param at Where to look up.
     * @return The Bortle class.
     */
    private fun lookup(client: LightPollutionClient, at: Coordinate = london) = runBlocking { client.bortle(at) }

    /** Test: London Is Class Nine. */
    @Test fun londonIsClassNine() = assertEquals(9, lookup(LightPollutionClient("k", StubFetcher("11.3390111923218"))))

    /** Test: Kielder Is Class Three. */
    @Test fun kielderIsClassThree() = assertEquals(3, lookup(LightPollutionClient("k", StubFetcher("0.0190951488912106")), kielder))

    /** Test: Zero Brightness Is Class One. */
    @Test fun zeroBrightnessIsClassOne() = assertEquals(1, BortleScale.bortleClass(0.0))

    /** Test: Each Boundary Maps To Its Class. */
    @Test fun eachBoundaryMapsToItsClass() {
        val edges = listOf(21.97 to 1, 21.89 to 2, 21.69 to 3, 20.49 to 4, 19.50 to 5, 18.94 to 6, 18.38 to 7, 17.80 to 8)
        for ((sqm, dark) in edges) {
            assertEquals(dark, BortleScale.bortleClass(artificial(sqm + 0.001)), "just darker than $sqm")
            assertEquals(dark + 1, BortleScale.bortleClass(artificial(sqm - 0.001)), "just brighter than $sqm")
        }
    }

    /** Test: Odd Inputs Are Clamped. */
    @Test fun oddInputsAreClamped() {
        assertEquals(1, BortleScale.bortleClass(-5.0))
        assertEquals(1, BortleScale.bortleClass(Double.NaN))
        assertEquals(9, BortleScale.bortleClass(1_000_000.0))
    }

    /** Test: Missing Key Throws Without Requesting. */
    @Test fun missingKeyThrowsWithoutRequesting() {
        for (key in listOf(null, "")) {
            val stub = StubFetcher("1")
            val error = assertThrows<LightPollutionException> { lookup(LightPollutionClient(key, stub)) }
            assertEquals(LightPollutionException.Failure.MissingKey, error.failure)
            assertTrue(stub.calls.isEmpty())
        }
    }

    /** Test: Http Error Is Reported. */
    @Test fun httpErrorIsReported() {
        val error = assertThrows<LightPollutionException> {
            lookup(LightPollutionClient("k", StubFetcher(failure = OpenMeteoException.http(500))))
        }
        assertEquals(LightPollutionException.Failure.Http, error.failure)
        assertEquals(500, error.statusCode)
    }

    /** Test: Non Numeric Body Is Decoding Error. */
    @Test fun nonNumericBodyIsDecodingError() {
        val body = "Invalid or missing authentication. Please request a key for API use."
        val error = assertThrows<LightPollutionException> { lookup(LightPollutionClient("k", StubFetcher(body))) }
        assertEquals(LightPollutionException.Failure.Decoding, error.failure)
    }

    /** Test: Network Failure Passes Through. */
    @Test fun networkFailurePassesThrough() {
        assertThrows<IOException> { lookup(LightPollutionClient("k", StubFetcher(failure = IOException("offline")))) }
    }

    /** Test: Request Uses Rounded Coordinate Longitude First. */
    @Test fun requestUsesRoundedCoordinateLongitudeFirst() {
        val stub = StubFetcher("1")
        lookup(LightPollutionClient("secret", stub), Coordinate.create(51.5072, -0.1276)!!)
        val url = stub.calls.single()
        assertTrue(url.startsWith("https://www.lightpollutionmap.info/QueryRaster/?"))
        assertTrue("ql=wa_2015" in url && "qt=point" in url && "qd=-0.13,51.51" in url && "key=secret" in url, url)
    }

    /** Test: Key Is Not In Any Error Message. */
    @Test fun keyIsNotInAnyErrorMessage() {
        val errors = listOf(
            LightPollutionException(LightPollutionException.Failure.MissingKey),
            LightPollutionException(LightPollutionException.Failure.Http, 401),
            LightPollutionException(LightPollutionException.Failure.Decoding),
        )
        for (error in errors) assertFalse("secret" in (error.message ?: ""))
    }

    /** Ten kilometres due north of [here]. */
    private val tenKmNorth = Coordinate.create(51.5072 + 10.0 / 111.19, -0.1276)!!
    /** Central London, where the test place is. */
    private val here = Coordinate.create(51.5072, -0.1276)!!

    /**
     * A test place in London.
     *
     * @param bortle Its class.
     * @param automatic Whether the class was found automatically.
     * @param current Whether it is the current location.
     * @param pulledAt Where an automatic class was looked up.
     * @return The place.
     */
    private fun place(bortle: Int? = null, automatic: Boolean = false, current: Boolean = false, pulledAt: Coordinate? = null) =
        Place(UUID.randomUUID(), "London", here, current, bortle, automatic, pulledAt)

    /** Test: Decodes Place Without New Fields. */
    @Test fun decodesPlaceWithoutNewFields() {
        val json = """{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Paris","coordinate":{"latitude":48.85,"longitude":2.35},"isCurrentLocation":false,"bortle":6}"""
        val place = Json.decodeFromString(Place.serializer(), json)
        assertEquals(6, place.bortle)
        assertFalse(place.bortleIsAutomatic)
        assertNull(place.bortlePulledAt)
    }

    /** Test: Round Trips New Fields. */
    @Test fun roundTripsNewFields() {
        val original = place(5, automatic = true, current = true, pulledAt = here)
        assertEquals(original, Json.decodeFromString(Place.serializer(), Json.encodeToString(Place.serializer(), original)))
    }

    /** Test: Distance London To Paris Is About 344 Km. */
    @Test fun distanceLondonToParisIsAbout344Km() {
        val paris = Coordinate.create(48.8566, 2.3522)!!
        assertTrue(abs(here.distanceKilometres(paris) - 343.6) < 1.5)
        assertEquals(0.0, here.distanceKilometres(here))
    }

    /** Test: Setting Off Never Needs Lookup. */
    @Test fun settingOffNeverNeedsLookup() {
        assertFalse(AutoBortlePolicy.needsLookup(place(), false))
        assertFalse(AutoBortlePolicy.needsLookup(place(current = true), false))
    }

    /** Test: Hand Set Class Never Needs Lookup. */
    @Test fun handSetClassNeverNeedsLookup() {
        assertFalse(AutoBortlePolicy.needsLookup(place(4), true))
        assertFalse(AutoBortlePolicy.needsLookup(place(4, current = true), true))
    }

    /** Test: New Place Without Class Needs Lookup. */
    @Test fun newPlaceWithoutClassNeedsLookup() = assertTrue(AutoBortlePolicy.needsLookup(place(), true))

    /** Test: Saved Place With Automatic Class Does Not. */
    @Test fun savedPlaceWithAutomaticClassDoesNot() =
        assertFalse(AutoBortlePolicy.needsLookup(place(7, automatic = true, pulledAt = here), true))

    /** Test: Current Location Under Ten Km Does Not. */
    @Test fun currentLocationUnderTenKmDoesNot() {
        val nine = Coordinate.create(51.5072 + 9.9 / 111.19, -0.1276)!!
        val current = Place(UUID.randomUUID(), "Here", nine, true, 7, true, here)
        assertFalse(AutoBortlePolicy.needsLookup(current, true))
    }

    /** Test: Current Location At Ten Km Does. */
    @Test fun currentLocationAtTenKmDoes() {
        val current = Place(UUID.randomUUID(), "Here", tenKmNorth, true, 7, true, here)
        assertTrue(AutoBortlePolicy.needsLookup(current, true))
    }

    /** Test: Current Location Without Pull Point Does. */
    @Test fun currentLocationWithoutPullPointDoes() =
        assertTrue(AutoBortlePolicy.needsLookup(place(7, automatic = true, current = true), true))

    /** Test: Applying Never Replaces Hand Set Class. */
    @Test fun applyingNeverReplacesHandSetClass() {
        val result = AutoBortlePolicy.applying(9, here, place(3))
        assertEquals(3, result.bortle)
        assertFalse(result.bortleIsAutomatic)
    }

    /** Test: Applying Sets Automatic Class And Pull Point. */
    @Test fun applyingSetsAutomaticClassAndPullPoint() {
        val result = AutoBortlePolicy.applying(8, here, place())
        assertEquals(8, result.bortle)
        assertTrue(result.bortleIsAutomatic)
        assertEquals(here, result.bortlePulledAt)
    }

    /** Test: Applying Null Clears Automatic Class. */
    @Test fun applyingNullClearsAutomaticClass() {
        val result = AutoBortlePolicy.applying(null, here, place(8, automatic = true, pulledAt = here))
        assertNull(result.bortle)
        assertFalse(result.bortleIsAutomatic)
        assertNull(result.bortlePulledAt)
    }
}
