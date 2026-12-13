// android/app/src/test/kotlin/org/davemercer/astroforecast/app/ResourceStringsTest.kt
//
// Purpose:
//   Tests that catalog keys map to the generated string resources.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** Tests that catalog keys map to the generated string resources. */
class ResourceStringsTest {
    /** Test: Resource Name Matches Script. */
    @Test
    fun resourceNameMatchesScript() {
        // scripts/test_xcstrings_to_android.py pins the same names.
        assertEquals("s_ca31a603705d00e5", ResourceStrings.resourceName("Cloud %lld%%"))
        assertEquals("s_0e91610117029a62", ResourceStrings.resourceName("Refresh"))
    }

    /** Test: Generated Resources Hold The Key Under That Name. */
    @Test
    fun generatedResourcesHoldTheKeyUnderThatName() {
        val xml = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/values/strings.xml"))
        val nodes = xml.getElementsByTagName("string")
        val values = (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
        assertEquals("Cloud %d%%", values[ResourceStrings.resourceName("Cloud %lld%%")])
        assertEquals("Refresh", values[ResourceStrings.resourceName("Refresh")])
    }
}
