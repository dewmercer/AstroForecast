// windows/AstroForecast.ViewModels/Formats.cs
//
// Purpose:
//   Display formatting for times, dates, units and coordinates, and the words behind scores.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Seeing;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.ViewModels;

/// <summary>The PC's culture (number, date and time formats) and its clock's UTC offset at an instant.</summary>
/// <param name="Culture">The culture numbers, dates and times are written in.</param>
/// <param name="DeviceOffset">The PC clock's UTC offset at an instant.</param>
public sealed record DisplayContext(CultureInfo Culture, Func<Instant, Offset> DeviceOffset)
{
    /// <summary>The PC's current culture and clock.</summary>
    public static DisplayContext Current => new(CultureInfo.CurrentCulture,
        instant => Offset.FromTimeSpan(TimeZoneInfo.Local.GetUtcOffset(instant.ToDateTimeOffset())));

    /// <summary>The region's usual units, as the Mac's "Automatic": mph in the US and UK, °F in the US.</summary>
    public SpeedUnit DefaultSpeedUnit => Region is "US" or "LR" or "MM" or "GB" ? SpeedUnit.MilesPerHour : SpeedUnit.KilometersPerHour;
    /// <summary>The locale's usual temperature unit. <c>AppSettings</c> resolves "Automatic" with it.</summary>
    public TemperatureUnit DefaultTemperatureUnit => Region is "US" or "LR" or "MM" ? TemperatureUnit.Fahrenheit : TemperatureUnit.Celsius;

    /// <summary>The culture's two-letter region code, or empty when there is none.</summary>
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

/// <summary>
/// Display formatting for times, nights and units: a port of the Mac <c>Formatters</c>. Times use the chosen clock, or
/// the culture's (Windows' time format) when none is chosen.
/// </summary>
/// <param name="text">The text lookup.</param>
/// <param name="display">The PC's culture and clock offset.</param>
/// <param name="clock">The chosen clock, or null to follow the culture.</param>
public sealed class Formats(Text text, DisplayContext display, ClockFormat? clock = null)
{
    /// <summary>The culture numbers and times are written in.</summary>
    private CultureInfo Culture => text.Culture;
    /// <summary>Whether times show on a 12-hour clock.</summary>
    private bool Uses12Hour => Is12Hour(clock, Culture);

    /// <summary>
    /// Whether times show on a 12-hour clock: the chosen clock, else the culture's short time pattern.
    /// </summary>
    /// <param name="clock">The chosen clock, or null to follow the culture.</param>
    /// <param name="culture">The culture.</param>
    /// <returns>True for a 12-hour clock.</returns>
    public static bool Is12Hour(ClockFormat? clock, CultureInfo culture) => clock switch
    {
        ClockFormat.TwelveHour => true,
        ClockFormat.TwentyFourHour => false,
        _ => culture.DateTimeFormat.ShortTimePattern.Contains('h'),
    };

    /// <summary>A moment as local time in a zone, in a .NET format pattern.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <param name="pattern">The .NET date and time format pattern.</param>
    /// <returns>The formatted time.</returns>
    private string Local(double time, DateTimeZone zone, string pattern) =>
        NightCalendar.ToInstant(time).InZone(zone).LocalDateTime.ToDateTimeUnspecified().ToString(pattern, Culture);

    /// <summary>Hour and minute with two-digit hours, e.g. "06:00" or "06:00 AM".</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The time, e.g. "06:00".</returns>
    public string Time(double time, DateTimeZone zone) => Local(time, zone, Uses12Hour ? "hh:mm tt" : "HH:mm");

    /// <summary>The hour alone, for grid headers, e.g. "18" or "6 PM".</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The hour.</returns>
    public string Hour(double time, DateTimeZone zone) => Local(time, zone, Uses12Hour ? "h tt" : "HH");

    /// <summary>"18:02–05:41".</summary>
    /// <param name="interval">The span.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The range.</returns>
    public string Range(Interval interval, DateTimeZone zone) => text.T("%@–%@", Time(interval.Start, zone), Time(interval.End, zone));

