// windows/AstroForecast.Core/Sky/SkyCache.cs
//
// Purpose:
//   Caches "What's up" for a night and place.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Sky;

/// <summary>
/// Port of Sky/SkyCache.swift: each night's "What's up" for a place, computed once; keeps the most recent nights.
/// </summary>
/// <param name="capacity">The most nights kept.</param>
/// <param name="compute">Computes a night's sky on a miss.</param>
public sealed class SkyCache(int capacity = 32, Func<NightWindow, Coordinate, SkyTonight>? compute = null)
{
    /// <summary>The cache the app's views share.</summary>
    public static readonly SkyCache Shared = new();

    /// <summary>Guards <c>entries</c> and <c>order</c>.</summary>
    private readonly object _lock = new();
    /// <summary>The most nights kept.</summary>
    private readonly int _capacity = Math.Max(1, capacity);
    /// <summary>Computes a night's sky on a miss.</summary>
    private readonly Func<NightWindow, Coordinate, SkyTonight> _compute = compute ?? SkyTonight.Compute;
    /// <summary>The cached nights.</summary>
    private readonly Dictionary<(double, double, double, double), SkyTonight> _entries = new();
    /// <summary>Oldest first.</summary>
    private readonly Queue<(double, double, double, double)> _order = new();

    /// <summary>The night's sky, from the cache or computed and cached.</summary>
    /// <param name="window">The night.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>What's up that night.</returns>
    public SkyTonight Sky(NightWindow window, Coordinate coordinate)
    {
        var key = (window.Start, window.End, coordinate.Latitude, coordinate.Longitude);
        lock (_lock) if (_entries.TryGetValue(key, out var hit)) return hit;
        var sky = _compute(window, coordinate);
        lock (_lock)
        {
            if (_entries.TryAdd(key, sky))
            {
                _order.Enqueue(key);
                while (_order.Count > _capacity) _entries.Remove(_order.Dequeue());
            }
        }
        return sky;
    }
}
