import Foundation
import XCTest
@testable import HabitGarden

final class FlowerTests: XCTestCase {
    private let cal = Day.calendar(firstWeekday: 2)
    private let key = "2026-01-05"

    private func day(_ key: String) throws -> Date { try XCTUnwrap(Day.date(key, cal)) }

    private func earned(_ days: Int) -> FlowerLedger {
        FlowerLedger(claimedDays: (1...days).map { String(format: "2025-12-%02d", $0) })
    }

    func testMaximumStageAtOneHundredCompletedDays() throws {
        var habit = Habit(name: "Water", goal: 8, start: key)
        let start = try day(key)
        XCTAssertEqual(Habit.growthThresholds, [0, 3, 10, 30, 100])
        for index in 0..<101 {
            let date = try XCTUnwrap(cal.date(byAdding: .day, value: index, to: start))
            habit.complete(key: Day.key(date, cal))
            if index == 98 { XCTAssertEqual(habit.stage, 3) }
            if index >= 99 { XCTAssertEqual(habit.stage, 4) }
        }
        habit.undo(key: key)
        XCTAssertEqual(habit.total, 100)
        XCTAssertEqual(habit.stage, 4)
        habit.markLeave(true, key: "2026-01-06")
        XCTAssertEqual(habit.stage, 3)
        XCTAssertEqual(Habit.stageTitles.count, 5)
    }

    func testOnlyTodaysLastGoalEarnsFlowersAndUndoCannotFarmThem() throws {
        let now = try day(key)
        let tomorrow = try day("2026-01-06")
        for pro in [false, true] {
            var garden = GardenData()
            XCTAssertFalse(garden.claimFlowers(for: key, now: now, pro: pro))
            garden.habits = [Habit(name: "A", goal: 2, start: key), Habit(name: "B", start: key),
                             Habit(name: "C", frequency: .weekdays([4]), start: key)]
            garden.habits[0].record(1, key: key)
            garden.habits[1].markLeave(true, key: key)
            XCTAssertFalse(garden.claimFlowers(for: key, now: now, pro: pro))
            garden.habits[0].markLeave(true, key: key)
            XCTAssertFalse(garden.claimFlowers(for: key, now: now, pro: pro))
            garden.habits[0].record(2, key: key)
            XCTAssertFalse(garden.claimFlowers(for: key, now: tomorrow, pro: pro))
            XCTAssertTrue(garden.claimFlowers(for: key, now: now, pro: pro))
            XCTAssertFalse(garden.claimFlowers(for: key, now: now.addingTimeInterval(3600), pro: pro))
            garden.habits[0].undo(key: key)
            XCTAssertEqual(garden.ledger.balance, 3)
            garden.habits[0].complete(key: key)
            XCTAssertFalse(garden.claimFlowers(for: key, now: now, pro: pro))
            for i in 0...1 { garden.habits[i].complete(key: "2026-01-06") }
            XCTAssertFalse(garden.claimFlowers(for: "2026-01-06", now: now, pro: pro))
            XCTAssertTrue(garden.claimFlowers(for: "2026-01-06", now: tomorrow, pro: pro))
            XCTAssertEqual(garden.ledger.claimedDays, [key, "2026-01-06"])
            XCTAssertEqual(garden.ledger.balance, 6)
            try garden.validate()
        }
    }

    func testCompletedWeeklyQuotaAndReadOnlyRowsMatchTodayList() throws {
        var weekly = Habit(name: "Run", frequency: .weekly(1), start: key)
        weekly.complete(key: key)
        var daily = Habit(name: "Read", start: key)
        daily.complete(key: "2026-01-06")
        var garden = GardenData(habits: [weekly, daily, Habit(name: "Later", start: "2026-02-01"),
                                         Habit(name: "Locked", start: key)])
        let now = try day("2026-01-06")
        XCTAssertFalse(garden.claimFlowers(for: "2026-01-06", now: now, pro: true))
        XCTAssertTrue(garden.claimFlowers(for: "2026-01-06", now: now, pro: false))
    }

    func testPricesDefaultRotationAndOnePurchaseAcrossHabits() throws {
        let habits = (0..<4).map { Habit(name: String($0), start: key) }
        var garden = GardenData(habits: habits)
        XCTAssertEqual(PotKind.allCases.map(\.price), [0, 40, 0, 20, 60, 40, 0, 60, 20])
        XCTAssertEqual(PotKind.allCases.filter { garden.ledger.owns($0) }, [.porcelain, .rattan, .wood])
        XCTAssertEqual(habits.map { garden.pot(for: $0) }, [.porcelain, .rattan, .wood, .porcelain])
        garden.flowers = earned(20)
        let before = garden
        XCTAssertFalse(garden.equip(.cat, for: UUID()))
        XCTAssertEqual(garden, before)
        XCTAssertTrue(garden.equip(.cat, for: habits[0].id))
        XCTAssertEqual(garden.ledger.balance, 0)
        XCTAssertTrue(garden.equip(.cat, for: habits[1].id))
        XCTAssertTrue(garden.equip(.cat, for: habits[1].id))
        XCTAssertFalse(garden.equip(.blue, for: habits[0].id))
        XCTAssertEqual(garden.ledger.purchases, [.cat])
        XCTAssertEqual(garden.habits[0].pot, .cat)
        garden.habits.removeFirst()
        XCTAssertEqual(garden.habits.map { garden.pot(for: $0) }, [.cat, .rattan, .wood])
        XCTAssertTrue(garden.equip(.wood, for: garden.habits[0].id))
        XCTAssertTrue(garden.ledger.owns(.cat))
        try garden.validate()
    }

