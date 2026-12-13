// windows/AstroForecast.Core.Tests/AstronomyTests.cs
//
// Purpose:
//   Tests for the Sun's and Moon's positions, the Moon's illumination, moonrise and moonset, and when
//   the Moon is up.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using static AstroForecast.Core.Tests.TestTime;

namespace AstroForecast.Core.Tests;

// Ported from SolarTests.swift and LunarTests.swift.
/// <summary>Tests for Solar.</summary>
public class SolarTests
{
    /// <summary>Test: Julian day epoch.</summary>
    [Fact]
    public void JulianDayEpoch() => Assert.Equal(2451545.0, AstroMath.JulianDay(Local(2000, 1, 1, 12)));

    /// <summary>Test: Sun meeus25a.</summary>
    [Fact]
    public void SunMeeus25a()
    {
        var position = Solar.Equatorial(2448908.5);
        Assert.True(Math.Abs(position.RightAscension - 198.38083) < 0.01);
        Assert.True(Math.Abs(position.Declination - -7.78507) < 0.01);
    }
}

/// <summary>Tests for Lunar.</summary>
public class LunarTests
{
    /// <summary>London.</summary>
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;
    /// <summary>Tromsø, above the Arctic Circle.</summary>
    private static readonly Coordinate Tromso = Coordinate.Create(69.65, 18.96)!.Value;

    /// <summary>The span from noon on a day to noon the next, local time.</summary>
    /// <param name="year">The year.</param>
    /// <param name="month">The month.</param>
    /// <param name="day">The day of the month.</param>
    /// <param name="zone">The IANA time zone id.</param>
    /// <returns>The span.</returns>
    private static Interval Night(int year, int month, int day, string zone) =>
        new(Local(year, month, day, 12, zone: zone), Local(year, month, day + 1, 12, zone: zone));

    /// <summary>Test: Moon meeus47a.</summary>
    [Fact]
    public void MoonMeeus47a()
    {
        var position = Lunar.Equatorial(2448724.5);
        Assert.True(Math.Abs(position.RightAscension - 134.688470) < 0.05);
        Assert.True(Math.Abs(position.Declination - 13.768368) < 0.05);
    }

    /// <summary>Test: Moon illumination meeus48a.</summary>
    [Fact]
    public void MoonIlluminationMeeus48a() =>
        Assert.True(Math.Abs(Lunar.Illumination(FromJulianDay(2448724.5)) - 0.6786) < 0.005);

    /// <summary>USNO: moonrise 2026-01-04 17:18 UT and moonset 2026-01-05 09:46 UT at 51.51° N, 0.13° W.</summary>
    [Fact]
    public void LondonRiseAndSetMatchUsno()
    {
        var moon = Lunar.RiseAndSet(Night(2026, 1, 4, "Europe/London"), London);
        Assert.False(moon.IsUpAtStart);
        Assert.Equal(new[] { MoonEventKind.Rise, MoonEventKind.Set }, moon.Events.Select(e => e.Kind));
        Assert.True(Math.Abs(moon.Events[0].Time - Local(2026, 1, 4, 17, 18)) <= 180);
        Assert.True(Math.Abs(moon.Events[1].Time - Local(2026, 1, 5, 9, 46)) <= 180);
        Assert.InRange(moon.Illumination!.Value, 0.93, 0.99);
        Assert.False(moon.IsUpAllNight);
        Assert.False(moon.IsDownAllNight);
    }

    /// <summary>Test: Events are within aminute of the crossing.</summary>
    [Fact]
    public void EventsAreWithinAMinuteOfTheCrossing()
    {
        var moon = Lunar.RiseAndSet(Night(2026, 1, 4, "Europe/London"), London);
        foreach (var e in moon.Events)
        {
            var before = Lunar.Altitude(e.Time - 60, London);
            var after = Lunar.Altitude(e.Time + 60, London);
            if (e.Kind == MoonEventKind.Rise) Assert.True(before < Lunar.HorizonAltitude && after > Lunar.HorizonAltitude);
            else Assert.True(before > Lunar.HorizonAltitude && after < Lunar.HorizonAltitude);
        }
    }

    /// <summary>Test: Tromso new moon is down all night.</summary>
    [Fact]
    public void TromsoNewMoonIsDownAllNight()
    {
        var moon = Lunar.RiseAndSet(Night(2026, 12, 8, "Europe/Oslo"), Tromso);
        Assert.Empty(moon.Events);
        Assert.True(moon.IsDownAllNight);
        Assert.Null(moon.Illumination);
    }

    /// <summary>Test: Tromso full moon is up all night.</summary>
    [Fact]
    public void TromsoFullMoonIsUpAllNight()
    {
        var moon = Lunar.RiseAndSet(Night(2026, 12, 22, "Europe/Oslo"), Tromso);
        Assert.Empty(moon.Events);
        Assert.True(moon.IsUpAllNight);
        Assert.True(moon.Illumination > 0.95);
    }

    /// <summary>An arbitrary instant the Moon events are placed around.</summary>
    private const double Base = 1_800_000_000;
    /// <summary>An instant some hours after <c>Base</c>.</summary>
    /// <param name="hours">The hours after it.</param>
    /// <returns>Unix seconds.</returns>
    private static double At(double hours) => Base + hours * 3600;

    /// <summary>A Moon that is up, sets at +3 h and rises at +10 h, half lit.</summary>
    private static MoonNight SetThenRise => new(true,
        new[] { new MoonEvent(MoonEventKind.Set, At(3)), new MoonEvent(MoonEventKind.Rise, At(10)) }, 0.5);

    /// <summary>Test: Is up follows the events.</summary>
    [Fact]
    public void IsUpFollowsTheEvents()
    {
        Assert.True(SetThenRise.IsUp(At(1)));
        Assert.False(SetThenRise.IsUp(At(5)));
        Assert.True(SetThenRise.IsUp(At(12)));
    }

    /// <summary>Test: Is up during an interval.</summary>
    [Fact]
    public void IsUpDuringAnInterval()
    {
        Assert.True(SetThenRise.IsUpDuring(new Interval(At(2), At(4))));
        Assert.False(SetThenRise.IsUpDuring(new Interval(At(4), At(9))));
        Assert.True(SetThenRise.IsUpDuring(new Interval(At(4), At(11))));
    }

    /// <summary>Test: Next event after.</summary>
    [Fact]
    public void NextEventAfter()
    {
        Assert.Equal(new MoonEvent(MoonEventKind.Set, At(3)), SetThenRise.NextEvent(At(0)));
        Assert.Equal(new MoonEvent(MoonEventKind.Rise, At(10)), SetThenRise.NextEvent(At(4)));
        Assert.Null(SetThenRise.NextEvent(At(11)));
    }
}
