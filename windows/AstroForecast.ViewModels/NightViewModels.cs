// windows/AstroForecast.ViewModels/NightViewModels.cs
//
// Purpose:
//   The view models for a night's card, its detail and the hourly grid.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.Sky;
using AstroForecast.Core.Models;
using NodaTime;

namespace AstroForecast.ViewModels;

/// <summary>Everything a night's text needs: the strings, formats, units and display zone.</summary>
/// <param name="text">The text lookup.</param>
/// <param name="formats">The number and time formatters.</param>
/// <param name="scores">The score wording.</param>
/// <param name="settings">The app settings.</param>
/// <param name="now">The current time, Unix seconds.</param>
public sealed class NightPresenter(Text text, Formats formats, ScoreText scores, AppSettings settings, double now)
{
    /// <summary>The text lookup.</summary>
    public Text Text { get; } = text;
    /// <summary>The number and time formatters.</summary>
    public Formats Formats { get; } = formats;
    /// <summary>The score wording.</summary>
    public ScoreText Scores { get; } = scores;
    /// <summary>The app settings.</summary>
    public AppSettings Settings { get; } = settings;
    /// <summary>The current time, Unix seconds.</summary>
    public double Now { get; } = now;
    /// <summary>The wind-speed unit in use.</summary>
    public SpeedUnit SpeedUnit => Formats.Resolve(Settings.SpeedUnit);
    /// <summary>The temperature unit in use.</summary>
    public TemperatureUnit TemperatureUnit => Formats.Resolve(Settings.TemperatureUnit);

    /// <summary>The zone a night's times are shown in: the place's, or UTC.</summary>
    /// <param name="night">The night.</param>
    /// <returns>The zone.</returns>
    public DateTimeZone Zone(NightForecast night) => Formats.DisplayZone(night.Window.TimeZone, Settings.TimeDisplay);

    /// <summary>One score's line for a night.</summary>
    /// <param name="night">The night.</param>
    /// <param name="kind">Which score.</param>
    /// <returns>The line.</returns>
    public ScoreLineViewModel Line(NightForecast night, NightScoreKind kind)
    {
        var score = kind == NightScoreKind.Planetary ? night.Planetary : night.DeepSky;
        var confidence = kind == NightScoreKind.Planetary ? night.SeeingConfidence : night.Confidence;
        // An all-Bad night has no window worth suggesting.
        var window = score.Window is { } w && score.Rating > Rating.Bad ? Formats.BestWindow(w, Zone(night)) : null;
        return new ScoreLineViewModel(kind, Scores.KindName(kind), (int)score.Rating, Scores.RatingLabel(score.Rating),
            Scores.Dots(score.Rating), Scores.Reason(score.LimitingFactor, kind, SpeedUnit), window, confidence == Confidence.Low);
    }
}

/// <summary>One score: "Planetary ●●●●○ Good", its reason and best window, faded when confidence is low.</summary>
/// <param name="Kind">Which score.</param>
/// <param name="Name">The score's name.</param>
/// <param name="Rating">The rating, 1–5.</param>
/// <param name="RatingLabel">The rating's word.</param>
/// <param name="DotsLabel">The rating read out, e.g. "4 of 5".</param>
/// <param name="Reason">What limits the score.</param>
/// <param name="BestWindow">The best window, or null when the score is Bad.</param>
/// <param name="IsFaded">Whether confidence is low.</param>
public sealed record ScoreLineViewModel(
    NightScoreKind Kind, string Name, int Rating, string RatingLabel, string DotsLabel, string Reason, string? BestWindow,
    bool IsFaded);

