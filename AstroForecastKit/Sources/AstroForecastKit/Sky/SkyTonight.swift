import Foundation

/// A planet that is well up during a night's dark hours.
public struct PlanetVisibility: Sendable, Equatable {
    public var planet: Planet
    /// When it is at least `SkyTonight.minimumAltitude` up within the dark hours.
    public var visible: DateInterval
    public var highestAltitude: Double
    public var highestAt: Date

    public init(planet: Planet, visible: DateInterval, highestAltitude: Double, highestAt: Date) {
        self.planet = planet
        self.visible = visible
        self.highestAltitude = highestAltitude
        self.highestAt = highestAt
    }
}

/// A deep-sky object that climbs well up during a night's dark hours.
public struct DeepSkyVisibility: Sendable, Equatable {
    public var object: DeepSkyObject
    public var highestAltitude: Double
    public var highestAt: Date

    public init(object: DeepSkyObject, highestAltitude: Double, highestAt: Date) {
        self.object = object
        self.highestAltitude = highestAltitude
        self.highestAt = highestAt
    }
}

/// What's up on a night: planets, deep-sky objects, meteor showers and a lunar eclipse.
public struct SkyTonight: Sendable, Equatable {
    public var planets: [PlanetVisibility]
    public var showers: [ActiveShower]
    public var lunarEclipse: LunarEclipse?
    /// The brightest catalogue objects well up while it is dark, in the order they are highest.
    public var deepSky: [DeepSkyVisibility] = []

    /// Lower than this, a planet is lost in murk and buildings.
    public static let minimumAltitude = 10.0
    /// Faint, extended objects need more height: below this the sky's glow and murk drown them.
    public static let deepSkyMinimumAltitude = 30.0
    /// How many deep-sky objects a night lists at most: the brightest.
    public static let deepSkyLimit = 10

    public init(planets: [PlanetVisibility], showers: [ActiveShower], lunarEclipse: LunarEclipse?,
                deepSky: [DeepSkyVisibility] = []) {
        self.planets = planets
        self.showers = showers
        self.lunarEclipse = lunarEclipse
        self.deepSky = deepSky
    }

    public static func compute(window: NightWindow, coordinate: Coordinate) -> SkyTonight {
        SkyTonight(
            planets: planets(window: window, coordinate: coordinate),
            showers: MeteorShowers.active(onEvening: window.eveningDate).filter {
                // The radiant must climb well up at some time of night.
                90 - abs(coordinate.latitude - $0.shower.radiantDeclination) >= 20
            },
            lunarEclipse: eclipse(window: window, coordinate: coordinate),
            deepSky: deepSky(window: window, coordinate: coordinate)
        )
    }

    /// On a night that gets dark (at least nautically), each catalogue object's highest point within the dark
    /// span, kept when it reaches `deepSkyMinimumAltitude`; then the `deepSkyLimit` brightest, by time.
    private static func deepSky(window: NightWindow, coordinate: Coordinate) -> [DeepSkyVisibility] {
        guard window.darkness != .none, let span = darkSpan(window) else { return [] }
        let samples = stride(from: 0, through: span.duration, by: 600).map { span.start.addingTimeInterval($0) }
            + [span.end]
        let visible = DeepSkyCatalog.objects.compactMap { object -> DeepSkyVisibility? in
            let highest = samples.map { ($0, AstroMath.horizontal(object.position, at: $0, coordinate: coordinate)) }
                .max { $0.1 < $1.1 }
            guard let highest, highest.1 >= deepSkyMinimumAltitude else { return nil }
            return DeepSkyVisibility(object: object, highestAltitude: highest.1, highestAt: highest.0)
        }
        return Array(visible.sorted { $0.object.magnitude < $1.object.magnitude }.prefix(deepSkyLimit))
            .sorted { $0.highestAt != $1.highestAt ? $0.highestAt < $1.highestAt : $0.object.id < $1.object.id }
    }

    /// The span planets are looked for in: the dark interval, or on a night without one, the hours the Sun is down.
    private static func darkSpan(_ window: NightWindow) -> DateInterval? {
        if let dark = window.darkInterval, window.darkness != .none { return dark }
        guard let first = window.darkHours.first, let last = window.darkHours.last, first < last else { return nil }
        return DateInterval(start: first, end: last)
    }

    private static func planets(window: NightWindow, coordinate: Coordinate) -> [PlanetVisibility] {
        guard let span = darkSpan(window) else { return [] }
        let step: TimeInterval = 600
        let samples = stride(from: 0, through: span.duration, by: step).map { span.start.addingTimeInterval($0) }
            + [span.end]
        return Planet.allCases.compactMap { planet -> PlanetVisibility? in
            let altitudes = samples.map { ($0, Planets.altitude(planet, at: $0, coordinate: coordinate)) }
            let up = altitudes.filter { $0.1 >= minimumAltitude }
            guard let first = up.first, let last = up.last,
                  let highest = altitudes.max(by: { $0.1 < $1.1 }) else { return nil }
            return PlanetVisibility(planet: planet, visible: DateInterval(start: first.0, end: last.0),
                                    highestAltitude: highest.1, highestAt: highest.0)
        }
        .sorted { $0.highestAt < $1.highestAt }
    }

    /// A partial or total eclipse in the night's window while the Moon is above the place's horizon.
    private static func eclipse(window: NightWindow, coordinate: Coordinate) -> LunarEclipse? {
        let search = DateInterval(start: window.start.addingTimeInterval(-6 * 3600), end: window.end.addingTimeInterval(6 * 3600))
        let night = DateInterval(start: window.start, end: window.end)
        return LunarEclipses.eclipses(in: search).first { eclipse in
            guard let overlap = eclipse.partialPhase.intersection(with: night) else { return false }
            return stride(from: 0, through: overlap.duration, by: 300).contains {
                Lunar.altitude(at: overlap.start.addingTimeInterval($0), coordinate: coordinate) > 0
            }
        }
    }
}
