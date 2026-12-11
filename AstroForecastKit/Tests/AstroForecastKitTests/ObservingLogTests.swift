import Foundation
import Testing
@testable import AstroForecastKit

struct ObservingLogTests {
    private func entry(_ id: UUID = UUID(), day: Int, modified: TimeInterval, notes: String = "") -> LogEntry {
        LogEntry(id: id, date: Date(timeIntervalSince1970: Double(day) * 86_400), placeName: "Home",
                 notes: notes, modified: Date(timeIntervalSince1970: modified))
    }

    /// The union by id, the later edit of each entry winning, newest observation first.
    @Test func mergeKeepsTheLaterEditOfEachEntry() {
        let shared = UUID()
        let local = [entry(shared, day: 2, modified: 100, notes: "old"), entry(day: 1, modified: 50)]
        let remote = [entry(shared, day: 2, modified: 200, notes: "new"), entry(day: 3, modified: 10)]
        let merged = ObservingLog.merged(local, remote)
        #expect(merged.count == 3)
        #expect(merged.first { $0.id == shared }?.notes == "new")
        #expect(merged.map(\.date) == merged.map(\.date).sorted(by: >))
        #expect(ObservingLog.merged(remote, local) == merged)
    }

    @Test func entriesRoundTripThroughTheirSyncKey() throws {
        let original = LogEntry(
            date: Date(timeIntervalSince1970: 1_800_000_000), placeName: "Dark site", placeID: UUID(),
            forecastPlanetary: .good, forecastDeepSky: .fair, seeing: .excellent, transparency: .poor,
            targets: "M42, Jupiter", notes: "Dew after midnight", modified: Date(timeIntervalSince1970: 1_800_000_100)
        )
        let key = ObservingLog.key(for: original.id)
        #expect(key.hasPrefix(ObservingLog.keyPrefix))
        #expect(ObservingLog.id(fromKey: key) == original.id)
        #expect(ObservingLog.id(fromKey: "clock") == nil)
        #expect(ObservingLog.decode(try #require(ObservingLog.encode(original))) == original)
    }

    /// An entry written with only the required fields (an older or a newer app may leave some out) still reads.
    @Test func sparseEntryDecodes() throws {
        let json = #"{"id":"11111111-2222-3333-4444-555555555555","date":1800000000,"placeName":"Home","modified":1800000000}"#
        let entry = try #require(ObservingLog.decode(Data(json.utf8)))
        #expect(entry.placeName == "Home" && entry.notes.isEmpty && entry.targets.isEmpty && entry.seeing == nil)
    }
}
