using AstroForecast.Core.Models;

namespace AstroForecast.Core.Log;

// Port of Log/LogAccuracy.swift.

public enum AccuracyKind { Planetary, DeepSky }

/// How the forecast compared with what the observer saw, over the logged nights that have both: the planetary
/// score against the seeing they rated, the deep-sky score against the transparency.
public sealed record LogAccuracy(AccuracyKind Kind, int Count, int Exact, int WithinOne, double Bias)
{
    /// The mean difference beyond which the forecast is said to run high or low, in rating steps.
    public const double BiasThreshold = 0.5;

    public bool RunsHigh => Bias >= BiasThreshold;
    public bool RunsLow => Bias <= -BiasThreshold;

    /// Planetary first, then deep sky; a kind with no comparable nights is left out.
    public static IReadOnlyList<LogAccuracy> Compute(IEnumerable<LogEntry> entries)
    {
        var list = entries.ToList();
        return new[]
        {
            Of(AccuracyKind.Planetary, list.Where(e => e.ForecastPlanetary is not null && e.Seeing is not null)
                .Select(e => (int)e.ForecastPlanetary!.Value - (int)e.Seeing!.Value).ToList()),
            Of(AccuracyKind.DeepSky, list.Where(e => e.ForecastDeepSky is not null && e.Transparency is not null)
                .Select(e => (int)e.ForecastDeepSky!.Value - (int)e.Transparency!.Value).ToList()),
        }.OfType<LogAccuracy>().ToList();
    }

    private static LogAccuracy? Of(AccuracyKind kind, List<int> differences) => differences.Count == 0 ? null
        : new LogAccuracy(kind, differences.Count, differences.Count(d => d == 0), differences.Count(d => Math.Abs(d) <= 1),
            differences.Average());
}
