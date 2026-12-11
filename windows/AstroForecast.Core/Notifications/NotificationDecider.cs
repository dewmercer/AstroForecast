using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Notifications;

// Port of Notifications/NotificationDecider.swift.

public enum ScoreKind { Planetary, DeepSky, Either }

/// The evening alert's settings. A null `PlaceId` means the current location. `BestNightOfWeek` also announces the
/// coming week's best night when it beats tonight (off in settings saved before it existed).
public sealed record NotificationRule(
    bool Enabled = false,
    Guid? PlaceId = null,
    ScoreKind ScoreKind = ScoreKind.Either,
    Rating Threshold = Rating.Good,
    int Hour = 16,
    int Minute = 0,
    bool BestNightOfWeek = false);

/// `Kind` is Planetary or DeepSky, never Either. `EveningDate` is the night's, in the place's zone.
public readonly record struct NotificationDecision(ScoreKind Kind, Rating Rating, Interval Window, string NightKey,
    NodaTime.LocalDate EveningDate = default);

public static class NotificationDecider
{
    private const double MinimumWindowDuration = 7200;

    /// The key that stops a second alert for the same place and night: "<UUID>-YYYY-MM-DD", the UUID upper case as Swift prints it.
    public static string NightKey(Guid placeId, NightForecast night) =>
        placeId.ToString("D").ToUpperInvariant() + "-"
        + night.Window.EveningDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    public static NotificationDecision? Decide(NightForecast tonight, Guid placeId, NotificationRule rule,
        IReadOnlySet<string> alreadySent)
    {
        if (!rule.Enabled) return null;
        var nightKey = NightKey(placeId, tonight);
        if (alreadySent.Contains(nightKey)) return null;
        return Candidate(tonight, rule, nightKey);
    }

    /// The coming week's best night for the rule, when the rule asks for it: the night after tonight with the highest
    /// qualifying rating (the earliest on a tie), if that beats tonight. Low-confidence nights are not announced. Each
    /// is announced once: its key is "best-" + `NightKey`.
    public static NotificationDecision? BestNight(IReadOnlyList<NightForecast> nights, Guid placeId, NotificationRule rule,
        IReadOnlySet<string> alreadySent)
    {
        if (!rule.Enabled || !rule.BestNightOfWeek || nights.Count == 0) return null;
        var tonightRating = Candidate(nights[0], rule, "")?.Rating;
        NotificationDecision? best = null;
        foreach (var night in nights.Skip(1))
        {
            if (Candidate(night, rule, "best-" + NightKey(placeId, night), confidentOnly: true) is not { } decision) continue;
            if (best is null || decision.Rating > best.Value.Rating) best = decision;
        }
        if (best is not { } found || (tonightRating is { } tonight && found.Rating <= tonight) || alreadySent.Contains(found.NightKey))
            return null;
        return found;
    }

    /// The night's better qualifying score for the rule: at or above the threshold with a window of two hours.
    private static NotificationDecision? Candidate(NightForecast night, NotificationRule rule, string nightKey,
        bool confidentOnly = false)
    {
        NotificationDecision? Candidate(ScoreKind kind, NightScore score, Confidence confidence) =>
            score.Rating >= rule.Threshold && !(confidentOnly && confidence == Confidence.Low)
            && score.Window is { } window && window.Duration >= MinimumWindowDuration
                ? new NotificationDecision(kind, score.Rating, window, nightKey, night.Window.EveningDate)
                : null;

        var planetary = Candidate(ScoreKind.Planetary, night.Planetary, night.SeeingConfidence);
        var deepSky = Candidate(ScoreKind.DeepSky, night.DeepSky, night.Confidence);
        return rule.ScoreKind switch
        {
            ScoreKind.Planetary => planetary,
            ScoreKind.DeepSky => deepSky,
            _ => planetary is null ? deepSky
                : deepSky is null ? planetary
                : deepSky.Value.Rating > planetary.Value.Rating ? deepSky : planetary,
        };
    }
}
