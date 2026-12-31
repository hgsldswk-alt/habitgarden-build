import XCTest
@testable import HabitGarden

final class WeeklyArchiveBoundaryTests: XCTestCase {
    func testRestoredWeeklyQuotaCrossesYearAndResetsOnMondayNotJanuaryFirst() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("new")
        let old = Repository(root: root.appendingPathComponent("old"))
        let fresh = Repository(root: destination)
        var run = Habit(name: "Run", frequency: .weekly(2), start: "2026-12-28")
        for key in ["2026-12-28", "2026-12-31"] { run.record(1, key: key) }
        let saved = try old.update { $0.habits = [run] }
        let restored = try fresh.restore(old.export(), expectedRevision: fresh.restoreRevision())
        for key in ["2027-01-01", "2027-01-03", "2027-01-04"] {
            let day = try XCTUnwrap(Day.date(key, restored.calendar))
            _ = try fresh.update { $0.check(id: run.id, on: day) }
        }
        run.logs["2027-01-04"] = DayLog(count: 1, target: 1)
        XCTAssertEqual(try Repository(root: destination).read().habits, [run])
        XCTAssertEqual(try old.read(), saved)
    }
}
