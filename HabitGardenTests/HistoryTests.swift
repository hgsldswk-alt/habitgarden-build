import Foundation
import XCTest
@testable import HabitGarden

final class HistoryTests: XCTestCase {
    private let cal = Day.calendar(firstWeekday: 2, zone: TimeZone(secondsFromGMT: 0)!)

    private func date(_ key: String) throws -> Date {
        try XCTUnwrap(Day.date(key, cal))
    }

    @MainActor
    func testTodayGoalChangesWithoutTruncatingRecordedMinutes() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let key = Day.key(store.today, store.calendar)
        var draft = Habit(name: "Read", goal: 30, unit: .minutes)
        XCTAssertTrue(store.save(draft))
        XCTAssertTrue(store.complete([draft.id], on: store.today))
        draft.goal = 5
        XCTAssertTrue(store.save(draft))
        let lowered = try XCTUnwrap(store.habits.first { $0.id == draft.id })
        XCTAssertEqual(lowered.logs[key]?.target, 5)
        XCTAssertEqual(lowered.logs[key]?.count, 30)
        XCTAssertEqual(lowered.total, 1)
        let saved = try JSONEncoder().encode(GardenData(habits: [lowered]))
        let decoded = try JSONDecoder().decode(GardenData.self, from: saved)
        try decoded.validate()
        XCTAssertEqual(decoded.habits.first?.logs[key]?.count, 30)
        draft.goal = 30
        XCTAssertTrue(store.save(draft))
        let restored = try XCTUnwrap(store.habits.first { $0.id == draft.id })
        XCTAssertEqual(restored.logs[key]?.target, 30)
        XCTAssertEqual(restored.logs[key]?.count, 30)
    }

    func testReducedGoalStillAllowsAnExplicitSingleStepDecrement() throws {
        var original = Habit(name: "Water", goal: 8, start: "2026-01-01")
        original.record(7, key: original.start)
        var changed = original
        changed.goal = 2
        changed.preserveHistory(from: original, effectiveOn: original.start)
        changed.complete(key: original.start)
        XCTAssertEqual(changed.logs[original.start]?.count, 7)
        changed.record(6, key: original.start)
        XCTAssertEqual(changed.logs[original.start]?.count, 6)
        changed.logs[original.start]?.count = 1441
        XCTAssertThrowsError(try GardenData(habits: [changed]).validate())
    }

    func testClearingAndCancelingLeaveKeepOldTargetForBackfill() throws {
        let key = "2026-01-01"
        var h = Habit(name: "Water", goal: 8, start: key)
        h.record(8, key: key)
        h.markLeave(true, key: "2026-01-02")
        h.goal = 1
        h.record(0, key: key)
        h.markLeave(false, key: "2026-01-02")
        for day in [key, "2026-01-02"] {
            XCTAssertEqual(h.logs[day]?.hasActivity, false)
            XCTAssertEqual(h.logs[day]?.target, 8)
            h.record(1, key: day)
            XCTAssertEqual(h.logs[day]?.finished(h.goal), false)
            XCTAssertEqual(h.logs[day]?.target, 8)
        }
        XCTAssertEqual(h.total, 0)
        try GardenData(habits: [h]).validate()
    }

    func testBatchAndWidgetCompletionRememberPartialMinutesAcrossReload() throws {
        let key = "2026-01-05"
        var h = Habit(name: "Read", goal: 30, unit: .minutes, start: key)
        h.record(12, key: key)
        h.complete(key: key)
        h.complete(key: key)
        h.undo(key: key)
        XCTAssertEqual(h.logs[key]?.count, 12)
        var garden = GardenData(habits: [h])
        let local = try XCTUnwrap(Day.date(key, garden.calendar))
        garden.check(id: h.id, on: local)
        let saved = try JSONEncoder().encode(garden)
        let decoded = try JSONDecoder().decode(GardenData.self, from: saved)
        try decoded.validate()
        var restored = try XCTUnwrap(decoded.habits.first)
        XCTAssertEqual(restored.logs[key]?.count, 30)
        restored.undo(key: key)
        XCTAssertEqual(restored.logs[key]?.count, 12)
        restored.complete(key: key)
        restored.record(9, key: key)
        XCTAssertNil(restored.logs[key]?.priorMinutes)
    }

    func testFrequencyChangeDoesNotRetroactivelyScheduleRestDays() throws {
        var january = Habit(name: "Run", frequency: .weekdays([2]), start: "2026-01-05")
        for day in ["2026-01-05", "2026-01-12", "2026-01-19", "2026-01-26"] {
            january.record(1, key: day)
        }
        var edited = january
        edited.frequency = .daily
        edited.preserveHistory(from: january, effectiveOn: "2026-02-02")
        let saved = try JSONEncoder().encode(edited)
        let restored = try JSONDecoder().decode(Habit.self, from: saved)
        try GardenData(habits: [restored]).validate()
        let m = HabitMetrics.evaluate(restored, through: try date("2026-01-31"), calendar: cal)
        XCTAssertEqual(m.completed, 4)
        XCTAssertEqual(m.expected, 4)
        XCTAssertEqual(m.current, 4)
        XCTAssertFalse(restored.scheduled(on: try date("2026-02-01"), calendar: cal))
        XCTAssertTrue(restored.scheduled(on: try date("2026-02-03"), calendar: cal))
        var revised = restored
        revised.frequency = .interval(2)
        revised.preserveHistory(from: restored, effectiveOn: "2026-02-02")
        XCTAssertEqual(revised.frequencyHistory.count, 2)
        XCTAssertTrue(revised.scheduled(on: try date("2026-02-02"), calendar: cal))
        XCTAssertFalse(revised.scheduled(on: try date("2026-02-03"), calendar: cal))
        revised.frequencyHistory["2026-01-05"] = .interval(0)
        XCTAssertThrowsError(try GardenData(habits: [revised]).validate())
    }

    func testMidweekRuleChangeKeepsPriorDaysAndWeeklyQuotaSeparate() throws {
        var original = Habit(frequency: .weekly(2), start: "2026-01-05")
        original.record(1, key: original.start)
        original.markLeave(true, key: "2026-01-06")
        var daily = original
        daily.frequency = .daily
        daily.preserveHistory(from: original, effectiveOn: "2026-01-07")
        daily.record(1, key: "2026-01-07")
        let m = HabitMetrics.evaluate(daily, through: try date("2026-01-07"), calendar: cal)
        XCTAssertEqual(m.completed, 2)
        XCTAssertEqual(m.expected, 2)
        XCTAssertEqual(m.current, 1)
        XCTAssertFalse(m.currentIsWeekly)
        XCTAssertTrue(m.longestIsWeekly)
    }

    func testAprilDoesNotChargeAgainForQuotaMetInMarch() throws {
        var h = Habit(frequency: .weekly(2), start: "2026-03-30")
        for day in ["2026-03-30", "2026-03-31", "2026-04-06", "2026-04-07", "2026-04-13",
                    "2026-04-14", "2026-04-20", "2026-04-21", "2026-04-27", "2026-04-28"] {
            h.record(1, key: day)
        }
        let summary = ReviewSummary(habits: [h], date: try date("2026-04-01"), period: .month,
                                    today: try date("2026-05-02"), calendar: cal)
        XCTAssertEqual(summary.visits, 8)
        XCTAssertEqual(summary.best?.metrics.expected, 8)
        XCTAssertEqual(summary.best?.metrics.completed, 8)
        XCTAssertEqual(summary.best?.metrics.rate, 1)
    }

    func testJanuaryCarriesOverBothLeaveAndCompletionsWithoutCountingDecemberVisits() throws {
        var h = Habit(frequency: .weekly(3), start: "2025-12-29")
        h.record(1, key: "2025-12-29")
        h.markLeave(true, key: "2025-12-30")
        h.record(1, key: "2026-01-01")
        let summary = ReviewSummary(habits: [h], date: try date("2026-01-01"), period: .year,
                                    today: try date("2026-01-04"), calendar: cal)
        XCTAssertEqual(summary.visits, 1)
        XCTAssertEqual(summary.best?.metrics.completed, 1)
        XCTAssertEqual(summary.best?.metrics.expected, 1)
    }

    func testLeaveSatisfiesWeeklyRemainderWithoutCountingAsCompletion() throws {
        var h = Habit(name: "Run", frequency: .weekly(2), reminders: [480], start: "2026-01-05")
        h.record(1, key: h.start)
        h.markLeave(true, key: "2026-01-06")
        let wednesday = try date("2026-01-07")
        let progress = h.weekProgress(on: wednesday, calendar: cal)
        XCTAssertEqual(progress.completed, 1)
        XCTAssertEqual(progress.required, 1)
        XCTAssertEqual(progress.remaining, 0)
        XCTAssertTrue(h.due(on: try date(h.start), calendar: cal))
        XCTAssertTrue(h.due(on: try date("2026-01-06"), calendar: cal))
        XCTAssertFalse(h.due(on: wednesday, calendar: cal))
        XCTAssertFalse(h.pending(on: wednesday, calendar: cal))
        let m = HabitMetrics.evaluate(h, through: wednesday, calendar: cal)
        XCTAssertEqual(m.completed, 1)
        XCTAssertEqual(m.expected, 1)
        XCTAssertEqual(m.current, 1)
        var garden = GardenData(habits: [h])
        let notices = Reminders.plan(garden, from: wednesday, limit: 1, calendar: cal)
        XCTAssertEqual(Day.key(try XCTUnwrap(notices.first?.fire), cal), "2026-01-12")
        let local = try XCTUnwrap(Day.date("2026-01-07", garden.calendar))
        garden.check(id: h.id, on: local)
        XCTAssertNil(garden.habits[0].logs["2026-01-07"])
        h.logs["2026-01-07"] = DayLog(count: 1, target: 2)
        XCTAssertTrue(h.due(on: wednesday, calendar: cal))
        XCTAssertFalse(h.pending(on: wednesday, calendar: cal))
        h.markLeave(false, key: "2026-01-06")
        XCTAssertTrue(h.pending(on: wednesday, calendar: cal))
    }

    func testLocalMidnightGapDoesNotShiftNextDayOrInterval() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Santiago"))
        let local = Day.calendar(firstWeekday: 2, zone: zone)
        let sunday = try XCTUnwrap(Day.date("2026-09-06", local))
        let monday = try XCTUnwrap(Day.date("2026-09-07", local))
        let tuesday = try XCTUnwrap(Day.date("2026-09-08", local))
        XCTAssertEqual(Day.next(sunday, local), monday)
        var h = Habit(start: "2026-09-06")
        h.record(1, key: h.start)
        h.record(1, key: "2026-09-07")
        XCTAssertEqual(HabitMetrics.evaluate(h, through: monday, calendar: local).current, 2)
        h.frequency = .interval(2)
        XCTAssertFalse(h.scheduled(on: monday, calendar: local))
        XCTAssertTrue(h.scheduled(on: tuesday, calendar: local))
    }
}
