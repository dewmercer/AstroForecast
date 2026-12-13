// windows/AstroForecast.Core.Tests/NightCalendarTests.cs
//
// Purpose:
//   Tests for splitting time into nights and finding their dark hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;
using static AstroForecast.Core.Tests.TestTime;

namespace AstroForecast.Core.Tests;

// Ported from NightCalendarTests.swift.
/// <summary>Tests for Night calendar.</summary>
public class NightCalendarTests
{
    /// <summary>London.</summary>
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;
    /// <summary>Tromsø, above the Arctic Circle.</summary>
    private static readonly Coordinate Tromso = Coordinate.Create(69.65, 18.96)!.Value;
    /// <summary>New York.</summary>
    private static readonly Coordinate NewYork = Coordinate.Create(40.71, -74.01)!.Value;
    /// <summary>Paris.</summary>
    private static readonly Coordinate Paris = Coordinate.Create(48.86, 2.35)!.Value;

    /// <summary>The nights from a moment, at a place in a zone.</summary>
    /// <param name="now">The moment, Unix seconds.</param>
    /// <param name="count">How many nights.</param>
    /// <param name="zone">The IANA time zone id.</param>
    /// <param name="c">The place.</param>
    /// <returns>The nights.</returns>
    private static IReadOnlyList<NightWindow> Nights(double now, int count, string zone, Coordinate c) =>
        NightCalendar.Nights(now, count, Zone(zone), c);

    /// <summary>Test: London midsummer has no astronomical night.</summary>
    [Fact]
    public void LondonMidsummerHasNoAstronomicalNight()
    {
        var nights = Nights(Local(2026, 6, 21, 15, zone: "Europe/London"), 1, "Europe/London", London);
        Assert.Single(nights);
        Assert.Equal(Darkness.Nautical, nights[0].Darkness);
        Assert.NotNull(nights[0].DarkInterval);
    }

    /// <summary>Test: Tromso midnight sun.</summary>
    [Fact]
    public void TromsoMidnightSun()
    {
        var night = Nights(Local(2026, 6, 21, 15, zone: "Europe/Oslo"), 1, "Europe/Oslo", Tromso)[0];
        Assert.Equal(Darkness.None, night.Darkness);
        Assert.Empty(night.DarkHours);
        Assert.Null(night.DarkInterval);
    }

    /// <summary>Test: Tromso polar night.</summary>
    [Fact]
    public void TromsoPolarNight()
    {
        var night = Nights(Local(2026, 12, 21, 15, zone: "Europe/Oslo"), 1, "Europe/Oslo", Tromso)[0];
        Assert.Equal(Darkness.Astronomical, night.Darkness);
        Assert.Equal(24, night.DarkHours.Count);
    }

    /// <summary>Test: Dst fall back new york.</summary>
    [Fact]
    public void DstFallBackNewYork()
    {
        var nights = Nights(Local(2026, 10, 31, 15, zone: "America/New_York"), 2, "America/New_York", NewYork);
        Assert.Equal(2, nights.Count);
        Assert.Equal(25 * 3600, nights[0].End - nights[0].Start);
        Assert.Equal(new LocalDate(2026, 11, 1), nights[1].EveningDate);
        Assert.Equal(24 * 3600, nights[1].End - nights[1].Start);
        Assert.Equal(Local(2026, 11, 1, 12, zone: "America/New_York"), nights[1].Start);
        var hours = nights[0].DarkHours;
        Assert.NotEmpty(hours);
        for (var i = 1; i < hours.Count; i++) Assert.Equal(3600, hours[i] - hours[i - 1]);
    }

    /// <summary>Test: Dst spring paris.</summary>
    [Fact]
    public void DstSpringParis()
    {
        var night = Nights(Local(2026, 3, 28, 15, zone: "Europe/Paris"), 1, "Europe/Paris", Paris)[0];
        Assert.Equal(23 * 3600, night.End - night.Start);
        Assert.Equal(28, night.EveningDate.Day);
    }

    /// <summary>Test: After midnight belongs to previous evening.</summary>
    [Fact]
    public void AfterMidnightBelongsToPreviousEvening()
    {
        var night = Nights(Local(2026, 12, 10, 2, zone: "Europe/London"), 1, "Europe/London", London)[0];
        Assert.Equal(new LocalDate(2026, 12, 9), night.EveningDate);
        Assert.Equal(Local(2026, 12, 9, 12, zone: "Europe/London"), night.Start);
    }

    /// <summary>Test: Seven nights.</summary>
    [Fact]
    public void SevenNights()
    {
        var nights = Nights(Local(2026, 12, 10, 15, zone: "Europe/London"), 7, "Europe/London", London);
        Assert.Equal(7, nights.Count);
        for (var i = 1; i < nights.Count; i++) Assert.Equal(nights[i - 1].End, nights[i].Start);
    }

    /// <summary>Test: Dark interval brackets the astronomical threshold.</summary>
    [Fact]
    public void DarkIntervalBracketsTheAstronomicalThreshold()
    {
        var night = Nights(Local(2026, 12, 10, 15, zone: "Europe/London"), 1, "Europe/London", London)[0];
        Assert.Equal(Darkness.Astronomical, night.Darkness);
        var interval = night.DarkInterval!.Value;
        Assert.True(interval.Start > night.Start && interval.End < night.End);
        Assert.True(Solar.Altitude(interval.Start + 120, London) < -18);
        Assert.True(Solar.Altitude(interval.Start - 120, London) > -18);
        Assert.True(Solar.Altitude(interval.End - 120, London) < -18);
        Assert.True(Solar.Altitude(interval.End + 120, London) > -18);
    }

    /// <summary>Review Focus 1: the place's zone decides the nights, never the PC's zone.</summary>
    [Fact]
    public void NightCalendar_MatchesSwift_ForAucklandFromLondonPc()
    {
        var saved = Environment.GetEnvironmentVariable("TZ");
        Environment.SetEnvironmentVariable("TZ", "Europe/London");
        TimeZoneInfo.ClearCachedData();
        try
        {
            var expected = ParityFixture.Load("auckland");
            var c = Coordinate.Create(-36.85, 174.76)!.Value;
            var nights = NightCalendar.Nights(expected.Now, 7, Zone("Pacific/Auckland"), c);
            var swift = expected.Nights;
            for (var i = 0; i < swift.Count; i++)
            {
                Assert.Equal(swift[i].EveningDate, nights[i].EveningDate.ToString("yyyy-MM-dd", null));
                Assert.Equal(swift[i].Start, nights[i].Start);
                Assert.Equal(swift[i].DarkHours, nights[i].DarkHours);
            }
        }
        finally
        {
            Environment.SetEnvironmentVariable("TZ", saved);
            TimeZoneInfo.ClearCachedData();
        }
    }
}
