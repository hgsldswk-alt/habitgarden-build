import Foundation
import UserNotifications
import XCTest
@testable import HabitGarden

final class ReminderCapacityTests: XCTestCase {
    private let firstDay = "2027-01-04"

    private func makeGarden() -> GardenData {
        let habits = (0..<12).map { i in
            Habit(name: "H\(i)", reminders: [480, 481 + i], start: firstDay)
        }
        return GardenData(habits: habits)
    }

    func testSharedSlotCountsOnceAndSlot65EntersAfterTheFirstFires() throws {
        let garden = makeGarden()
        let cal = garden.calendar
        let start = try XCTUnwrap(Day.date(firstDay, cal))
        let days = [firstDay, "2027-01-05", "2027-01-06", "2027-01-07", "2027-01-08"]
        let ids = garden.habits.map { $0.id.uuidString }
        let plan = Reminders.plan(garden, from: start, limit: 65)
        XCTAssertEqual(plan.count, 64)
        XCTAssertEqual(Set(plan.map(\.name)).count, 64)
        for (offset, notice) in plan.enumerated() {
            let minute = offset % 13
            XCTAssertEqual(Day.key(notice.fire, cal), days[offset / 13])
            XCTAssertEqual(cal.component(.hour, from: notice.fire), 8)
            XCTAssertEqual(cal.component(.minute, from: notice.fire), minute)
            XCTAssertEqual(notice.ids, minute == 0 ? ids : [ids[minute - 1]])
        }
        let first = try XCTUnwrap(plan.first)
        let advanced = Reminders.plan(garden, from: first.fire, limit: 65)
        XCTAssertEqual(advanced.count, 64)
        XCTAssertEqual(advanced.dropLast().map(\.name), plan.dropFirst().map(\.name))
        let last = try XCTUnwrap(advanced.last)
        XCTAssertEqual(Day.key(last.fire, cal), "2027-01-08")
        XCTAssertEqual(cal.component(.hour, from: last.fire), 8)
        XCTAssertEqual(cal.component(.minute, from: last.fire), 12)
        XCTAssertEqual(last.ids, [ids[11]])
    }

    func testOnlyOriginalMembersCanKeepAnOldGroupedRequestAlive() throws {
        var garden = makeGarden()
        let cal = garden.calendar
        let start = try XCTUnwrap(Day.date(firstDay, cal))
        let first = try XCTUnwrap(Reminders.plan(garden, from: start, limit: 1).first)
        let request = first.request(calendar: cal)
        let original = garden.habits.map { $0.id.uuidString }
        XCTAssertEqual(request.content.userInfo["habits"] as? [String], original)
        for i in 0..<11 { garden.habits[i].record(1, key: firstDay) }
        XCTAssertTrue(Reminders.shouldPresent(request, garden: garden, pro: true, now: first.fire))
        let remaining = try XCTUnwrap(Reminders.plan(garden, from: start, limit: 1).first)
        XCTAssertEqual(remaining.ids, [original[11]])
        garden.habits[11].record(1, key: firstDay)
        XCTAssertFalse(Reminders.shouldPresent(request, garden: garden, pro: true, now: first.fire))
        let tomorrow = try XCTUnwrap(Reminders.plan(garden, from: first.fire, limit: 1).first)
        XCTAssertEqual(Day.key(tomorrow.fire, cal), "2027-01-05")
        XCTAssertEqual(tomorrow.ids, original)
        let newcomer = Habit(name: "New", reminders: [480], start: firstDay)
        garden.habits.append(newcomer)
        XCTAssertFalse(Reminders.shouldPresent(request, garden: garden, pro: true, now: first.fire))
        let replacement = try XCTUnwrap(Reminders.plan(garden, from: start, limit: 1).first)
        XCTAssertEqual(replacement.ids, [newcomer.id.uuidString])
        let fresh = replacement.request(calendar: cal)
        XCTAssertTrue(Reminders.shouldPresent(fresh, garden: garden, pro: true, now: first.fire))
    }
}
