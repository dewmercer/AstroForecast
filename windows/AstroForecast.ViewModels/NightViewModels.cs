using AstroForecast.Core.Forecast;
using AstroForecast.Core.Sky;
using AstroForecast.Core.Models;
using NodaTime;

namespace AstroForecast.ViewModels;

/// Everything a night's text needs: the strings, formats, units and display zone.
public sealed class NightPresenter(Text text, Formats formats, ScoreText scores, AppSettings settings, double now)
{
    public Text Text { get; } = text;
    public Formats Formats { get; } = formats;
    public ScoreText Scores { get; } = scores;
    public AppSettings Settings { get; } = settings;
    public double Now { get; } = now;
    public SpeedUnit SpeedUnit => Formats.Resolve(Settings.SpeedUnit);
    public TemperatureUnit TemperatureUnit => Formats.Resolve(Settings.TemperatureUnit);

    public DateTimeZone Zone(NightForecast night) => Formats.DisplayZone(night.Window.TimeZone, Settings.TimeDisplay);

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

/// One score: "Planetary ●●●●○ Good", its reason and best window, faded when confidence is low.
public sealed record ScoreLineViewModel(
    NightScoreKind Kind, string Name, int Rating, string RatingLabel, string DotsLabel, string Reason, string? BestWindow,
    bool IsFaded);

/// A night in the list: tonight's card (with the darkness and Moon lines) or a later night's row.
public sealed class NightCardViewModel
{
    public NightCardViewModel(NightForecast night, bool isTonight, NightPresenter p)
    {
        Night = night;
        IsTonight = isTonight;
        var zone = p.Zone(night);
        Title = p.Formats.NightTitle(night.Window, isTonight);
        DarknessLine = p.Scores.Darkness(night.Window, isTonight, zone);
        MoonLine = isTonight ? p.Scores.MoonTonight(night.Moon, night.Window.DarkInterval, zone) : null;
        Planetary = p.Line(night, NightScoreKind.Planetary);
        DeepSky = p.Line(night, NightScoreKind.DeepSky);
        IsLowConfidence = night.Confidence == Confidence.Low || night.SeeingConfidence == Confidence.Low;
        LowConfidenceText = !IsLowConfidence ? null
            : night.ModelsDisagree ? p.Text["Models disagree"] : p.Text["Low confidence"];
        NoHoursText = night.Hours.Count == 0 ? p.Text["No dark hours left to forecast"] : null;
        TimeZoneNote = isTonight ? p.Formats.TimeZoneNote(night.Window.TimeZone, p.Settings.TimeDisplay, p.Now) : null;
    }

    public NightForecast Night { get; }
    public double Id => Night.Id;
    public bool IsTonight { get; }
    public bool HasHours => Night.Hours.Count > 0;
    public string Title { get; }
    public string DarknessLine { get; }
    public string? MoonLine { get; }
    public ScoreLineViewModel Planetary { get; }
    public ScoreLineViewModel DeepSky { get; }
    public bool IsLowConfidence { get; }
    public string? LowConfidenceText { get; }
    public string? NoHoursText { get; }
    public string? TimeZoneNote { get; }
}

/// The hourly grid's rows, in the Mac grid's order.
public enum GridRowKind
{
    Hour, Planetary, DeepSky, Cloud, CloudLow, CloudMid, CloudHigh, Seeing, Transparency, Haze,
    JetStream, Wind, Temperature, DewPoint, MoonAltitude, MoonIllumination, Dew,
}

public sealed record GridRow(GridRowKind Kind, string Title, bool IsFaded);

/// One cell. `Rating` (1–5) colours a score; `Shade` is a white overlay's opacity (cloud and haze); `IsPlaceholder`
/// marks "–"; `IsDew` shows the dew symbol; `Tooltip` holds the seeing range.
public sealed record GridCell(string Text, int? Rating = null, bool IsHighlighted = false, double Shade = 0,
    bool IsPlaceholder = false, bool IsDew = false, string? Tooltip = null);

/// One hour's column. `TwilightShade` is the blue tint's opacity: 0.22 while the Sun is above −12°, 0.11 above −18°.
/// `IsInWindows` is false for an hour outside the observation windows (dimmed); `ShowsWindowBar` marks the hours in
/// them when any are set. `IsScored` marks an hour a night score was computed from (framed); `FramedBefore` and
/// `FramedAfter` say whether the neighbouring column is framed too, so one frame runs around each run of them.
public sealed record GridColumn(double Time, double TwilightShade, IReadOnlyList<GridCell> Cells, bool IsInWindows = true,
    bool ShowsWindowBar = false, bool IsScored = false, bool FramedBefore = false, bool FramedAfter = false,
    string? AccessibilityValue = null);

/// The night detail: header lines, both scores in full, the hourly grid and its legend.
public sealed class NightDetailViewModel
{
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
        Title = p.Formats.NightTitle(night.Window, isTonight);
        DarknessLine = p.Scores.Darkness(night.Window, isTonight, zone);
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

