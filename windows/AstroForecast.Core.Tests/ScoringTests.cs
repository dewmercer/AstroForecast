using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;
using L = AstroForecast.Core.Seeing.LimitingFactor;

namespace AstroForecast.Core.Tests;

/// Ports of the Swift `WeatherHour.fixture` helper and its `var` edits.
internal static class Hours
{
    private static readonly Dictionary<PressureLevel, double> Heights = new()
    {
        [PressureLevel.HPa1000] = 110, [PressureLevel.HPa925] = 760, [PressureLevel.HPa850] = 1460,
        [PressureLevel.HPa700] = 3010, [PressureLevel.HPa500] = 5570, [PressureLevel.HPa300] = 9160,
        [PressureLevel.HPa250] = 10360, [PressureLevel.HPa200] = 11790,
    };

    /// Levels 1000...500 hPa use `shearProfile` wind speed; 300/250/200 hPa use `jet`. All winds share one direction.
    public static WeatherHour Fixture(double jet, double shearProfile = 5, double gusts = 2,
        IEnumerable<PressureLevel>? levels = null, double temperature = 15)
    {
        var included = (levels ?? PressureLevels.All).ToHashSet();
        var data = new Dictionary<PressureLevel, LevelData>();
        foreach (var (level, height) in Heights)
        {
            if (!included.Contains(level)) continue;
            var upper = (int)level <= 300;
            data[level] = new LevelData(upper ? jet : shearProfile, 270, 15 - 6.5 * height / 1000, 50, height);
        }
        return new WeatherHour(0, temperature, 5, 50, 2, gusts, null, 0, 0, 0, 0, data);
    }

    public static WeatherHour Plain(double time, double temperature = 5, double dewPoint = 0, double wind = 1,
        double gusts = 2, double? visibility = null, double cloud = 0) =>
        new(time, temperature, dewPoint, 50, wind, gusts, visibility, cloud, 0, 0, 0,
            new Dictionary<PressureLevel, LevelData>());

    public static WeatherHour WithLevel(this WeatherHour hour, PressureLevel level, Func<LevelData, LevelData> change)
    {
        var levels = hour.Levels.ToDictionary(p => p.Key, p => p.Value);
        if (levels.TryGetValue(level, out var data)) levels[level] = change(data);
        return hour with { Levels = levels };
    }

    public static WeatherHour WithHumidity(this WeatherHour hour, double rh) =>
        new[] { PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500 }
            .Aggregate(hour, (h, level) => h.WithLevel(level, d => d with { RelativeHumidity = rh }));
}

// Ported from SeeingModelTests.swift, TransparencyTests.swift and DewTests.swift.
public class SeeingModelTests
{
    private static Rating Rating(WeatherHour h) => SeeingModel.Estimate(h, null).Rating;

    [Fact] public void CalmStableIsExcellent() => Assert.Equal(Models.Rating.Excellent, Rating(Hours.Fixture(10, gusts: 2)));

    [Fact]
    public void JetOnset25PutsExcellentGoodBoundaryAt32_5()
    {
        Assert.Equal(Models.Rating.Excellent, Rating(Hours.Fixture(32)));
        Assert.Equal(Models.Rating.Good, Rating(Hours.Fixture(33)));
    }

    [Fact] public void StrongJetIsPoorOrWorse() => Assert.True(Rating(Hours.Fixture(55)) <= Models.Rating.Poor);

    [Fact]
    public void JetShearAndGustsAreMonotonic()
    {
        void Monotonic(IEnumerable<WeatherHour> hours)
        {
            var last = Models.Rating.Excellent;
            foreach (var h in hours)
            {
                var r = Rating(h);
                Assert.True(r <= last);
                last = r;
            }
        }
        Monotonic(Enumerable.Range(0, 13).Select(i => Hours.Fixture(10 + 5 * i)));
        Monotonic(Enumerable.Range(0, 13).Select(i => Hours.Fixture(5 + 5 * i, shearProfile: 5)));
        Monotonic(Enumerable.Range(0, 21).Select(g => Hours.Fixture(10, gusts: g)));
    }

    [Fact]
    public void MissingUpperLevelsCapsAtFair()
    {
        var e = SeeingModel.Estimate(Hours.Fixture(10, levels: [PressureLevel.HPa1000, PressureLevel.HPa925, PressureLevel.HPa850]), null);
        Assert.True(e.Rating <= Models.Rating.Fair);
        Assert.Null(e.JetStreamSpeed);
    }

