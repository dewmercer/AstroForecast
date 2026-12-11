using System.Globalization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Input;

/// Port of Input/CoordinateParser.swift: decimal pairs (`.` or `,` as decimal mark), hemisphere letters,
/// DMS (`51°30'26"N`) and DM (`40° 26.767' N`).
public static class CoordinateParser
{
    public static Coordinate? Parse(string text)
    {
        var tokens = Tokenize(ResolveCommas(text));
        if (tokens is null) return null;
        var components = Split(tokens);
        if (components is null || components.Count != 2) return null;
        var first = ValueOf(components[0]);
        var second = ValueOf(components[1]);
        if (first is null || second is null) return null;

        // Letters on both components decide the order; otherwise latitude comes first.
        return (first.Value.Axis, second.Value.Axis) switch
        {
            (Axis.Latitude or null, Axis.Longitude or null) => Coordinate.Create(first.Value.Degrees, second.Value.Degrees),
            (Axis.Longitude, Axis.Latitude) => Coordinate.Create(second.Value.Degrees, first.Value.Degrees),
            _ => null,
        };
    }

    /// Makes `.` the only decimal mark and whitespace the only separator.
    private static string ResolveCommas(string text)
    {
        var s = text;
        foreach (var (from, to) in new[]
                 {
                     ("−", "-"), ("′", "'"), ("’", "'"), ("″", "\""),
                     ("”", "\""), ("º", "°"), ("˚", "°"),
                 })
            s = s.Replace(from, to, StringComparison.Ordinal);
        var commaCount = s.Count(c => c == ',');
        if (s.Contains(';')) return s.Replace(',', '.').Replace(';', ' ');
        switch (commaCount)
        {
            case 1: return s.Replace(',', ' ');
            case 2: return s.Replace(',', '.');
            case 3:
                var seen = 0;
                return new string(s.Select(ch =>
                {
                    if (ch != ',') return ch;
                    seen++;
                    return seen == 2 ? ' ' : '.';
                }).ToArray());
            case > 3: return "?";
            default: return s;
        }
    }

    private enum Mark { Degree, Minute, Second }
    private enum Axis { Latitude, Longitude }

    private abstract record Token;
    private sealed record NumberToken(double Value, bool Negative) : Token;
    private sealed record MarkToken(Mark Mark) : Token;
    private sealed record HemisphereToken(Axis Axis, bool Negative) : Token;

    private static bool IsAsciiDigit(char c) => c is >= '0' and <= '9';

    private static List<Token>? Tokenize(string s)
    {
        var tokens = new List<Token>();
        var i = 0;
        while (i < s.Length)
        {
            var c = s[i];
            if (char.IsWhiteSpace(c)) { i++; continue; }  // includes pasted no-break and thin spaces
            switch (c)
            {
                case '°': tokens.Add(new MarkToken(Mark.Degree)); i++; continue;
                case '\'': tokens.Add(new MarkToken(Mark.Minute)); i++; continue;
                case '"': tokens.Add(new MarkToken(Mark.Second)); i++; continue;
                case 'N' or 'n': tokens.Add(new HemisphereToken(Axis.Latitude, false)); i++; continue;
                case 'S' or 's': tokens.Add(new HemisphereToken(Axis.Latitude, true)); i++; continue;
                case 'E' or 'e': tokens.Add(new HemisphereToken(Axis.Longitude, false)); i++; continue;
                case 'W' or 'w': tokens.Add(new HemisphereToken(Axis.Longitude, true)); i++; continue;
            }
            if (c is '+' or '-' || IsAsciiDigit(c))
            {
                var j = i;
                var negative = false;
                if (c is '+' or '-') { negative = c == '-'; j++; }
                var start = j;
                while (j < s.Length && IsAsciiDigit(s[j])) j++;
                if (j == start) return null;
                if (j + 1 < s.Length && s[j] == '.' && IsAsciiDigit(s[j + 1]))
                {
                    j++;
                    while (j < s.Length && IsAsciiDigit(s[j])) j++;
                }
                if (!double.TryParse(s.AsSpan(start, j - start), NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var v))
                    return null;
                tokens.Add(new NumberToken(v, negative));
                i = j;
                continue;
            }
            return null;
        }
        return tokens;
    }

