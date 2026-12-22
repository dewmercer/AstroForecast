// windows/AstroForecast.Core.Tests/SkyTests.cs
//
// Purpose:
//   Tests for planet positions, the deep-sky catalogue, meteor showers and lunar eclipses.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using AstroForecast.Core.Sky;
using NodaTime;
using Xunit;

namespace AstroForecast.Core.Tests;

// Mirrors AstroForecastKitTests/SkyTests.swift.

/// <summary>Tests for Sky.</summary>
public class SkyTests
{
    /// <summary>London.</summary>
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;
    /// <summary>London's time zone.</summary>
    private static readonly DateTimeZone LondonZone = DateTimeZoneProviders.Tzdb["Europe/London"];

    /// <summary>A UTC date and time as Unix seconds.</summary>
    /// <param name="year">The year.</param>
    /// <param name="month">The month.</param>
    /// <param name="day">The day of the month.</param>
    /// <param name="hour">The hour.</param>
    /// <param name="minute">The minute; 0 by default.</param>
    /// <returns>Unix seconds.</returns>
    private static double Utc(int year, int month, int day, int hour = 0, int minute = 0) =>
        new LocalDateTime(year, month, day, hour, minute).InUtc().ToInstant().ToUnixTimeSeconds();

    /// <summary>The angle between two sky positions.</summary>
    /// <param name="a">One position.</param>
    /// <param name="b">The other.</param>
    /// <returns>The separation, degrees.</returns>
    private static double Separation(Equatorial a, Equatorial b)
    {
        /// <summary>Degrees to radians.</summary>
        /// <param name="d">The angle, degrees.</param>
        /// <returns>The angle, radians.</returns>
        static double R(double d) => d * Math.PI / 180;
        var cosine = Math.Sin(R(a.Declination)) * Math.Sin(R(b.Declination))
            + Math.Cos(R(a.Declination)) * Math.Cos(R(b.Declination)) * Math.Cos(R(a.RightAscension - b.RightAscension));
        return Math.Acos(Math.Clamp(cosine, -1, 1)) * 180 / Math.PI;
    }

    /// <summary>JPL Horizons positions: the planet, the case (0 or 1), right ascension (hours) and declination (degrees).</summary>
    public static TheoryData<Planet, int, double, double> Horizons => new()
    {
        { Planet.Mercury, 0, 243.71985, -20.76104 }, { Planet.Mercury, 1, 92.62034, 25.05328 },
        { Planet.Venus, 0, 212.51284, -10.52977 }, { Planet.Venus, 1, 131.79619, 19.92794 },
        { Planet.Mars, 0, 157.81509, 12.05720 }, { Planet.Mars, 1, 211.79890, -14.09756 },
        { Planet.Jupiter, 0, 149.51621, 13.29683 }, { Planet.Jupiter, 1, 263.59393, -22.83961 },
        { Planet.Saturn, 0, 8.29051, 0.80338 }, { Planet.Saturn, 1, 72.81763, 21.01113 },
        { Planet.Uranus, 0, 61.08240, 20.63176 }, { Planet.Uranus, 1, 82.46695, 23.36631 },
        { Planet.Neptune, 0, 2.03587, -0.63538 }, { Planet.Neptune, 1, 14.70182, 4.61633 },
    };

    /// <summary>JPL Horizons, 2026-12-10 00:00 (0) and 2031-06-15 12:00 UT (1): within a tenth of a degree.</summary>
    /// <param name="planet">The planet.</param>
    /// <param name="when">Which moment: 0 or 1.</param>
    /// <param name="ra">The right ascension expected, hours.</param>
    /// <param name="dec">The declination expected, degrees.</param>
    [Theory, MemberData(nameof(Horizons))]
    public void PlanetPositionsMatchJpl(Planet planet, int when, double ra, double dec)
    {
        var time = when == 0 ? Utc(2026, 12, 10) : Utc(2031, 6, 15, 12);
        var position = Planets.Equatorial(planet, AstroMath.JulianDay(time));
        Assert.True(Separation(position, new Equatorial(ra, dec)) < 0.1, $"{planet} {when}");
    }

    /// <summary>Test: Finds known lunar eclipses.</summary>
    [Fact]
    public void FindsKnownLunarEclipses()
    {
        var eclipses = LunarEclipses.InRange(Utc(2025, 1, 1), Utc(2029, 1, 1));
        (EclipseKind, double)[] expected =
        [
            (EclipseKind.Total, Utc(2025, 3, 14, 6, 59)), (EclipseKind.Total, Utc(2025, 9, 7, 18, 12)),
            (EclipseKind.Total, Utc(2026, 3, 3, 11, 34)), (EclipseKind.Partial, Utc(2026, 8, 28, 4, 13)),
            (EclipseKind.Partial, Utc(2028, 1, 12, 4, 13)), (EclipseKind.Partial, Utc(2028, 7, 6, 18, 20)),
            (EclipseKind.Total, Utc(2028, 12, 31, 16, 52)),
        ];
        Assert.Equal(expected.Length, eclipses.Count);
        foreach (var (eclipse, (kind, greatest)) in eclipses.Zip(expected))
        {
            Assert.Equal(kind, eclipse.Kind);
            Assert.True(Math.Abs(eclipse.Greatest - greatest) < 3 * 60);
            Assert.True(eclipse.PartialStart < eclipse.Greatest && eclipse.Greatest < eclipse.PartialEnd);
            Assert.Equal(kind == EclipseKind.Total, eclipse.Totality is not null);
        }
    }

