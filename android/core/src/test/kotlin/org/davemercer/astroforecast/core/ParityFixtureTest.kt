package org.davemercer.astroforecast.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class ParityFixtureTest {
    @Test
    fun loadsEveryCase() {
        assertEquals(11, ParityFixture.cases().size)
        assertEquals("2026-12-10", ParityFixture.load("london").nights.first().eveningDate)
        ParityFixture.cases().forEach { ParityFixture.load(it.id) }
    }
}
