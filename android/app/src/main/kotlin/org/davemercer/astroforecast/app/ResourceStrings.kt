package org.davemercer.astroforecast.app

import android.content.res.Resources
import org.davemercer.astroforecast.viewmodels.StringKey
import org.davemercer.astroforecast.viewmodels.Strings
import java.util.concurrent.ConcurrentHashMap

/**
 * Catalog keys looked up in the generated string resources (`s_<hash>`, see scripts/xcstrings-to-android.py), in the
 * app's current language. A key without a resource falls back to itself, the English source text.
 */
class ResourceStrings(private val resources: () -> Resources, private val packageName: String) : Strings {
    private val ids = ConcurrentHashMap<String, Int>()

    override fun get(key: String): String {
        val res = resources()
        val id = ids.getOrPut(key) { res.getIdentifier(resourceName(key), "string", packageName) }
        return if (id == 0) key else res.getString(id)
    }

    companion object {
        fun resourceName(key: String): String = StringKey.name(key)
    }
}
