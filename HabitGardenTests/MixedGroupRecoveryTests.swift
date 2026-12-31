import XCTest
@testable import HabitGarden

final class MixedGroupRecoveryTests: XCTestCase {
    @MainActor func testUndoMixedProgressPreservesAllElevenLogs() throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let day = store.today, key = Day.key(store.today, store.calendar)
        let id = try XCTUnwrap(store.groups.first?.id)
        let retained = Array(store.habits.suffix(7))
        for old in store.habits.dropLast(7) { XCTAssertTrue(store.delete(old.id)) }
        let water = Habit(name: "Water", goal: 8, groupID: id)
        let reading = Habit(name: "Read", goal: 30, unit: .minutes, groupID: id)
        let walk = Habit(name: "Walk", groupID: id), stretch = Habit(name: "Stretch", groupID: id)
        let group = [water, reading, walk, stretch]
        for habit in group { XCTAssertTrue(store.save(habit)) }
        XCTAssertTrue(store.setCount(5, for: ProgressEntry(water, key: key)))
        XCTAssertTrue(store.setCount(20, for: ProgressEntry(reading, key: key)))
        XCTAssertTrue(store.setLeave(true, for: stretch.id, on: day))
        let before = store.habits
        XCTAssertEqual(before.count, 11)
        XCTAssertEqual(Array(before.prefix(7)), retained)
        XCTAssertEqual(before.suffix(4).map { $0.logs[key] }, [DayLog(count: 5, target: 8),
            DayLog(count: 20, target: 30), nil, DayLog(leave: true, target: 1)])
        let members = before.filter { $0.groupID == id && store.canTrack($0) }
        XCTAssertEqual(members.map(\.id), group.map(\.id))
        let pending = members.filter { $0.pending(on: day, calendar: store.calendar) }
        let receipt = try XCTUnwrap(store.completeGroup(pending.map(\.id), in: id, on: day))
        XCTAssertEqual(receipt.entries.map(\.id), [water.id, reading.id, walk.id])
        XCTAssertEqual(Array(store.habits.prefix(7)), retained)
        XCTAssertEqual(store.habits.suffix(4).map { $0.logs[key] }, [DayLog(count: 8, target: 8),
            DayLog(count: 30, target: 30, priorMinutes: 20), DayLog(count: 1, target: 1), DayLog(leave: true, target: 1)])
        XCTAssertTrue(store.undoGroup(receipt, on: day))
        XCTAssertEqual(store.habits, before)
    }
}