    [Fact]
    public void ArcsecondsMatchRating()
    {
        var e = SeeingModel.Estimate(Hours.Fixture(10, gusts: 10), null);
        Assert.Equal(Models.Rating.Good, e.Rating);
        Assert.Equal((1.0, 1.5), (e.ArcsecondsMin, e.ArcsecondsMax));
    }

    [Fact]
    public void CoolingAddsPenalty()
    {
        var now = Hours.Fixture(10, gusts: 7.5, temperature: 10);
        var prev = Hours.Fixture(10, gusts: 7.5, temperature: 13);
        Assert.Equal(Models.Rating.Excellent, SeeingModel.Estimate(now, null).Rating);
        Assert.Equal(Models.Rating.Good, SeeingModel.Estimate(now, prev).Rating);
    }

    [Fact]
    public void StableLayerAmplifiesShear()
    {
        var h = Hours.Fixture(10);
        var t850 = h.Levels[PressureLevel.HPa850].Temperature;
        h = h.WithLevel(PressureLevel.HPa850, d => d with { WindSpeed = 5 })
            .WithLevel(PressureLevel.HPa700, d => d with { WindSpeed = 5 + 3 * 1.55, Temperature = t850 });
        Assert.True(Math.Abs(SeeingModel.Estimate(h, null).MaxShear!.Value - 3.75) < 0.01);
    }

    [Fact]
    public void OpposingWindsShearMoreThanAlignedWinds()
    {
        var aligned = Hours.Fixture(20, shearProfile: 20);
        var opposed = aligned.WithLevel(PressureLevel.HPa500, d => d with { WindDirection = 90 });
        var a = SeeingModel.Estimate(aligned, null);
        var o = SeeingModel.Estimate(opposed, null);
        Assert.True(a.MaxShear < 1e-9);
        Assert.True(o.MaxShear > 8.5);
        Assert.True(o.Rating < a.Rating);
    }

    [Fact]
    public void LargestPenaltyNamesTheTerm()
    {
        Assert.Equal(SeeingTerm.Gusts, SeeingModel.Estimate(Hours.Fixture(36, gusts: 12), null).LargestPenalty);
        Assert.Equal(12, SeeingModel.Estimate(Hours.Fixture(36, gusts: 12), null).WindGusts);
        Assert.Equal(SeeingTerm.JetStream, SeeingModel.Estimate(Hours.Fixture(60), null).LargestPenalty);
        var opposed = Hours.Fixture(20, shearProfile: 20).WithLevel(PressureLevel.HPa500, d => d with { WindDirection = 90 });
        Assert.Equal(SeeingTerm.Shear, SeeingModel.Estimate(opposed, null).LargestPenalty);
        Assert.Equal(SeeingTerm.Cooling,
            SeeingModel.Estimate(Hours.Fixture(10, temperature: 10), Hours.Fixture(10, temperature: 13)).LargestPenalty);
        Assert.Null(SeeingModel.Estimate(Hours.Fixture(10), null).LargestPenalty);
    }
}

public class TransparencyAndDewTests
{
    private static WeatherHour Hour(double rh, double highCloud = 0, double? visibility = null) =>
        Hours.Fixture(10).WithHumidity(rh) with { CloudCoverHigh = highCloud, Visibility = visibility };

    [Fact] public void DryClearIsExcellent() => Assert.Equal(Rating.Excellent, TransparencyModel.Rating(Hour(20), 0.05));
    [Fact] public void HumidHazyIsPoor() => Assert.True(TransparencyModel.Rating(Hour(85), 0.4) <= Rating.Poor);
    [Fact] public void MissingAodIgnored() => Assert.Equal(Rating.Excellent, TransparencyModel.Rating(Hour(20), null));

    [Fact]
    public void NoPressureLevelsMeansNoHumidityPenalty() =>
        Assert.Equal(Rating.Excellent, TransparencyModel.Rating(Hour(90) with { Levels = new Dictionary<PressureLevel, LevelData>() }, null));

    private static WeatherHour DewHour(double wind) => Hours.Fixture(10, temperature: 10) with { DewPoint = 8.5, WindSpeed10m = wind };

    [Fact] public void DewRiskWhenSpreadSmallAndCalm() => Assert.True(DewModel.IsRisk(DewHour(1)));
    [Fact] public void NoDewRiskWhenWindy() => Assert.False(DewModel.IsRisk(DewHour(5)));
}

