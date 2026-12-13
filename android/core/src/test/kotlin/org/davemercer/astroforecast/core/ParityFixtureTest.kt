// android/core/src/test/kotlin/org/davemercer/astroforecast/core/ParityFixtureTest.kt
//
// Purpose:
//   Tests that the parity fixtures load.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

/** Tests that the parity fixtures load. */
class ParityFixtureTest {
    /** Test: Loads Every Case. */
    @Test
    fun loadsEveryCase() {
        assertEquals(11, ParityFixture.cases().size)
        assertEquals("2026-12-10", ParityFixture.load("london").nights.first().eveningDate)
        ParityFixture.cases().forEach { ParityFixture.load(it.id) }
    }
}
