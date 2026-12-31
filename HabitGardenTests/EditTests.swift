import Foundation
import XCTest
@testable import HabitGarden

final class EditTests: XCTestCase {
    @MainActor
    func testFreeBatchActionsKeepExcessHistoryReadOnly() async throws {
        let store = GardenStore(arguments: ["-demo", "paywall"])
        let today = store.today
        let key = Day.key(today, store.calendar)
        let group = try XCTUnwrap(store.groups.first)
        for var h in store.habits.prefix(4) {
            h.groupID = group.id
            h.plant = .sunflower
            h.frequency = .daily
            h.goal = 30
            XCTAssertTrue(store.save(h))
        }
        let items = Array(store.habits.prefix(4))
        XCTAssertEqual(items.filter { store.canTrack($0) }.count, 3)
        let locked = items[3]
        XCTAssertFalse(store.canTrack(locked))
        XCTAssertTrue(locked.pending(on: today, calendar: store.calendar))
        for h in items.prefix(3) {
            XCTAssertTrue(store.setCount(0, for: ProgressEntry(h, key: key)))
        }
        let ids = items.map(\.id)
        XCTAssertTrue(store.setLeave(true, for: ids, on: today))
        XCTAssertTrue(store.habits.prefix(3).allSatisfy { $0.logs[key]?.leave == true })
        XCTAssertEqual(store.habits[3], locked)
        XCTAssertTrue(store.setLeave(false, for: ids, on: today))
        XCTAssertTrue(store.complete(ids, on: today))
        XCTAssertTrue(store.habits.prefix(3).allSatisfy { $0.logs[key]?.finished($0.goal) == true })
        XCTAssertEqual(store.habits[3], locked)
        XCTAssertFalse(store.showPaywall)
        XCTAssertFalse(store.setLeave(true, for: locked.id, on: today))
        XCTAssertEqual(store.habits[3], locked)
    }

    func testRestrictedGroupCanBeKeptOrLeftButNotEntered() {
        let first = HabitGroup(name: "First")
        let extra = HabitGroup(name: "Extra")
        let data = GardenData(groups: [first, extra])
        XCTAssertFalse(data.allowsGroup(extra.id, keeping: nil, pro: false))
        XCTAssertFalse(data.allowsGroup(extra.id, keeping: first.id, pro: false))
        XCTAssertTrue(data.allowsGroup(extra.id, keeping: extra.id, pro: false))
        XCTAssertTrue(data.allowsGroup(first.id, keeping: extra.id, pro: false))
        XCTAssertTrue(data.allowsGroup(nil, keeping: extra.id, pro: false))
        XCTAssertTrue(data.allowsGroup(extra.id, keeping: nil, pro: true))
        XCTAssertFalse(data.allowsGroup(UUID(), keeping: nil, pro: true))
    }

