// android/core/src/main/kotlin/org/davemercer/astroforecast/core/openmeteo/OpenMeteoClient.kt
//
// Purpose:
//   Fetches forecasts from Open-Meteo with caching and fallback, and searches places by name.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.openmeteo

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withContext
import org.davemercer.astroforecast.core.models.Coordinate
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI

/** Fetches a URL's body; throws [OpenMeteoException] with failure Http on a non-2xx status. */
interface HttpFetcher {
    /**
     * Fetches a URL's body.
     *
     * @param url The URL.
     * @return The response body.
     * @throws OpenMeteoException An HTTP failure (a non-2xx status).
     * @throws java.io.IOException The request couldn't be made.
     */
    suspend fun get(url: String): ByteArray
}

/**
 * [HttpFetcher] over `HttpURLConnection`: no third-party HTTP library, nothing sent but the request itself.
 *
 * @property userAgent The User-Agent header sent with each request.
 */
class UrlConnectionFetcher(private val userAgent: String = "AstroForecast-Android/1.0") : HttpFetcher {
    /**
     * Fetches a URL's body on the IO dispatcher.
     *
     * @param url The URL.
     * @return The response body.
     * @throws OpenMeteoException An HTTP failure (a non-2xx status).
     * @throws java.io.IOException The request couldn't be made.
     */
    override suspend fun get(url: String): ByteArray = withContext(Dispatchers.IO) {
        val connection = URI(url).toURL().openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 20_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("User-Agent", userAgent)
            val status = connection.responseCode
            if (status !in 200..299) throw OpenMeteoException.http(status)
            connection.inputStream.use { it.readBytes() }
        } finally {
            connection.disconnect()
        }
    }
}

/**
 * Port of OpenMeteo/OpenMeteoClient.swift via OpenMeteoClient.cs: a fresh cache is served without fetching; on
 * failure a cached bundle is served flagged [ForecastResult.servedFromCacheAfterError]; air quality and the model
 * spread failing are never fatal.
 *
 * @property fetcher How URLs are fetched.
 * @property cache Where bundles are cached.
 * @property now The current time (replaceable in tests).
 */
