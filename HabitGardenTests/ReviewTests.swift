import XCTest
import UIKit
@testable import HabitGarden

final class ReviewTests: XCTestCase {
    private let calendar = Day.calendar(firstWeekday: 2, zone: TimeZone(secondsFromGMT: 9 * 3600) ?? .current)

    private func date(_ key: String) throws -> Date {
        try XCTUnwrap(Day.date(key, calendar))
    }

    func testLeapMonthUsesRecordedGoalAndHistoricalStage() throws {
        var habit = Habit(goal: 2, start: "2024-02-27")
        habit.record(2, key: "2024-02-27")
        habit.markLeave(true, key: "2024-02-28")
        habit.record(2, key: "2024-02-29")
        habit.goal = 8
        habit.record(8, key: "2024-03-01")
        let summary = ReviewSummary(habits: [habit], date: try date("2024-02-29"), period: .month,
                                    today: try date("2024-03-02"), calendar: calendar)
        XCTAssertEqual(summary.points.count, 29)
        XCTAssertEqual(summary.points.suffix(3).map(\.count), [1, 0, 1])
        XCTAssertEqual(summary.visits, 2)
        XCTAssertEqual(summary.best?.metrics.rate, 1)
        XCTAssertEqual(summary.best?.habit.stage, 0)
        XCTAssertEqual(habit.stage, 1)
    }

    func testWeeklyQuotaAtMonthEndExcludesFollowingMonth() throws {
        var habit = Habit(frequency: .weekly(3), start: "2025-03-31")
        habit.record(1, key: "2025-03-31")
        habit.record(1, key: "2025-04-01")
        let summary = ReviewSummary(habits: [habit], date: try date("2025-03-31"), period: .month,
                                    today: try date("2025-04-04"), calendar: calendar)
        XCTAssertEqual(summary.best?.metrics.expected, 1)
        XCTAssertEqual(summary.best?.metrics.completed, 1)
        XCTAssertEqual(summary.activeDays, 1)
    }

    func testWeekStartChangesBucketsAcrossYearsWithoutDiscardingExtraCheckIns() throws {
        var habit = Habit(frequency: .weekly(2), start: "2024-12-01")
        for day in ["2024-12-29", "2024-12-30", "2025-01-01", "2025-01-03"] {
            habit.record(1, key: day)
        }
        let focus = try date("2025-01-02")
        let today = try date("2025-01-08")
        let monday = ReviewSummary(habits: [habit], date: focus, period: .week, today: today, calendar: calendar)
        let sunday = ReviewSummary(habits: [habit], date: focus, period: .week, today: today,
                                   calendar: Day.calendar(firstWeekday: 1, zone: calendar.timeZone))
        XCTAssertEqual(monday.points.first?.id, try date("2024-12-30"))
        XCTAssertEqual(monday.points.map(\.count), [1, 0, 1, 0, 1, 0, 0])
        XCTAssertEqual(monday.visits, 3)
        XCTAssertEqual(monday.best?.metrics.completed, 2)
        XCTAssertEqual(sunday.points.first?.id, try date("2024-12-29"))
        XCTAssertEqual(sunday.visits, 4)
    }

    func testYearGroupsByMonthAndCountsDistinctDays() throws {
        var daily = Habit(start: "2026-01-31")
        daily.record(1, key: "2026-01-31")
        daily.record(1, key: "2026-02-01")
        var second = Habit(start: "2026-02-01")
        second.record(1, key: "2026-02-01")
        let today = try date("2026-02-01")
        let summary = ReviewSummary(habits: [second, daily], date: today, period: .year,
                                    today: today, calendar: calendar)
        XCTAssertEqual(summary.points.count, 12)
        XCTAssertEqual(summary.points.prefix(3).map(\.count), [1, 2, 0])
        XCTAssertEqual(summary.points.filter(\.future).count, 10)
        XCTAssertEqual(summary.visits, 3)
        XCTAssertEqual(summary.activeDays, 2)
        XCTAssertEqual(summary.best?.id, daily.id)
    }

    func testUnstartedHabitDoesNotAppearInPastReport() throws {
        let summary = ReviewSummary(habits: [Habit(start: "2026-06-01")], date: try date("2026-05-31"),
                                    period: .month, today: try date("2026-06-02"), calendar: calendar)
        XCTAssertTrue(summary.results.isEmpty)
        XCTAssertNil(summary.best)
        XCTAssertEqual(summary.visits, 0)
        XCTAssertEqual(summary.percent, "—")
    }

    func testTimelineTracksOnePhotoPerDayNewestFirst() {
        var habit = Habit(start: "2026-04-29")
        for day in ["2026-04-29", "2026-04-30", "2026-05-01"] {
            habit.record(1, key: day)
        }
        habit.logs["2026-04-29"]?.photo = "first.jpg"
        habit.logs["2026-05-01"]?.photo = "last.jpg"
        habit.logs["2026-05-01"]?.photo = "new.jpg"
        XCTAssertEqual(PhotoStamp.entries(for: habit, calendar: calendar).map(\.name), ["new.jpg", "first.jpg"])
        habit.logs["2026-05-01"]?.photo = nil
        XCTAssertEqual(PhotoStamp.entries(for: habit, calendar: calendar).map(\.name), ["first.jpg"])
        XCTAssertEqual(habit.total, 3)
    }

    @MainActor
    func testReportImageIsPortraitAndThreeTimesTheCardSize() async throws {
        var habit = Habit(name: "A", start: "2026-01-01")
        habit.record(1, key: "2026-01-01")
        let today = try date("2026-01-02")
        let summary = ReviewSummary(habits: [habit], date: today, period: .month, today: today, calendar: calendar)
        let picture = ReportCard(title: "2026-01", month: 1, summary: summary).render()
        let pixels = try XCTUnwrap(picture?.cgImage)
        XCTAssertEqual(pixels.width, 1080)
        XCTAssertEqual(pixels.height, 1350)
    }

    @MainActor
    func testPhotoCodecRejectsInvalidInputAndBoundsLongEdge() async throws {
        XCTAssertNil(PhotoCodec.jpeg(Data([0, 1, 2])))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 2000, height: 1000)
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.green.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let jpeg = try XCTUnwrap(PhotoCodec.jpeg(png))
        XCTAssertTrue(jpeg.starts(with: [0xff, 0xd8]))
        let image = try XCTUnwrap(UIImage(data: jpeg)?.cgImage)
        XCTAssertLessThanOrEqual(image.width, 1600)
        XCTAssertLessThanOrEqual(abs(image.width - image.height * 2), 2)
        let thumbnail = try XCTUnwrap(PhotoCodec.thumbnail(jpeg, pixels: 480))
        XCTAssertLessThanOrEqual(thumbnail.width, 480)
    }
}
