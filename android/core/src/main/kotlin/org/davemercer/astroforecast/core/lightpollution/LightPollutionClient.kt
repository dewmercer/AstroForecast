// android/core/src/main/kotlin/org/davemercer/astroforecast/core/lightpollution/LightPollutionClient.kt
//
// Purpose:
//   Looks up a place's Bortle class from lightpollutionmap.info's raster query (the World Atlas 2015 artificial
//   sky brightness at a point). Port of LightPollution/LightPollutionClient.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.lightpollution

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.openmeteo.HttpFetcher
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoException

/**
 * Why a lookup failed. The message never contains the API key.
 *
 * @property failure What kind of failure it is.
 * @property statusCode The HTTP status, for an HTTP failure; null otherwise.
 */
class LightPollutionException(val failure: Failure, val statusCode: Int? = null) :
    Exception(statusCode?.let { "$failure $it" } ?: failure.name) {
    /** The kinds of failure: no key, a non-2xx status, or a body that wasn't a number. */
    enum class Failure {
        /** The build has no API key. */
        MissingKey,
        /** The server answered with a non-2xx status. */
        Http,
        /** The body wasn't a number. */
        Decoding,
    }
}

/**
 * Looks up Bortle classes.
 *
 * @property apiKey The lightpollutionmap.info key, or null or empty when the build has none (lookups then fail
 *   with [LightPollutionException.Failure.MissingKey] without any request).
 * @property fetcher How URLs are fetched.
 */
class LightPollutionClient(private val apiKey: String?, private val fetcher: HttpFetcher) {
    /**
     * The Bortle class at a coordinate, rounded to two decimals (about 1 km) for the request.
     *
     * @param coordinate Where to look up.
     * @return The class, 1 (darkest) to 9.
     * @throws LightPollutionException No key, an HTTP failure, or a body that isn't a number.
     * @throws java.io.IOException The request couldn't be made.
     */
    suspend fun bortle(coordinate: Coordinate): Int {
        if (apiKey.isNullOrEmpty()) throw LightPollutionException(LightPollutionException.Failure.MissingKey)
        val point = coordinate.rounded(2)
        val url = "https://www.lightpollutionmap.info/QueryRaster/?ql=wa_2015&qt=point&qd=${point.longitude},${point.latitude}&key=$apiKey"
        val body = try {
            fetcher.get(url)
        } catch (e: OpenMeteoException) {
            throw LightPollutionException(LightPollutionException.Failure.Http, e.statusCode)
        }
        val brightness = String(body, Charsets.UTF_8).trim().toDoubleOrNull()?.takeIf { it.isFinite() }
            ?: throw LightPollutionException(LightPollutionException.Failure.Decoding)
        return BortleScale.bortleClass(brightness)
    }
}
