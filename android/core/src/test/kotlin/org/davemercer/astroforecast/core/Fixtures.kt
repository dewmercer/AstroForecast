package org.davemercer.astroforecast.core

import java.io.File

/** The Kit's test fixtures (AstroForecastKit/Tests/AstroForecastKitTests/Fixtures). */
object Fixtures {
    fun read(name: String): ByteArray =
        File(System.getProperty("fixtures.dir") ?: error("fixtures.dir is not set"), "$name.json").readBytes()
}
