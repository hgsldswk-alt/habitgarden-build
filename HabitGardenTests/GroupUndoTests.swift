import Foundation
import XCTest
@testable import HabitGarden

final class GroupUndoTests: XCTestCase {
    @MainActor
    func testDemoRestoresExactWaterCountAndAbsentWeeklyEntry() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, cal = store.calendar
        let key = Day.key(date, cal)
        let group = try XCTUnwrap(store.groups.first)
        let before = store.habits
        let water = before[1], run = before[2]
        XCTAssertEqual(water.logs[key]?.count, 5)
        XCTAssertNil(run.logs[key])
        XCTAssertEqual(run.weekProgress(on: date, calendar: cal).remaining, 1)
        var changed: [UUID] = []
        let callback: GardenStore.SavedChange = { old, new in
            XCTAssertEqual(store.habits.first { $0.id == new.id }, new)
            XCTAssertNotEqual(old.logs[key], new.logs[key])
            changed.append(new.id)
        }
        let receipt = try XCTUnwrap(store.completeGroup(before.map(\.id) + [water.id], in: group.id,
                                                       on: date, didSave: callback))
        XCTAssertEqual(changed, [water.id, run.id])
        XCTAssertEqual(receipt.entries.map(\.id), changed)
        XCTAssertEqual(store.habits[1].logs[key]?.count, 8)
        XCTAssertFalse(store.habits[2].pending(on: date, calendar: cal))
        XCTAssertTrue(store.undoGroup(receipt, on: date, didSave: callback))
        XCTAssertEqual(changed, [water.id, run.id, water.id, run.id])
        XCTAssertEqual(store.habits, before)
        XCTAssertFalse(store.undoGroup(receipt, on: date, didSave: callback))
        XCTAssertEqual(changed.count, 4)
    }

    @MainActor
    func testOneRemainingWithPhotoAndMinutesRestoresExactLog() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, key = Day.key(date, store.calendar)
        let habit = Habit(name: "Pages", goal: 20, unit: .minutes)
        XCTAssertTrue(store.save(habit))
        XCTAssertTrue(store.setCount(7, for: ProgressEntry(habit, key: key)))
        let photo = PhotoTarget(id: habit.id, key: key, expectedName: nil, complete: false)
        let image = try XCTUnwrap(Demo.picture(Demo.recentPhoto))
        XCTAssertTrue(store.setPhoto(image, for: photo))
        let before = store.habits
        let skipped = before[4]
        XCTAssertEqual(skipped.logs[key]?.leave, true)
        let receipt = try XCTUnwrap(store.completeGroup([skipped.id, habit.id], in: nil, on: date))
        XCTAssertEqual(receipt.entries.map(\.id), [habit.id])
        XCTAssertEqual(store.habits.last?.logs[key]?.priorMinutes, 7)
        XCTAssertTrue(store.undoGroup(receipt, on: date))
        XCTAssertEqual(store.habits, before)
        let name = try XCTUnwrap(store.habits.last?.logs[key]?.photo)
        XCTAssertEqual(store.photoData(name), image)
    }

    @MainActor
    func testDoesNotRollBackLaterWritesEvenAfterValueReturnsToSameCount() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, key = Day.key(date, store.calendar)
        let water = store.habits[1]
        let receipt = try XCTUnwrap(store.completeGroup([water.id], in: water.groupID, on: date))
        XCTAssertTrue(store.undo(water.id, on: date))
        XCTAssertEqual(store.habits[1].logs[key]?.count, 7)
        XCTAssertTrue(store.check(water.id, on: date))
        XCTAssertEqual(store.habits[1].logs[key]?.count, 8)
        let current = store.data
        XCTAssertNotEqual(current.revision, receipt.revision)
        XCTAssertFalse(store.undoGroup(receipt, on: date))
        XCTAssertEqual(store.data, current)
    }

    @MainActor
    func testLaterPhotoBlocksOldReceipt() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, key = Day.key(date, store.calendar)
        let water = store.habits[1]
        let receipt = try XCTUnwrap(store.completeGroup(store.habits.map(\.id), in: water.groupID, on: date))
        let target = PhotoTarget(id: water.id, key: key, expectedName: nil, complete: false)
        XCTAssertTrue(store.setPhoto(try XCTUnwrap(Demo.picture(Demo.earlierPhoto)), for: target))
        let current = store.data
        XCTAssertFalse(store.undoGroup(receipt, on: date))
        XCTAssertEqual(store.data, current)
    }

    @MainActor
    func testOriginalDayAndAllMembersMustStillMatch() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, cal = store.calendar
        let other = try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: date))
        let receipt = try XCTUnwrap(store.completeGroup(store.habits.map(\.id), in: store.habits[1].groupID, on: date))
        let current = store.data
        var moved = current
        XCTAssertThrowsError(try receipt.restore(in: &moved, on: date, now: other, pro: true))
        XCTAssertThrowsError(try receipt.restore(in: &moved, on: other, now: date, pro: true))
        XCTAssertEqual(moved, current)
        for modification in 0..<3 {
            var candidate = current
            switch modification {
            case 0: candidate.habits.remove(at: 2)
            case 1: candidate.habits[2].logs[receipt.key]?.photo = Demo.earlierPhoto
            default: candidate.habits[2].groupID = nil
            }
            let before = candidate
            XCTAssertThrowsError(try receipt.restore(in: &candidate, on: date, now: date, pro: true))
            XCTAssertEqual(candidate, before, "An earlier member must not be rolled back alone")
        }
    }

    @MainActor
    func testWeekAlreadyFullExcludedAndExcessHistoryRemainsLocked() async throws {
        let store = GardenStore(arguments: ["-demo", "paywall"])
        let date = store.today, cal = store.calendar
        let group = try XCTUnwrap(store.groups.first)
        var extra = store.habits[6]
        extra.groupID = group.id
        extra.plant = .sunflower
        XCTAssertTrue(store.save(extra))
        XCTAssertTrue(extra.pending(on: date, calendar: cal))
        XCTAssertFalse(store.canTrack(extra))
        let tomorrow = try XCTUnwrap(Day.next(date, cal))
        XCTAssertTrue(store.complete([store.habits[2].id], on: date))
        XCTAssertFalse(store.habits[2].pending(on: tomorrow, calendar: cal))
        let original = store.habits
        let receipt = try XCTUnwrap(store.completeGroup(original.map(\.id), in: group.id, on: date))
        XCTAssertEqual(receipt.entries.map(\.id), [original[1].id])
        XCTAssertTrue(store.undoGroup(receipt, on: date))
        XCTAssertEqual(store.habits, original)
        XCTAssertFalse(store.showPaywall)
    }

    @MainActor
    func testBackfillSkipsAnotherDayWhenWeeklyQuotaAlreadyMet() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let cal = store.calendar
        let day = try XCTUnwrap(cal.date(byAdding: .day, value: -5, to: store.today))
        let key = Day.key(day, cal)
        let run = store.habits[2], water = store.habits[1]
        XCTAssertTrue(run.scheduled(on: day, calendar: cal))
        XCTAssertFalse(run.pending(on: day, calendar: cal))
        XCTAssertNil(run.logs[key])
        XCTAssertTrue(store.setCount(2, for: ProgressEntry(water, key: key)))
        let before = store.habits
        let receipt = try XCTUnwrap(store.completeGroup([water.id, run.id], in: water.groupID, on: day))
        XCTAssertEqual(receipt.entries.map(\.id), [water.id])
        XCTAssertEqual(store.habits[2], run)
        XCTAssertTrue(store.undoGroup(receipt, on: day))
        XCTAssertEqual(store.habits, before)
    }

    @MainActor
    func testRevokedAccessHidesUndoAndPreventsPartialRestoreWithoutRevisionChange() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today
        let group = try XCTUnwrap(store.groups.first)
        var extra = store.habits[6]
        extra.groupID = group.id
        extra.plant = .sunflower
        XCTAssertTrue(store.save(extra))
        let receipt = try XCTUnwrap(store.completeGroup([store.habits[1].id, extra.id], in: group.id, on: date))
        XCTAssertEqual(receipt.entries.count, 2)
        var garden = store.data
        XCTAssertTrue(receipt.available(in: garden, on: date, now: date, pro: true))
        XCTAssertFalse(receipt.available(in: garden, on: date, now: date, pro: false))
        XCTAssertThrowsError(try receipt.restore(in: &garden, on: date, now: date, pro: false))
        XCTAssertEqual(garden, store.data)
    }

    func testPersistedRevisionBlocksUndoAfterWidgetOrRestore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = Repository(root: root)
        let date = Demo.date, key = Day.key(date, Demo.calendar)
        var habit = Habit(name: "Walk", goal: 10, start: key)
        habit.logs[key] = DayLog(count: 2, target: 8)
        let original = habit
        habit.complete(key: key)
        let other = Habit(name: "Read", start: key)
        let saved = try repo.update { $0.habits = [habit, other] }
        let change = GroupCheckIn.Entry(id: habit.id, before: original.logs[key], after: try XCTUnwrap(habit.logs[key]))
        let receipt = GroupCheckIn(groupID: nil, key: key, issuedDay: key, revision: saved.revision, entries: [change])
        let backup = try repo.export()
        let refreshed = try repo.update { $0.check(id: other.id, on: date) }
        XCTAssertNotEqual(refreshed.revision, saved.revision)
        XCTAssertThrowsError(try repo.update { try receipt.restore(in: &$0, on: date, now: date, pro: true) })
        XCTAssertEqual(try repo.read(), refreshed)
        let restored = try repo.restore(backup, expectedRevision: refreshed.revision)
        XCTAssertThrowsError(try repo.update { try receipt.restore(in: &$0, on: date, now: date, pro: true) })
        XCTAssertEqual(try repo.read(), restored)
        let fresh = GroupCheckIn(groupID: nil, key: key, issuedDay: key, revision: restored.revision, entries: [change])
        try repo.update { try fresh.restore(in: &$0, on: date, now: date, pro: true) }
        XCTAssertEqual(try repo.read().habits, [original, other])
    }
}