/// <summary>A night in the list: tonight's card (with the darkness and Moon lines) or a later night's row.</summary>
public sealed class NightCardViewModel
{
    /// <summary>Words a night for the list.</summary>
    /// <param name="night">The night.</param>
    /// <param name="isTonight">Whether it is tonight.</param>
    /// <param name="p">The presenter.</param>
    public NightCardViewModel(NightForecast night, bool isTonight, NightPresenter p)
    {
        Night = night;
        IsTonight = isTonight;
        IsMorning = isTonight && night.Window.IsMorning(p.Now);
        var zone = p.Zone(night);
        Title = p.Formats.NightTitle(night.Window, isTonight, p.Now);
        DarknessLine = p.Scores.Darkness(night.Window, isTonight, zone, p.Now);
        MoonLine = isTonight ? p.Scores.MoonTonight(night.Moon, night.Window.DarkInterval, zone) : null;
        Planetary = p.Line(night, NightScoreKind.Planetary);
        DeepSky = p.Line(night, NightScoreKind.DeepSky);
        IsLowConfidence = night.Confidence == Confidence.Low || night.SeeingConfidence == Confidence.Low;
        LowConfidenceText = !IsLowConfidence ? null
            : night.ModelsDisagree ? p.Text["Models disagree"] : p.Text["Low confidence"];
        NoHoursText = night.Hours.Count == 0 ? p.Text["No dark hours left to forecast"] : null;
        TimeZoneNote = isTonight ? p.Formats.TimeZoneNote(night.Window.TimeZone, p.Settings.TimeDisplay, p.Now) : null;
    }

    /// <summary>The night.</summary>
    public NightForecast Night { get; }
    /// <summary>The night's id (its window start).</summary>
    public double Id => Night.Id;
    /// <summary>Whether it is tonight.</summary>
    public bool IsTonight { get; }
    /// <summary>Whether it is tonight and past midnight, so its title says "This Morning".</summary>
    public bool IsMorning { get; }
    /// <summary>Whether the night has dark hours.</summary>
    public bool HasHours => Night.Hours.Count > 0;
    /// <summary>"Tonight · Tue 9 Dec", "This Morning · Wed 10 Dec" or the date.</summary>
    public string Title { get; }
    /// <summary>How dark the night gets.</summary>
    public string DarknessLine { get; }
    /// <summary>Tonight's Moon line, or null.</summary>
    public string? MoonLine { get; }
    /// <summary>The planetary score.</summary>
    public ScoreLineViewModel Planetary { get; }
    /// <summary>The deep-sky score.</summary>
    public ScoreLineViewModel DeepSky { get; }
    /// <summary>Whether either score has low confidence.</summary>
    public bool IsLowConfidence { get; }
    /// <summary>"Models disagree" or "Low confidence", or null.</summary>
    public string? LowConfidenceText { get; }
    /// <summary>Shown when the night has no dark hours left, or null.</summary>
    public string? NoHoursText { get; }
    /// <summary>
    /// Which zone the times are in: "Times are UTC." in UTC mode, else the place's zone when it differs from the
    /// PC's. Shows nothing when the times are simply the PC's local time.
    /// </summary>
    public string? TimeZoneNote { get; }
}

/// <summary>The hourly grid's rows, in the Mac grid's order.</summary>
public enum GridRowKind
{
    /// <summary>The hour, both scores, the cloud layers, seeing, transparency and haze.</summary>
    Hour, Planetary, DeepSky, Cloud, CloudLow, CloudMid, CloudHigh, Seeing, Transparency, Haze,
    /// <summary>The jet stream, wind, temperature, dew point, the Moon and dew on optics.</summary>
    JetStream, Wind, Temperature, DewPoint, MoonAltitude, MoonIllumination, Dew,
}

/// <summary>One row of the hourly grid.</summary>
/// <param name="Kind">Which score.</param>
/// <param name="Title">The row's label.</param>
/// <param name="IsFaded">Whether confidence is low.</param>
public sealed record GridRow(GridRowKind Kind, string Title, bool IsFaded);