    /// <summary>"Best window 01:00–04:00", flagged when the window is only about an hour.</summary>
    /// <param name="window">The night.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The label.</returns>
    public string BestWindow(Interval window, DateTimeZone zone) =>
        window.Duration < 2 * 3600
            ? text.T("Best window %@ (1 h only)", Range(window, zone))
            : text.T("Best window %@", Range(window, zone));

    /// <summary>
    /// The evening date, e.g. "Tue 9 Dec", prefixed "Tonight · " for the first night. From midnight the first night is
    /// "This Morning" with the morning's own date, e.g. "This Morning · Wed 10 Dec".
    /// </summary>
    /// <param name="window">The night.</param>
    /// <param name="isTonight">Whether it is tonight.</param>
    /// <param name="now">The current time, Unix seconds.</param>
    /// <returns>The title.</returns>
    public string NightTitle(NightWindow window, bool isTonight, double now)
    {
        var monthFirst = Culture.DateTimeFormat.MonthDayPattern.TrimStart().StartsWith('M');
        var isMorning = isTonight && window.IsMorning(now);
        var date = Local(isMorning ? window.End : window.Start, window.TimeZone, monthFirst ? "ddd MMM d" : "ddd d MMM");
        if (isMorning) return text.T("This Morning · %@", date);
        return isTonight ? text.T("Tonight · %@", date) : date;
    }

    /// <summary>A calendar date, e.g. "Mon 14 Dec".</summary>
    /// <param name="date">The date.</param>
    /// <returns>The date.</returns>
    public string Day(LocalDate date)
    {
        var monthFirst = Culture.DateTimeFormat.MonthDayPattern.TrimStart().StartsWith('M');
        return date.ToString(monthFirst ? "ddd MMM d" : "ddd d MMM", Culture);
    }

    /// <summary>A date and time, for the offline banner, e.g. "Tue 9 Dec 14:05".</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The date and time.</returns>
    public string DateTime(double time, DateTimeZone zone) =>
        NightTitle(new NightWindow(default, time, time, zone, Darkness.None, null, []), false, time) + " " + Time(time, zone);

    /// <summary>A speed given in m/s, in another unit.</summary>
    /// <param name="metersPerSecond">The speed, m/s.</param>
    /// <param name="unit">The unit.</param>
    /// <returns>The speed in that unit.</returns>
    public static double Convert(double metersPerSecond, SpeedUnit unit) => unit switch
    {
        SpeedUnit.KilometersPerHour => metersPerSecond * 3.6,
        SpeedUnit.MilesPerHour => metersPerSecond / 0.44704,
        SpeedUnit.Knots => metersPerSecond * 3600 / 1852,
        _ => metersPerSecond,
    };

    /// <summary>A temperature given in °C, in another unit.</summary>
    /// <param name="celsius">The temperature, °C.</param>
    /// <param name="unit">The unit.</param>
    /// <returns>The temperature in that unit.</returns>
    public static double Convert(double celsius, TemperatureUnit unit) =>
        unit == TemperatureUnit.Fahrenheit ? celsius * 9 / 5 + 32 : celsius;

    /// <summary>
    /// The unit's standard abbreviation, e.g. "mph", "km/h", "m/s", "kn" or "°C". These symbols are used
    /// internationally; ICU's short names are less familiar ("mi/hr" in en_US).
    /// </summary>
    /// <param name="unit">The unit.</param>
    /// <returns>Its symbol.</returns>
    public static string UnitName(SpeedUnit unit) => unit switch
    {
        SpeedUnit.KilometersPerHour => "km/h",
        SpeedUnit.MilesPerHour => "mph",
        SpeedUnit.Knots => "kn",
        _ => "m/s",
    };

