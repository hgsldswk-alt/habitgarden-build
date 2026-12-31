import Foundation
import UIKit
import XCTest
@testable import HabitGarden

final class PhotoBackupTests: XCTestCase {
    private let first = "2025-12-30"
    private let leave = "2025-12-31"
    private let next = "2026-01-01"

    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    @MainActor
    private func jpeg(_ color: UIColor) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 12, height: 8)
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return try XCTUnwrap(PhotoCodec.jpeg(png))
    }

    private func portableFile(_ backup: Backup) throws -> URL {
        let url = try directory().appendingPathComponent("HabitGarden.json")
        try JSONEncoder().encode(backup).write(to: url, options: .atomic)
        return url
    }

    @MainActor
    func testOldSnapshotRebuildsSeparateTimelinesAndProgressWithoutSourceFiles() async throws {
        let oldRoot = try directory().appendingPathComponent("Old", isDirectory: true)
        let source = Repository(root: oldRoot)
        let red = try jpeg(.red), green = try jpeg(.green), blue = try jpeg(.blue)
        XCTAssertEqual(Set([red, green, blue]).count, 3)
        var minutes = Habit(name: "Read", goal: 30, unit: .minutes, start: first)
        minutes.record(11, key: first)
        minutes.complete(key: first)
        minutes.record(6, key: leave)
        var pages = Habit(name: minutes.name, goal: 8, start: first)
        pages.record(5, key: first)
        try source.update(photo: red) { garden, name in
            minutes.logs[first]?.photo = name
            garden.habits = [minutes, pages]
        }
        try source.update(photo: green) { garden, name in
            garden.habits[0].logs[leave]?.photo = name
            garden.habits[0].markLeave(true, key: leave)
        }
        let saved = try source.update(photo: blue) { garden, name in
            garden.habits[1].logs[first]?.photo = name
            garden.habits[0].goal = 45
            garden.habits[0].record(45, key: next)
        }
        let date = try XCTUnwrap(Day.date(next, saved.calendar))
        try source.snapshot(now: date)
        try source.update { $0.habits.removeAll() }
        try source.snapshot(now: XCTUnwrap(Day.next(date, saved.calendar)))
        XCTAssertTrue(try source.export().photos.isEmpty)
        let url = try portableFile(source.export(snapshot: next + ".json"))
        try FileManager.default.removeItem(at: oldRoot)

        let backup = try Transfers.read(url)
        XCTAssertEqual(backup.garden, saved)
        XCTAssertEqual(backup.photos.count, 3)
        let root = try directory()
        let target = Repository(root: root)
        _ = try target.restore(backup, expectedRevision: target.restoreRevision())
        let reopened = Repository(root: root)
        let data = try reopened.read()
        XCTAssertEqual(data.habits.count, 2)
        let timed = try XCTUnwrap(data.habits.first { $0.id == minutes.id })
        let counted = try XCTUnwrap(data.habits.first { $0.id == pages.id })
        XCTAssertEqual([timed.name, counted.name], ["Read", "Read"])
        let timeline = PhotoStamp.entries(for: timed, calendar: data.calendar)
        let other = PhotoStamp.entries(for: counted, calendar: data.calendar)
        XCTAssertEqual(timeline.map(\.key), [leave, first])
        XCTAssertEqual(other.map(\.key), [first])
        XCTAssertEqual(try timeline.map { try reopened.photo($0.name) }, [green, red])
        XCTAssertEqual(try other.map { try reopened.photo($0.name) }, [blue])
        XCTAssertEqual(timed.goal, 45)
        XCTAssertEqual(timed.logs[first], DayLog(count: 30, photo: timeline.last?.name, target: 30, priorMinutes: 11))
        XCTAssertEqual(timed.logs[leave], DayLog(count: 6, leave: true, photo: timeline.first?.name, target: 30))
        XCTAssertEqual(timed.logs[next], DayLog(count: 45, target: 45))
        XCTAssertEqual(counted.logs[first], DayLog(count: 5, photo: other.first?.name, target: 8))
        let metrics = HabitMetrics.evaluate(timed, through: date, calendar: data.calendar)
        XCTAssertEqual(metrics.completed, 2)
        XCTAssertEqual(metrics.expected, 2)
        XCTAssertEqual(metrics.current, 2)
        var undone = timed
        undone.undo(key: first)
        XCTAssertEqual(undone.logs[first]?.count, 11)
        let skipped = try XCTUnwrap(Day.date(leave, data.calendar))
        let earlier = try XCTUnwrap(Day.date(first, data.calendar))
        let edited = try reopened.update {
            $0.check(id: timed.id, on: skipped)
            $0.check(id: counted.id, on: earlier)
        }
        XCTAssertEqual(edited.habits.first { $0.id == timed.id }, timed)
        XCTAssertEqual(edited.habits.first { $0.id == counted.id }?.logs[first]?.count, 6)
    }

    private func seed(_ root: URL, photo: Data) throws -> Repository {
        let repo = Repository(root: root)
        var habit = Habit(name: "Read", goal: 8, start: first)
        habit.record(5, key: first)
        let saved = try repo.update(photo: photo) { garden, name in
            habit.logs[first]?.photo = name
            garden.habits = [habit]
        }
        try repo.snapshot(now: XCTUnwrap(Day.date(first, saved.calendar)))
        return repo
    }

    private func incoming(name: String, photo: Data) -> Backup {
        var habit = Habit(name: "Read", start: leave)
        for day in [leave, next] {
            habit.record(1, key: day)
            habit.logs[day]?.photo = name
        }
        return Backup(garden: GardenData(habits: [habit]), photos: [name: photo])
    }

    private func files(in root: URL) throws -> [String: Data] {
        var bytes = ["garden.json": try Data(contentsOf: root.appendingPathComponent("garden.json"))]
        for folder in ["Photos", "Backups"] {
            let path = root.appendingPathComponent(folder)
            for url in try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil) {
                bytes[folder + "/" + url.lastPathComponent] = try Data(contentsOf: url)
            }
        }
        return bytes
    }

    @MainActor
    func testSameFilenameDifferentBytesRemapsBothDaysAndKeepsOriginalRecoverable() async throws {
        let repo = try seed(directory(), photo: jpeg(.red))
        let original = try repo.export()
        let name = try XCTUnwrap(original.photos.keys.first)
        let blue = try jpeg(.blue)
        let backup = try Transfers.read(portableFile(incoming(name: name, photo: blue)))
        _ = try repo.restore(backup, expectedRevision: repo.restoreRevision())
        let active = try repo.export()
        XCTAssertEqual(active.garden.habits.map(\.id), backup.garden.habits.map(\.id))
        let habit = try XCTUnwrap(active.garden.habits.first)
        let fresh = try XCTUnwrap(habit.logs[leave]?.photo)
        XCTAssertNotEqual(fresh, name)
        XCTAssertEqual(habit.logs[next]?.photo, fresh)
        XCTAssertEqual(active.photos, [fresh: blue])
        let copy = try XCTUnwrap(repo.recoveryNames().first)
        let previous = try repo.export(snapshot: copy)
        XCTAssertEqual(previous.garden, original.garden)
        XCTAssertEqual(previous.photos, original.photos)
        _ = try repo.restore(previous, expectedRevision: repo.restoreRevision())
        XCTAssertEqual(try repo.read().habits, original.garden.habits)
        XCTAssertEqual(try repo.export().photos, original.photos)
    }

    @MainActor
    func testInvalidImportsCannotBorrowLocalPhotoOrChangeOriginalFiles() async throws {
        let root = try directory()
        let repo = try seed(root, photo: jpeg(.red))
        let original = try repo.export()
        let name = try XCTUnwrap(original.photos.keys.first)
        let before = try files(in: root)
        var candidate = incoming(name: name, photo: try jpeg(.blue))
        candidate.garden.habits[0].logs[next] = nil
        try candidate.validate()

        func reject(_ bad: Backup, check: (Error) -> Void) throws {
            let url = try portableFile(bad)
            XCTAssertThrowsError(try Transfers.read(url)) { check($0) }
            XCTAssertThrowsError(try repo.restore(bad, expectedRevision: original.garden.revision)) { check($0) }
            XCTAssertEqual(try files(in: root), before)
            XCTAssertEqual(try repo.read(), original.garden)
        }

        var unsupported = candidate
        unsupported.garden.version += 1
        var duplicateID = candidate
        duplicateID.garden.habits.append(candidate.garden.habits[0])
        for invalid in [unsupported, duplicateID] {
            try reject(invalid) { error in
                guard let failure = error as? GardenFailure, case .invalid = failure
                else { return XCTFail("Unexpected failure: \(error)") }
            }
        }
        let image = try XCTUnwrap(candidate.photos[name])
        let damaged: [Data?] = [nil, Data(image.dropLast(2))]
        for bytes in damaged {
            candidate.photos[name] = bytes
            try reject(candidate) { error in
                guard let failure = error as? GardenFailure, case let .unreadablePhoto(habit, day) = failure
                else { return XCTFail("Unexpected failure: \(error)") }
                XCTAssertEqual(habit, "Read")
                XCTAssertEqual(day, leave)
            }
        }
    }

    @MainActor
    func testPhotoReplacementAloneInvalidatesPendingRestore() async throws {
        let root = try directory()
        let repo = try seed(root, photo: jpeg(.red))
        let pending = try Transfers.read(portableFile(repo.export()))
        let confirmed = try repo.restoreRevision()
        let blue = try jpeg(.blue)
        let latest = try Repository(root: root).update(photo: blue) { garden, name in
            garden.habits[0].logs[first]?.photo = name
        }
        let before = try files(in: root)
        XCTAssertNotEqual(confirmed, latest.revision)
        XCTAssertThrowsError(try repo.restore(pending, expectedRevision: confirmed)) { error in
            guard let failure = error as? GardenFailure, case .revisionChanged = failure
            else { return XCTFail("Unexpected failure: \(error)") }
        }
        XCTAssertEqual(try files(in: root), before)
        XCTAssertEqual(try repo.read(), latest)
        let name = try XCTUnwrap(latest.photoNames.first)
        XCTAssertEqual(try repo.photo(name), blue)
        XCTAssertEqual(try repo.export(snapshot: first + ".json").photos, pending.photos)
    }

    @MainActor
    func testSelectedDayExportsBeforeLaterEditsWithoutRestoring() async throws {
        let root = try directory()
        let red = try jpeg(.red), blue = try jpeg(.blue)
        let repo = try seed(root, photo: red)
        let original = try repo.export()
        let latest = try repo.update(photo: blue) { garden, name in
            garden.habits[0].logs[first]?.photo = name
            garden.habits[0].name = "New"
        }
        let before = try files(in: root)
        let old = try Transfers.prepare(.snapshot(first + ".json"), in: repo, today: next)
        let live = try Transfers.prepare(.current, in: repo, today: next)
        XCTAssertFalse(old.csv)
        XCTAssertEqual(old.filename, "HabitGarden-daily-" + first)
        XCTAssertEqual(live.filename, "HabitGarden-" + next)
        let target = try directory().appendingPathComponent(old.filename + ".json")
        try old.bytes.write(to: target)
        let transferred = try Transfers.read(target)
        XCTAssertEqual(transferred.photos, original.photos)
        XCTAssertEqual(transferred.garden, original.garden)
        let current = try JSONDecoder().decode(Backup.self, from: live.bytes)
        XCTAssertEqual(current.garden, latest)
        XCTAssertEqual(Array(current.photos.values), [blue])
        let table = try Transfers.prepare(.table, in: repo, today: next)
        XCTAssertTrue(table.csv)
        XCTAssertEqual(table.bytes, Transfers.csv(latest))
        XCTAssertEqual(try files(in: root), before)
        XCTAssertTrue(try repo.recoveryNames().isEmpty)
    }

    @MainActor
    func testBeforeRestoreCopiesDoNotShareAnExportFilenameOrModifyTheLiveGarden() async throws {
        let root = try directory()
        let repo = try seed(root, photo: jpeg(.red))
        let initial = try repo.export()
        let key = try XCTUnwrap(initial.photos.keys.first)
        let blue = try jpeg(.blue)
        let second = try repo.restore(incoming(name: key, photo: blue), expectedRevision: initial.garden.revision)
        _ = try repo.restore(initial, expectedRevision: second.revision)
        let saved = try files(in: root)
        let names = try repo.recoveryNames()
        XCTAssertEqual(names.count, 2)
        let exports = try names.map { try Transfers.prepare(.snapshot($0), in: repo, today: next) }
        XCTAssertEqual(Set(exports.map(\.filename)).count, 2)
        for (i, file) in exports.enumerated() {
            XCTAssertFalse(file.csv)
            XCTAssertTrue(file.filename.hasPrefix("HabitGarden-before-restore-"))
            XCTAssertTrue(file.filename.hasSuffix(String(names[i].dropFirst(7).dropLast(5))))
            let data = try JSONDecoder().decode(Backup.self, from: file.bytes)
            try data.validate()
            XCTAssertEqual(data.garden, i == 0 ? second : initial.garden)
            XCTAssertEqual(Array(data.photos.values), i == 0 ? [blue] : Array(initial.photos.values))
        }
        XCTAssertEqual(try files(in: root), saved)
    }

    @MainActor
    func testMissingSnapshotAndDamagedHistoricalPhotoNeverFallBackToCurrent() async throws {
        let root = try directory()
        let repo = try seed(root, photo: jpeg(.green))
        let name = try XCTUnwrap(repo.export().photos.keys.first)
        try repo.update { $0.habits.removeAll() }
        try Data([1, 2]).write(to: root.appendingPathComponent("Photos").appendingPathComponent(name))
        let before = try files(in: root)
        XCTAssertNoThrow(try Transfers.prepare(.current, in: repo, today: next))
        XCTAssertThrowsError(try Transfers.prepare(.snapshot(first + ".json"), in: repo, today: next)) { error in
            guard let failure = error as? GardenFailure, case .unreadablePhoto = failure
            else { return XCTFail("Expected a specific photo error: \(error)") }
        }
        XCTAssertThrowsError(try Transfers.prepare(.snapshot(leave + ".json"), in: repo, today: next)) { error in
            guard let failure = error as? GardenFailure, case .invalid = failure
            else { return XCTFail("Expected a missing snapshot error: \(error)") }
        }
        XCTAssertEqual(try files(in: root), before)
    }

    func testRecoveryTitlesDisambiguateSameSecondOnlyWhenNeeded() throws {
        let names = ["before-1798502400000200.json", "before-1798502400000100.json"]
        let labels = names.compactMap { Transfers.recoveryTitle($0, among: names) }
        XCTAssertEqual(Set(labels).count, 2)
        let simple = try XCTUnwrap(Transfers.recoveryTitle(names[0], among: [names[0]]))
        XCTAssertEqual(labels, [simple + " · #1", simple + " · #2"])
        XCTAssertNil(Transfers.recoveryTitle(first + ".json", among: names))
    }

    @MainActor
    func testRollingEighthDayDoesNotSilentlyExportAnotherDay() async throws {
        let root = try directory()
        let repo = try seed(root, photo: jpeg(.red))
        let oldest = try XCTUnwrap(repo.snapshotNames().first)
        let calendar = try repo.read().calendar
        var date = try XCTUnwrap(Day.date(first, calendar))
        for _ in 1...7 {
            date = try XCTUnwrap(Day.next(date, calendar))
            try repo.snapshot(now: date)
        }
        let names = try repo.snapshotNames()
        XCTAssertEqual(names.count, 7)
        XCTAssertFalse(names.contains(oldest))
        let before = try files(in: root)
        let today = Day.key(date, calendar)
        XCTAssertThrowsError(try Transfers.prepare(.snapshot(oldest), in: repo, today: today)) { error in
            guard let failure = error as? GardenFailure, case .invalid = failure
            else { return XCTFail("Expected an expired snapshot error: \(error)") }
        }
        let current = try Transfers.prepare(.snapshot(today + ".json"), in: repo, today: today)
        XCTAssertEqual(try JSONDecoder().decode(Backup.self, from: current.bytes).photos, try repo.export().photos)
        XCTAssertEqual(try files(in: root), before)
    }

    @MainActor
    func testFailedCommitAfterCollisionPreservesAllThreeRecoveryCopies() async throws {
        struct CommitFailure: Error {}
        let root = try directory()
        let repo = try seed(root, photo: jpeg(.red))
        let original = try repo.export()
        for _ in 1...3 {
            _ = try repo.restore(original, expectedRevision: repo.restoreRevision())
        }
        XCTAssertEqual(try repo.recoveryNames().count, 3)
        let name = try XCTUnwrap(original.photos.keys.first)
        let backup = try Transfers.read(portableFile(incoming(name: name, photo: jpeg(.blue))))
        let latest = try repo.read()
        let before = try files(in: root)
        let failing = Repository(root: root) { bytes, url in
            if url.lastPathComponent == "garden.json" { throw CommitFailure() }
            try bytes.write(to: url, options: .atomic)
        }
        XCTAssertThrowsError(try failing.restore(backup, expectedRevision: latest.revision)) { error in
            XCTAssertTrue(error is CommitFailure)
        }
        XCTAssertEqual(try files(in: root), before)
        XCTAssertEqual(try repo.read(), latest)
        XCTAssertEqual(try repo.export().photos, original.photos)
    }
}
