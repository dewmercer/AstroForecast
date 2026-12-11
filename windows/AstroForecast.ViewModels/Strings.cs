using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace AstroForecast.ViewModels;

/// Looks up user-facing text by its String Catalog key: the Apple key (e.g. "Cloud %lld%%") for strings the apps
/// share, or a Windows-only key from windows/Strings/Windows.xcstrings. Values keep Apple's format specifiers.
public interface IStrings
{
    string this[string key] { get; }
}

/// The catalogs' source language: every key is its own English text.
public sealed class SourceStrings : IStrings
{
    public string this[string key] => key;
}

/// A table of translations with the source text as the fallback for a missing key.
public sealed class CatalogStrings(IReadOnlyDictionary<string, string> table) : IStrings
{
    public string this[string key] => table.TryGetValue(key, out var value) && value.Length > 0 ? value : key;
}

/// Fills Apple format specifiers (`%@`, `%lld`/`%ld`/`%d`, positional `%1$@`, `%%`) and the `{0}` placeholders the
/// generated .resw files use.
public static partial class AppleFormat
{
    [GeneratedRegex(@"%(?:(\d+)\$)?(@|lld|ld|llu|lu|d|i|u|%)|\{(\d+)\}")]
    private static partial Regex Specifier();

    public static string Apply(string format, params object[] args) => Apply(CultureInfo.CurrentCulture, format, args);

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

/// Text lookup plus formatting in one place: `T("Cloud %lld%%", 80)`.
public sealed class Text(IStrings strings, CultureInfo culture)
{
    public CultureInfo Culture { get; } = culture;

    public string this[string key] => strings[key];

    public string T(string key, params object[] args) => AppleFormat.Apply(Culture, strings[key], args);
}

/// The .resw resource name for a catalog key: keys hold spaces, dots and symbols that resource names can't, so each is
/// named by a hash. scripts/xcstrings-to-resw.py computes the same names.
public static class StringKey
{
    public static string Name(string key) =>
        "S_" + Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(key)))[..16].ToLowerInvariant();
}
