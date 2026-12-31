import Foundation
import XCTest
@testable import HabitGarden

final class NoteTests: XCTestCase {
    @MainActor
    func testNoteLeavesProgressAloneAndClearingRemovesEmptyDay() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, key = Day.key(date, store.calendar)
        let run = store.habits[2]
        XCTAssertNil(run.logs[key])
        XCTAssertTrue(store.setNote("  5 km easy \n", for: ProgressEntry(run, key: key)))
        XCTAssertEqual(store.habits[2].logs[key]?.note, "5 km easy")
        XCTAssertEqual(store.habits[2].logs[key]?.count, 0)
        XCTAssertEqual(store.habits[2].total, run.total)
        XCTAssertTrue(store.check(run.id, on: date))
        XCTAssertEqual(store.habits[2].logs[key]?.note, "5 km easy")
        XCTAssertTrue(store.undo(run.id, on: date))
        XCTAssertEqual(store.habits[2].logs[key]?.note, "5 km easy")
        XCTAssertTrue(store.setNote("   ", for: ProgressEntry(store.habits[2], key: key)))
        XCTAssertNil(store.habits[2].logs[key])
    }

    @MainActor
    func testRestDayNoteIsLimitedAndStaleEditorIsRefused() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, key = Day.key(date, store.calendar)
        XCTAssertTrue(store.save(Habit(name: "Stretch", frequency: .weekdays([4]))))
        let rest = try XCTUnwrap(store.habits.last)
        XCTAssertFalse(rest.scheduled(on: date, calendar: store.calendar))
        let opened = ProgressEntry(rest, key: key)
        XCTAssertTrue(store.setNote(String(repeating: "a", count: 240), for: opened))
        XCTAssertEqual(store.habits.last?.logs[key]?.note?.count, DayLog.noteLimit)
        XCTAssertEqual(store.habits.last?.logs[key]?.count, 0)
        XCTAssertFalse(store.setNote("late", for: opened))
        XCTAssertEqual(store.habits.last?.logs[key]?.note?.count, DayLog.noteLimit)
    }

    @MainActor
    func testNoteAfterGroupCheckInIsNotRolledBack() async throws {
        let store = GardenStore(arguments: ["-demo", "today"])
        let date = store.today, key = Day.key(date, store.calendar)
        let group = try XCTUnwrap(store.groups.first)
        let receipt = try XCTUnwrap(store.completeGroup(store.habits.map(\.id), in: group.id, on: date))
        XCTAssertTrue(store.setNote("after group", for: ProgressEntry(store.habits[1], key: key)))
        XCTAssertFalse(store.undoGroup(receipt, on: date))
        XCTAssertEqual(store.habits[1].logs[key]?.note, "after group")
        XCTAssertEqual(store.habits[1].logs[key]?.count, 8)
    }

    func testNotesSurviveBackupAndCSVAndOldFilesStillDecode() throws {
        var garden = Demo.make()
        let key = Day.key(Demo.date, Demo.calendar)
        garden.habits[1].setNote("Felt \"great\"", key: key)
        try garden.validate()
        let copy = try JSONDecoder().decode(GardenData.self, from: JSONEncoder().encode(garden))
        XCTAssertEqual(copy.habits[1].logs[key]?.note, "Felt \"great\"")
        XCTAssertEqual(copy.habits[1].logs[key]?.count, 5)
        let old = Data(#"{"count":2,"leave":false}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(DayLog.self, from: old).note)
        XCTAssertTrue(String(decoding: Transfers.csv(copy), as: UTF8.self).contains("\"Felt \"\"great\"\"\""))
        garden.habits[1].logs[key]?.note = String(repeating: "a", count: DayLog.noteLimit + 1)
        XCTAssertThrowsError(try garden.validate())
    }
}
