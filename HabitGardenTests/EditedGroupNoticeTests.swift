import Foundation
import UserNotifications
import XCTest
@testable import HabitGarden

final class EditedGroupNoticeTests: XCTestCase {
    func testReplacementAtSameMinuteCannotReviveStaleGroup() throws {
        let day = "2027-01-04"
        let original = ["Tea", "Walk"].map {
            Habit(name: $0, reminders: [480], start: day)
        }
        let newcomer = Habit(name: "Read", reminders: [], start: day)
        let initial = GardenData(habits: original + [newcomer])
        let cal = initial.calendar
        let start = try XCTUnwrap(Day.date(day, cal))
        let first = try XCTUnwrap(Reminders.plan(initial, from: start, limit: 1).first)
        XCTAssertEqual(first.ids, original.map { $0.id.uuidString })
        XCTAssertEqual(cal.component(.hour, from: first.fire), 8)
        XCTAssertEqual(cal.component(.minute, from: first.fire), 0)
        let old = first.request(calendar: cal)
        let later = first.fire.addingTimeInterval(60)

        for moved in [0, 1] {
            var garden = initial
            garden.habits[moved].reminders = [481]
            XCTAssertTrue(Reminders.shouldPresent(old, garden: garden, pro: true, now: first.fire))
            garden.habits[1 - moved].complete(key: day)
            XCTAssertTrue(garden.habits[moved].pending(on: first.fire, calendar: cal))
            XCTAssertFalse(Reminders.shouldPresent(old, garden: garden, pro: true, now: first.fire))
            XCTAssertFalse(Reminders.shouldPresent(old, garden: garden, pro: true, now: later))

            garden.habits[2].reminders = [480]
            let updated = Reminders.plan(garden, from: start, limit: 2)
            XCTAssertEqual(updated.map(\.fire), [first.fire, later])
            XCTAssertEqual(updated.map(\.ids), [[newcomer.id.uuidString], [original[moved].id.uuidString]])
            let replacement = try XCTUnwrap(updated.first).request(calendar: cal)
            let rescheduled = try XCTUnwrap(updated.last).request(calendar: cal)
            XCTAssertEqual(old.identifier, replacement.identifier)
            XCTAssertNotEqual(old.identifier, rescheduled.identifier)
            XCTAssertFalse(Reminders.shouldPresent(old, garden: garden, pro: true, now: first.fire))
            XCTAssertTrue(Reminders.shouldPresent(replacement, garden: garden, pro: true, now: first.fire))
            XCTAssertFalse(Reminders.shouldPresent(rescheduled, garden: garden, pro: true, now: first.fire))
            XCTAssertTrue(Reminders.shouldPresent(rescheduled, garden: garden, pro: true, now: later))
            XCTAssertFalse(Reminders.shouldPresent(old, garden: garden, pro: true, now: later))

            garden.habits[moved].reminders = [480]
            XCTAssertTrue(Reminders.shouldPresent(old, garden: garden, pro: true, now: later))
            XCTAssertFalse(Reminders.shouldPresent(rescheduled, garden: garden, pro: true, now: later))
        }
    }
}