// Ported from BestWindowTests.swift.
public class BestWindowTests
{
    private const double T0 = 1_800_000_000;

    private static List<(double Time, Rating Rating)> Of(params int[] values) =>
        values.Select((v, i) => (T0 + i * 3600.0, (Rating)v)).ToList();

    private static int[] Span(Interval i) => [(int)((i.Start - T0) / 3600), (int)((i.End - T0) / 3600)];

    [Fact]
    public void PrefersTwoHourRunOverSinglePeak()
    {
        var r = BestWindow.Find(Of(3, 5, 3, 4, 4, 4, 2))!.Value;
        Assert.Equal(Rating.Good, r.Rating);
        Assert.Equal([3, 6], Span(r.Interval));
    }

    [Fact] public void LongestRunWins() => Assert.Equal([3, 6], Span(BestWindow.Find(Of(4, 4, 2, 4, 4, 4))!.Value.Interval));
    [Fact] public void EarliestOnTie() => Assert.Equal([0, 2], Span(BestWindow.Find(Of(4, 4, 2, 4, 4))!.Value.Interval));

    [Fact]
    public void SingleHourFallback()
    {
        var r = BestWindow.Find(Of(2, 4, 2))!.Value;
        Assert.Equal(Rating.Good, r.Rating);
        Assert.Equal([1, 2], Span(r.Interval));
    }

    [Fact]
    public void GapsBreakRuns() =>
        Assert.Equal([0, 1], Span(BestWindow.Find([(T0, Rating.Good), (T0 + 7200, Rating.Good)])!.Value.Interval));

    [Fact] public void EmptyIsNull() => Assert.Null(BestWindow.Find([]));
}

// Ported from ScoringTests.swift.
public class ScoringTests
{
    private static SeeingEstimate Seeing(Rating rating, double? jet = null, SeeingTerm? largest = null, double? gusts = null) =>
        new(rating, 1, 2, jet, null, largest, gusts);

    private static readonly (Rating, L) Night = Scoring.Darkness(-30, -10, 0.5);

    [Fact]
    public void HeavyCloudCapsBoth()
    {
        Assert.Equal(new Score(Rating.Bad, L.Cloud(90)), Scoring.Planetary(90, -30, Seeing(Rating.Excellent), Rating.Excellent));
        Assert.Equal(new Score(Rating.Bad, L.Cloud(90)), Scoring.DeepSky(90, Rating.Excellent, Night));
    }

    [Fact]
    public void BortleCapsDeepSky()
    {
        Assert.Equal(
            new[] { Rating.Excellent, Rating.Excellent, Rating.Excellent, Rating.Good, Rating.Fair, Rating.Fair, Rating.Poor, Rating.Poor, Rating.Poor },
            Enumerable.Range(1, 9).Select(b => Scoring.LightPollutionCap(b)).ToArray());
        Assert.Equal(Rating.Excellent, Scoring.LightPollutionCap(null));
        Assert.Equal(new Score(Rating.Poor, L.LightPollution(7)), Scoring.DeepSky(0, Rating.Excellent, Night, bortle: 7));
        Assert.Equal(Rating.Excellent, Scoring.DeepSky(0, Rating.Excellent, Night).Rating);
    }

    [Fact]
    public void MoonIsNamedBeforeLightPollution() =>
        Assert.Equal(new Score(Rating.Fair, L.Moon(50)), Scoring.DeepSky(0, Rating.Excellent, Scoring.Darkness(-30, 20, 0.5), bortle: 5));

    [Fact]
    public void BrightMoonLimitsDeepSky() =>
        Assert.Equal(new Score(Rating.Poor, L.Moon(78)), Scoring.DeepSky(0, Rating.Excellent, Scoring.Darkness(-30, 20, 0.78)));

    [Fact]
    public void IgnoredMoonLeavesTwilightOnly()
    {
        Assert.Equal((Rating.Excellent, L.None), Scoring.Darkness(-30, 20, 0.78, ignoreMoon: true));
        Assert.Equal((Rating.Fair, L.Twilight), Scoring.Darkness(-15, 20, 1, ignoreMoon: true));
    }

    [Fact]
    public void MoonBelowHorizonIgnored() =>
        Assert.Equal(new Score(Rating.Excellent, L.None), Scoring.DeepSky(0, Rating.Excellent, Scoring.Darkness(-30, -5, 1)));

