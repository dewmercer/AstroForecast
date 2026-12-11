using NodaTime;

namespace AstroForecast.Core.Tests;

/// Builds Unix-second instants the way the Swift tests build `Date`s from calendar components.
internal static class TestTime
{
    public static DateTimeZone Zone(string id) => DateTimeZoneProviders.Tzdb[id];

    public static double Local(int year, int month, int day, int hour, int minute = 0, string zone = "UTC") =>
        new LocalDateTime(year, month, day, hour, minute).InZoneLeniently(Zone(zone)).ToInstant().ToUnixTimeTicks()
            / (double)NodaConstants.TicksPerSecond;

    public static double FromJulianDay(double julianDay) => (julianDay - 2440587.5) * 86400;
}
