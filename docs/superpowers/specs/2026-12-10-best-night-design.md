# Best night this week alert

Decided by Claude while Dave was away (2026-12-10); feature 1 of the list Dave picked.

**Intent.** Plan ahead: hear about the week's best night in time to keep it free, not only on the evening itself.

**Design.**
- An option on the evening alert (Settings › Notifications › "Best night this week"), off by default, so it uses
  the alert's place, score kind, threshold and time. iOS only, like the evening alert; Windows follows in the
  Windows batch.
- At the daily check, `NotificationDecider.bestNight` picks the night after tonight with the highest rating that
  meets the rule (at the threshold, with a window of two hours or more), the earliest on a tie. It is announced
  only when it beats tonight's qualifying rating (tonight's own alert covers a tie), and only when its confidence
  is not low, so far-off guesses aren't announced.
- Each best night is announced once (sent key `best-<place>-<date>`). If the forecast later makes another night
  the best, that one is announced too; at most one best-night alert a day, since the check runs daily.
- Title "Best night this week", body "Sat 12 Dec · Deep sky: Excellent 22:00–04:00 · Home". It arrives at the
  alert time, alongside tonight's alert if there is one.
- `NotificationRule` gains `bestNightOfWeek`; rules saved before it decode with it off.
