// android/core/src/test/kotlin/org/davemercer/astroforecast/core/OpenMeteoTest.kt
//
// Purpose:
//   Tests for the Open-Meteo request URLs and decoders.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.openmeteo.AirQualityDecoder
import org.davemercer.astroforecast.core.openmeteo.AirQualityRequest
import org.davemercer.astroforecast.core.openmeteo.ForecastRequest
import org.davemercer.astroforecast.core.openmeteo.GeocodingDecoder
import org.davemercer.astroforecast.core.openmeteo.GeocodingRequest
import org.davemercer.astroforecast.core.openmeteo.GeocodingResult
import org.davemercer.astroforecast.core.openmeteo.ModelSpread
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoDecoder
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoException
import org.davemercer.astroforecast.core.openmeteo.PressureLevel
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.util.Locale

// Ported from OpenMeteoTests.cs (ForecastDecodingTests.swift, AirQualityTests.swift, GeocodingTests.swift).
/** Tests for the request URLs and the forecast, air-quality and spread decoders. */
class RequestTest {
    /** The forecast URL expected for Tromsø. */
    private val tromsoForecastUrl =
        "https://api.open-meteo.com/v1/forecast?latitude=69.65&longitude=18.95&timezone=auto&forecast_days=8&timeformat=unixtime&wind_speed_unit=ms&hourly=temperature_2m,dew_point_2m,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,visibility,cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,wind_speed_1000hPa,wind_direction_1000hPa,temperature_1000hPa,relative_humidity_1000hPa,geopotential_height_1000hPa,wind_speed_925hPa,wind_direction_925hPa,temperature_925hPa,relative_humidity_925hPa,geopotential_height_925hPa,wind_speed_850hPa,wind_direction_850hPa,temperature_850hPa,relative_humidity_850hPa,geopotential_height_850hPa,wind_speed_700hPa,wind_direction_700hPa,temperature_700hPa,relative_humidity_700hPa,geopotential_height_700hPa,wind_speed_500hPa,wind_direction_500hPa,temperature_500hPa,relative_humidity_500hPa,geopotential_height_500hPa,wind_speed_300hPa,wind_direction_300hPa,temperature_300hPa,relative_humidity_300hPa,geopotential_height_300hPa,wind_speed_250hPa,wind_direction_250hPa,temperature_250hPa,relative_humidity_250hPa,geopotential_height_250hPa,wind_speed_200hPa,wind_direction_200hPa,temperature_200hPa,relative_humidity_200hPa,geopotential_height_200hPa"
    /** The air-quality URL expected for Tromsø. */
    private val tromsoAirUrl =
        "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=69.65&longitude=18.95&hourly=aerosol_optical_depth&forecast_days=5&timeformat=unixtime&timezone=auto"
    /** Tromsø, above the Arctic Circle. */
    private val tromso = Coordinate.create(69.65, 18.96)!!

    /** Test: Urls Match The Kit Byte For Byte. */
    @Test
    fun urlsMatchTheKitByteForByte() {
        assertEquals(tromsoForecastUrl, ForecastRequest.url(tromso))
        assertEquals(tromsoAirUrl, AirQualityRequest.url(tromso))
    }

    /** Every parity case's URLs, as printed by `swift run ParityExport urls windows/Parity`. */
    @Test
    fun requestUrlsMatchSwift() {
        val lines = javaClass.getResource("/parity-urls.txt")!!.readText().lines().filter { it.isNotBlank() }
        val cases = ParityFixture.cases().associateBy { it.id }
        assertEquals(7, lines.size)
        for (line in lines) {
            val (id, forecast, air) = line.split(" ")
            val c = cases.getValue(id)
            val coordinate = Coordinate.create(c.latitude, c.longitude)!!
            assertEquals(forecast, ForecastRequest.url(coordinate), id)
            assertEquals(air, AirQualityRequest.url(coordinate), id)
        }
    }

    /** Test: Other Model Also Asks For Best Match. */
    @Test
    fun otherModelAlsoAsksForBestMatch() {
        assertEquals(tromsoForecastUrl, ForecastRequest.url(tromso, WeatherModel.BestMatch))
        assertEquals("$tromsoForecastUrl&models=gfs_seamless,best_match", ForecastRequest.url(tromso, WeatherModel.Gfs))
    }

