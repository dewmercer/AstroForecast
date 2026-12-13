// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/Strings.kt
//
// Purpose:
//   Looks up text by String Catalog key and fills Apple-style format specifiers.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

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
    /**
     * The text for a catalog key.
     *
     * @param key The catalog key.
     * @return The text, or the key itself when there is none.
     */
    operator fun get(key: String): String
}

/** The catalogs' source language: every key is its own English text. */
object SourceStrings : Strings {
    /**
     * The key itself, as its English text.
     *
     * @param key The catalog key.
     * @return The key.
     */
    override fun get(key: String) = key
}

/**
 * A table of translations with the source text as the fallback for a missing key.
 *
 * @property table Translated text by catalog key.
 */
class CatalogStrings(private val table: Map<String, String>) : Strings {
    /**
     * The translation for a key, or the key itself when it is missing or empty.
     *
     * @param key The catalog key.
     * @return The text.
     */
    override fun get(key: String) = table[key]?.takeIf { it.isNotEmpty() } ?: key
}

/** Fills `%@`, `%lld`/`%ld`/`%d`, `%s`, positional `%1$@`/`%1$s`, and `%%`. A missing argument becomes empty. */
object AppleFormat {
    /** Matches an Apple format specifier or a {n} placeholder. */
    private val SPECIFIER = Regex("""%(?:(\d+)\$)?(@|lld|ld|llu|lu|d|i|u|s|%)""")

    /**
     * Fills a format in a locale.
     *
     * @param locale The locale for decimal separators.
     * @param format The format, with Apple specifiers or {n} placeholders.
     * @param args The values, in order.
     * @return The filled text; a specifier without a value becomes empty.
     */
    fun apply(locale: Locale, format: String, vararg args: Any?): String {
        var next = 0
        return SPECIFIER.replace(format) { match ->
            if (match.groupValues[2] == "%") return@replace "%"
            val index = match.groups[1]?.value?.toInt()?.minus(1) ?: next++
            if (index in args.indices) text(args[index], locale) else ""
        }
    }

    /**
     * An argument as text; doubles use the locale's decimal separator.
     *
     * @param value The argument.
     * @param locale The locale.
     * @return The text; empty for null.
     */
    private fun text(value: Any?, locale: Locale): String = when (value) {
        null -> ""
        is Double, is Float -> value.toString().replace('.', DecimalFormatSymbols.getInstance(locale).decimalSeparator)
        else -> value.toString()
    }
}

/**
 * Text lookup plus formatting in one place: `t("Cloud %lld%%", 80)`.
 *
 * @property strings The text lookup.
 * @property locale The locale text is formatted in.
 */
class Text(private val strings: Strings, val locale: Locale) {
    /**
     * The text for a catalog key.
     *
     * @param key The catalog key.
     * @return The text, or the key when there is none.
     */
    operator fun get(key: String): String = strings[key]

    /**
     * The text for a catalog key, with its specifiers filled.
     *
     * @param key The catalog key.
     * @param args The values, in order.
     * @return The filled text.
     */
    fun t(key: String, vararg args: Any?): String = AppleFormat.apply(locale, strings[key], *args)
}

/**
 * The Android resource name for a catalog key: keys hold spaces and symbols that resource names can't, so each is
 * named by a hash. scripts/xcstrings-to-android.py computes the same names.
 */
object StringKey {
    /**
     * The resource name for a catalog key.
     *
     * @param key The catalog key.
     * @return "S_" and the first 16 hex digits of the key's SHA-256, lower case.
     */
    fun name(key: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(key.toByteArray(Charsets.UTF_8))
        return "s_" + digest.joinToString("") { "%02x".format(it) }.take(16)
    }
}