    /// <summary>The unit's symbol: "°C" or "°F".</summary>
    /// <param name="unit">The unit.</param>
    /// <returns>Its symbol.</returns>
    public static string UnitName(TemperatureUnit unit) => unit == TemperatureUnit.Fahrenheit ? "°F" : "°C";

    /// <summary>A whole number, rounded half away from zero like the Mac.</summary>
    /// <param name="value">The number.</param>
    /// <returns>The rounded number, without decimals.</returns>
    public string Whole(double value) => Math.Round(value, MidpointRounding.AwayFromZero).ToString("0", Culture);

    /// <summary>A speed in <c>unit</c> as a bare whole number, for grid cells whose row names the unit.</summary>
    /// <param name="metersPerSecond">The speed, m/s.</param>
    /// <param name="unit">The unit.</param>
    /// <returns>The number.</returns>
    public string SpeedValue(double metersPerSecond, SpeedUnit unit) => Whole(Convert(metersPerSecond, unit));
    /// <summary>
    /// A speed given in m/s, converted to <c>unit</c> and rounded to a whole number, e.g. "36 km/h".
    /// </summary>
    /// <param name="metersPerSecond">The speed, m/s.</param>
    /// <param name="unit">The unit to show.</param>
    /// <returns>The speed with its unit.</returns>
    public string Speed(double metersPerSecond, SpeedUnit unit) => SpeedValue(metersPerSecond, unit) + " " + UnitName(unit);
    /// <summary>
    /// A temperature in <c>unit</c> as a bare whole number, for grid cells whose row names the unit.
    /// </summary>
    /// <param name="celsius">The temperature, °C.</param>
    /// <param name="unit">The unit.</param>
    /// <returns>The number.</returns>
    public string TemperatureValue(double celsius, TemperatureUnit unit) => Whole(Convert(celsius, unit));

    /// <summary>"32°".</summary>
    /// <param name="value">The angle, degrees.</param>
    /// <returns>The whole degrees with a degree sign.</returns>
    public string Degrees(double value) => Whole(value) + "°";

    /// <summary>A 0–1 fraction as a whole percentage, e.g. "78%" ("78 %" in French).</summary>
    /// <param name="fraction">The fraction, 0...1.</param>
    /// <returns>The percentage.</returns>
    public string Percent(double fraction) =>
        (Math.Round(fraction * 100, MidpointRounding.AwayFromZero) / 100).ToString("P0", Culture);

    /// <summary>An aerosol optical depth to one decimal place, e.g. "1.2".</summary>
    /// <param name="value">The aerosol optical depth.</param>
    /// <returns>The AOD to one decimal place.</returns>
    public string Aod(double value) => Math.Round(value, 1, MidpointRounding.AwayFromZero).ToString("0.0", Culture);

    /// <summary>"≈1.0–1.5″".</summary>
    /// <param name="min">The lower bound, arcseconds.</param>
    /// <param name="max">The upper bound, arcseconds.</param>
    /// <returns>The range with a leading "≈" and an arcsecond mark.</returns>
    public string Arcseconds(double min, double max) => text.T("≈%@–%@″", min.ToString("0.0", Culture), max.ToString("0.0", Culture));

    /// <summary>"51.51°, -0.13°" or "51°30′26″N, 0°07′39″W", as the Mac's <c>Formatters.coordinate</c>.</summary>
    /// <param name="coordinate">The place.</param>
    /// <param name="format">Decimal or degrees-minutes-seconds.</param>
    /// <returns>The coordinate.</returns>
    public string Coordinate(Core.Models.Coordinate coordinate, CoordinateFormat format)
    {
        if (format == CoordinateFormat.Decimal)
            return text.T("%@°, %@°", coordinate.Latitude.ToString("0.00", Culture), coordinate.Longitude.ToString("0.00", Culture));
        return text.T("%@, %@",
            Dms(coordinate.Latitude, coordinate.Latitude < 0 ? text["S"] : text["N"]),
            Dms(coordinate.Longitude, coordinate.Longitude < 0 ? text["W"] : text["E"]));
    }