    private sealed class Component
    {
        public (Axis Axis, bool Negative)? Prefix;
        public (Axis Axis, bool Negative)? Suffix;
        public readonly List<(double Value, bool Negative, Mark? Mark)> Parts = new();
        public bool IsEmpty => Parts.Count == 0 && Prefix is null && Suffix is null;
    }

    /// Splits the tokens into one component per latitude/longitude.
    private static List<Component>? Split(List<Token> tokens)
    {
        var components = new List<Component>();
        var current = new Component();

        void Flush()
        {
            if (!current.IsEmpty) components.Add(current);
            current = new Component();
        }

        // Closed once it ended in a hemisphere letter, a plain number, or a seconds mark.
        bool IsClosed()
        {
            if (current.Suffix is not null) return true;
            if (current.Parts.Count == 0) return false;
            var last = current.Parts[^1];
            return last.Mark is null or Mark.Second;
        }

        for (var index = 0; index < tokens.Count; index++)
        {
            switch (tokens[index])
            {
                case HemisphereToken h:
                    if (current.IsEmpty) current.Prefix = (h.Axis, h.Negative);
                    else if (current.Parts.Count > 0 && current.Prefix is null && current.Suffix is null) current.Suffix = (h.Axis, h.Negative);
                    else if (current.Parts.Count == 0) return null;
                    else
                    {
                        Flush();
                        current.Prefix = (h.Axis, h.Negative);
                    }
                    break;
                case NumberToken n:
                    Mark? mark = null;
                    if (index + 1 < tokens.Count && tokens[index + 1] is MarkToken m)
                    {
                        mark = m.Mark;
                        index++;
                    }
                    if (current.Parts.Count > 0 && (IsClosed() || mark == Mark.Degree || mark is null)) Flush();
                    current.Parts.Add((n.Value, n.Negative, mark));
                    break;
                case MarkToken:
                    return null;
            }
        }
        Flush();
        return components;
    }

    private static (double Degrees, Axis? Axis)? ValueOf(Component c)
    {
        if (c.Parts.Count == 0) return null;
        if (c.Prefix is not null && c.Suffix is not null) return null;
        var letter = c.Prefix ?? c.Suffix;

        // Only the leading number may carry a sign, and not together with a letter.
        if (c.Parts.Skip(1).Any(p => p.Negative)) return null;
        var negativeSign = c.Parts[0].Negative;
        if (letter is not null && negativeSign) return null;

        // Marks must be unique and in degree, minute, second order; an unmarked number only stands alone.
        var marks = c.Parts.Select(p => p.Mark).ToList();
        if (!(marks.Count == 1 && marks[0] is null))
        {
            if (marks.Any(m => m is null)) return null;
            var ranks = marks.Select(m => (int)m!.Value).ToList();
            if (!ranks.SequenceEqual(Enumerable.Range(0, ranks.Count))) return null;
        }

        var numbers = c.Parts.Select(p => p.Value).ToList();
        var degrees = numbers[0];
        if (numbers.Count >= 2)
        {
            var minutes = numbers[1];
            if (!(minutes < 60) || degrees != Math.Round(degrees, MidpointRounding.AwayFromZero)) return null;
            degrees += minutes / 60;
            if (numbers.Count == 3)
            {
                var seconds = numbers[2];
                if (!(seconds < 60) || minutes != Math.Round(minutes, MidpointRounding.AwayFromZero)) return null;
                degrees += seconds / 3600;
            }
        }

        if (negativeSign || letter?.Negative == true) degrees = -degrees;
        return (degrees, letter?.Axis);
    }
}