/// <summary>
/// One cell. <c>Rating</c> (1–5) colours a score; <c>Shade</c> is a white overlay's opacity (cloud and haze);
/// <c>IsPlaceholder</c> marks "–"; <c>IsDew</c> shows the dew symbol; <c>Tooltip</c> holds the seeing range.
/// </summary>
/// <param name="Text">The cell's text.</param>
/// <param name="Rating">The rating, 1–5.</param>
/// <param name="IsHighlighted">Whether the hour is in the score's best window.</param>
/// <param name="Shade">The white overlay's opacity, 0–1.</param>
/// <param name="IsPlaceholder">Whether the cell shows "–" for missing data.</param>
/// <param name="IsDew">Whether to show the dew symbol.</param>
/// <param name="Tooltip">The seeing range, or null.</param>
public sealed record GridCell(string Text, int? Rating = null, bool IsHighlighted = false, double Shade = 0,
    bool IsPlaceholder = false, bool IsDew = false, string? Tooltip = null);

/// <summary>
/// One hour's column. <c>TwilightShade</c> is the blue tint's opacity: 0.22 while the Sun is above −12°, 0.11 above
/// −18°. <c>IsInWindows</c> is false for an hour outside the observation windows (dimmed); <c>ShowsWindowBar</c> marks
/// the hours in them when any are set. <c>IsScored</c> marks an hour a night score was computed from (framed);
/// <c>FramedBefore</c> and <c>FramedAfter</c> say whether the neighbouring column is framed too, so one frame runs
/// around each run of them.
/// </summary>
/// <param name="Time">The hour's start, Unix seconds.</param>
/// <param name="TwilightShade">The twilight tint's opacity.</param>
/// <param name="Cells">The column's cells, one per row.</param>
/// <param name="IsInWindows">Whether the hour is in an observation window.</param>
/// <param name="ShowsWindowBar">Whether to draw the window bar.</param>
/// <param name="IsScored">Whether a score was computed from the hour.</param>
/// <param name="FramedBefore">Whether the hour before is framed (so this one has no leading edge).</param>
/// <param name="FramedAfter">Whether the hour after is framed (so this one has no trailing edge).</param>
/// <param name="AccessibilityValue">What a screen reader adds for the hour, or null.</param>
public sealed record GridColumn(double Time, double TwilightShade, IReadOnlyList<GridCell> Cells, bool IsInWindows = true,
    bool ShowsWindowBar = false, bool IsScored = false, bool FramedBefore = false, bool FramedAfter = false,
    string? AccessibilityValue = null);

