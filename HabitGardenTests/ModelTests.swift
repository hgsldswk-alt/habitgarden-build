import Foundation
import XCTest
@testable import HabitGarden

final class ModelTests: XCTestCase {
    private let calendar = Day.calendar(firstWeekday: 2, zone: TimeZone(secondsFromGMT: 0)!)

    func testTemplateLibraryCoversAllFiveCategoriesAndBothUnits() throws {
        XCTAssertEqual(HabitCategory.allCases.count, 5)
        let templates = HabitCategory.allCases.flatMap(\.templates)
        XCTAssertGreaterThanOrEqual(templates.count, 40)
        XCTAssertEqual(Set(templates.map(\.id)).count, templates.count)
        XCTAssertEqual(Set(templates.map(\.habit.unit)), Set(GoalUnit.allCases))
        for category in HabitCategory.allCases {
            XCTAssertFalse(category.templates.isEmpty)
        }
        for template in templates {
            var habit = template.habit
            habit.start = "2026-01-01"
            XCTAssertEqual(habit.name, template.id)
            XCTAssertTrue(Limits.canUse(habit.plant, pro: false))
            XCTAssertTrue(habit.logs.isEmpty)
            try GardenData(habits: [habit]).validate()
        }
    }

    func testFreeCapsAndProUnlock() {
        XCTAssertTrue(Limits.canAddHabit(count: 2, pro: false))
        XCTAssertFalse(Limits.canAddHabit(count: 3, pro: false))
        XCTAssertFalse(Limits.canAddHabit(count: 15, pro: false))
        XCTAssertTrue(Limits.canAddGroup(count: 0, pro: false))
        XCTAssertFalse(Limits.canAddGroup(count: 1, pro: false))
        XCTAssertEqual(PlantKind.allCases.count, 12)
        let free = PlantKind.allCases.filter { Limits.canUse($0, pro: false) }
        XCTAssertEqual(free, [.sunflower, .tulip, .daisy])
        XCTAssertTrue(Limits.canUseWidget(small: true, pro: false))
        XCTAssertFalse(Limits.canUseWidget(small: false, pro: false))
        XCTAssertFalse(Limits.canShareReport(pro: false))
        XCTAssertTrue(Limits.canAddHabit(count: 10_000, pro: true))
        XCTAssertTrue(Limits.canAddGroup(count: 10_000, pro: true))
        XCTAssertTrue(PlantKind.allCases.allSatisfy { Limits.canUse($0, pro: true) })
        XCTAssertTrue(Limits.canUseWidget(small: true, pro: true))
        XCTAssertTrue(Limits.canUseWidget(small: false, pro: true))
        XCTAssertTrue(Limits.canShareReport(pro: true))
    }

    func testBackupDoesNotUnlockExtraHabitsOrPlants() {
        let plants: [PlantKind] = [.rose, .tulip, .sunflower, .daisy]
        let garden = GardenData(habits: plants.map { Habit(plant: $0) })
        XCTAssertEqual(garden.habits.map { garden.canTrack($0.id, pro: false) }, [false, true, true, false])
        XCTAssertTrue(garden.habits.allSatisfy { garden.canTrack($0.id, pro: true) })
    }

    @MainActor
    func testFreeModeBlocksNewPremiumChoicesButPreservesExistingHistory() async throws {
        let store = GardenStore(arguments: ["-demo", "paywall"])
        let before = store.data
        XCTAssertFalse(store.isPro)
        XCTAssertFalse(store.save(Habit(name: "Walk")))
        XCTAssertFalse(store.saveGroup(HabitGroup(name: "Evening")))
        var basic = try XCTUnwrap(store.habits.first { $0.plant == .sunflower })
        basic.plant = .rose
        XCTAssertFalse(store.save(basic))
        XCTAssertTrue(store.showPaywall)
        XCTAssertEqual(store.data, before)
        var existing = try XCTUnwrap(store.habits.first { $0.plant == .rose })
        existing.name = "Breakfast"
        XCTAssertTrue(store.save(existing))
        let edited = try XCTUnwrap(store.habits.first { $0.id == existing.id })
        XCTAssertEqual(edited.logs, existing.logs)
        XCTAssertEqual(edited.name, existing.name)
        XCTAssertEqual(edited.plant, .rose)
    }

