// windows/AstroForecast.App/Services/ResourceStrings.cs
//
// Purpose:
//   Looks up translated strings in the app's resources by their String Catalog key.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.ViewModels;
using Microsoft.Windows.ApplicationModel.Resources;

namespace AstroForecast.App.Services;

/// <summary>
/// Translations from the generated Strings/&lt;language&gt;/Resources.resw (see scripts/xcstrings-to-resw.py), in the
/// Windows display language. A key without a resource falls back to its English source text.
/// </summary>
internal sealed class ResourceStrings : IStrings
{
    /// <summary>Reads strings in the Windows display language.</summary>
    private readonly ResourceLoader? _loader;
    /// <summary>The strings, for a <c>--lang</c> override.</summary>
    private readonly ResourceMap? _map;
    /// <summary>The context carrying the <c>--lang</c> language.</summary>
    private readonly ResourceContext? _context;
    /// <summary>Strings already looked up, by key.</summary>
    private readonly Dictionary<string, string> _cache = [];

    /// <summary><c>language</c> (from <c>--lang</c>) overrides the Windows display language.</summary>
    /// <param name="language">The language code, or null for the Windows display language.</param>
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

    /// <summary>A string by its catalog key; the key itself (the English) when it is missing.</summary>
    /// <param name="key">The catalog key.</param>
    /// <returns>The translation.</returns>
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