class OpenMeteoClient(
    private val fetcher: HttpFetcher,
    private val cache: ForecastCache,
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    companion object {
        /** Cache younger than this, in seconds, is served without fetching. */
        const val FRESHNESS = 3600.0
        /** Cache younger than this, in seconds, is served even when a manual refresh is requested. */
        const val MANUAL_REFRESH = 600.0
        /** How many places one combined request asks for at most. */
        const val PREFETCH_BATCH = 10
    }

    /**
     * The forecast from [model] (best match filling its gaps), cached per model.
     *
     * @param coordinate The place.
     * @param model The weather model; best match by default.
     * @param forceRefresh True for a manual refresh.
     * @return The forecast, and whether it is a cached fallback after a failed fetch.
     * @throws OpenMeteoException The fetch failed with nothing cached: an HTTP or decoding failure, or
     *     `OfflineNoCache` for any other error.
     * @throws CancellationException The coroutine was cancelled.
     */
    suspend fun forecast(coordinate: Coordinate, model: WeatherModel = WeatherModel.BestMatch, forceRefresh: Boolean = false): ForecastResult {
        val cached = cache.load(coordinate, model)
        if (cached != null && isFresh(cached, if (forceRefresh) MANUAL_REFRESH else FRESHNESS)) return ForecastResult(cached, false)

        return supervisorScope {
            val weatherTask = async { fetcher.get(ForecastRequest.url(coordinate, model)) }
            val aerosolTask = async { fetcher.get(AirQualityRequest.url(coordinate)) }
            val spreadTask = async { fetcher.get(ModelSpread.url(coordinate)) }

            val weather = try {
                OpenMeteoDecoder.forecast(weatherTask.await(), model)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                aerosolTask.cancel()
                spreadTask.cancel()
                if (cached != null) return@supervisorScope ForecastResult(cached, true)
                throw if (e is OpenMeteoException && (e.failure == OpenMeteoException.Failure.Http || e.failure == OpenMeteoException.Failure.Decoding)) {
                    e
                } else {
                    OpenMeteoException(OpenMeteoException.Failure.OfflineNoCache, cause = e)
                }
            }
            val aerosol = optional(aerosolTask, AirQualityDecoder::aerosolOpticalDepth)
            val spread = optional(spreadTask, ModelSpread::cloudSpread)

            val bundle = ForecastBundle(weather, aerosol, now(), spread)
            try {
                cache.save(bundle, coordinate, model)
            } catch (e: IOException) {
                // A cache that cannot be written only costs a refetch next time.
            }
            ForecastResult(bundle, false)
        }
    }

    /**
     * Warms the cache for these places, skipping fresh ones and fetching the rest in one request per endpoint.
     * Best effort: a failure leaves the caches as they were.
     *
     * @param coordinates The places (sent on the 0.05° forecast grid).
     * @param model The weather model.
     * @throws CancellationException When the caller is cancelled.
     */
    suspend fun prefetch(coordinates: List<Coordinate>, model: WeatherModel = WeatherModel.BestMatch) {
        val seen = HashSet<Coordinate>()
        val stale = coordinates.filter { c ->
            if (!seen.add(c.forecastGrid)) return@filter false
            val cached = cache.load(c, model) ?: return@filter true
            !isFresh(cached, FRESHNESS)
        }
        if (stale.size == 1) {
            try {
                forecast(stale[0], model, false)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Best effort.
            }
            return
        }
        for (batch in stale.chunked(PREFETCH_BATCH)) fetchTogether(batch, model)
    }

    /**
     * Searches places by name.
     *
     * @param query The name typed by the user.
     * @param languageCode The language for result names, e.g. "en".
     * @return The places found, in Open-Meteo's order.
     * @throws OpenMeteoException An HTTP or decoding failure.
     * @throws java.io.IOException The request couldn't be made.
     */
    suspend fun search(query: String, languageCode: String): List<GeocodingResult> =
        GeocodingDecoder.results(fetcher.get(GeocodingRequest.url(query, languageCode)))

    /**
     * Whether a cached bundle is younger than [limit].
     *
     * @param bundle The cached forecast.
     * @param limit The age limit, seconds.
     * @return True when it was fetched less than [limit] seconds ago (and not in the future).
     */
    private fun isFresh(bundle: ForecastBundle, limit: Double): Boolean {
        val age = now() - bundle.fetchedAt
        return age >= 0 && age < limit
    }

    /**
     * An optional part of the forecast (aerosols or cloud spread): decoded when it arrived, empty when it failed.
     *
     * @param task The request.
     * @param decode Decodes its body.
     * @return The decoded values, or an empty map.
     * @throws CancellationException When the caller is cancelled.
     */
    private suspend fun <T> optional(task: Deferred<ByteArray>, decode: (ByteArray) -> Map<Double, T>): Map<Double, T> = try {
        decode(task.await())
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        emptyMap()
    }

    /**
     * Fetches several places in one request per endpoint and caches each place's bundle. Best effort: a place
     * whose weather fails to decode is skipped, and missing aerosols or spread leave those parts empty.
     *
     * @param coordinates The places (at most `prefetchBatch`).
     * @param model The weather model.
     */
    private suspend fun fetchTogether(coordinates: List<Coordinate>, model: WeatherModel) = supervisorScope {
        val weatherTask = async { parts(ForecastRequest.url(coordinates, model), coordinates.size) }
        val aerosolTask = async { parts(AirQualityRequest.url(coordinates), coordinates.size) }
        val spreadTask = async { parts(ModelSpread.url(coordinates), coordinates.size) }
        val weather = weatherTask.await() ?: return@supervisorScope
        val aerosol = aerosolTask.await()
        val spread = spreadTask.await()
        val fetchedAt = now()
        for (i in coordinates.indices) {
            try {
                val forecast = OpenMeteoDecoder.forecast(weather[i], model)
                val aod = aerosol?.let { runCatching { AirQualityDecoder.aerosolOpticalDepth(it[i]) }.getOrNull() } ?: emptyMap()
                val cloud = spread?.let { runCatching { ModelSpread.cloudSpread(it[i]) }.getOrNull() } ?: emptyMap()
                cache.save(ForecastBundle(forecast, aod, fetchedAt, cloud), coordinates[i], model)
            } catch (e: Exception) {
                // That place refetches when it is shown.
            }
        }
    }

    /**
     * A combined response's places, each as the bytes of a single-place response; null on any failure.
     *
     * @param url The combined request's URL.
     * @param count The number of places requested.
     * @return One single-place response body per place, or null on any failure.
     * @throws CancellationException When the caller is cancelled.
     */
    private suspend fun parts(url: String, count: Int): List<ByteArray>? = try {
        val root = JsonRead.parse(fetcher.get(url)) { it }
        val elements = if (root is kotlinx.serialization.json.JsonArray) root else null
        if (elements == null || elements.size != count) null else elements.map { it.toString().toByteArray() }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}