    func testFrequencyBoundaries() {
        XCTAssertTrue(Frequency.daily.valid)
        XCTAssertFalse(Frequency.weekdays([]).valid)
        XCTAssertFalse(Frequency.weekdays([0, 2]).valid)
        XCTAssertFalse(Frequency.weekdays([1, 8]).valid)
        XCTAssertTrue(Frequency.weekdays(Set(1...7)).valid)
        XCTAssertFalse(Frequency.weekly(0).valid)
        XCTAssertTrue(Frequency.weekly(1).valid)
        XCTAssertTrue(Frequency.weekly(7).valid)
        XCTAssertFalse(Frequency.weekly(8).valid)
        XCTAssertFalse(Frequency.interval(0).valid)
        XCTAssertTrue(Frequency.interval(1).valid)
        XCTAssertTrue(Frequency.interval(365).valid)
        XCTAssertFalse(Frequency.interval(366).valid)
    }

    func testScheduleUsesWeekdayAndStartDateAcrossLeapDay() throws {
        let before = try XCTUnwrap(Day.date("2024-02-27", calendar))
        let first = try XCTUnwrap(Day.date("2024-02-28", calendar))
        let leap = try XCTUnwrap(Day.date("2024-02-29", calendar))
        let march = try XCTUnwrap(Day.date("2024-03-01", calendar))
        var h = Habit(start: "2024-02-28")
        XCTAssertFalse(h.scheduled(on: before, calendar: calendar))
        XCTAssertTrue(h.scheduled(on: first, calendar: calendar))
        h.frequency = .weekdays([4, 5])
        XCTAssertTrue(h.scheduled(on: leap, calendar: calendar))
        XCTAssertFalse(h.scheduled(on: march, calendar: calendar))
        h.frequency = .interval(2)
        XCTAssertTrue(h.scheduled(on: first, calendar: calendar))
        XCTAssertFalse(h.scheduled(on: leap, calendar: calendar))
        XCTAssertTrue(h.scheduled(on: march, calendar: calendar))
        h.frequency = .weekly(2)
        XCTAssertFalse(h.scheduled(on: before, calendar: calendar))
        XCTAssertTrue(h.scheduled(on: march, calendar: calendar))
    }

    func testWeekCountRespectsStartOfWeekAndLeave() throws {
        let monday = try XCTUnwrap(Day.date("2026-01-05", calendar))
        var h = Habit(frequency: .weekly(3), start: "2025-12-28")
        for key in ["2026-01-04", "2026-01-05", "2026-01-06"] {
            h.record(1, key: key)
        }
        h.markLeave(true, key: "2026-01-06")
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        XCTAssertEqual(h.weekCount(on: monday, calendar: calendar), 1)
        XCTAssertEqual(h.weekCount(on: monday, calendar: sundayFirst), 2)
        h.markLeave(false, key: "2026-01-06")
        XCTAssertEqual(h.weekCount(on: monday, calendar: calendar), 2)
    }

    func testGrowthCountsCompletedDaysInsteadOfIndividualTaps() {
        var h = Habit(goal: 8, start: "2026-01-01")
        XCTAssertEqual(h.stage, 0)
        for day in 1...31 {
            let key = String(format: "2026-01-%02d", day)
            h.record(7, key: key)
            XCTAssertEqual(h.total, day - 1)
            h.record(8, key: key)
            h.record(9, key: key)
            XCTAssertEqual(h.logs[key]?.count, 8)
            XCTAssertEqual(h.total, day)
            let expected = day < 3 ? 0 : (day < 10 ? 1 : (day < 30 ? 2 : 3))
            XCTAssertEqual(h.stage, expected)
        }
        h.record(0, key: "2026-01-31")
        h.markLeave(true, key: "2026-01-30")
        XCTAssertEqual(h.total, 29)
        XCTAssertEqual(h.stage, 2)
    }

