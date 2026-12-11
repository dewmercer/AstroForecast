using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Notifications;

// Port of Notifications/NotificationDecider.swift.

public enum ScoreKind { Planetary, DeepSky, Either }

/// The evening alert's settings. A null `PlaceId` means the current location.
public sealed record NotificationRule(
    bool Enabled = false,
    Guid? PlaceId = null,
    ScoreKind ScoreKind = ScoreKind.Either,
    Rating Threshold = Rating.Good,
    int Hour = 16,
    int Minute = 0);

/// `Kind` is Planetary or DeepSky, never Either.
public readonly record struct NotificationDecision(ScoreKind Kind, Rating Rating, Interval Window, string NightKey);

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

        NotificationDecision? Candidate(ScoreKind kind, NightScore score) =>
            score.Rating >= rule.Threshold && score.Window is { } window && window.Duration >= MinimumWindowDuration
                ? new NotificationDecision(kind, score.Rating, window, nightKey)
                : null;

        var planetary = Candidate(ScoreKind.Planetary, tonight.Planetary);
        var deepSky = Candidate(ScoreKind.DeepSky, tonight.DeepSky);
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
