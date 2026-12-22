// AstroForecastKit/Sources/ParityExport/main.swift
//
// Purpose:
//   Command-line tool that writes the parity fixtures: runs the Swift engine on recorded inputs and
//   saves the expected output the Windows and Android engines are tested against, or lists the input
//   URLs.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

// Writes the reference ("golden") outputs that the Windows C# engine must reproduce.
//
//   swift run --package-path AstroForecastKit ParityExport export windows/Parity
//   swift run --package-path AstroForecastKit ParityExport urls windows/Parity   (for record-parity-inputs.sh)
//
// Inputs: <dir>/cases.json and <dir>/inputs/<id>-forecast.json (+ optional <id>-air.json, <id>-meta.json).
// Output: <dir>/expected/<id>.json. Times are Unix seconds; doubles are written in shortest round-trip form.
import AstroForecastKit
import Foundation

/// One parity case from cases.json: a place, its options and which recorded inputs to use.
struct Case: Decodable {
    /// The case's id, naming its expected output.
    let id: String
    /// Another case whose inputs this one reuses, or nil for its own.
    let inputs: String?
    /// The place's name.
    let name: String
    /// The place's latitude, degrees (-90 to 90).
    let latitude: Double
    /// The place's longitude, degrees (-180 to 180).
    let longitude: Double
    /// The place's id (fixed so notification keys are stable).
    let placeID: UUID
    /// Whether deep sky ignores the Moon.
    let ignoreMoon: Bool
    /// The place's Bortle class, 1 to 9, or nil.
    let bortle: Int?
    /// A fixed "now" in Unix seconds, or nil to take it from the meta file.
    let now: Double?

    /// The id the input files are named after.
    var inputID: String { inputs ?? id }
}

/// The cases.json file: its list of cases.
struct Cases: Decodable {
    /// The cases.
    let cases: [Case]
}
/// A meta file: when the inputs were recorded, in Unix seconds.
struct Meta: Decodable {
    /// When the inputs were recorded, Unix seconds.
    let now: Double
}

/// Prints a message to standard error and exits with status 1.
/// - Parameter message: The message.
/// - Returns: Never.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// The command line: the mode ("export" or "urls") and the parity folder.
let arguments = CommandLine.arguments
guard arguments.count == 3, ["export", "urls"].contains(arguments[1]) else {
    fail("usage: ParityExport export|urls <parity dir>")
}
/// The parity folder.
let root = URL(fileURLWithPath: arguments[2])
/// The folder of recorded inputs.
let inputs = root.appendingPathComponent("inputs")
/// The cases to run.
let cases: [Case]
do {
    cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: root.appendingPathComponent("cases.json"))).cases
} catch {
    fail("cannot read cases.json: \(error)")
}

/// A case's coordinate; exits on an invalid one.
/// - Parameter c: The case.
/// - Returns: The coordinate.
func coordinate(_ c: Case) -> Coordinate {
    guard let coordinate = Coordinate(latitude: c.latitude, longitude: c.longitude) else { fail("bad coordinate in \(c.id)") }
    return coordinate
}

if arguments[1] == "urls" {
    for c in cases where c.inputs == nil && c.now == nil {
        print(c.id, ForecastRequest.url(for: coordinate(c)).absoluteString, AirQualityRequest.url(for: coordinate(c)).absoluteString)
    }
    exit(0)
}

// MARK: - Export

/// - Parameter date: A date.
/// - Returns: It in Unix seconds.
func time(_ date: Date) -> Double { date.timeIntervalSince1970 }

/// - Parameter interval: A span, or nil.
/// - Returns: Its start and end in Unix seconds as a JSON object, or JSON null.
func interval(_ interval: DateInterval?) -> Any {
    guard let interval else { return NSNull() }
    return [time(interval.start), time(interval.end)]
}

/// - Parameter factor: A limiting factor.
/// - Returns: Its fixture name, with any value.
func factor(_ factor: LimitingFactor) -> String {
    switch factor {
    case .cloud(let percent): "cloud:\(percent)"
    case .seeing: "seeing"
    case .jetStream(let speed): "jetStream:\(speed)"
    case .gusts(let speed): "gusts:\(speed)"
    case .cooling: "cooling"
    case .transparency: "transparency"
    case .haze(let depth): "haze:\(depth)"
    case .twilight: "twilight"
    case .moon(let percent): "moon:\(percent)"
    case .lightPollution(let bortle): "lightPollution:\(bortle)"
    case .noObservingWindow: "noObservingWindow"
    case .none: "none"
    }
}

/// - Parameter darkness: A night's darkness.
/// - Returns: Its fixture name.
func darkness(_ darkness: Darkness) -> String {
    switch darkness {
    case .astronomical: "astronomical"
    case .nautical: "nautical"
    case .none: "none"
    }
}

/// - Parameter term: A seeing term, or nil.
/// - Returns: Its fixture name, or JSON null.
func term(_ term: SeeingTerm?) -> Any {
    switch term {
    case .jetStream: "jetStream"
    case .shear: "shear"
    case .gusts: "gusts"
    case .cooling: "cooling"
    case nil: NSNull()
    }
}

/// - Parameter value: A number, or nil.
/// - Returns: The number, or JSON null.
func optional(_ value: Double?) -> Any { value ?? NSNull() }

/// - Parameter kind: A score kind.
/// - Returns: Its fixture name.
func scoreKind(_ kind: ScoreKind) -> String {
    switch kind {
    case .planetary: "planetary"
    case .deepSky: "deepSky"
    case .either: "either"
    }
}

