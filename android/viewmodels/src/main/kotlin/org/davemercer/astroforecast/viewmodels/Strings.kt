package org.davemercer.astroforecast.viewmodels

import java.security.MessageDigest
import java.text.DecimalFormatSymbols
import java.util.Locale

/**
 * Looks up user-facing text by its String Catalog key: the Apple key (e.g. "Cloud %lld%%") for strings the apps
 * share, or an Android-only key from android/Strings/Android.xcstrings. Values keep a printf-style format: Apple's
 * specifiers in the catalogs, Java's in the generated resources; [AppleFormat] fills either.
 */
interface Strings {
    operator fun get(key: String): String
}

/** The catalogs' source language: every key is its own English text. */
object SourceStrings : Strings {
    override fun get(key: String) = key
}

/** A table of translations with the source text as the fallback for a missing key. */
class CatalogStrings(private val table: Map<String, String>) : Strings {
    override fun get(key: String) = table[key]?.takeIf { it.isNotEmpty() } ?: key
}

/** Fills `%@`, `%lld`/`%ld`/`%d`, `%s`, positional `%1$@`/`%1$s`, and `%%`. A missing argument becomes empty. */
object AppleFormat {
    private val SPECIFIER = Regex("""%(?:(\d+)\$)?(@|lld|ld|llu|lu|d|i|u|s|%)""")

    fun apply(locale: Locale, format: String, vararg args: Any?): String {
        var next = 0
        return SPECIFIER.replace(format) { match ->
            if (match.groupValues[2] == "%") return@replace "%"
            val index = match.groups[1]?.value?.toInt()?.minus(1) ?: next++
            if (index in args.indices) text(args[index], locale) else ""
        }
    }

    private fun text(value: Any?, locale: Locale): String = when (value) {
        null -> ""
        is Double, is Float -> value.toString().replace('.', DecimalFormatSymbols.getInstance(locale).decimalSeparator)
        else -> value.toString()
    }
}

/** Text lookup plus formatting in one place: `t("Cloud %lld%%", 80)`. */
class Text(private val strings: Strings, val locale: Locale) {
    operator fun get(key: String): String = strings[key]

    fun t(key: String, vararg args: Any?): String = AppleFormat.apply(locale, strings[key], *args)
}

/**
 * The Android resource name for a catalog key: keys hold spaces and symbols that resource names can't, so each is
 * named by a hash. scripts/xcstrings-to-android.py computes the same names.
 */
object StringKey {
    fun name(key: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(key.toByteArray(Charsets.UTF_8))
        return "s_" + digest.joinToString("") { "%02x".format(it) }.take(16)
    }
}
