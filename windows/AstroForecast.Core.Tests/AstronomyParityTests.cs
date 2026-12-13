// windows/AstroForecast.Core.Tests/AstronomyParityTests.cs
//
// Purpose:
//   Checks the C# night windows and Sun and Moon positions against the Swift Kit's exported values.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using static AstroForecast.Core.Tests.TestTime;

namespace AstroForecast.Core.Tests;

/// <summary>Sun and Moon positions and night windows against the Swift Kit's output for every parity case.</summary>
public class AstronomyParityTests
{
    /// <summary>How close the C# and Swift values must be.</summary>
    private const double Tolerance = 1e-6;

    /// <summary>The parity cases (places and dates) exported from the Swift Kit.</summary>
    /// <returns>The cases.</returns>
    public static TheoryData<ParityCase> Cases()
    {
        var data = new TheoryData<ParityCase>();
        foreach (var c in ParityFixture.Cases()) data.Add(c);
        return data;
    }

    /// <summary>Test: Night windows and positions match swift.</summary>
    /// <param name="c">The parity case.</param>
    [Theory, MemberData(nameof(Cases))]
    public void NightWindowsAndPositionsMatchSwift(ParityCase c)
    {
        var expected = ParityFixture.Load(c.Id);
        var coordinate = Coordinate.Create(c.Latitude, c.Longitude)!.Value;
        foreach (var night in expected.Nights)
        {
            var window = NightCalendar.Nights(night.Start, 1, Zone(night.TimeZone), coordinate)[0];
            var where = $"{c.Id} {night.EveningDate}";
            Assert.True(night.EveningDate == window.EveningDate.ToString("yyyy-MM-dd", null), where);
            Assert.True(night.End == window.End, where);
            Assert.True(night.Darkness == window.Darkness.ToString().ToLowerInvariant(), where);
            Assert.True(night.DarkHours.SequenceEqual(window.DarkHours), where);
            Assert.True(SameInterval(night.DarkInterval, window.DarkInterval), $"{where} dark interval");

            var moon = Lunar.RiseAndSet(new Interval(night.Start, night.End), coordinate);
            Assert.True(night.Moon.IsUpAtStart == moon.IsUpAtStart, where);
            Assert.True(night.Moon.Events.Select(e => (e.Kind, e.Time))
                .SequenceEqual(moon.Events.Select(e => (e.Kind.ToString().ToLowerInvariant(), e.Time))), $"{where} moon events");
            Assert.True(Close(night.Moon.Illumination, moon.Illumination), $"{where} moon illumination");
            Assert.True(Close(night.MoonIlluminationAtMidnight, Lunar.Illumination(night.Start + 12 * 3600)), where);

            foreach (var hour in night.Hours)
            {
                var at = $"{where} {hour.Time}";
                Assert.True(Close(hour.SunAltitude, Solar.Altitude(hour.Time, coordinate)), $"{at} sun");
                Assert.True(Close(hour.MoonAltitude, Lunar.Altitude(hour.Time, coordinate)), $"{at} moon");
                Assert.True(Close(hour.MoonIllumination, Lunar.Illumination(hour.Time)), $"{at} illumination");
            }
        }
    }

    /// <summary>Whether two optional values agree within <c>Tolerance</c> (both null counts as agreeing).</summary>
    /// <param name="a">The Swift value.</param>
    /// <param name="b">The C# value.</param>
    /// <returns>True when they agree.</returns>
    private static bool Close(double? a, double? b) =>
        a is null ? b is null : b is not null && Math.Abs(a.Value - b.Value) <= Tolerance;

    /// <summary>Whether two optional intervals are identical (both null counts as identical).</summary>
    /// <param name="swift">The Swift interval as [start, end].</param>
    /// <param name="csharp">The C# interval.</param>
    /// <returns>True when they are identical.</returns>
    private static bool SameInterval(double[]? swift, Interval? csharp) =>
        swift is null ? csharp is null : csharp is { } i && swift[0] == i.Start && swift[1] == i.End;
}
