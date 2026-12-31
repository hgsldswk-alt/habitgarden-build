import Foundation
import UserNotifications
import XCTest
@testable import HabitGarden

final class ReminderTests: XCTestCase {
    func testMergeBeforeLimitIncludesAllHabitsAtEachOfTheFirst64Times() throws {
        let habits = (1...22).map {
            Habit(name: "H\($0)", reminders: [1200, 480, 780], start: "2026-01-05")
        }
        let garden = GardenData(habits: habits)
        let cal = garden.calendar
        let start = try XCTUnwrap(Day.date("2026-01-05", cal))
        let notices = Reminders.plan(garden, from: start)
        XCTAssertEqual(notices.count, 64)
        XCTAssertEqual(Set(notices.map(\.name)).count, 64)
        XCTAssertEqual(notices.map(\.fire), notices.map(\.fire).sorted())
        XCTAssertEqual(notices.prefix(3).map { cal.component(.hour, from: $0.fire) }, [8, 13, 20])
        XCTAssertTrue(notices.allSatisfy { $0.ids == habits.map { $0.id.uuidString } })
        XCTAssertEqual(Day.key(try XCTUnwrap(notices.last?.fire), cal), "2026-01-26")
        XCTAssertTrue(Reminders.plan(garden, from: start, limit: 0).isEmpty)
    }

    func testSpringForwardSkipsMissingTimeAndRetainsTheRealThreeAM() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let cal = Day.calendar(firstWeekday: 2, zone: zone)
        let start = try XCTUnwrap(Day.date("2026-03-08", cal))
        let h = Habit(name: "Walk", reminders: [150, 180], start: "2026-03-08")
        let garden = GardenData(habits: [h])
        let notices = Reminders.plan(garden, from: start, limit: 2, calendar: cal)
        XCTAssertEqual(notices.map { Day.key($0.fire, cal) }, ["2026-03-08", "2026-03-09"])
        XCTAssertEqual(notices.map { cal.component(.hour, from: $0.fire) }, [3, 2])
        XCTAssertEqual(notices.map { cal.component(.minute, from: $0.fire) }, [0, 30])
        XCTAssertEqual(notices.first?.ids, [h.id.uuidString])
    }

    func testMidnightIsIncludedOnceAndSkippedWhenAlreadyDue() throws {
        let h = Habit(name: "Tea", reminders: [0], start: "2026-01-05")
        let garden = GardenData(habits: [h])
        let midnight = try XCTUnwrap(Day.date("2026-01-06", garden.calendar))
        let before = Reminders.plan(garden, from: midnight.addingTimeInterval(-60), limit: 1)
        XCTAssertEqual(before.first?.fire, midnight)
        let after = Reminders.plan(garden, from: midnight, limit: 1)
        XCTAssertEqual(after.first?.fire, Day.next(midnight, garden.calendar))
    }

    func testLeaveFillsWeeklyQuotaUntilNextWeekWithoutAnotherReminder() throws {
        var h = Habit(name: "Walk", frequency: .weekly(2), reminders: [480], start: "2026-01-05")
        h.record(1, key: h.start)
        h.markLeave(true, key: "2026-01-06")
        let garden = GardenData(habits: [h])
        let cal = garden.calendar
        let start = try XCTUnwrap(Day.date("2026-01-07", cal))
        let next = try XCTUnwrap(Reminders.plan(garden, from: start, limit: 1).first)
        XCTAssertEqual(Day.key(next.fire, cal), "2026-01-12")
    }

    func testLastScheduledSlotRejectsEarlyDeliveryButAllowsSameDayDelay() throws {
        let day = "2027-01-04"
        let garden = GardenData(habits: (0..<12).map { i in
            Habit(name: "H\(i)", reminders: [480, 481 + i], start: day)
        })
        let cal = garden.calendar
        let start = try XCTUnwrap(Day.date(day, cal))
        let plan = Reminders.plan(garden, from: start)
        XCTAssertEqual(plan.count, 64)
        let last = try XCTUnwrap(plan.last)
        let request = last.request(calendar: cal)
        for (offset, expected) in [(-1, false), (0, true), (1, true), (86400, false)] {
            let now = last.fire.addingTimeInterval(TimeInterval(offset))
            XCTAssertEqual(Reminders.shouldPresent(request, garden: garden, pro: true, now: now), expected, "offset: \(offset)")
        }
    }

    func testForegroundRechecksGroupedHabitsAndSettingsAgainstCurrentData() throws {
        let day = "2026-01-05"
        let a = Habit(name: "Tea", reminders: [480], start: day)
        let b = Habit(name: "Walk", reminders: [480], start: day)
        var garden = GardenData(habits: [a, b])
        let start = try XCTUnwrap(Day.date(day, garden.calendar))
        let notice = try XCTUnwrap(Reminders.plan(garden, from: start, limit: 1).first)
        let request = notice.request(calendar: garden.calendar)
        XCTAssertEqual(request.content.title, L("习惯提醒"))
        XCTAssertEqual(request.content.body, L("打开今天的清单，看看还有哪些习惯待打卡。"))
        func allowed() -> Bool {
            Reminders.shouldPresent(request, garden: garden, pro: false, now: notice.fire)
        }
        XCTAssertTrue(allowed())
        garden.remindersEnabled = false
        XCTAssertFalse(allowed())
        garden.remindersEnabled = true
        garden.habits[0].record(1, key: day)
        XCTAssertTrue(allowed())
        garden.habits[1].markLeave(true, key: day)
        XCTAssertFalse(allowed())
        garden.habits[1].markLeave(false, key: day)
        garden.habits[1].reminders = [540]
        XCTAssertFalse(allowed())
    }
}
