import Foundation
import UserNotifications
import XCTest
@testable import HabitGarden

final class YearTurnNoticeTests: XCTestCase {
    func testMidnightRetiresYesterdaysGroupButKeepsTodaysPendingMembers() throws {
        let habits = ["Tea", "Walk"].map {
            Habit(name: $0, reminders: [0, 1439], start: "2026-12-31")
        }
        let garden = GardenData(habits: habits)
        let cal = garden.calendar
        let day = "2027-01-01"
        let midnight = try XCTUnwrap(Day.date(day, cal))
        let previous = midnight.addingTimeInterval(-60)
        XCTAssertEqual(Day.key(previous, cal), "2026-12-31")
        let plan = Reminders.plan(garden, from: midnight.addingTimeInterval(-120), limit: 2)
        let ids = habits.map { $0.id.uuidString }
        XCTAssertEqual(plan.map(\.fire), [previous, midnight])
        XCTAssertEqual(plan.map(\.ids), [ids, ids])
        let old = try XCTUnwrap(plan.first).request(calendar: cal)
        let fresh = try XCTUnwrap(plan.last).request(calendar: cal)
        XCTAssertNotEqual(old.identifier, fresh.identifier)
        XCTAssertFalse(Reminders.shouldPresent(old, garden: garden, pro: true, now: previous.addingTimeInterval(-1)))
        XCTAssertTrue(Reminders.shouldPresent(old, garden: garden, pro: true, now: previous))
        XCTAssertTrue(Reminders.shouldPresent(old, garden: garden, pro: true, now: midnight.addingTimeInterval(-1)))
        XCTAssertFalse(Reminders.shouldPresent(fresh, garden: garden, pro: true, now: midnight.addingTimeInterval(-1)))
        XCTAssertFalse(Reminders.shouldPresent(old, garden: garden, pro: true, now: midnight))
        XCTAssertTrue(Reminders.shouldPresent(fresh, garden: garden, pro: true, now: midnight))
        XCTAssertTrue(Reminders.shouldPresent(fresh, garden: garden, pro: true, now: midnight.addingTimeInterval(1)))

        for completed in habits.indices {
            var updated = garden
            let other = 1 - completed
            updated.habits[completed].record(1, key: day)
            XCTAssertTrue(Reminders.shouldPresent(fresh, garden: updated, pro: true, now: midnight))
            updated.habits[other].markLeave(true, key: day)
            XCTAssertFalse(Reminders.shouldPresent(fresh, garden: updated, pro: true, now: midnight))
            updated.habits[other].markLeave(false, key: day)
            XCTAssertTrue(Reminders.shouldPresent(fresh, garden: updated, pro: true, now: midnight))
        }
    }
}
