// AstroForecastKit/Sources/AstroForecastKit/Widget/WidgetSchedule.swift
//
// Purpose:
//   When a widget's timeline should reload: hourly through the night, every three hours otherwise.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The widget reload schedule.
public enum WidgetSchedule {
    /// When the widget should reload: after `now`, up to and including the next local noon.
    /// On the hour from dusk - 2 h until dawn (the night's dark hours), every 3 h on the hour otherwise.
    /// - Parameters:
    ///   - now: The current time.
    ///   - night: The night shown.
    ///   - timeZone: The place's time zone.
    /// - Returns: The reload times, earliest first.
    public static func reloadDates(after now: Date, night: NightForecast, timeZone: TimeZone) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let noonParts = DateComponents(hour: 12, minute: 0, second: 0)
        guard let noon = calendar.nextDate(after: now, matching: noonParts, matchingPolicy: .nextTime),
              let firstHour = calendar.dateInterval(of: .hour, for: now)?.end else { return [] }

        var band: ClosedRange<Date>?
        if let dusk = night.hours.first?.time, let last = night.hours.last?.time {
            let dawn = last.addingTimeInterval(3600)
            let start = calendar.dateInterval(of: .hour, for: dusk.addingTimeInterval(-7200))?.start
                ?? dusk.addingTimeInterval(-7200)
            band = start...dawn
        }

        var dates: Set<Date> = [noon]
        var time = firstHour
        while time < noon {
            if (band?.contains(time) ?? false) || calendar.component(.hour, from: time) % 3 == 0 {
                dates.insert(time)
            }
            guard let next = calendar.date(byAdding: .hour, value: 1, to: time), next > time else { break }
            time = next
        }
        return dates.filter { $0 > now }.sorted()
    }
}