/// <summary>The night detail: header lines, both scores in full, the hourly grid and its legend.</summary>
public sealed class NightDetailViewModel
{
    /// <summary>Words a night's detail.</summary>
    /// <param name="night">The night.</param>
    /// <param name="isTonight">Whether it is tonight.</param>
    /// <param name="p">The presenter.</param>
    /// <param name="place">The place, for "What's up" and sharing; null leaves those out.</param>
    public NightDetailViewModel(NightForecast night, bool isTonight, NightPresenter p, Place? place = null)
    {
        Night = night;
        if (place is not null)
        {
            var sky = new SkyText(p.Text, p.Formats);
            SkyHeading = p.Text["What's up"];
            Sky = sky.Lines(SkyCache.Shared.Sky(night.Window, place.Coordinate), night.Window.EveningDate, p.Zone(night));
            ShareText = ForecastShareText.Text(night, isTonight, place.Name, p);
        }
        var zone = p.Zone(night);
        Title = p.Formats.NightTitle(night.Window, isTonight, p.Now);
        DarknessLine = p.Scores.Darkness(night.Window, isTonight, zone, p.Now);
        MoonLine = p.Scores.MoonDetail(night.Moon, zone);
        Planetary = p.Line(night, NightScoreKind.Planetary);
        DeepSky = p.Line(night, NightScoreKind.DeepSky);
        LowConfidenceText = night.ModelsDisagree && night.CloudSpread is { } spread
            ? p.Text.T("The weather models disagree on cloud: %lld points apart on average.", (int)Math.Round(spread))
            : night.Confidence == Confidence.Low || night.SeeingConfidence == Confidence.Low ? p.Text["Low confidence"] : null;
        TimeZoneNote = p.Formats.TimeZoneNote(night.Window.TimeZone, p.Settings.TimeDisplay, p.Now);
        Rows = RowsFor(p.Text, p.SpeedUnit, p.TemperatureUnit)
            .Select(r => r with { IsFaded = Fades(r.Kind, night) }).ToList();
        var rating = p.Settings.NightRating;
        var hasWindows = rating.Windows.Count > 0;
        var scored = night.Hours.Select(h => IsScored(h, night)).ToList();
        Columns = night.Hours.Select((hour, i) =>
        {
            var inWindows = rating.IsInWindows(hour.Time, night.Window.TimeZone);
            return Column(hour, night, zone, p) with
            {
                IsInWindows = inWindows,
                ShowsWindowBar = hasWindows && inWindows,
                IsScored = scored[i],
                FramedBefore = i > 0 && scored[i - 1],
                FramedAfter = i < scored.Count - 1 && scored[i + 1],
                AccessibilityValue = scored[i] ? p.Text["Used for the score"]
                    : hasWindows && !inWindows ? p.Text["Outside your observation windows"] : null,
            };
        }).ToList();
        HasObservationWindows = hasWindows;
        Legend =
        [
            p.Text["Framed columns are the hours the scores were computed from; each score’s own hours are highlighted. Shaded columns are twilight."],
            p.Text["Seeing is a forecast estimate. Point to a seeing value for its likely range in arcseconds."],
        ];
        WindowLegend = hasWindows
            ? p.Text["The bar marks your observation windows. Dimmed hours are outside them and don’t count toward the scores."] : null;
        TwilightLegend = rating.IgnoreTwilight ? p.Text["Twilight hours don’t count toward the scores."] : null;
        DewLegend = night.Hours.Any(h => h.DewRisk)
            ? p.Text["Dew likely on optics: air near its dew point with light wind. Use a dew heater or shield."] : null;
    }

    /// <summary>The night.</summary>
    public NightForecast Night { get; }
    /// <summary>"What's up": an eclipse, the planets, the meteor showers; empty without a place.</summary>
    public string? SkyHeading { get; }
    /// <summary>"What's up" lines, empty without a place.</summary>
    public IReadOnlyList<SkyLine> Sky { get; } = [];
    /// <summary>The night as text, for the clipboard.</summary>
    public string? ShareText { get; }
    /// <summary>"Tonight · Tue 9 Dec", "This Morning · Wed 10 Dec" or the date.</summary>
    public string Title { get; }
    /// <summary>How dark the night gets.</summary>
    public string DarknessLine { get; }
    /// <summary>The night's Moon line.</summary>
    public string MoonLine { get; }
    /// <summary>The planetary score.</summary>
    public ScoreLineViewModel Planetary { get; }
    /// <summary>The deep-sky score.</summary>
    public ScoreLineViewModel DeepSky { get; }
    /// <summary>Why the night has low confidence, or null.</summary>
    public string? LowConfidenceText { get; }
    /// <summary>
    /// Which zone the times are in: "Times are UTC." in UTC mode, else the place's zone when it differs from the
    /// PC's. Shows nothing when the times are simply the PC's local time.
    /// </summary>
    public string? TimeZoneNote { get; }
    /// <summary>The grid's rows, faded where confidence is low.</summary>
    public IReadOnlyList<GridRow> Rows { get; }
    /// <summary>The grid's columns, one per dark hour.</summary>
    public IReadOnlyList<GridColumn> Columns { get; }
    /// <summary>What the grid's colours, frames, bars and symbols mean.</summary>
    public IReadOnlyList<string> Legend { get; }
    /// <summary>Whether the user has set observation windows, which the grid then marks.</summary>
    public bool HasObservationWindows { get; }
    /// <summary>Explains the window bar and dimming, when windows are set.</summary>
    public string? WindowLegend { get; }
    /// <summary>Shown when twilight is ignored.</summary>
    public string? TwilightLegend { get; }
    /// <summary>Explains the dew symbol, when any hour has dew risk.</summary>
    public string? DewLegend { get; }