    /// <summary>One component rounded to the nearest second, so 59.6″ carries into the minutes.</summary>
    /// <param name="value">The latitude or longitude, degrees.</param>
    /// <param name="hemisphere">The compass letter.</param>
    /// <returns>e.g. "51°30′26″N".</returns>
    private string Dms(double value, string hemisphere)
    {
        var total = (long)Math.Round(Math.Abs(value) * 3600, MidpointRounding.AwayFromZero);
        return text.T("%@°%@′%@″%@", (total / 3600).ToString("0", Culture), (total / 60 % 60).ToString("00", Culture),
            (total % 60).ToString("00", Culture), hemisphere);
    }

    /// <summary>The speed unit in use: the chosen one, or the region's.</summary>
    /// <param name="unit">The unit.</param>
    /// <returns>The unit.</returns>
    public SpeedUnit Resolve(SpeedUnit? unit) => unit ?? display.DefaultSpeedUnit;
    /// <summary>The temperature unit in use: the chosen one, or the region's.</summary>
    /// <param name="unit">The unit.</param>
    /// <returns>The unit.</returns>
    public TemperatureUnit Resolve(TemperatureUnit? unit) => unit ?? display.DefaultTemperatureUnit;

    /// <summary>
    /// A zone by its offset at that moment, as the Apple apps label it: "GMT", "GMT+9", "GMT+5:30", "GMT-3".
    /// </summary>
    /// <param name="zone">The zone times are shown in.</param>
    /// <param name="at">The moment the offset is taken at.</param>
    /// <returns>The label.</returns>
    public static string ZoneLabel(DateTimeZone zone, Instant at)
    {
        var offset = zone.GetUtcOffset(at);
        if (offset == Offset.Zero) return "GMT";
        var minutes = Math.Abs(offset.Seconds) / 60;
        var sign = offset.Seconds < 0 ? "-" : "+";
        return minutes % 60 == 0 ? $"GMT{sign}{minutes / 60}" : $"GMT{sign}{minutes / 60}:{minutes % 60:00}";
    }

    /// <summary>The zone to show a place's times in.</summary>
    /// <param name="placeZone">The place's time zone.</param>
    /// <param name="timeDisplay">Local or UTC times.</param>
    /// <returns>The zone.</returns>
    public static DateTimeZone DisplayZone(DateTimeZone placeZone, TimeDisplay timeDisplay) =>
        timeDisplay == TimeDisplay.Utc ? DateTimeZone.Utc : placeZone;

    /// <summary>
    /// Which zone the times are in: "Times are UTC.", the place's zone when its clock differs from the PC's, or null.
    /// </summary>
    /// <param name="placeZone">The place's time zone.</param>
    /// <param name="timeDisplay">Local or UTC times.</param>
    /// <param name="now">The current time, Unix seconds.</param>
    /// <returns>The note, or null when the PC's clock matches the place's.</returns>
    public string? TimeZoneNote(DateTimeZone placeZone, TimeDisplay timeDisplay, double now)
    {
        if (timeDisplay == TimeDisplay.Utc) return text["Times are UTC."];
        var instant = NightCalendar.ToInstant(now);
        if (placeZone.GetUtcOffset(instant) == display.DeviceOffset(instant)) return null;
        return text.T("Times are the place’s local time (%@).", placeZone.GetZoneInterval(instant).Name);
    }
}

/// <summary>
/// Which of a night's two scores is shown. (The Kit's <c>ScoreKind</c> also has <c>.either</c>, for notifications.)
/// </summary>
public enum NightScoreKind
{
    /// <summary>The planetary score.</summary>
    Planetary,
    /// <summary>The deep-sky score.</summary>
    DeepSky,
}

/// <summary>The words behind scores and nights: rating labels, reasons, the darkness and Moon lines.</summary>
/// <param name="text">The text lookup.</param>
/// <param name="formats">The number and time formatters.</param>
public sealed class ScoreText(Text text, Formats formats)
{
    /// <summary>The score's name: Planetary or Deep sky.</summary>
    /// <param name="kind">Which score.</param>
    /// <returns>The name.</returns>
    public string KindName(NightScoreKind kind) => kind == NightScoreKind.Planetary ? text["Planetary"] : text["Deep sky"];

