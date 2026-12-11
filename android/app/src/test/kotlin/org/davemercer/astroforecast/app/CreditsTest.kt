package org.davemercer.astroforecast.app

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File

class CreditsTest {
    /** Every library in the release APK (build/generated/deps.txt, from the dependencyList task) has a credit. */
    @Test
    fun creditsCoverRuntimeDependencies() {
        val modules = File("build/generated/deps.txt").readLines().filter { it.isNotBlank() }
        assertTrue(modules.any { it.startsWith("androidx.compose") }, "the dependency list looks empty: $modules")
        val uncredited = modules.filter { Credits.creditFor(it) == null }
        assertEquals(emptyList<String>(), uncredited)
    }

    @Test
    fun everyCreditNamesOwnerLicenseAndLink() {
        (Credits.libraries + Credits.data).forEach {
            assertTrue(it.name.isNotBlank() && it.owner.isNotBlank() && it.license.isNotBlank(), it.toString())
            assertTrue(it.url.startsWith("https://"), it.url)
        }
    }
}