    func testInvalidBalancesPurchasesDatesAndSelectionsFailValidation() throws {
        let habit = Habit(name: "Read", start: key)
        for ledger in [
            FlowerLedger(claimedDays: [key, key]), FlowerLedger(claimedDays: ["2026-02-29"]),
            FlowerLedger(purchases: [.wood]), FlowerLedger(purchases: [.cat]),
            FlowerLedger(claimedDays: earned(20).claimedDays, purchases: [.violet, .violet])
        ] {
            let backup = Backup(garden: GardenData(habits: [habit], flowers: ledger), photos: [:])
            XCTAssertThrowsError(try backup.validate())
        }
        var garden = GardenData(habits: [habit])
        garden.habits[0].pot = .blue
        XCTAssertThrowsError(try garden.validate())
        let invalid = Data(#"{"claimedDays":[],"purchases":["fake"]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(FlowerLedger.self, from: invalid))
    }

    func testSortingAndPastReportsUseTheOriginalHabitOrderForPots() throws {
        var habits = [Habit(name: "Future", start: "2026-02-01"),
                      Habit(name: "Read", start: key),
                      Habit(name: "Walk", start: key)]
        habits[2].complete(key: key)
        let today = try day("2026-02-02")
        let report = ReviewSummary(habits: habits, date: try day(key), period: .month, today: today, calendar: cal)
        XCTAssertEqual(report.results.map(\.id), [habits[2].id, habits[1].id])
        XCTAssertEqual(report.results.map(\.pot), [.wood, .rattan])
        habits[2].pot = .porcelain
        let updated = ReviewSummary(habits: habits, date: try day(key), period: .month, today: today, calendar: cal)
        XCTAssertEqual(updated.best?.pot, .porcelain)
    }

    func testOldBackupAndNewSnapshotPortableRestoreRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = Repository(root: root)
        let old = GardenData(habits: [Habit(name: "Read", start: key)])
        let legacy = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("\"flowers\""))
        let decoded = try JSONDecoder().decode(GardenData.self, from: legacy)
        XCTAssertNil(decoded.habits[0].pot)
        XCTAssertEqual(decoded.ledger.balance, 0)
        try decoded.validate()
        let saved = try repo.update { garden in
            garden = decoded
            garden.flowers = earned(14)
            XCTAssertTrue(garden.equip(.blue, for: decoded.habits[0].id))
        }
        try repo.snapshot(now: day(key))
        let snapshot = try repo.export(snapshot: key + ".json")
        let portable = try JSONDecoder().decode(Backup.self, from: JSONEncoder().encode(repo.export()))
        XCTAssertEqual(portable.garden, snapshot.garden)
        let reset = try repo.update { $0 = old }
        let restored = try repo.restore(portable, expectedRevision: reset.revision)
        XCTAssertEqual(try repo.read(), restored)
        XCTAssertEqual(restored.flowers, saved.flowers)
        XCTAssertEqual(restored.habits[0].pot, .blue)
        XCTAssertEqual(restored.ledger.purchases, [.blue])
        XCTAssertEqual(restored.ledger.balance, 2)
    }

    @MainActor
    func testProgressPhotoGoalAndLeaveCanFinishTodayButBackfillCannot() async throws {
        for method in 0..<4 {
            let store = GardenStore(arguments: ["-demo", "flowers"])
            let today = store.today
            let key = Day.key(today, store.calendar)
            let water = store.habits[1], run = store.habits[2]
            let yesterday = try XCTUnwrap(store.calendar.date(byAdding: .day, value: -1, to: today))
            XCTAssertTrue(store.undo(store.habits[0].id, on: yesterday))
            XCTAssertTrue(store.complete([store.habits[0].id], on: yesterday))
            XCTAssertNil(store.flowerReward)
            XCTAssertEqual(store.data.ledger.balance, 36)
            XCTAssertTrue(store.complete([run.id], on: today))
            XCTAssertNil(store.flowerReward)
            switch method {
            case 0:
                XCTAssertTrue(store.setCount(8, for: ProgressEntry(water, key: key)))
            case 1:
                let target = PhotoTarget(id: water.id, key: key, expectedName: nil, complete: true)
                let jpeg = try XCTUnwrap(Demo.picture(Demo.recentPhoto))
                XCTAssertTrue(store.setPhoto(jpeg, for: target))
            case 2:
                var edited = water
                edited.goal = 5
                XCTAssertTrue(store.save(edited))
            default:
                XCTAssertTrue(store.setLeave(true, for: water.id, on: today))
            }
            XCTAssertEqual(store.flowerReward, water.id)
            XCTAssertEqual(store.data.ledger.balance, 39)
            try store.data.validate()
        }
    }

    @MainActor
    func testRewardBelongsToTheGroupWriteAndSurvivesItsUndo() async throws {
        let store = GardenStore(arguments: ["-demo", "flowers"])
        let original = store.habits
        let now = store.today
        XCTAssertEqual(store.data.ledger.balance, 36)
        let receipt = try XCTUnwrap(store.completeGroup(original.map(\.id), in: original[0].groupID, on: now))
        XCTAssertEqual(store.flowerReward, original.last?.id)
        XCTAssertEqual(store.data.ledger.balance, 39)
        store.flowerReward = nil
        XCTAssertTrue(store.undoGroup(receipt, on: now))
        XCTAssertEqual(store.habits, original)
        XCTAssertEqual(store.data.ledger.balance, 39)
        XCTAssertTrue(store.complete(original.map(\.id), on: now))
        XCTAssertNil(store.flowerReward)
        XCTAssertEqual(store.data.ledger.balance, 39)
    }
}
