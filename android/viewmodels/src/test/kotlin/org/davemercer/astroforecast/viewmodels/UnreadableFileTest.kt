// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/UnreadableFileTest.kt
//
// Purpose:
//   Tests that a data file which exists but can't be read at startup is never overwritten, so the empty state shown
//   for that session can't replace the user's places, settings or observing log.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import org.davemercer.astroforecast.core.log.LogEntry
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.Test
import java.io.File
import java.util.UUID

// Ported from UnreadableFileTests.cs.
/** Tests for data files that can't be read at startup. */
class UnreadableFileTest {
    /**
     * Runs [block] while [file] has no read permission, then gives it back. Skips the test where the permission can't
     * be taken away (running as root, say).
     *
     * @param file The file; it must exist.
     * @param block What to run.
     */
    private fun whileUnreadable(file: File, block: () -> Unit) {
        assumeTrue(file.setReadable(false, false) && !file.canRead(), "can't make a file unreadable here")
        try {
            block()
        } finally {
            file.setReadable(true, false)
        }
    }

    /** Test: An unreadable observing log starts empty and isn't overwritten by a save. */
    @Test
    fun logStoreLeavesAnUnreadableLogAlone() {
        val directory = TestPlaces.directory()
        val kept = LogEntry(UUID.randomUUID(), 1_800_000_000.0, "London", 1_800_000_000.0)
        LogStore(directory).save(kept)
        val file = File(directory, "observing-log.json")
        val before = file.readText()

        whileUnreadable(file) {
            val store = LogStore(directory)
            assertTrue(store.entries.isEmpty())
            store.save(LogEntry(UUID.randomUUID(), 1_800_100_000.0, "Paris", 1_800_100_000.0))
            assertEquals(1, store.entries.size, "kept in memory for the session")
        }

        assertEquals(before, file.readText())
        assertEquals(listOf(kept.id), LogStore(directory).entries.map { it.id })
    }

    /** Test: Unreadable places aren't overwritten when a place is added. */
    @Test
    fun appStoreLeavesUnreadablePlacesAlone() {
        val directory = TestPlaces.directory()
        AppStore(directory).addPlace(TestPlaces.london)
        val file = File(directory, "places.json")
        val before = file.readText()

        whileUnreadable(file) {
            val store = AppStore(directory)
            assertTrue(store.saved.isEmpty())
            store.addPlace(Place(UUID.randomUUID(), "Paris", Coordinate.create(48.86, 2.35)!!))
            assertEquals(1, store.saved.size)
        }

        assertEquals(before, file.readText())
        assertEquals(listOf("London"), AppStore(directory).saved.map { it.name })
    }

    /** Test: A log that reads but doesn't decode still starts empty and is replaced by the next save. */
    @Test
    fun logStoreReplacesALogThatDoesNotDecode() {
        val directory = TestPlaces.directory()
        File(directory, "observing-log.json").writeText("not json")
        val store = LogStore(directory)
        assertTrue(store.entries.isEmpty())
        store.save(LogEntry(UUID.randomUUID(), 1_800_000_000.0, "London", 1_800_000_000.0))
        assertEquals(1, LogStore(directory).entries.size)
    }
}
