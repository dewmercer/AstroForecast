// android/core/src/test/kotlin/org/davemercer/astroforecast/core/OpenMeteoClientTest.kt
//
// Purpose:
//   Tests for the Open-Meteo client: caching, fallback after a failure, optional parts and
//   prefetching.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import kotlinx.coroutines.runBlocking
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.openmeteo.ForecastBundle
import org.davemercer.astroforecast.core.openmeteo.ForecastCache
import org.davemercer.astroforecast.core.openmeteo.ForecastResult
import org.davemercer.astroforecast.core.openmeteo.HttpFetcher
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoDecoder
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoException
import org.davemercer.astroforecast.core.openmeteo.WeatherForecast
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.io.IOException
import java.net.URI
import java.nio.file.Files
import java.time.ZoneId
import java.util.Collections
import java.util.Locale

// Ported from OpenMeteoTests.cs (OpenMeteoClientTests.swift, ForecastCacheTests).
/** Tests for the Open-Meteo client: caching, fallback after a failure, optional parts and prefetching. */
class OpenMeteoClientTest {
    /** Three models' cloud cover for two hours: 10/30/70 (spread 60), then 50/50/null (0). */
    private val spread = """
        {"timezone":"Europe/London","hourly":{"time":[1765497600,1765501200],
         "cloud_cover_ecmwf_ifs025":[10,50],"cloud_cover_gfs_seamless":[30,50],"cloud_cover_icon_seamless":[70,null]}}
    """.trimIndent()

    /** Answers requests from the fixtures, recording each URL. */
    private inner class StubFetcher : HttpFetcher {
        /** The URLs requested so far. */
        val calls: MutableList<String> = Collections.synchronizedList(mutableListOf())
        /** An exception every request throws, or null. */
        var failAll: Exception? = null
        /** Whether air-quality requests fail with HTTP 500. */
        var failAirQuality = false
        /** Whether forecast requests answer with garbage. */
        var garbageForecast = false

        /**
         * Answers from the fixtures; a request for several places gets an array with one copy per place.
         *
         * @param url The URL.
         * @return The body.
         * @throws Throwable The failure set for every request, when there is one.
         */
        override suspend fun get(url: String): ByteArray {
            calls.add(url)
            failAll?.let { throw it }
            val one = answer(url)
            // Several places in one request: Open-Meteo answers with an array, one element per place.
            val places = url.substringAfter("latitude=").substringBefore('&').split(',').size
            if (places == 1) return one
            val element = one.toString(Charsets.UTF_8)
            return ("[" + List(places) { element }.joinToString(",") + "]").toByteArray()
        }

        /**
         * The fixture for a URL's host (the cloud spread for a spread request).
         *
         * @param url The URL.
         * @return The fixture body.
         * @throws OpenMeteoException An HTTP 500 when the air-quality request is set to fail.
         * @throws IOException An unknown host.
         */
        private fun answer(url: String): ByteArray {
            if ("hourly=cloud_cover&" in url) return spread.toByteArray()
            return when (URI(url).host) {
                "api.open-meteo.com" -> if (garbageForecast) "not json".toByteArray() else Fixtures.read("forecast-london")
                "air-quality-api.open-meteo.com" -> if (failAirQuality) throw OpenMeteoException.http(500) else Fixtures.read("air-quality-london")
                "geocoding-api.open-meteo.com" -> Fixtures.read("geocoding-paris-fr")
                else -> throw IOException("bad url")
            }
        }
    }

    /**
     * A client over the fixture fetcher and a fresh cache, with a settable clock.
     * clock.
     */
    private inner class Harness {
        /** The fixture fetcher. */
        val fetcher = StubFetcher()
        /** The current time, Unix seconds. */
        var now = 1_800_000_000.0
        /** A fresh cache in the temporary folder. */
        val cache = ForecastCache(Files.createTempDirectory("AFCache").toFile())
        /** The client under test. */
        val client = OpenMeteoClient(fetcher, cache) { now }
        /** London, with a fixed id. */
        val london = Coordinate.create(51.5074, -0.1278)!!
        /**
         * Moves the clock on.
         *
         * @param minutes The minutes to advance.
         */
        fun advance(minutes: Double) { now += minutes * 60 }
        /**
         * Fetches London's forecast.
         *
         * @param force Whether to force a refresh.
         * @return The result.
         */
        fun forecast(force: Boolean = false): ForecastResult = runBlocking { client.forecast(london, WeatherModel.BestMatch, force) }
    }

    /** Test: Cloud Spread Is Fetched And Cached. */
    @Test
    fun cloudSpreadIsFetchedAndCached() {
        val h = Harness()
        val result = h.forecast()
        val url = h.fetcher.calls.single { "hourly=cloud_cover&" in it }
        assertTrue("models=ecmwf_ifs025,gfs_seamless,icon_seamless" in url)
        assertEquals(mapOf(1765497600.0 to 60.0, 1765501200.0 to 0.0), result.bundle.cloudSpread)
        assertEquals(result.bundle.cloudSpread, h.cache.load(h.london)!!.cloudSpread)
    }

