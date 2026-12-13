// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ResourceStrings.kt
//
// Purpose:
//   Looks up catalog keys in the string resources generated from the String Catalogs, in the app's
//   current language.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

import android.content.res.Resources
import org.davemercer.astroforecast.viewmodels.StringKey
import org.davemercer.astroforecast.viewmodels.Strings
import java.util.concurrent.ConcurrentHashMap

/**
 * Catalog keys looked up in the generated string resources (`s_<hash>`, see scripts/xcstrings-to-android.py), in the
 * app's current language. A key without a resource falls back to itself, the English source text.
 *
 * @property resources Reads the current resources (they change with the language).
 * @property packageName The app's package, where the resources are.
 */
class ResourceStrings(private val resources: () -> Resources, private val packageName: String) : Strings {
    /** Resource ids by catalog key, looked up once. */
    private val ids = ConcurrentHashMap<String, Int>()

    /**
     * The text for a catalog key in the current language.
     *
     * @param key The catalog key.
     * @return The text, or the key itself when there is no resource.
     */
    override fun get(key: String): String {
        val res = resources()
        val id = ids.getOrPut(key) { res.getIdentifier(resourceName(key), "string", packageName) }
        return if (id == 0) key else res.getString(id)
    }

    companion object {
        /**
         * A catalog key's resource name.
         *
         * @param key The catalog key.
         * @return The name, e.g. "s_…".
         */
        fun resourceName(key: String): String = StringKey.name(key)
    }
}
