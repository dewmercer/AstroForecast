using AstroForecast.ViewModels;
using Microsoft.Windows.ApplicationModel.Resources;

namespace AstroForecast.App.Services;

/// Translations from the generated Strings/<language>/Resources.resw (see scripts/xcstrings-to-resw.py), in the
/// Windows display language. A key without a resource falls back to its English source text.
internal sealed class ResourceStrings : IStrings
{
    private readonly ResourceLoader? _loader;
    private readonly ResourceMap? _map;
    private readonly ResourceContext? _context;
    private readonly Dictionary<string, string> _cache = [];

    /// `language` (from `--lang`) overrides the Windows display language.
    public ResourceStrings(string? language = null)
    {
        try
        {
            if (language is null)
            {
                _loader = new ResourceLoader();
            }
            else
            {
                var manager = new ResourceManager();
                _map = manager.MainResourceMap.GetSubtree("Resources");
                _context = manager.CreateResourceContext();
                _context.QualifierValues["Language"] = language;
            }
        }
        catch (Exception)
        {
            _loader = null;  // No resources.pri: English throughout.
            _map = null;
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
                value = _map is not null && _context is not null
                    ? _map.TryGetValue(StringKey.Name(key), _context)?.ValueAsString ?? ""
                    : _loader?.GetString(StringKey.Name(key)) ?? "";
            }
            catch (Exception)
            {
                value = "";
            }
            return _cache[key] = value.Length > 0 ? value : key;
        }
    }
}
