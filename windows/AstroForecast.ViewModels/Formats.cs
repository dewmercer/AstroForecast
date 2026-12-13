using System.Globalization;
using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Seeing;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.ViewModels;

/// The PC's culture (number, date and time formats) and its clock's UTC offset at an instant.
public sealed record DisplayContext(CultureInfo Culture, Func<Instant, Offset> DeviceOffset)
{
    public static DisplayContext Current => new(CultureInfo.CurrentCulture,
        instant => Offset.FromTimeSpan(TimeZoneInfo.Local.GetUtcOffset(instant.ToDateTimeOffset())));

    /// The region's usual units, as the Mac's "Automatic": mph in the US and UK, °F in the US.
    public SpeedUnit DefaultSpeedUnit => Region is "US" or "LR" or "MM" or "GB" ? SpeedUnit.MilesPerHour : SpeedUnit.KilometersPerHour;
    public TemperatureUnit DefaultTemperatureUnit => Region is "US" or "LR" or "MM" ? TemperatureUnit.Fahrenheit : TemperatureUnit.Celsius;

    private string Region
    {
        get
        {
            try
            {
                return Culture.IsNeutralCulture || Culture.Name.Length == 0 ? RegionInfo.CurrentRegion.TwoLetterISORegionName
                    : new RegionInfo(Culture.Name).TwoLetterISORegionName;
            }
            catch (ArgumentException)
            {
                return "";
            }
        }
    }
}

/// Display formatting for times, nights and units: a port of the Mac `Formatters`. Times use the chosen clock, or
/// the culture's (Windows' time format) when none is chosen.
public sealed class Formats(Text text, DisplayContext display, ClockFormat? clock = null)
{
    private CultureInfo Culture => text.Culture;
    private bool Uses12Hour => Is12Hour(clock, Culture);

    /// Whether times show on a 12-hour clock: the chosen clock, else the culture's short time pattern.
    public static bool Is12Hour(ClockFormat? clock, CultureInfo culture) => clock switch
    {
        ClockFormat.TwelveHour => true,
        ClockFormat.TwentyFourHour => false,
        _ => culture.DateTimeFormat.ShortTimePattern.Contains('h'),
    };

    private string Local(double time, DateTimeZone zone, string pattern) =>
        NightCalendar.ToInstant(time).InZone(zone).LocalDateTime.ToDateTimeUnspecified().ToString(pattern, Culture);

    /// Hour and minute with two-digit hours, e.g. "06:00" or "06:00 AM".
    public string Time(double time, DateTimeZone zone) => Local(time, zone, Uses12Hour ? "hh:mm tt" : "HH:mm");

    /// The hour alone, for grid headers, e.g. "18" or "6 PM".
    public string Hour(double time, DateTimeZone zone) => Local(time, zone, Uses12Hour ? "h tt" : "HH");

    /// "18:02–05:41".
    public string Range(Interval interval, DateTimeZone zone) => text.T("%@–%@", Time(interval.Start, zone), Time(interval.End, zone));

    /// "Best window 01:00–04:00", flagged when the window is only about an hour.
    public string BestWindow(Interval window, DateTimeZone zone) =>
        window.Duration < 2 * 3600
            ? text.T("Best window %@ (1 h only)", Range(window, zone))
            : text.T("Best window %@", Range(window, zone));

    /// The evening date, e.g. "Tue 9 Dec", prefixed "Tonight · " for the first night.
    public string NightTitle(NightWindow window, bool isTonight)
    {
        var monthFirst = Culture.DateTimeFormat.MonthDayPattern.TrimStart().StartsWith('M');
        var date = Local(window.Start, window.TimeZone, monthFirst ? "ddd MMM d" : "ddd d MMM");
        return isTonight ? text.T("Tonight · %@", date) : date;
    }

    /// A calendar date, e.g. "Mon 14 Dec".
    public string Day(LocalDate date)
    {
        var monthFirst = Culture.DateTimeFormat.MonthDayPattern.TrimStart().StartsWith('M');
        return date.ToString(monthFirst ? "ddd MMM d" : "ddd d MMM", Culture);
    }

    /// A date and time, for the offline banner, e.g. "Tue 9 Dec 14:05".
    public string DateTime(double time, DateTimeZone zone) =>
        NightTitle(new NightWindow(default, time, time, zone, Darkness.None, null, []), false) + " " + Time(time, zone);

