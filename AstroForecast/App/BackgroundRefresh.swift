// AstroForecast/App/BackgroundRefresh.swift
//
// Purpose:
//   iPhone only: the evening check, a background app refresh that fetches tonight's forecast and
//   schedules the evening (and best-night) alert when the user's rule is met.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

// iOS only: macOS has no BGTaskScheduler, and the Mac app has no evening alert.
#if os(iOS)
import AstroForecastKit
import BackgroundTasks
import Foundation
import OSLog
import UserNotifications

/// The evening check: a background refresh that fetches tonight's forecast and, if it meets the
/// notification rule, schedules the alert. iOS decides when it actually runs.
enum BackgroundRefresh {
    /// The background task's identifier (listed in BGTaskSchedulerPermittedIdentifiers).
    static let taskIdentifier = "org.davemercer.astroforecast.refresh"
    /// How long before the target time the check may start, so the alert can be ready for it.
    static let lead: TimeInterval = 3600

    /// The evening check's log.
    fileprivate static let logger = Logger(subsystem: "org.davemercer.astroforecast", category: "BackgroundRefresh")

    /// Registers the launch handler. Call once, before the app finishes launching.
    /// - Parameter appModel: The app's model, which the check reads places and settings from.
    @MainActor static func register(appModel: AppModel) {
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: .main) { task in
            // Delivered on the main queue, as requested above.
            MainActor.assumeIsolated {
                handle(TaskCompletion(task), appModel: appModel)
            }
        }
        if !registered {
            // Fails when the id is missing from BGTaskSchedulerPermittedIdentifiers or is registered twice.
            logger.fault("Could not register the evening check \(taskIdentifier, privacy: .public)")
            assertionFailure("BGTaskScheduler.register failed for \(taskIdentifier)")
        }
    }

    /// Asks iOS for the next check, or cancels it when notifications are off.
    /// A new request replaces the pending one. Both the app (on going to the background) and the
    /// check itself call this, and both get the same answer: see `earliestBeginDate`.
    /// - Parameters:
    ///   - rule: The alert rule.
    ///   - now: The current time.
    static func scheduleNext(rule: NotificationRule, now: Date) {
        guard rule.enabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = earliestBeginDate(rule: rule, now: now)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.error("Could not schedule the evening check: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The start of the next lead hour that has not begun yet: `lead` before the first target time
    /// (`rule.hour:rule.minute`, device zone) that is more than `lead` after `now`. So it is never in
    /// the past, and a check that runs inside today's lead hour asks for tomorrow's.
    /// - Parameters:
    ///   - rule: The alert rule.
    ///   - now: The current time.
    ///   - calendar: The device calendar; the current one by default.
    /// - Returns: When the next check may begin.
    static func earliestBeginDate(rule: NotificationRule, now: Date, calendar: Calendar = .current) -> Date {
        let components = DateComponents(hour: rule.hour, minute: rule.minute, second: 0)
        let after = now.addingTimeInterval(lead)
        let target = calendar.nextDate(after: after, matching: components, matchingPolicy: .nextTime) ?? after
        return target.addingTimeInterval(-lead)
    }

    /// Loads the rule's place (or the last known location), fetches and builds the forecast, and schedules
    /// tonight's notification if the rule is met and the night has not been notified yet, and, when the rule
    /// asks, one about the coming week's best night.
    /// - Parameters:
    ///   - appModel: The app's model.
    ///   - center: The notification center.
    ///   - now: The current time.
    /// - Throws: The client's error when the forecast can't be fetched, `URLError(.notConnectedToInternet)` when only
    ///   a cached forecast is available, `CancellationError` when the task expired, or the notification center's
    ///   error when an alert can't be scheduled.
    @MainActor static func check(appModel: AppModel, center: NotificationCenterProtocol, now: Date) async throws {
        let settings = appModel.settings
        let rule = settings.notificationRule
        let options = settings.scoringOptions
        guard rule.enabled else { return }
        let places = appModel.places
        guard let place = rule.placeID.flatMap({ id in places.saved.first { $0.id == id } }) ?? places.current else {
            return
        }
        let model = settings.weatherModel
        let result = try await appModel.client.forecast(for: place.coordinate, model: model, forceRefresh: false)
        // A cached forecast served because the network failed is too old to alert on.
        guard !result.servedFromCacheAfterError else { throw URLError(.notConnectedToInternet) }
        // The rule or the scoring may have changed during the fetch. That change runs its own check.
        try Task.checkCancellation()
        guard settings.notificationRule == rule, settings.scoringOptions == options, settings.weatherModel == model else {
            return
        }
        var placeOptions = options
        placeOptions.bortle = place.bortle
        let nights = ForecastBuilder.build(result.bundle, coordinate: place.coordinate, now: now, options: placeOptions)
        guard let tonight = nights.first else { return }
        let sent = settings.sentNightKeys
        let decisions = [
            NotificationDecider.decide(tonight: tonight, placeID: place.id, rule: rule, alreadySent: sent)
                .map { ($0, false) },
            NotificationDecider.bestNight(nights: nights, placeID: place.id, rule: rule, alreadySent: sent)
                .map { ($0, true) },
        ].compactMap { $0 }
        var scheduler = NotificationScheduler()
        scheduler.locale = ClockFormat.locale(settings.clock)
        for (decision, isBestNight) in decisions {
            let scheduled = try await scheduler.scheduleIfNeeded(
                decision: decision, isBestNight: isBestNight, placeName: place.name, rule: rule, now: now,
                displayTimeZone: settings.displayTimeZone(for: tonight.window.timeZone), center: center
            )
            guard scheduled else { continue }
            guard settings.notificationRule == rule, settings.scoringOptions == options else {
                // Edited while adding: withdraw the alert made for the old rule and record nothing.
                center.removePendingNotificationRequests(withIdentifiers: [decision.nightKey])
                return
            }
            settings.recordSent(decision.nightKey)
        }
    }

    /// Runs one background check: schedules the next, runs `check`, and completes the task (cancelling the work if
    /// iOS expires it).
    /// - Parameters:
    ///   - completion: Completes the task once.
    ///   - appModel: The app's model.
    @MainActor private static func handle(_ completion: TaskCompletion, appModel: AppModel) {
        // Reschedule first, so every path leaves a next check.
        let now = Date()
        scheduleNext(rule: appModel.settings.notificationRule, now: now)

        let work = Task { @MainActor in
            do {
                try await check(appModel: appModel, center: UNUserNotificationCenter.current(), now: now)
                completion.complete(success: true)
            } catch {
                logger.error("Evening check failed: \(error.localizedDescription, privacy: .public)")
                completion.complete(success: false)
            }
        }
        completion.task.expirationHandler = {
            work.cancel()
            completion.complete(success: false)
        }
    }
}

/// Calls `setTaskCompleted` exactly once, whichever of the work and the expiration handler finishes first.
private final class TaskCompletion: @unchecked Sendable {
    /// The background task.
    let task: BGTask
    /// Guards `completed`.
    private let lock = NSLock()
    /// Whether the task has been completed.
    private var completed = false

    /// - Parameter task: The background task.
    init(_ task: BGTask) { self.task = task }

    /// Completes the task the first time it is called; later calls are logged and ignored.
    /// - Parameter success: Whether the check succeeded.
    func complete(success: Bool) {
        let first = lock.withLock {
            defer { completed = true }
            return !completed
        }
        guard first else {
            BackgroundRefresh.logger.info("Evening check already completed; ignoring success=\(success)")
            return
        }
        BackgroundRefresh.logger.info("Evening check completed, success=\(success)")
        task.setTaskCompleted(success: success)
    }
}
#endif
