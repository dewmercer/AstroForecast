// windows/AstroForecast.Core/Seeing/SeeingModel.cs
//
// Purpose:
//   Estimates seeing, transparency and dew risk from the forecast's hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;

namespace AstroForecast.Core.Seeing;

// Ports of Seeing/{SeeingModel,TransparencyModel,DewModel}.swift. See docs/seeing-algorithm.md.

/// <summary>A term of the seeing penalty.</summary>
public enum SeeingTerm
{
    /// <summary>The jet-stream speed.</summary>
    JetStream,
    /// <summary>Wind shear between altitude layers.</summary>
    Shear,
    /// <summary>Surface gusts.</summary>
    Gusts,
    /// <summary>How fast the air cools.</summary>
    Cooling,
}

/// <summary>Seeing for one hour: rating, expected disc in arcseconds, and the inputs that explain it.</summary>
/// <param name="Rating">The seeing rating.</param>
/// <param name="ArcsecondsMin">The expected star disc's lower bound, arcseconds.</param>
/// <param name="ArcsecondsMax">Its upper bound, arcseconds.</param>
/// <param name="JetStreamSpeed">Strongest wind over 300/250/200 hPa, m/s.</param>
/// <param name="MaxShear">Largest lapse-weighted vector shear between adjacent levels, m/s per km.</param>
/// <param name="LargestPenalty">The term with the largest penalty; null when no term costs anything.</param>
/// <param name="WindGusts">10 m wind gusts, m/s.</param>
public readonly record struct SeeingEstimate(
    Rating Rating,
    double ArcsecondsMin,
    double ArcsecondsMax,
    /// Strongest wind over 300/250/200 hPa, m/s.
    double? JetStreamSpeed,
    /// Largest lapse-weighted vector shear between adjacent levels, m/s per km.
    double? MaxShear,
    /// The term with the largest penalty; null when no term costs anything.
    SeeingTerm? LargestPenalty = null,
    /// 10 m wind gusts, m/s.
    double? WindGusts = null);

/// <summary>Heuristic seeing model (v2 coefficients).</summary>
public static class SeeingModel
{
    /// <summary>
    /// The coefficient set's version (see docs/seeing-algorithm.md); bump it when the coefficients change.
    /// </summary>
    public const int Version = 2;

    /// <summary>The levels, bottom to top, whose adjacent pairs are checked for shear.</summary>
    private static readonly PressureLevel[] ShearLevels =
        [PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500, PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200];

    /// <summary>The jet-stream levels: the strongest wind among them is the jet speed.</summary>
    private static readonly PressureLevel[] JetLevels = [PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200];

    /// <summary>
    /// Estimates an hour's seeing: 5 minus the jet, shear, gust and cooling penalties. Without upper-air data the
    /// rating is capped at Fair.
    /// </summary>
    /// <param name="hour">The hour's weather.</param>
    /// <param name="previous">The hour before, for the cooling term; null for the first hour.</param>
    /// <returns>The estimate.</returns>
    public static SeeingEstimate Estimate(WeatherHour hour, WeatherHour? previous)
    {
        var hasUpperAir = hour.Levels.Keys.Any(level => (int)level < (int)PressureLevel.HPa850);
        double? jet = null, maxShear = null;
        // In tie-break order: on equal penalties the first term is named.
        var terms = new List<(SeeingTerm Term, double Penalty)>();
        if (hasUpperAir)
        {
            var jets = JetLevels.Where(hour.Levels.ContainsKey).Select(level => hour.Levels[level].WindSpeed).ToList();
            jet = jets.Count == 0 ? null : jets.Max();
            maxShear = MaxShearOf(hour);
            if (jet is { } j) terms.Add((SeeingTerm.JetStream, Clamp((j - 25) / 15, 0, 2.5)));
            if (maxShear is { } s) terms.Add((SeeingTerm.Shear, Clamp((s - 8.5) / 4, 0, 1.5)));
        }
        terms.Add((SeeingTerm.Gusts, Clamp((hour.WindGusts10m - 5) / 5, 0, 1.0)));
        if (previous is not null && previous.Temperature - hour.Temperature > 2) terms.Add((SeeingTerm.Cooling, 0.5));

        var penalty = terms.Aggregate(0.0, (sum, term) => sum + term.Penalty);
        (SeeingTerm Term, double Penalty)? largest = null;
        foreach (var term in terms)
            if (term.Penalty > (largest?.Penalty ?? 0)) largest = term;

        var rating = RatingMath.Clamping(5 - penalty);
        if (!hasUpperAir && rating > Rating.Fair) rating = Rating.Fair;
        var (min, max) = Arcseconds(rating);
        return new SeeingEstimate(rating, min, max, jet, maxShear, largest?.Term, hour.WindGusts10m);
    }