    public static double Convert(double metersPerSecond, SpeedUnit unit) => unit switch
    {
        SpeedUnit.KilometersPerHour => metersPerSecond * 3.6,
        SpeedUnit.MilesPerHour => metersPerSecond / 0.44704,
        SpeedUnit.Knots => metersPerSecond * 3600 / 1852,
        _ => metersPerSecond,
    };

    public static double Convert(double celsius, TemperatureUnit unit) =>
        unit == TemperatureUnit.Fahrenheit ? celsius * 9 / 5 + 32 : celsius;

    public static string UnitName(SpeedUnit unit) => unit switch
    {
        SpeedUnit.KilometersPerHour => "km/h",
        SpeedUnit.MilesPerHour => "mph",
        SpeedUnit.Knots => "kn",
        _ => "m/s",
    };

    public static string UnitName(TemperatureUnit unit) => unit == TemperatureUnit.Fahrenheit ? "°F" : "°C";

    /// A whole number, rounded half away from zero like the Mac.
    public string Whole(double value) => Math.Round(value, MidpointRounding.AwayFromZero).ToString("0", Culture);

    public string SpeedValue(double metersPerSecond, SpeedUnit unit) => Whole(Convert(metersPerSecond, unit));
    public string Speed(double metersPerSecond, SpeedUnit unit) => SpeedValue(metersPerSecond, unit) + " " + UnitName(unit);
    public string TemperatureValue(double celsius, TemperatureUnit unit) => Whole(Convert(celsius, unit));

    /// "32°".
    public string Degrees(double value) => Whole(value) + "°";

    /// A 0–1 fraction as a whole percentage, e.g. "78%" ("78 %" in French).
    public string Percent(double fraction) =>
        (Math.Round(fraction * 100, MidpointRounding.AwayFromZero) / 100).ToString("P0", Culture);

    /// An aerosol optical depth to one decimal place, e.g. "1.2".
    public string Aod(double value) => Math.Round(value, 1, MidpointRounding.AwayFromZero).ToString("0.0", Culture);

    /// "≈1.0–1.5″".
    public string Arcseconds(double min, double max) => text.T("≈%@–%@″", min.ToString("0.0", Culture), max.ToString("0.0", Culture));

    /// "51.51°, -0.13°" or "51°30′26″N, 0°07′39″W", as the Mac's `Formatters.coordinate`.
    public string Coordinate(Core.Models.Coordinate coordinate, CoordinateFormat format)
    {
        if (format == CoordinateFormat.Decimal)
            return text.T("%@°, %@°", coordinate.Latitude.ToString("0.00", Culture), coordinate.Longitude.ToString("0.00", Culture));
        return text.T("%@, %@",
            Dms(coordinate.Latitude, coordinate.Latitude < 0 ? text["S"] : text["N"]),
            Dms(coordinate.Longitude, coordinate.Longitude < 0 ? text["W"] : text["E"]));
    }

    /// One component rounded to the nearest second, so 59.6″ carries into the minutes.
    private string Dms(double value, string hemisphere)
    {
        var total = (long)Math.Round(Math.Abs(value) * 3600, MidpointRounding.AwayFromZero);
        return text.T("%@°%@′%@″%@", (total / 3600).ToString("0", Culture), (total / 60 % 60).ToString("00", Culture),
            (total % 60).ToString("00", Culture), hemisphere);
    }

    public SpeedUnit Resolve(SpeedUnit? unit) => unit ?? display.DefaultSpeedUnit;
    public TemperatureUnit Resolve(TemperatureUnit? unit) => unit ?? display.DefaultTemperatureUnit;

    /// A zone by its offset at that moment, as the Apple apps label it: "GMT", "GMT+9", "GMT+5:30", "GMT-3".
    public static string ZoneLabel(DateTimeZone zone, Instant at)
    {
        var offset = zone.GetUtcOffset(at);
        if (offset == Offset.Zero) return "GMT";
        var minutes = Math.Abs(offset.Seconds) / 60;
        var sign = offset.Seconds < 0 ? "-" : "+";
        return minutes % 60 == 0 ? $"GMT{sign}{minutes / 60}" : $"GMT{sign}{minutes / 60}:{minutes % 60:00}";
    }

    /// The zone to show a place's times in.
    public static DateTimeZone DisplayZone(DateTimeZone placeZone, TimeDisplay timeDisplay) =>
        timeDisplay == TimeDisplay.Utc ? DateTimeZone.Utc : placeZone;

