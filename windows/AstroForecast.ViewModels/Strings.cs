// windows/AstroForecast.ViewModels/Strings.cs
//
// Purpose:
//   String lookup by catalog key, and Apple-style format specifiers.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace AstroForecast.ViewModels;

/// <summary>
/// Looks up user-facing text by its String Catalog key: the Apple key (e.g. "Cloud %lld%%") for strings the apps share,
/// or a Windows-only key from windows/Strings/Windows.xcstrings. Values keep Apple's format specifiers.
/// </summary>
public interface IStrings
{
    /// <summary>The text for a catalog key.</summary>
    /// <param name="key">The catalog key.</param>
    /// <returns>The text.</returns>
    string this[string key] { get; }
}

/// <summary>The catalogs' source language: every key is its own English text.</summary>
public sealed class SourceStrings : IStrings
{
    /// <summary>The key itself, which is its English text.</summary>
    /// <param name="key">The catalog key.</param>
    /// <returns>The text.</returns>
    public string this[string key] => key;
}

/// <summary>A table of translations with the source text as the fallback for a missing key.</summary>
/// <param name="table">Translated text by catalog key.</param>
public sealed class CatalogStrings(IReadOnlyDictionary<string, string> table) : IStrings
{
    /// <summary>The translation, or the key (its English text) when there is none.</summary>
    /// <param name="key">The catalog key.</param>
    /// <returns>The text.</returns>
    public string this[string key] => table.TryGetValue(key, out var value) && value.Length > 0 ? value : key;
}

/// <summary>
/// Fills Apple format specifiers (<c>%@</c>, <c>%lld</c>/<c>%ld</c>/<c>%d</c>, positional <c>%1$@</c>, <c>%%</c>) and
/// the <c>{0}</c> placeholders the generated .resw files use.
/// </summary>
public static partial class AppleFormat
{
    /// <summary>Matches an Apple format specifier or a {n} placeholder.</summary>
    /// <returns>The compiled pattern.</returns>
    [GeneratedRegex(@"%(?:(\d+)\$)?(@|lld|ld|llu|lu|d|i|u|%)|\{(\d+)\}")]
    private static partial Regex Specifier();

    /// <summary>Fills a format in the current culture.</summary>
    /// <param name="format">The format, with Apple specifiers or {n} placeholders.</param>
    /// <param name="args">The values, in order.</param>
    /// <returns>The filled text; a specifier without a value becomes empty.</returns>
    public static string Apply(string format, params object[] args) => Apply(CultureInfo.CurrentCulture, format, args);

    /// <summary>Fills a format in a culture.</summary>
    /// <param name="culture">The culture numbers are written in.</param>
    /// <param name="format">The format, with Apple specifiers or {n} placeholders.</param>
    /// <param name="args">The values, in order.</param>
    /// <returns>The filled text; a specifier without a value becomes empty.</returns>
    public static string Apply(IFormatProvider culture, string format, params object[] args)
    {
        var next = 0;
        return Specifier().Replace(format, match =>
        {
            if (match.Groups[2].Value == "%") return "%";
            var index = match.Groups[3].Success ? int.Parse(match.Groups[3].Value, CultureInfo.InvariantCulture)
                : match.Groups[1].Success ? int.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture) - 1 : next++;
            return index >= 0 && index < args.Length ? Convert.ToString(args[index], culture) ?? "" : "";
        });
    }
}

/// <summary>Text lookup plus formatting in one place: <c>T("Cloud %lld%%", 80)</c>.</summary>
/// <param name="strings">The text lookup.</param>
/// <param name="culture">The culture numbers are written in.</param>
public sealed class Text(IStrings strings, CultureInfo culture)
{
    /// <summary>The culture numbers are written in.</summary>
    public CultureInfo Culture { get; } = culture;

    /// <summary>The unformatted text for a catalog key.</summary>
    /// <param name="key">The catalog key.</param>
    /// <returns>The text.</returns>
    public string this[string key] => strings[key];

    /// <summary>The text for a catalog key, with its specifiers filled.</summary>
    /// <param name="key">The catalog key.</param>
    /// <param name="args">The values, in order.</param>
    /// <returns>The filled text.</returns>
    public string T(string key, params object[] args) => AppleFormat.Apply(Culture, strings[key], args);
}

/// <summary>
/// The .resw resource name for a catalog key: keys hold spaces, dots and symbols that resource names can't, so each is
/// named by a hash. scripts/xcstrings-to-resw.py computes the same names.
/// </summary>
public static class StringKey
{
    /// <summary>The resource name for a catalog key.</summary>
    /// <param name="key">The catalog key.</param>
    /// <returns>"S_" and the first 16 hex digits of the key's SHA-256, lower case.</returns>
    public static string Name(string key) =>
        "S_" + Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(key)))[..16].ToLowerInvariant();
}