    /// <summary>The grid's rows, labelled in the chosen units.</summary>
    /// <param name="text">The text lookup.</param>
    /// <param name="speed">The wind-speed unit.</param>
    /// <param name="temperature">The temperature unit.</param>
    /// <returns>The rows, in order.</returns>
    public static IReadOnlyList<GridRow> RowsFor(Text text, SpeedUnit speed, TemperatureUnit temperature)
    {
        var s = Formats.UnitName(speed);
        var t = Formats.UnitName(temperature);
        return
        [
            new(GridRowKind.Hour, "", false),
            new(GridRowKind.Planetary, text["Planetary"], false),
            new(GridRowKind.DeepSky, text["Deep sky"], false),
            new(GridRowKind.Cloud, text["Cloud"], false),
            new(GridRowKind.CloudLow, text["Low cloud"], false),
            new(GridRowKind.CloudMid, text["Mid cloud"], false),
            new(GridRowKind.CloudHigh, text["High cloud"], false),
            new(GridRowKind.Seeing, text["Seeing"], false),
            new(GridRowKind.Transparency, text["Transparency"], false),
            new(GridRowKind.Haze, text["Haze (AOD)"], false),
            new(GridRowKind.JetStream, text.T("Jet (%@)", s), false),
            new(GridRowKind.Wind, text.T("Wind (%@)", s), false),
            new(GridRowKind.Temperature, text.T("Temp (%@)", t), false),
            new(GridRowKind.DewPoint, text.T("Dew point (%@)", t), false),
            new(GridRowKind.MoonAltitude, text["Moon alt."], false),
            new(GridRowKind.MoonIllumination, text["Moon lit"], false),
            new(GridRowKind.Dew, text["Dew on optics"], false),
        ];
    }

    /// <summary>Seeing-driven rows fade with seeing confidence; everything else with the night's confidence.</summary>
    /// <param name="kind">Which score.</param>
    /// <param name="night">The night.</param>
    /// <returns>True when the row's confidence is low.</returns>
    private static bool Fades(GridRowKind kind, NightForecast night) => kind switch
    {
        GridRowKind.Hour => false,
        GridRowKind.Planetary or GridRowKind.Seeing or GridRowKind.JetStream => night.SeeingConfidence == Confidence.Low,
        _ => night.Confidence == Confidence.Low,
    };

    /// <summary>
    /// Whether the hour is one a night score was computed from: in the planetary or deep-sky score's window (the same
    /// hours whose rating cells are highlighted).
    /// </summary>
    /// <param name="hour">The hour.</param>
    /// <param name="night">The night.</param>
    /// <returns>True when it was scored.</returns>
    private static bool IsScored(HourForecast hour, NightForecast night)
    {
        /// <summary>Whether the hour is in a score's best window, on a night better than Bad.</summary>
        /// <param name="score">One of the night's scores.</param>
        /// <returns>True when it is.</returns>
        bool In(NightScore score) => score.Rating > Rating.Bad && score.Window is { } w && hour.Time >= w.Start && hour.Time < w.End;
        return In(night.Planetary) || In(night.DeepSky);
    }

