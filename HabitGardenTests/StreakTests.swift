import Foundation
import XCTest
@testable import HabitGarden

final class StreakTests: XCTestCase {
    private let cal = Day.calendar(firstWeekday: 2, zone: TimeZone(secondsFromGMT: 0)!)

    func testNoHistoryAndNoScheduledDays() throws {
        let date = try XCTUnwrap(Day.date("2026-03-01", cal))
        let h = Habit(start: "2026-03-02")
        let m = HabitMetrics.evaluate(h, through: date, calendar: cal)
        XCTAssertEqual(m, HabitMetrics())
        XCTAssertEqual(m.rate, 0)
    }

    func testLeapDayAndExcusedDaysAcrossMonths() throws {
        var habit = Habit(start: "2024-02-27")
        for day in ["2024-02-27", "2024-02-28", "2024-03-01"] { habit.record(1, key: day) }
        habit.markLeave(true, key: "2024-02-29")
        let today = try XCTUnwrap(Day.date("2024-03-02", cal))
        var m = HabitMetrics.evaluate(habit, through: today, calendar: cal)
        XCTAssertEqual(m.current, 3)
        XCTAssertEqual(m.longest, 3)
        XCTAssertEqual(m.rate, 0.75, accuracy: 0.0001)
        habit.markLeave(false, key: "2024-02-29")
        m = HabitMetrics.evaluate(habit, through: today, calendar: cal)
        XCTAssertEqual(m.current, 1)
        XCTAssertEqual(m.longest, 2)
        XCTAssertEqual(m.expected, 5)
        habit.record(1, key: "2024-02-29")
        XCTAssertEqual(HabitMetrics.evaluate(habit, through: today, calendar: cal).current, 4)
    }

    func testSelectedWeekdaysSkipTheWeekendAndLeave() throws {
        var habit = Habit(frequency: .weekdays([2, 3, 4, 5, 6]), start: "2026-01-02")
        habit.record(1, key: "2026-01-02")
        habit.markLeave(true, key: "2026-01-05")
        habit.record(1, key: "2026-01-06")
        let m = HabitMetrics.evaluate(habit, through: try XCTUnwrap(Day.date("2026-01-06", cal)), calendar: cal)
        XCTAssertEqual(m.current, 2)
        XCTAssertEqual(m.expected, 2)
        XCTAssertEqual(m.rate, 1)
    }

    func testWeeklyStreakResetsOnlyWhenAnIncompleteWeekHasClosed() throws {
        var h = Habit(frequency: .weekly(2), start: "2025-12-22")
        for day in ["2025-12-23", "2025-12-28", "2025-12-29", "2026-01-01", "2026-01-04", "2026-01-06"] {
            h.record(1, key: day)
        }
        let sunday = try XCTUnwrap(Day.date("2026-01-11", cal))
        let monday = try XCTUnwrap(Day.date("2026-01-12", cal))
        var m = HabitMetrics.evaluate(h, through: sunday, calendar: cal)
        XCTAssertEqual(m.current, 2)
        XCTAssertEqual(m.completed, 5)
        XCTAssertEqual(m.expected, 6)
        m = HabitMetrics.evaluate(h, through: monday, calendar: cal)
        XCTAssertEqual(m.current, 0)
        XCTAssertEqual(m.longest, 2)
        h.markLeave(true, key: "2026-01-08")
        m = HabitMetrics.evaluate(h, through: monday, calendar: cal)
        XCTAssertEqual(m.current, 3)
        XCTAssertEqual(m.completed, 5)
        XCTAssertEqual(m.expected, 7)
    }

    func testWeekOffNeitherAddsNorBreaksAStreak() throws {
        var h = Habit(frequency: .weekly(1), start: "2026-01-05")
        h.record(1, key: "2026-01-05")
        for day in 12...18 { h.markLeave(true, key: "2026-01-\(day)") }
        h.record(1, key: "2026-01-19")
        let m = HabitMetrics.evaluate(h, through: try XCTUnwrap(Day.date("2026-01-20", cal)), calendar: cal)
        XCTAssertEqual(m.current, 2)
        XCTAssertEqual(m.rate, 1)
    }

    func testLocalDatesSurviveDaylightSavingAndTravel() throws {
        let la = Day.calendar(firstWeekday: 1, zone: try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles")))
        let tokyo = Day.calendar(firstWeekday: 1, zone: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo")))
        var h = Habit(frequency: .interval(2), start: "2026-03-07")
        h.record(1, key: "2026-03-07")
        h.record(1, key: "2026-03-09")
        let start = try XCTUnwrap(Day.date(h.start, la))
        let after = try XCTUnwrap(Day.date("2026-03-09", la))
        XCTAssertEqual(after.timeIntervalSince(start), 47 * 3600)
        for calendar in [la, tokyo] {
            let local = try XCTUnwrap(Day.date("2026-03-09", calendar))
            XCTAssertEqual(Day.key(local, calendar), "2026-03-09")
            XCTAssertEqual(HabitMetrics.evaluate(h, through: local, calendar: calendar).current, 2)
        }
        let instant = try XCTUnwrap(Day.date("2026-03-10", tokyo))
        XCTAssertEqual(Day.key(instant, la), "2026-03-09")
        XCTAssertEqual(Day.key(instant, tokyo), "2026-03-10")
        XCTAssertNil(Day.date("2026-02-29", cal))
    }
}