    /** Test: Model Ids Match The Kit. */
    @Test
    fun modelIdsMatchTheKit() {
        assertEquals(
            listOf("best_match", "ecmwf_ifs025", "gfs_seamless", "icon_seamless", "ukmo_seamless", "meteofrance_seamless", "gem_seamless"),
            WeatherModel.entries.map { it.id },
        )
        assertEquals(WeatherModel.Icon, WeatherModel.fromId("icon_seamless"))
        assertEquals(WeatherModel.BestMatch, WeatherModel.fromId(null))
        assertEquals(WeatherModel.BestMatch, WeatherModel.fromId("sundial"))
    }

    /** Test: Model Spread Url. */
    @Test
    fun modelSpreadUrl() {
        assertEquals(
            "https://api.open-meteo.com/v1/forecast?latitude=69.65&longitude=18.95&hourly=cloud_cover&models=ecmwf_ifs025,gfs_seamless,icon_seamless&forecast_days=8&timeformat=unixtime&timezone=auto",
            ModelSpread.url(tromso),
        )
        assertEquals(40.0, ModelSpread.DISAGREEMENT)
    }

    /** The chosen model's values win, its nulls come from best match (as OpenMeteoDecoder.swift). */
    @Test
    fun chosenModelValuesWinAndBestMatchFillsGaps() {
        /**
         * One variable's JSON columns for the two models.
         *
         * @param name The variable.
         * @param gfs The GFS values, comma separated.
         * @param best The best-match values, comma separated.
         * @return The two JSON members.
         */
        fun column(name: String, gfs: String, best: String) = "\"${name}_gfs_seamless\":[$gfs],\"${name}_best_match\":[$best]"
        val json = "{\"timezone\":\"Europe/London\",\"hourly\":{\"time\":[1800000000,1800003600]," +
            listOf(
                column("temperature_2m", "5,null", "4,3"), column("dew_point_2m", "1,null", "0,0"),
                column("cloud_cover", "20,null", "90,80"), column("visibility", "null,null", "24000,30000"),
                column("wind_speed_250hPa", "40,null", "30,31"), column("wind_direction_250hPa", "270,null", "260,261"),
                column("temperature_250hPa", "-50,null", "-51,-52"), column("relative_humidity_250hPa", "null,null", "40,41"),
                column("geopotential_height_250hPa", "10400,null", "10390,10391"),
            ).joinToString(",") + "}}"
        val forecast = OpenMeteoDecoder.forecast(json.toByteArray(), WeatherModel.Gfs)
        assertEquals(2, forecast.hours.size)
        assertEquals(5.0, forecast.hours[0].temperature)
        assertEquals(20.0, forecast.hours[0].cloudCover)
        assertEquals(24000.0, forecast.hours[0].visibility)
        assertEquals(40.0, forecast.hours[0].levels.getValue(PressureLevel.HPa250).windSpeed)
        assertEquals(40.0, forecast.hours[0].levels.getValue(PressureLevel.HPa250).relativeHumidity)
        assertEquals(3.0, forecast.hours[1].temperature)
    }

    /** Test: Coordinates Rounded To The Forecast Grid. */
    @Test
    fun coordinatesRoundedToTheForecastGrid() {
        val c = Coordinate.create(51.507412, -0.127758)!!
        assertTrue("latitude=51.50&longitude=-0.15" in ForecastRequest.url(c))
        assertTrue("latitude=51.50&longitude=-0.15" in AirQualityRequest.url(c))
        assertEquals(Coordinate.create(-33.85, 151.25), Coordinate.create(-33.874, 151.226)!!.forecastGrid)
        assertFalse(1.0 / Coordinate.create(51.48, -0.001)!!.forecastGrid.longitude < 0)
    }

    /** Test: Tiny Coordinates Avoid Scientific Notation And Negative Zero. */
    @Test
    fun tinyCoordinatesAvoidScientificNotationAndNegativeZero() {
        val url = ForecastRequest.url(Coordinate.create(0.00001, -0.00001)!!)
        assertTrue("latitude=0.00&longitude=0.00&" in url)
        assertFalse("e-" in url.lowercase())
    }

    /** Review Focus 4: a comma-decimal locale never leaks into requests. */
    @Test
    fun requestsIgnoreACommaDecimalLocale() {
        val saved = Locale.getDefault()
        Locale.setDefault(Locale.FRANCE)
        try {
            assertEquals(tromsoForecastUrl, ForecastRequest.url(tromso))
        } finally {
            Locale.setDefault(saved)
        }
    }

