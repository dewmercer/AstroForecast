using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Sky;

/// Port of Sky/SkyCache.swift: each night's "What's up" for a place, computed once; keeps the most recent nights.
public sealed class SkyCache(int capacity = 32, Func<NightWindow, Coordinate, SkyTonight>? compute = null)
{
    public static readonly SkyCache Shared = new();

    private readonly object _lock = new();
    private readonly int _capacity = Math.Max(1, capacity);
    private readonly Func<NightWindow, Coordinate, SkyTonight> _compute = compute ?? SkyTonight.Compute;
    private readonly Dictionary<(double, double, double, double), SkyTonight> _entries = new();
    private readonly Queue<(double, double, double, double)> _order = new();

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