    [Fact]
    public void PlanetaryLimitedByJet() =>
        Assert.Equal(new Score(Rating.Poor, L.JetStream(50)),
            Scoring.Planetary(0, -30, Seeing(Rating.Poor, 50, SeeingTerm.JetStream), Rating.Excellent));

    [Fact]
    public void PlanetaryNamesLargestSeeingPenalty()
    {
        L Factor(SeeingTerm? largest) =>
            Scoring.Planetary(0, -30, Seeing(Rating.Fair, 36, largest, 12), Rating.Excellent).LimitingFactor;
        Assert.Equal(L.JetStream(36), Factor(SeeingTerm.JetStream));
        Assert.Equal(L.Seeing, Factor(SeeingTerm.Shear));
        Assert.Equal(L.Gusts(12), Factor(SeeingTerm.Gusts));
        Assert.Equal(L.Cooling, Factor(SeeingTerm.Cooling));
        Assert.Equal(L.Seeing, Factor(null));
    }

    [Fact]
    public void GustyNightWithModerateJetNamesGusts() =>
        Assert.Equal(new Score(Rating.Fair, L.Gusts(12)),
            Scoring.Planetary(0, -30, SeeingModel.Estimate(Hours.Fixture(36, gusts: 12), null), Rating.Excellent));

    [Fact]
    public void PlanetarySeeingAndTransparency()
    {
        Assert.Equal(new Score(Rating.Fair, L.Seeing), Scoring.Planetary(0, -30, Seeing(Rating.Fair, 20), Rating.Excellent));
        Assert.Equal(new Score(Rating.Good, L.Transparency), Scoring.Planetary(0, -30, Seeing(Rating.Excellent), Rating.Fair));
        Assert.Equal(L.Cloud(60), Scoring.Planetary(60, -30, Seeing(Rating.Poor), Rating.Fair).LimitingFactor);
        Assert.Equal(new Score(Rating.Excellent, L.None), Scoring.Planetary(0, -30, Seeing(Rating.Excellent), Rating.Excellent));
    }

    [Fact]
    public void TwilightLimitsDeepSky() =>
        Assert.Equal(new Score(Rating.Poor, L.Twilight), Scoring.DeepSky(0, Rating.Excellent, Scoring.Darkness(-10, -5, 0)));

    [Fact]
    public void PlanetaryCappedInCivilTwilight()
    {
        Score P(double sun, double cloud = 0) => Scoring.Planetary(cloud, sun, Seeing(Rating.Excellent), Rating.Excellent);
        Assert.Equal(new Score(Rating.Bad, L.Twilight), P(-3));
        Assert.Equal(new Score(Rating.Bad, L.Twilight), P(2));
        Assert.Equal(new Score(Rating.Poor, L.Twilight), P(-3.1));
        Assert.Equal(new Score(Rating.Poor, L.Twilight), P(-6));
        Assert.Equal(new Score(Rating.Excellent, L.None), P(-6.1));
        Assert.Equal(new Score(Rating.Poor, L.Cloud(60)), P(-4, 60));
    }

    [Fact]
    public void CloudCapThresholds()
    {
        Assert.Equal(Rating.Excellent, Scoring.CloudCap(24.9));
        Assert.Equal(Rating.Fair, Scoring.CloudCap(25));
        Assert.Equal(Rating.Poor, Scoring.CloudCap(50));
        Assert.Equal(Rating.Bad, Scoring.CloudCap(80));
    }

    private static (Score Planetary, Score DeepSky) Scores(double aod, double cloud = 0, (Rating, L)? darkness = null)
    {
        var transparency = TransparencyModel.Rating(Hours.Fixture(10).WithHumidity(20), aod);
        return (Scoring.Planetary(cloud, -30, Seeing(Rating.Excellent), transparency, aod),
            Scoring.DeepSky(cloud, transparency, darkness ?? Night, aod));
    }