    /// <summary>
    /// One hour's column: its cells in row order and the twilight tint (the caller adds the window and frame marks).
    /// </summary>
    /// <param name="hour">The hour.</param>
    /// <param name="night">The night.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <param name="p">The presenter.</param>
    /// <returns>The column.</returns>
    private static GridColumn Column(HourForecast hour, NightForecast night, DateTimeZone zone, NightPresenter p)
    {
        var f = p.Formats;
        /// <summary>Whether the hour is in a score's best window, on a night better than Bad.</summary>
        /// <param name="score">One of the night's scores.</param>
        /// <returns>True when it is.</returns>
        bool InWindow(NightScore score) =>
            score.Rating > Rating.Bad && score.Window is { } w && hour.Time >= w.Start && hour.Time < w.End;
        /// <summary>A cell with a rating.</summary>
        /// <param name="rating">The rating.</param>
        /// <param name="highlighted">True inside the best window; false by default.</param>
        /// <param name="tooltip">Its tooltip, or null.</param>
        /// <returns>The cell.</returns>
        GridCell RatingCell(Rating rating, bool highlighted = false, string? tooltip = null) =>
            new(((int)rating).ToString(p.Text.Culture), (int)rating, highlighted, Tooltip: tooltip);
        /// <summary>A cell with a cloud percentage, shaded by how cloudy it is.</summary>
        /// <param name="percent">The cloud cover, percent (0 to 100).</param>
        /// <returns>The cell.</returns>
        GridCell CloudCell(double percent) => new(f.Percent(percent / 100), Shade: 0.32 * Math.Clamp(percent, 0, 100) / 100);
        /// <summary>A cell with a number, or a dash without one.</summary>
        /// <param name="text">The formatted number, or null.</param>
        /// <returns>The cell.</returns>
        GridCell Number(string? text) => text is null ? new GridCell("–", IsPlaceholder: true) : new GridCell(text);

        var w = hour.Weather;
        var cells = new List<GridCell>
        {
            new(f.Hour(hour.Time, zone)),
            RatingCell(hour.Planetary.Rating, InWindow(night.Planetary)),
            RatingCell(hour.DeepSky.Rating, InWindow(night.DeepSky)),
            CloudCell(w.CloudCover),
            CloudCell(w.CloudCoverLow),
            CloudCell(w.CloudCoverMid),
            CloudCell(w.CloudCoverHigh),
            RatingCell(hour.Seeing.Rating, tooltip: f.Arcseconds(hour.Seeing.ArcsecondsMin, hour.Seeing.ArcsecondsMax)),
            RatingCell(hour.Transparency),
            hour.AerosolOpticalDepth is { } aod
                ? new GridCell(f.Aod(aod), Shade: HazeShade(aod))
                : new GridCell("–", IsPlaceholder: true),
            Number(hour.Seeing.JetStreamSpeed is { } jet ? f.SpeedValue(jet, p.SpeedUnit) : null),
            Number(f.SpeedValue(w.WindSpeed10m, p.SpeedUnit)),
            Number(f.TemperatureValue(w.Temperature, p.TemperatureUnit)),
            Number(f.TemperatureValue(w.DewPoint, p.TemperatureUnit)),
            Number(hour.MoonAltitude > 0 ? f.Degrees(hour.MoonAltitude) : null),
            Number(hour.MoonAltitude > 0 ? f.Percent(hour.MoonIllumination) : null),
            new("", IsDew: hour.DewRisk),
        };
        var shade = hour.SunAltitude >= -12 ? 0.22 : hour.SunAltitude >= -18 ? 0.11 : 0;
        return new GridColumn(hour.Time, shade, cells);
    }

    /// <summary>
    /// The haze cell's shade, judged on the displayed AOD as the caps are: none below the deep-sky Poor cap, the cloud
    /// rows' half-shade at it and their full shade from the Bad cap.
    /// </summary>
    /// <param name="aod">The aerosol optical depth.</param>
    /// <returns>The opacity: 0, 0.16 or 0.32.</returns>
    public static double HazeShade(double aod)
    {
        var shown = Core.Seeing.AerosolThresholds.Displayed(aod);
        if (shown < Core.Seeing.AerosolThresholds.DeepSkyPoor) return 0;
        return shown >= Core.Seeing.AerosolThresholds.DeepSkyBad ? 0.32 : 0.16;
    }
}
