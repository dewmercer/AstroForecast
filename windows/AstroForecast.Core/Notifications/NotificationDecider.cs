// windows/AstroForecast.Core/Notifications/NotificationDecider.cs
//
// Purpose:
//   Decides the evening alert and the week's best night from the forecast and the alert rule.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Notifications;

// Port of Notifications/NotificationDecider.swift.

/// <summary>Which score an alert watches.</summary>
public enum ScoreKind
{
    /// <summary>The planetary score.</summary>
    Planetary,
    /// <summary>The deep-sky score.</summary>
    DeepSky,
    /// <summary>Whichever of the two is better.</summary>
    Either,
}

/// <summary>
/// The evening alert's settings. A null <c>PlaceId</c> means the current location. <c>BestNightOfWeek</c> also
/// announces the coming week's best night when it beats tonight (off in settings saved before it existed).
/// </summary>
/// <param name="Enabled">Whether the alert is on.</param>
/// <param name="PlaceId">null means the current location.</param>
/// <param name="ScoreKind">Which score to watch.</param>
/// <param name="Threshold">The lowest rating worth an alert.</param>
/// <param name="Hour">The hour of the evening check, 0–23.</param>
/// <param name="Minute">The minute of the evening check.</param>
/// <param name="BestNightOfWeek">Also announce the coming week's best night, when it beats tonight.</param>
public sealed record NotificationRule(
    bool Enabled = false,
    Guid? PlaceId = null,
    ScoreKind ScoreKind = ScoreKind.Either,
    Rating Threshold = Rating.Good,
    int Hour = 16,
    int Minute = 0,
    bool BestNightOfWeek = false);

/// <summary>
/// <c>Kind</c> is Planetary or DeepSky, never Either. <c>EveningDate</c> is the night's, in the place's zone.
/// </summary>
/// <param name="Kind"><c>.planetary</c> or <c>.deepSky</c>, never <c>.either</c>.</param>
/// <param name="Rating">The qualifying rating.</param>
/// <param name="Window">The best window.</param>
/// <param name="NightKey">The key recorded once sent, so the night is announced only once.</param>
/// <param name="EveningDate">The night's evening date (year, month, day, in the place's zone).</param>
public readonly record struct NotificationDecision(ScoreKind Kind, Rating Rating, Interval Window, string NightKey,
    NodaTime.LocalDate EveningDate = default);

/// <summary>Decides whether to send the evening alert.</summary>
public static class NotificationDecider
{
    /// <summary>A qualifying score needs a window at least this long: two hours.</summary>
    private const double MinimumWindowDuration = 7200;

    /// <summary>
    /// The key that stops a second alert for the same place and night: "&lt;UUID&gt;-YYYY-MM-DD", the UUID upper case
    /// as Swift prints it.
    /// </summary>
    /// <param name="placeId">The place's id.</param>
    /// <param name="night">The night.</param>
    /// <returns>A key unique to this place and night, recorded once its alert is sent.</returns>
    public static string NightKey(Guid placeId, NightForecast night) =>
        placeId.ToString("D").ToUpperInvariant() + "-"
        + night.Window.EveningDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    /// <summary>Tonight's alert, if the rule is on, tonight qualifies and it hasn't been announced.</summary>
    /// <param name="tonight">Tonight's forecast.</param>
    /// <param name="placeId">The place's id.</param>
    /// <param name="rule">The alert rule.</param>
    /// <param name="alreadySent">The keys of alerts already sent.</param>
    /// <returns>The alert, or null.</returns>
    public static NotificationDecision? Decide(NightForecast tonight, Guid placeId, NotificationRule rule,
        IReadOnlySet<string> alreadySent)
    {
        if (!rule.Enabled) return null;
        var nightKey = NightKey(placeId, tonight);
        if (alreadySent.Contains(nightKey)) return null;
        return Candidate(tonight, rule, nightKey);
    }

    /// <summary>
    /// The coming week's best night for the rule, when the rule asks for it: the night after tonight with the highest
    /// qualifying rating (the earliest on a tie), if that beats tonight. Low-confidence nights are not announced. Each
    /// is announced once: its key is "best-" + <c>NightKey</c>.
    /// </summary>
    /// <param name="nights">The nights, tonight first.</param>
    /// <param name="placeId">The place's id.</param>
    /// <param name="rule">The alert rule.</param>
    /// <param name="alreadySent">The keys of alerts already sent.</param>
    /// <returns>The best-night alert, or null.</returns>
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

    /// <summary>
    /// The night's better qualifying score for the rule: at or above the threshold with a window of two hours.
    /// </summary>
    /// <param name="night">The night.</param>
    /// <param name="rule">The alert rule.</param>
    /// <param name="nightKey">The key to put on the decision.</param>
    /// <param name="confidentOnly">True to skip scores with low confidence.</param>
    /// <returns>The better qualifying score as a decision, or null.</returns>
    private static NotificationDecision? Candidate(NightForecast night, NotificationRule rule, string nightKey,
        bool confidentOnly = false)
    {
        /// <summary>One score as a decision, if it qualifies.</summary>
        /// <param name="kind">Which score it is.</param>
        /// <param name="score">The score.</param>
        /// <param name="confidence">How much the score can be trusted.</param>
        /// <returns>The decision, or null when the score doesn't qualify.</returns>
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
