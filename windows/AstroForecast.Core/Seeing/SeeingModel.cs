using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;

namespace AstroForecast.Core.Seeing;

// Ports of Seeing/{SeeingModel,TransparencyModel,DewModel}.swift. See docs/seeing-algorithm.md.

/// A term of the seeing penalty.
public enum SeeingTerm { JetStream, Shear, Gusts, Cooling }

/// Seeing for one hour: rating, expected disc in arcseconds, and the inputs that explain it.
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

/// Heuristic seeing model (v2 coefficients).
public static class SeeingModel
{
    public const int Version = 2;

    private static readonly PressureLevel[] ShearLevels =
        [PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500, PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200];

    private static readonly PressureLevel[] JetLevels = [PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200];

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

    /// Meteorological convention: direction is where the wind blows from.
    private static (double U, double V) Components(LevelData level)
    {
        var rad = level.WindDirection * Math.PI / 180;
        return (-level.WindSpeed * Math.Sin(rad), -level.WindSpeed * Math.Cos(rad));
    }

    private static (double, double) Arcseconds(Rating rating) => rating switch
    {
        Rating.Excellent => (0.5, 1.0),
        Rating.Good => (1.0, 1.5),
        Rating.Fair => (1.5, 2.5),
        Rating.Poor => (2.5, 4.0),
        _ => (4.0, 6.0),
    };

    /// Swift's `min(hi, max(lo, x))`, which passes NaN through like Swift does.
    internal static double Clamp(double x, double lo, double hi) => Math.Min(hi, Math.Max(lo, x));
}

/// v1 heuristic sky-transparency model: humidity, high cloud, aerosols and visibility.
public static class TransparencyModel
{
    private static readonly PressureLevel[] HumidityLevels = [PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500];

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

public static class DewModel
{
    /// Dew is likely when the air is near saturation and there is little wind.
    public static bool IsRisk(WeatherHour hour) => hour.Temperature - hour.DewPoint <= 2.5 && hour.WindSpeed10m < 3;
}
