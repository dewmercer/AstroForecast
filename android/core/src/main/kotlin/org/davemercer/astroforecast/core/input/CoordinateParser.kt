// android/core/src/main/kotlin/org/davemercer/astroforecast/core/input/CoordinateParser.kt
//
// Purpose:
//   Parses typed coordinates in decimal or degrees, minutes and seconds, with signs or hemisphere
//   letters.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.input

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.roundAwayFromZero

/**
 * Port of Input/CoordinateParser.swift via CoordinateParser.cs: decimal pairs (`.` or `,` as decimal mark),
 * hemisphere letters, DMS (`51°30'26"N`) and DM (`40° 26.767' N`). Never reads the device locale.
 */
object CoordinateParser {
    /**
     * Parses a typed coordinate pair.
     *
     * @param text The text typed.
     * @return The coordinate, or null when the text isn't a valid pair or is out of range.
     */
    fun parse(text: String): Coordinate? {
        val tokens = tokenize(resolveCommas(text)) ?: return null
        val components = split(tokens) ?: return null
        if (components.size != 2) return null
        val first = valueOf(components[0]) ?: return null
        val second = valueOf(components[1]) ?: return null
        // Letters on both components decide the order; otherwise latitude comes first.
        return when {
            first.second != Axis.Longitude && second.second != Axis.Latitude -> Coordinate.create(first.first, second.first)
            first.second == Axis.Longitude && second.second == Axis.Latitude -> Coordinate.create(second.first, first.first)
            else -> null
        }
    }

    /**
     * Makes `.` the only decimal mark and whitespace the only separator.
     *
     * @param text The text typed.
     * @return The normalized text.
     */
    private fun resolveCommas(text: String): String {
        var s = text
        for ((from, to) in listOf("−" to "-", "′" to "'", "’" to "'", "″" to "\"", "”" to "\"", "º" to "°", "˚" to "°")) {
            s = s.replace(from, to)
        }
        val commas = s.count { it == ',' }
        if (';' in s) return s.replace(',', '.').replace(';', ' ')
        return when {
            commas == 1 -> s.replace(',', ' ')
            commas == 2 -> s.replace(',', '.')
            commas == 3 -> {
                var seen = 0
                s.map { ch ->
                    if (ch != ',') {
                        ch
                    } else {
                        seen++
                        if (seen == 2) ' ' else '.'
                    }
                }.joinToString("")
            }
            commas > 3 -> "?"
            else -> s
        }
    }

    /** A unit mark: °, ′ or ″. */
    private enum class Mark {
        /** Degrees, °. */
        Degree,
        /** Minutes, ′. */
        Minute,
        /** Seconds, ″. */
        Second,
    }
    /** Which coordinate a hemisphere letter names. */
    private enum class Axis {
        /** North or south. */
        Latitude,
        /** East or west. */
        Longitude,
    }

    /** One lexical piece of the input. */
    private sealed class Token {
        /**
         * A number, with whether a minus sign came before it.
         *
         * @property value The number's value.
         * @property negative Whether a minus sign preceded it.
         */
        data class Number(val value: Double, val negative: Boolean) : Token()
        /**
         * A unit mark.
         *
         * @property mark The mark.
         */
        data class MarkToken(val mark: Mark) : Token()
        /**
         * A hemisphere letter (N, S, E or W).
         *
         * @property axis Which coordinate it names.
         * @property negative True for S and W.
         */
        data class Hemisphere(val axis: Axis, val negative: Boolean) : Token()
    }

    /**
     * Whether a character is an ASCII digit 0–9.
     *
     * @param c The character.
     * @return True for 0–9.
     */
    private fun isAsciiDigit(c: Char) = c in '0'..'9'

    /**
     * Splits normalized text into tokens.
     *
     * @param s The normalized text.
     * @return The tokens, or null on an unexpected character.
     */
    private fun tokenize(s: String): List<Token>? {
        val tokens = mutableListOf<Token>()
        var i = 0
        while (i < s.length) {
            val c = s[i]
            // Includes pasted no-break and thin spaces.
            if (c.isWhitespace() || c == ' ' || c == ' ') {
                i++
                continue
            }
            val simple: Token? = when (c) {
                '°' -> Token.MarkToken(Mark.Degree)
                '\'' -> Token.MarkToken(Mark.Minute)
                '"' -> Token.MarkToken(Mark.Second)
                'N', 'n' -> Token.Hemisphere(Axis.Latitude, false)
                'S', 's' -> Token.Hemisphere(Axis.Latitude, true)
                'E', 'e' -> Token.Hemisphere(Axis.Longitude, false)
                'W', 'w' -> Token.Hemisphere(Axis.Longitude, true)
                else -> null
            }
            if (simple != null) {
                tokens.add(simple)
                i++
                continue
            }
            if (c == '+' || c == '-' || isAsciiDigit(c)) {
                var j = i
                var negative = false
                if (c == '+' || c == '-') {
                    negative = c == '-'
                    j++
                }
                val start = j
                while (j < s.length && isAsciiDigit(s[j])) j++
                if (j == start) return null
                if (j + 1 < s.length && s[j] == '.' && isAsciiDigit(s[j + 1])) {
                    j++
                    while (j < s.length && isAsciiDigit(s[j])) j++
                }
                val v = s.substring(start, j).toDoubleOrNull() ?: return null
                tokens.add(Token.Number(v, negative))
                i = j
                continue
            }
            return null
        }
        return tokens
    }