    func testGoalEditKeepsCompletedAndPartialHistory() throws {
        var h = Habit(goal: 10, unit: .minutes, start: "2026-04-01")
        h.record(10, key: "2026-04-01")
        h.record(5, key: "2026-04-02")
        h.goal = 20
        XCTAssertEqual(h.total, 1)
        h.record(10, key: "2026-04-02")
        h.record(10, key: "2026-04-03")
        XCTAssertEqual(h.total, 2)
        XCTAssertEqual(h.logs["2026-04-02"]?.target, 10)
        XCTAssertEqual(h.logs["2026-04-03"]?.target, 20)
        h.goal = 2
        let saved = try JSONEncoder().encode(h)
        let restored = try JSONDecoder().decode(Habit.self, from: saved)
        XCTAssertEqual(restored.total, 2)
        XCTAssertEqual(restored, h)
    }

    func testSharedCheckInSkipsLeaveAndDaysOffAndCapsAtTarget() throws {
        var h = Habit(frequency: .weekdays([2, 3]), goal: 2, start: "2026-01-05")
        h.markLeave(true, key: "2026-01-06")
        var data = GardenData(habits: [h])
        let monday = try XCTUnwrap(Day.date("2026-01-05", data.calendar))
        let tuesday = try XCTUnwrap(Day.date("2026-01-06", data.calendar))
        let wednesday = try XCTUnwrap(Day.date("2026-01-07", data.calendar))
        for _ in 0..<4 {
            for day in [monday, tuesday, wednesday] { data.check(id: h.id, on: day) }
        }
        XCTAssertEqual(data.habits[0].logs["2026-01-05"]?.count, 2)
        XCTAssertEqual(data.habits[0].logs["2026-01-06"]?.leave, true)
        XCTAssertEqual(data.habits[0].logs["2026-01-06"]?.count, 0)
        XCTAssertNil(data.habits[0].logs["2026-01-07"])
        XCTAssertEqual(data.habits[0].total, 1)
    }

    func testWeeklyTaskLeavesListAfterQuotaUntilNextWeek() throws {
        let h = Habit(name: "Run", frequency: .weekly(1), goal: 30, unit: .minutes, start: "2026-01-05")
        var garden = GardenData(habits: [h])
        let monday = try XCTUnwrap(Day.date("2026-01-05", garden.calendar))
        let tuesday = try XCTUnwrap(Day.date("2026-01-06", garden.calendar))
        let next = try XCTUnwrap(Day.date("2026-01-12", garden.calendar))
        garden.check(id: h.id, on: monday)
        let checked = garden.habits[0]
        XCTAssertEqual(checked.logs[h.start]?.count, 30)
        XCTAssertTrue(checked.due(on: monday, calendar: garden.calendar))
        XCTAssertFalse(checked.due(on: tuesday, calendar: garden.calendar))
        XCTAssertTrue(checked.due(on: next, calendar: garden.calendar))
    }

    @MainActor
    func testBatchCompletionAndGroupDeletionInIsolatedDemo() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let group = HabitGroup(name: "Morning")
        XCTAssertTrue(store.saveGroup(group))
        let a = Habit(name: "Water", goal: 8, groupID: group.id)
        let b = Habit(name: "Read", goal: 15, unit: .minutes, groupID: group.id)
        XCTAssertTrue(store.save(a))
        XCTAssertTrue(store.save(b))
        let today = store.today
        let key = Day.key(today, store.calendar)
        store.check(a.id, on: today)
        store.setLeave(true, for: b.id, on: today)
        store.complete([a.id, b.id], on: today)
        store.complete([a.id, b.id], on: today)
        store.deleteGroup(group.id)
        let water = try XCTUnwrap(store.habits.first { $0.id == a.id })
        let reading = try XCTUnwrap(store.habits.first { $0.id == b.id })
        XCTAssertNil(water.groupID)
        XCTAssertNil(reading.groupID)
        XCTAssertEqual(water.logs[key]?.count, 8)
        XCTAssertEqual(water.total, 1)
        XCTAssertEqual(reading.logs[key]?.leave, true)
        XCTAssertEqual(reading.total, 0)
    }
}