    /** Test: Decodes London Fixture. */
    @Test
    fun decodesLondonFixture() {
        val forecast = OpenMeteoDecoder.forecast(Fixtures.read("forecast-london"))
        assertEquals("Europe/London", forecast.timeZone.id)
        assertTrue(forecast.hours.size >= 180)
        assertEquals(8, forecast.hours[0].levels.size)
        for (i in 1 until forecast.hours.size) assertTrue(forecast.hours[i - 1].time < forecast.hours[i].time)
    }

    /** Test: Drops Hours With Null Core Values. */
    @Test
    fun dropsHoursWithNullCoreValues() = assertEquals(2, OpenMeteoDecoder.forecast(Fixtures.read("forecast-nulls")).hours.size)

    /** Test: Omits Level With Nulls. */
    @Test
    fun omitsLevelWithNulls() {
        val last = OpenMeteoDecoder.forecast(Fixtures.read("forecast-nulls")).hours.last()
        assertFalse(PressureLevel.HPa250 in last.levels)
        assertTrue(PressureLevel.HPa200 in last.levels)
    }

    /** Test: Unknown Time Zone Fails. */
    @Test
    fun unknownTimeZoneFails() {
        assertThrows<OpenMeteoException> {
            OpenMeteoDecoder.forecast("""{"timezone":"Mars/Olympus","hourly":{"time":[]}}""".toByteArray())
        }
    }

    /** Test: Malformed Json Is ADecoding Failure. */
    @Test
    fun malformedJsonIsADecodingFailure() {
        val e = assertThrows<OpenMeteoException> { OpenMeteoDecoder.forecast("not json".toByteArray()) }
        assertEquals(OpenMeteoException.Failure.Decoding, e.failure)
    }

    /** Test: Decodes Aod. */
    @Test
    fun decodesAod() {
        val aod = AirQualityDecoder.aerosolOpticalDepth(Fixtures.read("air-quality-london"))
        assertTrue(aod.isNotEmpty())
        assertTrue(aod.values.all { it >= 0 })
    }

    /** Test: Aod Skips Nulls. */
    @Test
    fun aodSkipsNulls() {
        val aod = AirQualityDecoder.aerosolOpticalDepth("""{"hourly":{"time":[0,3600,7200],"aerosol_optical_depth":[0.1,null,0.3]}}""".toByteArray())
        assertEquals(2, aod.size)
        assertFalse(3600.0 in aod)
    }

    /** Test: Cloud Spread Needs Two Models. */
    @Test
    fun cloudSpreadNeedsTwoModels() {
        val spread = ModelSpread.cloudSpread(
            """{"hourly":{"time":[0,3600],"cloud_cover_ecmwf_ifs025":[10,50],"cloud_cover_gfs_seamless":[70,null],"cloud_cover_icon_seamless":[40,null]}}""".toByteArray(),
        )
        assertEquals(mapOf(0.0 to 60.0), spread)
    }
}

/** Tests for the geocoding request and decoder. */
class GeocodingTest {
    /** Test: Geocoding Paris French. */
    @Test
    fun geocodingParisFrench() {
        val first = GeocodingDecoder.results(Fixtures.read("geocoding-paris-fr"))[0]
        assertEquals("France", first.country)
        assertTrue("Paris" in first.displayName)
    }

    /** Test: Geocoding Empty Is Empty Array. */
    @Test
    fun geocodingEmptyIsEmptyArray() = assertTrue(GeocodingDecoder.results(Fixtures.read("geocoding-empty")).isEmpty())

    /** Test: Geocoding Url Encodes Query. */
    @Test
    fun geocodingUrlEncodesQuery() = assertEquals(
        "https://geocoding-api.open-meteo.com/v1/search?name=S%C3%A3o%20Paulo&count=10&language=pt&format=json",
        GeocodingRequest.url("São Paulo", "pt"),
    )

    /** Test: Geocoding Url Escapes Query Separators. */
    @Test
    fun geocodingUrlEscapesQuerySeparators() = assertTrue("name=A%26B%3DC" in GeocodingRequest.url("A&B=C", "en"))

    /** Test: Display Name Skips Nulls. */
    @Test
    fun displayNameSkipsNulls() = assertEquals("X, Y", GeocodingResult(1, "X", null, "Y", Coordinate.create(0.0, 0.0)!!).displayName)

    /** Test: Skips Results With Bad Coordinates. */
    @Test
    fun skipsResultsWithBadCoordinates() {
        val results = GeocodingDecoder.results(
            """{"results":[{"id":1,"name":"A"},{"id":2,"name":"B","latitude":95,"longitude":0},{"id":3,"name":"C","latitude":1,"longitude":2}]}""".toByteArray(),
        )
        assertEquals(listOf(3), results.map { it.id })
    }
}