    public NightForecast Night { get; }
    /// "What's up": an eclipse, the planets, the meteor showers; empty without a place.
    public string? SkyHeading { get; }
    public IReadOnlyList<SkyLine> Sky { get; } = [];
    /// The night as text, for the clipboard.
    public string? ShareText { get; }
    public string Title { get; }
    public string DarknessLine { get; }
    public string MoonLine { get; }
    public ScoreLineViewModel Planetary { get; }
    public ScoreLineViewModel DeepSky { get; }
    public string? LowConfidenceText { get; }
    public string? TimeZoneNote { get; }
    public IReadOnlyList<GridRow> Rows { get; }
    public IReadOnlyList<GridColumn> Columns { get; }
    public IReadOnlyList<string> Legend { get; }
    public bool HasObservationWindows { get; }
    /// Explains the window bar and dimming, when windows are set.
    public string? WindowLegend { get; }
    /// Shown when twilight is ignored.
    public string? TwilightLegend { get; }
    public string? DewLegend { get; }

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

    /// Seeing-driven rows fade with seeing confidence; everything else with the night's confidence.
    private static bool Fades(GridRowKind kind, NightForecast night) => kind switch
    {
        GridRowKind.Hour => false,
        GridRowKind.Planetary or GridRowKind.Seeing or GridRowKind.JetStream => night.SeeingConfidence == Confidence.Low,
        _ => night.Confidence == Confidence.Low,
    };

    /// Whether the hour is one a night score was computed from: in the planetary or deep-sky score's window (the same
    /// hours whose rating cells are highlighted).
    private static bool IsScored(HourForecast hour, NightForecast night)
    {
        bool In(NightScore score) => score.Rating > Rating.Bad && score.Window is { } w && hour.Time >= w.Start && hour.Time < w.End;
        return In(night.Planetary) || In(night.DeepSky);
    }

    private static GridColumn Column(HourForecast hour, NightForecast night, DateTimeZone zone, NightPresenter p)
    {
        var f = p.Formats;
        bool InWindow(NightScore score) =>
            score.Rating > Rating.Bad && score.Window is { } w && hour.Time >= w.Start && hour.Time < w.End;
        GridCell RatingCell(Rating rating, bool highlighted = false, string? tooltip = null) =>
            new(((int)rating).ToString(p.Text.Culture), (int)rating, highlighted, Tooltip: tooltip);
        GridCell CloudCell(double percent) => new(f.Percent(percent / 100), Shade: 0.32 * Math.Clamp(percent, 0, 100) / 100);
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

    /// The haze cell's shade, judged on the displayed AOD as the caps are: none below the deep-sky Poor cap, the
    /// cloud rows' half-shade at it and their full shade from the Bad cap.
    public static double HazeShade(double aod)
    {
        var shown = Core.Seeing.AerosolThresholds.Displayed(aod);
        if (shown < Core.Seeing.AerosolThresholds.DeepSkyPoor) return 0;
        return shown >= Core.Seeing.AerosolThresholds.DeepSkyBad ? 0.32 : 0.16;
    }
}