    @MainActor
    func testStaleDraftCannotRollBackACheckInOrChangeUnits() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let key = Day.key(store.today, store.calendar)
        var h = Habit(name: "Water", goal: 8)
        XCTAssertTrue(store.save(h))
        XCTAssertTrue(store.setCount(2, for: ProgressEntry(h, key: key)))
        let entry = ProgressEntry(try XCTUnwrap(store.habits.last), key: key)
        XCTAssertTrue(store.check(h.id, on: store.today))
        let latest = store.data
        XCTAssertTrue(store.setCount(2, for: entry))
        XCTAssertEqual(store.data, latest)
        XCTAssertFalse(store.setCount(4, for: entry))
        XCTAssertEqual(store.data, latest)
        h.unit = .minutes
        XCTAssertFalse(store.save(h))
        XCTAssertEqual(store.data, latest)
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 3)
        let refreshed = ProgressEntry(try XCTUnwrap(store.habits.last), key: key)
        XCTAssertTrue(store.setCount(4, for: refreshed))
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 4)
    }

    @MainActor
    func testLastMinuteIncrementAndUndoRestoreLastActualAmount() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let key = Day.key(store.today, store.calendar)
        let h = Habit(name: "Read", goal: 30, unit: .minutes)
        XCTAssertTrue(store.save(h))
        XCTAssertTrue(store.setCount(29, for: ProgressEntry(h, key: key)))
        XCTAssertTrue(store.check(h.id, on: store.today))
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 30)
        XCTAssertTrue(store.undo(h.id, on: store.today))
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 29)
    }

    @MainActor
    func testReplacingPhotoPreservesProgressAndStaleRemovalCannotDeleteIt() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let h = Habit(name: "Water", goal: 8)
        XCTAssertTrue(store.save(h))
        let key = Day.key(store.today, store.calendar)
        let first = PhotoTarget(id: h.id, key: key, expectedName: nil, complete: true)
        XCTAssertTrue(store.setPhoto(Data([1]), for: first))
        let full = try XCTUnwrap(store.habits.last)
        XCTAssertEqual(full.logs[key]?.count, 8)
        let old = try XCTUnwrap(full.logs[key]?.photo)
        XCTAssertTrue(store.setCount(7, for: ProgressEntry(full, key: key)))
        let previous = PhotoTarget(id: h.id, key: key, expectedName: old, complete: false)
        XCTAssertTrue(store.setPhoto(Data([2]), for: previous))
        let fresh = try XCTUnwrap(store.habits.last?.logs[key]?.photo)
        XCTAssertNotEqual(old, fresh)
        XCTAssertFalse(store.setPhoto(nil, for: previous))
        XCTAssertEqual(store.habits.last?.logs[key]?.photo, fresh)
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 7)
        XCTAssertTrue(store.setPhoto(nil, for: PhotoTarget(id: h.id, key: key, expectedName: fresh, complete: false)))
        XCTAssertNil(store.habits.last?.logs[key]?.photo)
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 7)
    }

    @MainActor
    func testTimelineRemovalUsesOriginalDayKeyAcrossTimeZones() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let habit = try XCTUnwrap(store.habits.first)
        let tokyo = Day.calendar(firstWeekday: 2, zone: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo")))
        let shanghai = Day.calendar(firstWeekday: 2, zone: try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai")))
        let stamp = try XCTUnwrap(PhotoStamp.entries(for: habit, calendar: tokyo).first)
        let previous = Day.key(try XCTUnwrap(Day.date(stamp.key, tokyo)), shanghai)
        XCTAssertNotEqual(previous, stamp.key)
        let other = PhotoTarget(id: habit.id, key: previous, expectedName: nil, complete: true)
        XCTAssertTrue(store.setPhoto(Data([3]), for: other))
        let keep = try XCTUnwrap(store.habits.first?.logs[previous]?.photo)
        let target = PhotoTarget(id: habit.id, key: stamp.key, expectedName: stamp.name, complete: false)
        XCTAssertTrue(store.setPhoto(nil, for: target))
        XCTAssertNil(store.habits.first?.logs[stamp.key]?.photo)
        XCTAssertEqual(store.habits.first?.logs[previous]?.photo, keep)
    }

    @MainActor
    func testCheckAndUndoReportCommittedChangesOnly() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today
        XCTAssertTrue(store.save(Habit(name: "Walk")))
        let original = try XCTUnwrap(store.habits.last)
        var changes: [(Habit, Habit)] = []
        let record: GardenStore.SavedChange = { before, after in
            XCTAssertEqual(store.habits.last, after)
            changes.append((before, after))
        }
        XCTAssertTrue(store.check(original.id, on: date, didSave: record))
        let checked = try XCTUnwrap(store.habits.last)
        XCTAssertTrue(checked.log(on: date, calendar: store.calendar).finished(checked.goal))
        XCTAssertFalse(store.check(original.id, on: date, didSave: record))
        XCTAssertTrue(store.undo(original.id, on: date, didSave: record))
        XCTAssertEqual(changes.map { $0.0 }, [original, checked])
        XCTAssertEqual(changes.map { $0.1 }, [checked, original])
    }

    @MainActor
    func testBatchReportsEachChangedHabitOnce() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today
        let pending = store.habits.filter { $0.pending(on: date, calendar: store.calendar) }
        let ids = store.habits.map(\.id)
        var saved: [UUID] = []
        XCTAssertTrue(store.complete(ids, on: date, didSave: { _, after in saved.append(after.id) }))
        XCTAssertEqual(saved.count, pending.count)
        XCTAssertEqual(Set(saved), Set(pending.map(\.id)))
    }
}
