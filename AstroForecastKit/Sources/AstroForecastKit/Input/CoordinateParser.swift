// AstroForecastKit/Sources/AstroForecastKit/Input/CoordinateParser.swift
//
// Purpose:
//   Parses coordinates typed by the user in decimal, degrees-minutes or degrees-minutes-seconds form,
//   with signs or hemisphere letters and either decimal mark.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Parses user-typed coordinates: decimal pairs (with `.` or `,` as decimal mark),
/// hemisphere letters, DMS (`51°30'26"N`) and DM (`40° 26.767' N`).
public enum CoordinateParser {
    /// Parses a typed coordinate pair.
    /// - Parameter text: The text typed.
    /// - Returns: The coordinate, or nil when the text isn't a valid pair or is out of range.
    public static func parse(_ text: String) -> Coordinate? {
        guard let tokens = tokenize(resolveCommas(in: text)),
              let components = split(tokens), components.count == 2,
              let first = value(of: components[0]),
              let second = value(of: components[1])
        else { return nil }

        // Letters on both components decide the order; otherwise latitude comes first.
        switch (first.axis, second.axis) {
        case (.latitude?, .longitude?), (.latitude?, nil), (nil, .longitude?), (nil, nil):
            return Coordinate(latitude: first.degrees, longitude: second.degrees)
        case (.longitude?, .latitude?):
            return Coordinate(latitude: second.degrees, longitude: first.degrees)
        default:
            return nil
        }
    }

    // MARK: - Separators