    /// Which zone the times are in: "Times are UTC.", the place's zone when its clock differs from the PC's, or null.
    public string? TimeZoneNote(DateTimeZone placeZone, TimeDisplay timeDisplay, double now)
    {
        if (timeDisplay == TimeDisplay.Utc) return text["Times are UTC."];
        var instant = NightCalendar.ToInstant(now);
        if (placeZone.GetUtcOffset(instant) == display.DeviceOffset(instant)) return null;
        return text.T("Times are the place’s local time (%@).", placeZone.GetZoneInterval(instant).Name);
    }
}

public enum NightScoreKind { Planetary, DeepSky }

/// The words behind scores and nights: rating labels, reasons, the darkness and Moon lines.
public sealed class ScoreText(Text text, Formats formats)
{
    public string KindName(NightScoreKind kind) => kind == NightScoreKind.Planetary ? text["Planetary"] : text["Deep sky"];

    public string RatingLabel(Core.Models.Rating rating) => rating switch
    {
        Core.Models.Rating.Bad => text["Bad"],
        Core.Models.Rating.Poor => text["Poor"],
        Core.Models.Rating.Fair => text["Fair"],
        Core.Models.Rating.Good => text["Good"],
        _ => text["Excellent"],
    };

    /// "4 of 5", for screen readers.
    public string Dots(Core.Models.Rating rating) => text.T("%lld of 5", (int)rating);

    /// The short reason behind a score (`LimitingFactorText`).
    public string Reason(LimitingFactor factor, NightScoreKind kind, SpeedUnit speedUnit) => factor.Kind switch
    {
        FactorKind.Cloud => text.T("Cloud %lld%%", (int)factor.Value),
        FactorKind.Seeing => text["Turbulent air"],
        FactorKind.JetStream => text.T("Jet stream %@", formats.Speed(factor.Value, speedUnit)),
        FactorKind.Gusts => text.T("Gusts %@", formats.Speed(factor.Value, speedUnit)),
        FactorKind.Cooling => text["Rapid cooling"],
        FactorKind.Transparency => text["Poor transparency"],
        FactorKind.Haze => text.T("Smoke/haze (AOD %@)", formats.Aod(factor.Value)),
        FactorKind.Twilight => text["Twilight"],
        FactorKind.Moon => text.T("Moon %lld%%", (int)factor.Value),
        FactorKind.LightPollution => text.T("Light pollution (Bortle %lld)", (int)factor.Value),
        FactorKind.NoObservingWindow => text["No observing window"],
        _ => kind == NightScoreKind.Planetary ? text["Clear and steady"] : text["Clear and dark"],
    };

    /// How dark the night gets, e.g. "Dark 18:02–05:41".
    public string Darkness(NightWindow window, bool isTonight, DateTimeZone zone)
    {
        if (window.DarkInterval is not { } interval || window.Darkness == Core.Astronomy.Darkness.None)
            return isTonight ? text["No darkness tonight"] : text["No darkness"];
        var times = formats.Range(interval, zone);
        return window.Darkness == Core.Astronomy.Darkness.Astronomical
            ? text.T("Dark %@", times)
            : text.T("No full darkness · nautical twilight %@", times);
    }

    /// The whole night's Moon, e.g. "Moon 78% · rises 21:40 · sets 09:12".
    public string MoonDetail(MoonNight moon, DateTimeZone zone)
    {
        if (moon.Illumination is not { } illumination) return text["Moon below horizon all night"];
        var percent = formats.Percent(illumination);
        if (moon.Events.Count == 0) return text.T("Moon %@ · up all night", percent);
        return text.T("Moon %@ · %@", percent, string.Join(" · ", moon.Events.Select(e => MoonEventText(e, zone))));
    }

    /// Tonight's card: the first rise or set after dusk, or null when the Moon stays down while it is dark.
    public string? MoonTonight(MoonNight moon, Interval? dark, DateTimeZone zone)
    {
        if (dark is not { } d || !moon.IsUpDuring(d) || moon.Illumination is not { } illumination) return null;
        var percent = formats.Percent(illumination);
        return moon.NextEvent(d.Start) is { } next
            ? text.T("Moon %@ · %@", percent, MoonEventText(next, zone))
            : text.T("Moon %@ · up all night", percent);
    }

    private string MoonEventText(MoonEvent e, DateTimeZone zone) =>
        text.T(e.Kind == MoonEventKind.Rise ? "rises %@" : "sets %@", formats.Time(e.Time, zone));
}
