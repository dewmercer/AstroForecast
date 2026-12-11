using AstroForecast.ViewModels;
using Microsoft.Windows.ApplicationModel.Resources;

namespace AstroForecast.App.Services;

/// Translations from the generated Strings/<language>/Resources.resw (see scripts/xcstrings-to-resw.py), in the
/// Windows display language. A key without a resource falls back to its English source text.
internal sealed class ResourceStrings : IStrings
{
    private readonly ResourceLoader? _loader;
    private readonly Dictionary<string, string> _cache = [];

    public ResourceStrings()
    {
        try
        {
            _loader = new ResourceLoader();
        }
        catch (Exception)
        {
            _loader = null;  // No resources.pri: English throughout.
        }
    }

    public string this[string key]
    {
        get
        {
            if (_cache.TryGetValue(key, out var cached)) return cached;
            string value;
            try
            {
                value = _loader?.GetString(StringKey.Name(key)) ?? "";
            }
            catch (Exception)
            {
                value = "";
            }
            return _cache[key] = value.Length > 0 ? value : key;
        }
    }
}
