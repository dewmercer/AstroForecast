// AstroForecastKit/Sources/AstroForecastKit/Sky/SkyCache.swift
//
// Purpose:
//   A small thread-safe cache of each night's "What's up" per place, so redraws don't recompute planet
//   and deep-sky positions.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Remembers each night's "What's up" for a place, so views that redraw often (and a night shown again) don't
/// recompute the planets and deep-sky objects. Keeps the most recently computed nights, up to `capacity`.
public final class SkyCache: @unchecked Sendable {
    /// The cache the app's views share.
    public static let shared = SkyCache()

    /// A night (its window) at a place.
    private struct Key: Hashable {
        /// The window's start and end (Unix seconds) and the place.
        let start: TimeInterval, end: TimeInterval, latitude: Double, longitude: Double
    }

    /// Guards `entries` and `order`.
    private let lock = NSLock()
    /// The most nights kept.
    private let capacity: Int
    /// Computes a night's sky on a miss.
    private let compute: @Sendable (NightWindow, Coordinate) -> SkyTonight
    /// The cached nights.
    private var entries: [Key: SkyTonight] = [:]
    /// Oldest first.
    private var order: [Key] = []

    /// Creates a cache.
    /// - Parameters:
    ///   - capacity: The most nights kept (at least 1); 32 by default.
    ///   - compute: How a night's sky is computed; `SkyTonight.compute` by default.
    public init(capacity: Int = 32,
                compute: @escaping @Sendable (NightWindow, Coordinate) -> SkyTonight = SkyTonight.compute) {
        self.capacity = max(1, capacity)
        self.compute = compute
    }

    /// The night's sky, from the cache or computed and cached.
    /// - Parameters:
    ///   - window: The night.
    ///   - coordinate: The place.
    /// - Returns: What's up that night.
    public func sky(window: NightWindow, coordinate: Coordinate) -> SkyTonight {
        let key = Key(start: window.start.timeIntervalSince1970, end: window.end.timeIntervalSince1970,
                      latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let hit = lock.withLock({ entries[key] }) { return hit }
        // Computed outside the lock: two callers may both compute a new night, which is harmless.
        let sky = compute(window, coordinate)
        lock.withLock {
            guard entries[key] == nil else { return }
            entries[key] = sky
            order.append(key)
            while order.count > capacity { entries[order.removeFirst()] = nil }
        }
        return sky
    }
}