    /// <summary>The rating's word: Bad, Poor, Fair, Good or Excellent.</summary>
    /// <param name="rating">The rating.</param>
    /// <returns>The word.</returns>
    public string RatingLabel(Core.Models.Rating rating) => rating switch
    {
        Core.Models.Rating.Bad => text["Bad"],
        Core.Models.Rating.Poor => text["Poor"],
        Core.Models.Rating.Fair => text["Fair"],
        Core.Models.Rating.Good => text["Good"],
        _ => text["Excellent"],
    };

    /// <summary>"4 of 5", for screen readers.</summary>
    /// <param name="rating">The rating.</param>
    /// <returns>The text read out.</returns>
    public string Dots(Core.Models.Rating rating) => text.T("%lld of 5", (int)rating);

    /// <summary>The short reason behind a score (<c>LimitingFactorText</c>).</summary>
    /// <param name="factor">What limited the score.</param>
    /// <param name="kind">Which score.</param>
    /// <param name="speedUnit">The wind-speed unit.</param>
    /// <returns>The reason, e.g. "Cloud 80%".</returns>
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

    /// <summary>How dark the night gets, e.g. "Dark 18:02–05:41".</summary>
    /// <param name="window">The night.</param>
    /// <param name="isTonight">Whether it is tonight.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <param name="now">The current time, Unix seconds.</param>
    /// <returns>The text.</returns>
    public string Darkness(NightWindow window, bool isTonight, DateTimeZone zone, double now)
    {
        if (window.DarkInterval is not { } interval || window.Darkness == Core.Astronomy.Darkness.None)
            // After midnight the plain wording: "tonight" would read as the coming evening.
            return isTonight && !window.IsMorning(now) ? text["No darkness tonight"] : text["No darkness"];
        var times = formats.Range(interval, zone);
        return window.Darkness == Core.Astronomy.Darkness.Astronomical
            ? text.T("Dark %@", times)
            : text.T("No full darkness · nautical twilight %@", times);
    }

    /// <summary>The whole night's Moon, e.g. "Moon 78% · rises 21:40 · sets 09:12".</summary>
    /// <param name="moon">The night's Moon.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The line.</returns>
    public string MoonDetail(MoonNight moon, DateTimeZone zone)
    {
        if (moon.Illumination is not { } illumination) return text["Moon below horizon all night"];
        var percent = formats.Percent(illumination);
        if (moon.Events.Count == 0) return text.T("Moon %@ · up all night", percent);
        return text.T("Moon %@ · %@", percent, string.Join(" · ", moon.Events.Select(e => MoonEventText(e, zone))));
    }

    /// <summary>
    /// Tonight's card: the first rise or set after dusk, or null when the Moon stays down while it is dark.
    /// </summary>
    /// <param name="moon">The night's Moon.</param>
    /// <param name="dark">The dark span, or null.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The line, or null.</returns>
    public string? MoonTonight(MoonNight moon, Interval? dark, DateTimeZone zone)
    {
        if (dark is not { } d || !moon.IsUpDuring(d) || moon.Illumination is not { } illumination) return null;
        var percent = formats.Percent(illumination);
        return moon.NextEvent(d.Start) is { } next
            ? text.T("Moon %@ · %@", percent, MoonEventText(next, zone))
            : text.T("Moon %@ · up all night", percent);
    }

    /// <summary>A rise or set, e.g. "rises 21:40".</summary>
    /// <param name="e">The event.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The text.</returns>
    private string MoonEventText(MoonEvent e, DateTimeZone zone) =>
        text.T(e.Kind == MoonEventKind.Rise ? "rises %@" : "sets %@", formats.Time(e.Time, zone));
}
