import Foundation
import UserNotifications
import XCTest
@testable import HabitGarden

final class ClockGapOwnershipTests: XCTestCase {
    func testSkippedMinuteNeverAttachesToAnotherHabit() throws {
        for (zone, day, tomorrow, gap, edge, shifted) in [
            ("America/Los_Angeles", "2026-03-08", "2026-03-09", 150, 180, 210),
            ("Australia/Lord_Howe", "2026-10-04", "2026-10-05", 135, 150, 165)
        ] {
            let cal = Day.calendar(firstWeekday: 2, zone: try XCTUnwrap(TimeZone(identifier: zone)))
            let start = try XCTUnwrap(Day.date(day, cal))
            let skipped = Habit(name: "Tea", reminders: [gap], start: day)
            let boundary = Habit(name: "Walk", reminders: [edge], start: day)
            let later = Habit(name: "Read", reminders: [shifted], start: day)
            let garden = GardenData(habits: [later, skipped, boundary])
            let notices = Reminders.plan(garden, from: start, limit: 5, calendar: cal)
            let owners = [boundary, later, skipped, boundary, later].map { [$0.id.uuidString] }

            XCTAssertEqual(notices.map { Day.key($0.fire, cal) },
                           [day, day, tomorrow, tomorrow, tomorrow], zone)
            XCTAssertEqual(notices.map {
                cal.component(.hour, from: $0.fire) * 60 + cal.component(.minute, from: $0.fire)
            }, [edge, shifted, gap, edge, shifted], zone)
            XCTAssertEqual(notices.map(\.ids), owners, zone)
            let deliveredIDs = try notices.map { notice in
                let request = notice.request(calendar: cal)
                return try XCTUnwrap(request.content.userInfo["habits"] as? [String], zone)
            }
            XCTAssertEqual(deliveredIDs, owners, zone)
        }
    }
}