    /** Test: Prefetch Fetches Several Places In One Request. */
    @Test
    fun prefetchFetchesSeveralPlacesInOneRequest() = runBlocking {
        val h = Harness()
        h.forecast()
        val paris = Coordinate.create(48.8566, 2.3522)!!
        val oxford = Coordinate.create(51.752, -1.2577)!!
        h.client.prefetch(listOf(h.london, paris, oxford, Coordinate.create(51.76, -1.26)!!), WeatherModel.BestMatch)
        assertEquals(6, h.fetcher.calls.size)
        assertTrue(h.fetcher.calls.drop(3).all { "latitude=48.85,51.75&longitude=2.35,-1.25" in it })
        assertNotNull(h.cache.load(paris))
        assertNotNull(h.cache.load(oxford))
        h.client.forecast(paris, WeatherModel.BestMatch, false)
        h.client.prefetch(listOf(paris, oxford), WeatherModel.BestMatch)
        assertEquals(6, h.fetcher.calls.size)
    }

    /** Test: Prefetch Of One Place And Failures. */
    @Test
    fun prefetchOfOnePlaceAndFailures() = runBlocking {
        val h = Harness()
        h.client.prefetch(listOf(h.london), WeatherModel.BestMatch)
        assertEquals(3, h.fetcher.calls.size)
        assertNotNull(h.cache.load(h.london))
        h.fetcher.failAll = IOException("offline")
        val paris = Coordinate.create(48.8566, 2.3522)!!
        h.client.prefetch(listOf(paris, Coordinate.create(40.4168, -3.7038)!!), WeatherModel.BestMatch)
        assertNull(h.cache.load(paris))
    }

    /** Test: Models Are Fetched And Cached Separately. */
    @Test
    fun modelsAreFetchedAndCachedSeparately() = runBlocking {
        val h = Harness()
        h.client.forecast(h.london, WeatherModel.BestMatch, false)
        assertEquals(3, h.fetcher.calls.size)
        val gfs = h.client.forecast(h.london, WeatherModel.Gfs, false)
        assertEquals(6, h.fetcher.calls.size)
        assertTrue("models=gfs_seamless" in h.fetcher.calls.last { "api.open-meteo.com/v1/forecast" in it && "hourly=cloud_cover&" !in it })
        assertEquals(gfs.bundle, h.cache.load(h.london, WeatherModel.Gfs))
        h.client.forecast(h.london, WeatherModel.BestMatch, false)
        assertEquals(6, h.fetcher.calls.size)
        assertNotNull(h.cache.load(h.london))
    }

    /** Test: First Fetch Populates Cache. */
    @Test
    fun firstFetchPopulatesCache() {
        val h = Harness()
        val result = h.forecast()
        assertEquals(3, h.fetcher.calls.size)
        assertFalse(result.servedFromCacheAfterError)
        assertTrue(result.bundle.aerosol.isNotEmpty())
        assertEquals(result.bundle, h.cache.load(h.london))
    }

    /** Test: Fresh Cache Skips Network. */
    @Test
    fun freshCacheSkipsNetwork() {
        val h = Harness()
        h.forecast()
        h.advance(30.0)
        val result = h.forecast()
        assertEquals(3, h.fetcher.calls.size)
        assertFalse(result.servedFromCacheAfterError)
    }

    /** Test: Stale Cache Refetches. */
    @Test
    fun staleCacheRefetches() {
        val h = Harness()
        val first = h.forecast()
        h.advance(61.0)
        val second = h.forecast()
        assertEquals(6, h.fetcher.calls.size)
        assertTrue(second.bundle.fetchedAt > first.bundle.fetchedAt)
    }

    /** Test: Force Refresh Throttled. */
    @Test
    fun forceRefreshThrottled() {
        val h = Harness()
        h.forecast()
        h.advance(5.0)
        h.forecast(force = true)
        assertEquals(3, h.fetcher.calls.size)
        h.advance(6.0)
        h.forecast(force = true)
        assertEquals(6, h.fetcher.calls.size)
    }

    /** Test: Air Quality Failure Is Non Fatal. */
    @Test
    fun airQualityFailureIsNonFatal() {
        val h = Harness()
        h.fetcher.failAirQuality = true
        val result = h.forecast()
        assertTrue(result.bundle.aerosol.isEmpty())
        assertFalse(result.servedFromCacheAfterError)
    }

    /** Review Focus 2: offline with a 3-hour-old cache serves the cache, flagged. */
    @Test
    fun networkFailureServesCacheMarked() {
        val h = Harness()
        val first = h.forecast()
        h.advance(180.0)
        h.fetcher.failAll = IOException("offline")
        val result = h.forecast()
        assertTrue(result.servedFromCacheAfterError)
        assertEquals(first.bundle, result.bundle)
    }