    /**
     * A coordinate component: a number with its sign and unit mark.
     *
     * @property value The number.
     * @property negative Whether a minus sign preceded it.
     * @property mark Its unit mark, or null when it has none.
     */
    private class Part(val value: Double, val negative: Boolean, val mark: Mark?)

    /** One coordinate's tokens: an optional leading or trailing hemisphere letter and its numbers. */
    private class Component {
        /** A hemisphere letter before the numbers, or null. */
        var prefix: Token.Hemisphere? = null
        /** A hemisphere letter after the numbers, or null. */
        var suffix: Token.Hemisphere? = null
        /** The numbers, each with its sign and unit mark. */
        val parts = mutableListOf<Part>()
        /** Whether nothing has been read into the component. */
        val isEmpty get() = parts.isEmpty() && prefix == null && suffix == null
    }

    /**
     * Splits the tokens into one component per latitude/longitude.
     *
     * @param tokens The tokens.
     * @return The components, or null when they can't be split.
     */
    private fun split(tokens: List<Token>): List<Component>? {
        val components = mutableListOf<Component>()
        var current = Component()
        /** Ends the current component, keeping it if it holds anything, and starts the next. */
        fun flush() {
            if (!current.isEmpty) components.add(current)
            current = Component()
        }
        /**
         * Whether the current component is closed: it ended in a hemisphere letter, a plain number, or a seconds mark.
         *
         * @return True when it is closed.
         */
        fun isClosed(): Boolean {
            if (current.suffix != null) return true
            if (current.parts.isEmpty()) return false
            val last = current.parts.last()
            return last.mark == null || last.mark == Mark.Second
        }
        var index = 0
        while (index < tokens.size) {
            when (val token = tokens[index]) {
                is Token.Hemisphere -> when {
                    current.isEmpty -> current.prefix = token
                    current.parts.isNotEmpty() && current.prefix == null && current.suffix == null -> current.suffix = token
                    current.parts.isEmpty() -> return null
                    else -> {
                        flush()
                        current.prefix = token
                    }
                }
                is Token.Number -> {
                    var mark: Mark? = null
                    val next = tokens.getOrNull(index + 1)
                    if (next is Token.MarkToken) {
                        mark = next.mark
                        index++
                    }
                    if (current.parts.isNotEmpty() && (isClosed() || mark == Mark.Degree || mark == null)) flush()
                    current.parts.add(Part(token.value, token.negative, mark))
                }
                is Token.MarkToken -> return null
            }
            index++
        }
        flush()
        return components
    }

    /**
     * A component's value in decimal degrees, and the axis its letter names.
     *
     * @param c The component.
     * @return The value and axis, or null when the component is malformed.
     */
    private fun valueOf(c: Component): Pair<Double, Axis?>? {
        if (c.parts.isEmpty()) return null
        if (c.prefix != null && c.suffix != null) return null
        val letter = c.prefix ?: c.suffix
        // Only the leading number may carry a sign, and not together with a letter.
        if (c.parts.drop(1).any { it.negative }) return null
        val negativeSign = c.parts[0].negative
        if (letter != null && negativeSign) return null
        // Marks must be unique and in degree, minute, second order; an unmarked number only stands alone.
        val marks = c.parts.map { it.mark }
        if (!(marks.size == 1 && marks[0] == null)) {
            if (marks.any { it == null }) return null
            if (marks.map { it!!.ordinal } != marks.indices.toList()) return null
        }
        val numbers = c.parts.map { it.value }
        var degrees = numbers[0]
        if (numbers.size >= 2) {
            val minutes = numbers[1]
            if (!(minutes < 60) || degrees != roundAwayFromZero(degrees)) return null
            degrees += minutes / 60
            if (numbers.size == 3) {
                val seconds = numbers[2]
                if (!(seconds < 60) || minutes != roundAwayFromZero(minutes)) return null
                degrees += seconds / 3600
            }
        }
        if (negativeSign || letter?.negative == true) degrees = -degrees
        return degrees to letter?.axis
    }
}
