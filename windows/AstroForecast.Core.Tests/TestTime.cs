// windows/AstroForecast.Core.Tests/TestTime.cs
//
// Purpose:
//   Builds Unix-second instants from calendar dates for the tests.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using NodaTime;

namespace AstroForecast.Core.Tests;

/// <summary>Builds Unix-second instants the way the Swift tests build <c>Date</c>s from calendar components.</summary>
internal static class TestTime
{
    /// <summary>A time zone by its IANA id.</summary>
    /// <param name="id">The IANA id, e.g. "Europe/London".</param>
    /// <returns>The zone.</returns>
    public static DateTimeZone Zone(string id) => DateTimeZoneProviders.Tzdb[id];

    /// <summary>A local date and time in a zone, as Unix seconds (a skipped time moves forward).</summary>
    /// <param name="year">The year.</param>
    /// <param name="month">The month.</param>
    /// <param name="day">The day of the month.</param>
    /// <param name="hour">The hour.</param>
    /// <param name="minute">The minute; 0 by default.</param>
    /// <param name="zone">The IANA time zone id.</param>
    /// <returns>Unix seconds.</returns>
    public static double Local(int year, int month, int day, int hour, int minute = 0, string zone = "UTC") =>
        new LocalDateTime(year, month, day, hour, minute).InZoneLeniently(Zone(zone)).ToInstant().ToUnixTimeTicks()
            / (double)NodaConstants.TicksPerSecond;

    /// <summary>A Julian Day as Unix seconds.</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>Unix seconds.</returns>
    public static double FromJulianDay(double julianDay) => (julianDay - 2440587.5) * 86400;
}