    /** Test: Offline Without Cache Throws. */
    @Test
    fun offlineWithoutCacheThrows() {
        val h = Harness()
        h.fetcher.failAll = IOException("offline")
        assertEquals(OpenMeteoException.Failure.OfflineNoCache, assertThrows<OpenMeteoException> { h.forecast() }.failure)
    }

    /** Test: Http Error Without Cache Throws Http. */
    @Test
    fun httpErrorWithoutCacheThrowsHttp() {
        val h = Harness()
        h.fetcher.failAll = OpenMeteoException.http(503)
        val error = assertThrows<OpenMeteoException> { h.forecast() }
        assertEquals(OpenMeteoException.Failure.Http, error.failure)
        assertEquals(503, error.statusCode)
    }

    /** Test: Decoding Failure Without Cache Throws Decoding. */
    @Test
    fun decodingFailureWithoutCacheThrowsDecoding() {
        val h = Harness()
        h.fetcher.garbageForecast = true
        assertEquals(OpenMeteoException.Failure.Decoding, assertThrows<OpenMeteoException> { h.forecast() }.failure)
    }

    /** Test: Decoding Failure With Cache Serves Cache. */
    @Test
    fun decodingFailureWithCacheServesCache() {
        val h = Harness()
        h.forecast()
        h.advance(120.0)
        h.fetcher.garbageForecast = true
        assertTrue(h.forecast().servedFromCacheAfterError)
    }

    /** Test: Cache Keyed On Two Place Rounding. */
    @Test
    fun cacheKeyedOnTwoPlaceRounding() {
        val h = Harness()
        h.forecast()
        assertNotNull(h.cache.load(Coordinate.create(51.5051, -0.1260)!!))
        assertNull(h.cache.load(Coordinate.create(48.85, 2.35)!!))
    }

    /** Test: Search Returns Results And Hits Geocoding Host. */
    @Test
    fun searchReturnsResultsAndHitsGeocodingHost() = runBlocking {
        val h = Harness()
        assertTrue(h.client.search("Paris", "fr").isNotEmpty())
        assertEquals("geocoding-api.open-meteo.com", URI(h.fetcher.calls[0]).host)
    }

    /** Test: Search Propagates Errors. */
    @Test
    fun searchPropagatesErrors() {
        val h = Harness()
        h.fetcher.failAll = OpenMeteoException.http(503)
        assertEquals(503, assertThrows<OpenMeteoException> { runBlocking { h.client.search("Paris", "fr") } }.statusCode)
    }

    /** The cache is keyed on the same grid: places a couple of km apart, and either side of 0°, share a file. */
    @Test
    fun cacheKeyedOnTheForecastGrid() {
        val dir = Files.createTempDirectory("AFGrid").toFile()
        val cache = ForecastCache(dir)
        val bundle = ForecastBundle(WeatherForecast(ZoneId.of("UTC"), emptyList()), emptyMap(), 1_800_000_000.0)
        cache.save(bundle, Coordinate.create(51.5072, -0.1276)!!)
        assertNotNull(cache.load(Coordinate.create(51.49, -0.14)!!))
        cache.save(bundle, Coordinate.create(51.4779, 0.001)!!)
        assertNotNull(cache.load(Coordinate.create(51.4779, -0.001)!!))
        assertEquals(2, dir.listFiles()!!.size)
    }

    /** Review Focus 4: a comma-decimal locale never leaks into the cache. */
    @Test
    fun cacheIgnoresACommaDecimalLocale() {
        val saved = Locale.getDefault()
        Locale.setDefault(Locale.FRANCE)
        try {
            val dir = Files.createTempDirectory("AFCache").toFile()
            val cache = ForecastCache(dir)
            val tromso = Coordinate.create(69.65, 18.96)!!
            val bundle = ForecastBundle(OpenMeteoDecoder.forecast(Fixtures.read("forecast-nulls")), mapOf(3600.0 to 0.25), 1.5)
            cache.save(bundle, tromso)
            val file = dir.listFiles()!!.single()
            assertTrue(file.name.endsWith("forecast_69.65_18.95.json"), file.name)
            assertTrue("0.25" in file.readText())
            assertEquals(bundle, cache.load(tromso))
        } finally {
            Locale.setDefault(saved)
        }
    }

    /** Test: Corrupt Cache Reads As Missing. */
    @Test
    fun corruptCacheReadsAsMissing() {
        val dir = Files.createTempDirectory("AFCache").toFile()
        val cache = ForecastCache(dir)
        val london = Coordinate.create(51.5074, -0.1278)!!
        cache.save(ForecastBundle(WeatherForecast(ZoneId.of("UTC"), emptyList()), emptyMap(), 1.0), london)
        dir.listFiles()!!.single().writeText("{ not json")
        assertNull(cache.load(london))
    }
}