/// - Parameter h: A scored hour.
/// - Returns: Its fixture JSON.
func hour(_ h: HourForecast) -> [String: Any] {
    [
        "time": time(h.time),
        "seeing": [
            "rating": h.seeing.rating.rawValue,
            "arcsecondsMin": h.seeing.arcseconds.lowerBound,
            "arcsecondsMax": h.seeing.arcseconds.upperBound,
            "jetStreamSpeed": optional(h.seeing.jetStreamSpeed),
            "maxShear": optional(h.seeing.maxShear),
            "largestPenalty": term(h.seeing.largestPenalty),
            "windGusts": optional(h.seeing.windGusts),
        ],
        "transparency": h.transparency.rawValue,
        "dewRisk": h.dewRisk,
        "sunAltitude": h.sunAltitude,
        "moonAltitude": h.moonAltitude,
        "moonIllumination": h.moonIllumination,
        "planetary": ["rating": h.planetary.rating.rawValue, "factor": factor(h.planetary.limitingFactor)],
        "deepSky": ["rating": h.deepSky.rating.rawValue, "factor": factor(h.deepSky.limitingFactor)],
        "aerosolOpticalDepth": optional(h.aerosolOpticalDepth),
    ]
}

/// - Parameter s: A night score.
/// - Returns: Its fixture JSON.
func nightScore(_ s: NightScore) -> [String: Any] {
    ["rating": s.rating.rawValue, "window": interval(s.window), "factor": factor(s.limitingFactor)]
}

/// - Parameter n: A night.
/// - Returns: Its fixture JSON.
func night(_ n: NightForecast) -> [String: Any] {
    let date = n.window.eveningDate
    return [
        "eveningDate": String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0),
        "start": time(n.window.start),
        "end": time(n.window.end),
        "timeZone": n.window.timeZone.identifier,
        "darkness": darkness(n.window.darkness),
        "darkInterval": interval(n.window.darkInterval),
        "darkHours": n.window.darkHours.map(time),
        "planetary": nightScore(n.planetary),
        "deepSky": nightScore(n.deepSky),
        "confidence": n.confidence == .normal ? "normal" : "low",
        "seeingConfidence": n.seeingConfidence == .normal ? "normal" : "low",
        "moonIlluminationAtMidnight": n.moonIlluminationAtMidnight,
        "moon": [
            "isUpAtStart": n.moon.isUpAtStart,
            "events": n.moon.events.map { ["kind": $0.kind == .rise ? "rise" : "set", "time": time($0.time)] },
            "illumination": optional(n.moon.illumination),
        ],
        "hours": n.hours.map(hour),
    ]
}

/// The folder the expected outputs are written to.
let expected = root.appendingPathComponent("expected")
try? FileManager.default.createDirectory(at: expected, withIntermediateDirectories: true)

for c in cases {
    let forecastURL = inputs.appendingPathComponent("\(c.inputID)-forecast.json")
    let airURL = inputs.appendingPathComponent("\(c.inputID)-air.json")
    let metaURL = inputs.appendingPathComponent("\(c.inputID)-meta.json")
    let weather: WeatherForecast
    do { weather = try OpenMeteoDecoder.forecast(from: Data(contentsOf: forecastURL)) } catch { fail("\(c.id): \(error)") }
    let aerosol = (try? Data(contentsOf: airURL)).flatMap { try? AirQualityDecoder.aerosolOpticalDepth(from: $0) } ?? [:]
    let nowSeconds: Double
    if let now = c.now {
        nowSeconds = now
    } else if let data = try? Data(contentsOf: metaURL), let meta = try? JSONDecoder().decode(Meta.self, from: data) {
        nowSeconds = meta.now
    } else {
        fail("\(c.id): no now in cases.json and no \(c.inputID)-meta.json")
    }
    let now = Date(timeIntervalSince1970: nowSeconds)
    let place = Place(id: c.placeID, name: c.name, coordinate: coordinate(c))
    let bundle = ForecastBundle(weather: weather, aerosol: aerosol, fetchedAt: now)
    let nights = ForecastBuilder.build(bundle, coordinate: place.coordinate, now: now,
                                       options: ScoringOptions(ignoreMoon: c.ignoreMoon, bortle: c.bortle))

    var output: [String: Any] = ["id": c.id, "now": nowSeconds, "nights": nights.map(night)]

    if let summary = TonightSummary.make(place: place, nights: nights, fetchedAt: now, fetchFailed: false, now: now) {
        output["tonight"] = [
            "nightStart": time(summary.night.window.start),
            "nextNightStarts": summary.nextNights.map { time($0.window.start) },
            "timeZone": summary.timeZone.identifier,
        ]
        var decisions: [[String: Any]] = []
        for kind in ScoreKind.allCases {
            for threshold in [Rating.poor, .good, .excellent] {
                let rule = NotificationRule(enabled: true, placeID: place.id, scoreKind: kind, threshold: threshold)
                let decision = NotificationDecider.decide(tonight: summary.night, placeID: place.id, rule: rule, alreadySent: [])
                decisions.append([
                    "scoreKind": scoreKind(kind),
                    "threshold": threshold.rawValue,
                    "decision": decision.map {
                        ["kind": scoreKind($0.kind), "rating": $0.rating.rawValue,
                         "window": [time($0.window.start), time($0.window.end)], "nightKey": $0.nightKey] as [String: Any]
                    } ?? NSNull(),
                ])
            }
        }
        output["decisions"] = decisions
    } else {
        output["tonight"] = NSNull()
        output["decisions"] = []
    }

    do {
        let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try (data + Data("\n".utf8)).write(to: expected.appendingPathComponent("\(c.id).json"), options: .atomic)
    } catch {
        fail("\(c.id): \(error)")
    }
    print("wrote \(c.id): \(nights.count) nights")
}