    [Fact]
    public void SmokeAndHazeCaps()
    {
        Assert.Equal(new Score(Rating.Good, L.Transparency), Scores(0.3).DeepSky);
        Assert.Equal(new Score(Rating.Excellent, L.None), Scores(0.3).Planetary);
        Assert.Equal(new Score(Rating.Poor, L.Haze(0.6)), Scores(0.6).DeepSky);
        Assert.Equal(new Score(Rating.Excellent, L.None), Scores(0.6).Planetary);
        Assert.Equal(new Score(Rating.Bad, L.Haze(1.5)), Scores(1.5).DeepSky);
        Assert.Equal(new Score(Rating.Poor, L.Haze(1.5)), Scores(1.5).Planetary);
        Assert.Equal(new Score(Rating.Poor, L.Cloud(60)), Scores(0.6, 60).DeepSky);
        Assert.Equal(new Score(Rating.Bad, L.Cloud(90)), Scores(1.5, 90).DeepSky);
        Assert.Equal(new Score(Rating.Poor, L.Cloud(60)), Scores(1.5, 60).Planetary);
        Assert.Equal(L.Haze(1.2), Scores(1.234).DeepSky.LimitingFactor);
        Assert.Equal(new Score(Rating.Bad, L.Haze(1.5)), Scores(1.5, darkness: Scoring.Darkness(-30, 20, 0.9, ignoreMoon: true)).DeepSky);
    }

    [Fact]
    public void AerosolCapThresholdsUseTheDisplayedAod()
    {
        Assert.Equal(Rating.Excellent, Scoring.DeepSkyAerosolCap(null));
        Assert.Equal(Rating.Excellent, Scoring.DeepSkyAerosolCap(0.44));
        Assert.Equal(Rating.Poor, Scoring.DeepSkyAerosolCap(AerosolThresholds.DeepSkyPoor));
        Assert.Equal(Rating.Bad, Scoring.DeepSkyAerosolCap(AerosolThresholds.DeepSkyBad));
        Assert.Equal(Rating.Excellent, Scoring.PlanetaryAerosolCap(null));
        Assert.Equal(Rating.Excellent, Scoring.PlanetaryAerosolCap(0.94));
        Assert.Equal(Rating.Poor, Scoring.PlanetaryAerosolCap(AerosolThresholds.PlanetaryPoor));
        Assert.Equal((0.5, 1.0, 1.0), (AerosolThresholds.DeepSkyPoor, AerosolThresholds.DeepSkyBad, AerosolThresholds.PlanetaryPoor));
        Assert.Equal(1.0, AerosolThresholds.Displayed(0.96));
        Assert.Equal(0.4, AerosolThresholds.Displayed(0.44));
        Assert.Equal(0.1, AerosolThresholds.Displayed(0.05));  // half away from zero, like Swift's rounded()
        Assert.Equal(Rating.Bad, Scoring.DeepSkyAerosolCap(0.96));
        Assert.Equal(Rating.Poor, Scoring.PlanetaryAerosolCap(0.96));
        Assert.Equal(Rating.Poor, Scoring.DeepSkyAerosolCap(0.46));
        Assert.Equal(new Score(Rating.Bad, L.Haze(1.0)), Scores(0.96).DeepSky);
        Assert.NotEqual(L.Haze(0.4), Scores(0.44).DeepSky.LimitingFactor);
    }

    [Fact]
    public void PlanetarySeeingWinsATieWithHaze() =>
        Assert.Equal(new Score(Rating.Poor, L.Seeing), Scoring.Planetary(0, -30, Seeing(Rating.Poor), Rating.Excellent, 1.5));

    [Fact]
    public void MissingAodChangesNothing()
    {
        foreach (var cloud in new[] { 0.0, 30, 60, 90 })
        foreach (var transparency in Enum.GetValues<Rating>())
        foreach (var (sun, moon) in new[] { (-30.0, -10.0), (-30, 30), (-10, -10), (-4, -10) })
        {
            var dark = Scoring.Darkness(sun, moon, 0.8);
            Assert.Equal(Scoring.DeepSky(cloud, transparency, dark), Scoring.DeepSky(cloud, transparency, dark, null));
            Assert.Equal(Scoring.Planetary(cloud, sun, Seeing(Rating.Fair), transparency),
                Scoring.Planetary(cloud, sun, Seeing(Rating.Fair), transparency, null));
        }
    }

    [Fact]
    public void ParityStringsMatchTheExporter()
    {
        Assert.Equal("cloud:80", L.Cloud(80).ParityString);
        Assert.Equal("haze:1.0", L.Haze(1.0).ParityString);
        Assert.Equal("haze:1.2", L.Haze(1.2).ParityString);
        Assert.Equal("jetStream:41", L.JetStream(41).ParityString);
        Assert.Equal("none", L.None.ParityString);
        Assert.Equal("transparency", L.Transparency.ParityString);
    }
}