    /// <summary>The largest lapse-weighted vector wind shear between adjacent levels.</summary>
    /// <param name="hour">The hour.</param>
    /// <returns>The shear, m/s per km, or null with fewer than two levels.</returns>
    private static double? MaxShearOf(WeatherHour hour)
    {
        var present = ShearLevels.Where(hour.Levels.ContainsKey).Select(level => hour.Levels[level]).ToList();
        double? best = null;
        for (var i = 1; i < present.Count; i++)
        {
            var (lower, upper) = (present[i - 1], present[i]);
            var dz = (upper.GeopotentialHeight - lower.GeopotentialHeight) / 1000;
            if (!(dz > 0)) continue;
            var (u1, v1) = Components(lower);
            var (u2, v2) = Components(upper);
            var shear = Math.Sqrt((u2 - u1) * (u2 - u1) + (v2 - v1) * (v2 - v1)) / dz;
            var lapse = -(upper.Temperature - lower.Temperature) / dz;
            var weighted = shear * (lapse < 4 ? 1.25 : 1.0);
            best = Math.Max(best ?? weighted, weighted);
        }
        return best;
    }

    /// <summary>Meteorological convention: direction is where the wind blows from.</summary>
    /// <param name="level">The level's wind speed and direction.</param>
    /// <returns>The eastward (u) and northward (v) wind components, m/s.</returns>
    private static (double U, double V) Components(LevelData level)
    {
        var rad = level.WindDirection * Math.PI / 180;
        return (-level.WindSpeed * Math.Sin(rad), -level.WindSpeed * Math.Cos(rad));
    }

    /// <summary>The typical seeing disc for a rating.</summary>
    /// <param name="rating">The seeing rating.</param>
    /// <returns>The arcsecond range shown for it.</returns>
    private static (double, double) Arcseconds(Rating rating) => rating switch
    {
        Rating.Excellent => (0.5, 1.0),
        Rating.Good => (1.0, 1.5),
        Rating.Fair => (1.5, 2.5),
        Rating.Poor => (2.5, 4.0),
        _ => (4.0, 6.0),
    };

    /// <summary>Swift's <c>min(hi, max(lo, x))</c>, which passes NaN through like Swift does.</summary>
    /// <param name="x">The value.</param>
    /// <param name="lo">The lowest result.</param>
    /// <param name="hi">The highest result.</param>
    /// <returns><c>x</c> clamped to <c>lo...hi</c>.</returns>
    internal static double Clamp(double x, double lo, double hi) => Math.Min(hi, Math.Max(lo, x));
}

/// <summary>v1 heuristic sky-transparency model: humidity, high cloud, aerosols and visibility.</summary>
public static class TransparencyModel
{
    /// <summary>The pressure levels whose relative humidity is averaged (about 1.5, 3 and 5.5 km up).</summary>
    private static readonly PressureLevel[] HumidityLevels = [PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500];

    /// <summary>Rates the hour's transparency by starting at 5 and subtracting penalties.</summary>
    /// <param name="hour">The hour's weather: humidity aloft, high cloud (%) and visibility (m).</param>
    /// <param name="aerosolOpticalDepth">Aerosol optical depth at 550 nm, or null when not available.</param>
    /// <returns>The transparency rating.</returns>
    public static Rating Rating(WeatherHour hour, double? aerosolOpticalDepth)
    {
        var penalty = 0.0;
        var humidities = HumidityLevels.Where(hour.Levels.ContainsKey).Select(level => hour.Levels[level].RelativeHumidity).ToList();
        if (humidities.Count > 0)
        {
            var meanRh = humidities.Aggregate(0.0, (a, b) => a + b) / humidities.Count;
            penalty += SeeingModel.Clamp((meanRh - 40) / 25, 0, 2);
        }
        penalty += SeeingModel.Clamp(hour.CloudCoverHigh / 40, 0, 1.5);
        if (aerosolOpticalDepth is { } aod) penalty += SeeingModel.Clamp((aod - 0.1) / 0.15, 0, 1.5);
        if ((hour.Visibility ?? double.PositiveInfinity) < 10_000) penalty += 0.5;
        return RatingMath.Clamping(5 - penalty);
    }
}

/// <summary>Decides whether dew is likely to form on optics in a given hour.</summary>
public static class DewModel
{
    /// <summary>Dew is likely when the air is near saturation and there is little wind.</summary>
    /// <param name="hour">The hour's weather (temperature and dew point in °C, wind at 10 m in m/s).</param>
    /// <returns>True when the temperature is within 2.5 °C of the dew point and the wind is under 3 m/s.</returns>
    public static bool IsRisk(WeatherHour hour) => hour.Temperature - hour.DewPoint <= 2.5 && hour.WindSpeed10m < 3;
}