    /// <summary>Test: Meteor showers follow the calendar.</summary>
    [Fact]
    public void MeteorShowersFollowTheCalendar()
    {
        var december = MeteorShowers.Active(new LocalDate(2026, 12, 10));
        Assert.Equal([MeteorShower.Geminids], december.Select(s => s.Shower));
        Assert.Equal(new LocalDate(2026, 12, 14), december[0].Peak);
        Assert.Equal(150, MeteorShower.Geminids.ZenithalHourlyRate());
        Assert.Contains(MeteorShowers.Active(new LocalDate(2026, 12, 30)),
            s => s.Shower == MeteorShower.Quadrantids && s.Peak == new LocalDate(2027, 1, 3));
        Assert.Contains(MeteorShowers.Active(new LocalDate(2027, 1, 2)),
            s => s.Shower == MeteorShower.Quadrantids && s.Peak == new LocalDate(2027, 1, 3));
        Assert.Empty(MeteorShowers.Active(new LocalDate(2027, 3, 5)));
    }

    /// <summary>The London night starting on a day.</summary>
    /// <param name="year">The year.</param>
    /// <param name="month">The month.</param>
    /// <param name="day">The day of the month.</param>
    /// <returns>The night.</returns>
    private static NightWindow Night(int year, int month, int day)
    {
        var noon = new LocalDateTime(year, month, day, 12, 0).InZoneLeniently(LondonZone).ToInstant().ToUnixTimeSeconds();
        return NightCalendar.Nights(noon, 1, LondonZone, London)[0];
    }

    /// <summary>The same objects, heights and times as the Kit for this night (see SkyTests.swift).</summary>
    [Fact]
    public void DeepSkyObjectsMatchTheKit()
    {
        var sky = SkyTonight.Compute(Night(2026, 12, 10), London);
        Assert.Equal(["M39", "M31", "M33", "M45", "M42", "M37", "M35", "M48", "M44", "M13"], sky.DeepSky.Select(d => d.Object.Id));
        var andromeda = sky.DeepSky[1];
        Assert.Equal(79.76, andromeda.HighestAltitude, 2);
        Assert.Equal(1796930700, andromeda.HighestAt);
        Assert.Equal(1796968312, sky.DeepSky[^1].HighestAt, 0);
        Assert.Equal(50, DeepSkyCatalog.Objects.Count);
    }

    /// <summary>Port of skyCacheComputesEachNightOnce.</summary>
    [Fact]
    public void SkyCacheComputesEachNightOnce()
    {
        var calls = 0;
        var cache = new SkyCache(2, (w, c) => { calls++; return SkyTonight.Compute(w, c); });
        var paris = Coordinate.Create(48.8566, 2.3522)!.Value;
        Assert.Equal(SkyTonight.Compute(Night(2026, 12, 10), London).DeepSky, cache.Sky(Night(2026, 12, 10), London).DeepSky);
        cache.Sky(Night(2026, 12, 10), London);
        Assert.Equal(1, calls);
        cache.Sky(Night(2026, 12, 10), paris);
        cache.Sky(Night(2026, 12, 11), London);
        Assert.Equal(3, calls);
        cache.Sky(Night(2026, 12, 10), London);
        Assert.Equal(4, calls);
    }

    /// <summary>Test: Planets up on adecember night.</summary>
    [Fact]
    public void PlanetsUpOnADecemberNight()
    {
        var sky = SkyTonight.Compute(Night(2026, 12, 10), London);
        var names = sky.Planets.Select(p => p.Planet).ToList();
        Assert.Contains(Planet.Jupiter, names);
        Assert.Contains(Planet.Saturn, names);
        Assert.Contains(Planet.Mars, names);
        Assert.DoesNotContain(Planet.Mercury, names);
        var jupiter = sky.Planets.First(p => p.Planet == Planet.Jupiter);
        Assert.InRange(jupiter.HighestAltitude, 45, 55);
        Assert.Equal([MeteorShower.Geminids], sky.Showers.Select(s => s.Shower));
        Assert.Null(sky.LunarEclipse);
        Assert.Equal(sky.Planets.Select(p => p.HighestAt).Order(), sky.Planets.Select(p => p.HighestAt));
    }

    /// <summary>Test: Lunar eclipses seen from the place only.</summary>
    [Fact]
    public void LunarEclipsesSeenFromThePlaceOnly()
    {
        Assert.Equal(EclipseKind.Total, SkyTonight.Compute(Night(2025, 9, 7), London).LunarEclipse?.Kind);
        Assert.Null(SkyTonight.Compute(Night(2026, 3, 2), London).LunarEclipse);
        Assert.Null(SkyTonight.Compute(Night(2026, 3, 3), London).LunarEclipse);
    }
}
