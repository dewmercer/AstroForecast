import Foundation

/// Remembers each night's "What's up" for a place, so views that redraw often (and a night shown again) don't
/// recompute the planets and deep-sky objects. Keeps the most recently computed nights, up to `capacity`.
public final class SkyCache: @unchecked Sendable {
    public static let shared = SkyCache()

    private struct Key: Hashable {
        let start: TimeInterval, end: TimeInterval, latitude: Double, longitude: Double
    }

    private let lock = NSLock()
    private let capacity: Int
    private let compute: @Sendable (NightWindow, Coordinate) -> SkyTonight
    private var entries: [Key: SkyTonight] = [:]
    /// Oldest first.
    private var order: [Key] = []

    public init(capacity: Int = 32,
                compute: @escaping @Sendable (NightWindow, Coordinate) -> SkyTonight = SkyTonight.compute) {
        self.capacity = max(1, capacity)
        self.compute = compute
    }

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
