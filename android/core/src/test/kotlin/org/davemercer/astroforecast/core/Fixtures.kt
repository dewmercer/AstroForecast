// android/core/src/test/kotlin/org/davemercer/astroforecast/core/Fixtures.kt
//
// Purpose:
//   Reads the Kit's shared test fixtures.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import java.io.File

/** The Kit's test fixtures (AstroForecastKit/Tests/AstroForecastKitTests/Fixtures). */
object Fixtures {
    /**
     * Reads a fixture.
     *
     * @param name The file's name without .json.
     * @return Its bytes.
     * @throws IllegalStateException The fixtures.dir system property is not set.
     * @throws java.io.IOException The fixture can't be read.
     */
    fun read(name: String): ByteArray =
        File(System.getProperty("fixtures.dir") ?: error("fixtures.dir is not set"), "$name.json").readBytes()
}
