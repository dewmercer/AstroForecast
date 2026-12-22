// windows/AstroForecast.Core/Log/LogAccuracy.cs
//
// Purpose:
//   Compares the logged forecasts with what the user saw.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;

namespace AstroForecast.Core.Log;

// Port of Log/LogAccuracy.swift.

/// <summary>Which forecast score a logged session is compared with.</summary>
public enum AccuracyKind
{
    /// <summary>The planetary score.</summary>
    Planetary,
    /// <summary>The deep-sky score.</summary>
    DeepSky,
}

/// <summary>
/// How the forecast compared with what the observer saw, over the logged nights that have both: the planetary score
/// against the seeing they rated, the deep-sky score against the transparency.
/// </summary>
/// <param name="Kind">Which score is compared.</param>
/// <param name="Count">Nights compared.</param>
/// <param name="Exact">Nights the forecast matched exactly.</param>
/// <param name="WithinOne">Nights the forecast was at most one step off.</param>
/// <param name="Bias">
/// The mean of forecast minus seen, in rating steps: positive when the forecast promised more.
/// </param>
public sealed record LogAccuracy(AccuracyKind Kind, int Count, int Exact, int WithinOne, double Bias)
{
    /// <summary>The mean difference beyond which the forecast is said to run high or low, in rating steps.</summary>
    public const double BiasThreshold = 0.5;

    /// <summary>The forecast tends to promise more than was seen.</summary>
    public bool RunsHigh => Bias >= BiasThreshold;
    /// <summary>The forecast tends to promise less than was seen.</summary>
    public bool RunsLow => Bias <= -BiasThreshold;

    /// <summary>Planetary first, then deep sky; a kind with no comparable nights is left out.</summary>
    /// <param name="entries">The log entries.</param>
    /// <returns>Up to two summaries.</returns>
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

    /// <summary>The accuracy of one score over the logged sessions.</summary>
    /// <param name="kind">Which score.</param>
    /// <param name="differences">Each session's forecast rating minus the observed one.</param>
    /// <returns>The accuracy, or null when no session has both ratings.</returns>
    private static LogAccuracy? Of(AccuracyKind kind, List<int> differences) => differences.Count == 0 ? null
        : new LogAccuracy(kind, differences.Count, differences.Count(d => d == 0), differences.Count(d => Math.Abs(d) <= 1),
            differences.Average());
}