    /// Turns the text into a form where `.` is the only decimal mark and
    /// whitespace the only separator.
    /// - Parameter text: The text typed.
    /// - Returns: The normalized text.
    private static func resolveCommas(in text: String) -> String {
        var s = text
        for (from, to) in [("\u{2212}", "-"), ("\u{2032}", "'"), ("\u{2019}", "'"), ("\u{2033}", "\""),
                           ("\u{201D}", "\""), ("\u{00BA}", "\u{00B0}"), ("\u{02DA}", "\u{00B0}")] {
            s = s.replacingOccurrences(of: from, with: to)
        }
        let commaCount = s.filter { $0 == "," }.count
        if s.contains(";") {
            s = s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: ";", with: " ")
        } else if commaCount == 1 {
            s = s.replacingOccurrences(of: ",", with: " ")
        } else if commaCount == 2 {
            s = s.replacingOccurrences(of: ",", with: ".")
        } else if commaCount == 3 {
            var seen = 0
            s = String(s.map { ch -> Character in
                guard ch == "," else { return ch }
                seen += 1
                return seen == 2 ? " " : "."
            })
        } else if commaCount > 3 {
            return "?"
        }
        return s
    }

    // MARK: - Tokens

    /// A unit mark: °, ′ or ″.
    private enum Mark {
        /// Degrees, °.
        case degree
        /// Minutes, ′.
        case minute
        /// Seconds, ″.
        case second
    }
    /// Which coordinate a hemisphere letter names.
    private enum Axis {
        /// North or south.
        case latitude
        /// East or west.
        case longitude
    }

    /// One lexical piece of the input.
    private enum Token {
        /// A number and whether it had a minus sign.
        case number(Double, negative: Bool)
        /// A unit mark.
        case mark(Mark)
        /// A hemisphere letter (N, S, E, W): its axis and whether it is south or west.
        case hemisphere(Axis, negative: Bool)
    }

    /// Splits normalized text into tokens.
    /// - Parameter s: The normalized text.
    /// - Returns: The tokens, or nil on an unexpected character.
    private static func tokenize(_ s: String) -> [Token]? {
        var tokens: [Token] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            switch c {
            case _ where c.isWhitespace:  // includes pasted no-break and thin spaces
                i += 1
            case "\u{00B0}": tokens.append(.mark(.degree)); i += 1
            case "'": tokens.append(.mark(.minute)); i += 1
            case "\"": tokens.append(.mark(.second)); i += 1
            case "N", "n": tokens.append(.hemisphere(.latitude, negative: false)); i += 1
            case "S", "s": tokens.append(.hemisphere(.latitude, negative: true)); i += 1
            case "E", "e": tokens.append(.hemisphere(.longitude, negative: false)); i += 1
            case "W", "w": tokens.append(.hemisphere(.longitude, negative: true)); i += 1
            case "+", "-", "0"..."9":
                var j = i
                var negative = false
                if c == "+" || c == "-" { negative = c == "-"; j += 1 }
                let start = j
                while j < chars.count, chars[j].isASCII, chars[j].isNumber { j += 1 }
                guard j > start else { return nil }
                if j + 1 < chars.count, chars[j] == ".", chars[j + 1].isASCII, chars[j + 1].isNumber {
                    j += 1
                    while j < chars.count, chars[j].isASCII, chars[j].isNumber { j += 1 }
                }
                guard let v = Double(String(chars[start..<j])) else { return nil }
                tokens.append(.number(v, negative: negative))
                i = j
            default:
                return nil
            }
        }
        return tokens
    }

    // MARK: - Components

    /// One coordinate's tokens: an optional leading or trailing hemisphere letter and its numbers.
    private struct Component {
        /// A hemisphere letter before the numbers, or nil.
        var prefix: (axis: Axis, negative: Bool)?
        /// A hemisphere letter after the numbers, or nil.
        var suffix: (axis: Axis, negative: Bool)?
        /// The numbers, each with its sign and unit mark.
        var parts: [(value: Double, negative: Bool, mark: Mark?)] = []
    }

    /// Splits the token stream into coordinate components (one per latitude/longitude).
    /// - Parameter tokens: The tokens.
    /// - Returns: The components, or nil when they can't be split.
    private static func split(_ tokens: [Token]) -> [Component]? {
        var components: [Component] = []
        var current = Component()

        /// Ends the current component, keeping it if it holds anything, and starts the next.
        func flush() {
            if !current.parts.isEmpty || current.prefix != nil || current.suffix != nil {
                components.append(current)
            }
            current = Component()
        }
        /// Whether the current component is closed: it ended in a hemisphere letter, a plain number,
        /// or a seconds mark. A new degree number then starts the next component.
        /// - Returns: True when it is closed.
        func isClosed() -> Bool {
            if current.suffix != nil { return true }
            guard let last = current.parts.last else { return false }
            return last.mark == nil || last.mark == .second
        }

        var index = 0
        while index < tokens.count {
            switch tokens[index] {
            case .hemisphere(let axis, let negative):
                if current.parts.isEmpty && current.prefix == nil && current.suffix == nil {
                    current.prefix = (axis, negative)
                } else if !current.parts.isEmpty && current.prefix == nil && current.suffix == nil {
                    current.suffix = (axis, negative)
                } else if current.parts.isEmpty {
                    return nil
                } else {
                    flush()
                    current.prefix = (axis, negative)
                }
            case .number(let v, let negative):
                var mark: Mark?
                if index + 1 < tokens.count, case .mark(let m) = tokens[index + 1] {
                    mark = m
                    index += 1
                }
                if !current.parts.isEmpty && (isClosed() || mark == .degree || mark == nil) {
                    flush()
                }
                current.parts.append((v, negative, mark))
            case .mark:
                return nil
            }
            index += 1
        }
        flush()
        return components
    }

    /// A component's value in decimal degrees, and the axis its letter names.
    /// - Parameter c: The component.
    /// - Returns: The degrees and axis, or nil for a malformed component.
    private static func value(of c: Component) -> (degrees: Double, axis: Axis?)? {
        guard !c.parts.isEmpty else { return nil }
        if c.prefix != nil && c.suffix != nil { return nil }
        let letter = c.prefix ?? c.suffix

        // Only the leading number may carry a sign, and not together with a letter.
        if c.parts.dropFirst().contains(where: { $0.negative }) { return nil }
        let negativeSign = c.parts[0].negative
        if letter != nil && negativeSign { return nil }

        // Marks must be unique and in degree, minute, second order; an unmarked number
        // is only valid on its own.
        let marks = c.parts.map(\.mark)
        let order: [Mark] = [.degree, .minute, .second]
        if marks == [nil] {
            // plain decimal degrees
        } else {
            guard !marks.contains(where: { $0 == nil }) else { return nil }
            let ranks = marks.compactMap { m in order.firstIndex(where: { $0 == m }) }
            // Marks must start at degrees and be contiguous.
            guard ranks == Array(0..<ranks.count) else { return nil }
        }

        let numbers = c.parts.map(\.value)
        var degrees = numbers[0]
        if numbers.count >= 2 {
            let minutes = numbers[1]
            guard minutes < 60, degrees == degrees.rounded() else { return nil }
            degrees += minutes / 60
            if numbers.count == 3 {
                let seconds = numbers[2]
                guard seconds < 60, minutes == minutes.rounded() else { return nil }
                degrees += seconds / 3600
            }
        }

        if negativeSign || letter?.negative == true { degrees = -degrees }
        return (degrees, letter?.axis)
    }
}
