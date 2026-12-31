import Foundation
import UIKit
import XCTest
@testable import HabitGarden

final class StorageTests: XCTestCase {
    private func folder() -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func repository() -> Repository { Repository(root: folder()) }

    @MainActor private func jpeg() -> Data {
        let size = CGSize(width: 8, height: 8)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.85) { context in
            UIColor.green.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    @MainActor
    func testBackupRetentionAndRestoreAfterDeletingAPhoto() async throws {
        let repo = repository()
        let cal = Day.calendar(firstWeekday: 2)
        var h = Habit(name: "Read", start: "2026-01-01")
        let bytes = jpeg()
        h.record(1, key: h.start)
        try repo.update(photo: bytes) { data, name in
            h.logs[h.start]?.photo = name
            data.habits = [h]
        }
        let filename = try XCTUnwrap(h.logs[h.start]?.photo)
        for day in 1...10 {
            let key = String(format: "2026-01-%02d", day)
            let now = try XCTUnwrap(Day.date(key, cal))
            try repo.snapshot(now: now)
            try repo.snapshot(now: now)
            if day == 4 { try repo.update { $0.habits.removeAll() } }
        }
        let names = try repo.snapshotNames()
        XCTAssertEqual(names.count, 7)
        XCTAssertEqual(names.first, "2026-01-10.json")
        XCTAssertEqual(names.last, "2026-01-04.json")
        let backup = try repo.export(snapshot: "2026-01-04.json")
        XCTAssertEqual(backup.photos[filename], bytes)
        XCTAssertTrue(try repo.read().habits.isEmpty)
        let restored = try repo.restore(backup, expectedRevision: repo.restoreRevision())
        XCTAssertEqual(restored.habits, [h])
        XCTAssertEqual(try repo.photo(filename), bytes)
    }

    @MainActor
    func testPortableBackupRoundTripToAnotherDevice() async throws {
        let source = repository()
        let target = repository()
        let bytes = jpeg()
        let group = HabitGroup(name: "Morning")
        var h = Habit(name: "Water", goal: 8, reminders: [420, 720, 1240], groupID: group.id, start: "2026-03-12")
        h.record(8, key: h.start)
        try source.update(photo: bytes) { data, name in
            h.logs[h.start]?.photo = name
            data = GardenData(habits: [h], groups: [group], theme: 4, weekStart: 1)
        }
        let encoded = try JSONEncoder().encode(source.export())
        let backup = try JSONDecoder().decode(Backup.self, from: encoded)
        let restored = try target.restore(backup, expectedRevision: target.restoreRevision())
        XCTAssertEqual(restored.weekStart, 1)
        XCTAssertEqual(restored.groups, [group])
        XCTAssertEqual(restored.habits.first?.reminders, h.reminders)
        XCTAssertEqual(restored.habits.first?.stage, 0)
        let photo = try XCTUnwrap(restored.habits.first?.logs[h.start]?.photo)
        XCTAssertEqual(try target.photo(photo), bytes)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("gardenUnlocked"))
    }

    func testCorruptBackupAndInvalidMutationPreserveLocalData() throws {
        let repo = repository()
        let before = try repo.update { $0.theme = 3 }
        var bad = Backup(garden: before, photos: [:])
        bad.garden.version = 100
        XCTAssertThrowsError(try repo.restore(bad, expectedRevision: before.revision))
        bad.garden = before
        var h = Habit(name: "Music", start: "2026-03-01")
        h.logs[h.start] = DayLog(count: 1, photo: "../bad.jpg")
        bad.garden.habits = [h]
        XCTAssertThrowsError(try repo.restore(bad, expectedRevision: before.revision))
        h.logs[h.start]?.photo = UUID().uuidString + ".jpg"
        bad.garden.habits = [h]
        XCTAssertThrowsError(try repo.restore(bad, expectedRevision: before.revision))
        XCTAssertThrowsError(try repo.update { $0.weekStart = 8 })
        XCTAssertThrowsError(try repo.export(snapshot: "../../garden.json"))
        XCTAssertEqual(try repo.read(), before)
    }

    func testIndependentWritersMergeCheckInsWithoutOverwritingOtherFields() throws {
        let repo = repository()
        let habit = Habit(name: "Water", goal: 8, start: "2026-01-01")
        let old = try repo.update { $0.habits.append(habit) }
        let monday = try XCTUnwrap(Day.date("2026-01-05", old.calendar))
        try repo.update { $0.check(id: habit.id, on: monday) }
        try repo.update { $0.theme = 7 }
        try repo.update { $0.check(id: habit.id, on: monday) }
        let saved = try repo.read()
        XCTAssertEqual(saved.habits.first?.logs["2026-01-05"]?.count, 2)
        XCTAssertEqual(saved.theme, 7)
    }

    func testRestoreRequiresNewConfirmationAfterWidgetCheckIn() throws {
        let root = folder()
        let app = Repository(root: root)
        let widget = Repository(root: root)
        let h = Habit(name: "Water", goal: 8, start: "2026-01-05")
        let initial = try app.update { $0.habits = [h] }
        try app.snapshot()
        let requested = try app.export()
        let confirmed = try app.restoreRevision()
        let day = try XCTUnwrap(Day.date(h.start, initial.calendar))
        let latest = try widget.update { $0.check(id: h.id, on: day) }
        XCTAssertNotEqual(confirmed, latest.revision)
        XCTAssertThrowsError(try app.restore(requested, expectedRevision: confirmed)) { error in
            guard let failure = error as? GardenFailure, case .revisionChanged = failure
            else { return XCTFail("Unexpected failure: \(error)") }
        }
        XCTAssertEqual(try app.read(), latest)
        XCTAssertTrue(try app.recoveryNames().isEmpty)
        let restored = try app.restore(requested, expectedRevision: app.restoreRevision())
        XCTAssertNotEqual(restored.revision, initial.revision)
        XCTAssertNotEqual(restored.revision, latest.revision)
        let name = try XCTUnwrap(app.recoveryNames().first)
        XCTAssertEqual(try app.export(snapshot: name).garden, latest)
        XCTAssertEqual(try app.snapshotNames().count, 1)
    }

    @MainActor
    func testRecoveryCopiesKeepThreeAndProtectPhotosAcrossDailyRotation() async throws {
        let repo = repository()
        let h = Habit(name: "Walk", start: "2026-01-01")
        let original = try repo.update(photo: jpeg()) { garden, name in
            garden.habits = [h]
            garden.habits[0].logs[h.start] = DayLog(count: 1, photo: name)
        }
        let photo = try XCTUnwrap(original.habits[0].logs[h.start]?.photo)
        func replace(_ theme: Int) throws {
            let backup = Backup(garden: GardenData(theme: theme), photos: [:])
            _ = try repo.restore(backup, expectedRevision: repo.restoreRevision())
        }
        for theme in 1...3 { try replace(theme) }
        let copies = try repo.recoveryNames()
        XCTAssertEqual(copies.count, 3)
        let first = try XCTUnwrap(copies.last)
        for day in 1...10 {
            let key = String(format: "2026-01-%02d", day)
            try repo.snapshot(now: XCTUnwrap(Day.date(key, original.calendar)))
        }
        XCTAssertEqual(try repo.snapshotNames().count, 7)
        XCTAssertEqual(try repo.recoveryNames(), copies)
        XCTAssertEqual(try repo.export(snapshot: first).garden, original)
        try replace(4)
        let kept = try repo.recoveryNames()
        XCTAssertEqual(kept.count, 3)
        XCTAssertFalse(kept.contains(first))
        XCTAssertEqual(try kept.map { try repo.export(snapshot: $0).garden.theme }, [3, 2, 1])
        try repo.snapshot(now: XCTUnwrap(Day.date("2026-01-11", original.calendar)))
        XCTAssertThrowsError(try repo.photo(photo))
    }

    func testDamagedDatabaseIsPreservedAndCanStillBeReplaced() throws {
        let root = folder()
        let repo = Repository(root: root)
        let file = root.appendingPathComponent("garden.json")
        let backup = try repo.export()
        let orphan = root.appendingPathComponent("Photos").appendingPathComponent(UUID().uuidString + ".jpg")
        try Data([42]).write(to: orphan)
        try Data([0]).write(to: file)
        let confirmed = try repo.restoreRevision()
        let damaged = Data([1, 2])
        try damaged.write(to: file)
        XCTAssertThrowsError(try repo.restore(backup, expectedRevision: confirmed))
        let restored = try repo.restore(backup, expectedRevision: repo.restoreRevision())
        let copy = try XCTUnwrap(repo.recoveryNames().first)
        let url = root.appendingPathComponent("Backups").appendingPathComponent(copy)
        XCTAssertEqual(try Data(contentsOf: url), damaged)
        XCTAssertEqual(try repo.read(), restored)
        try repo.snapshot()
        XCTAssertEqual(try repo.snapshotNames().count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
    }

    @MainActor
    func testExportAndRestoreRejectUnreadablePhotoWithHabitAndDay() async throws {
        let root = folder()
        let repo = Repository(root: root)
        let h = Habit(name: "Water", start: "2026-01-01")
        let local = try repo.update(photo: jpeg()) { garden, name in
            garden.habits = [h]
            garden.habits[0].logs[h.start] = DayLog(count: 1, photo: name)
        }
        let name = try XCTUnwrap(local.habits[0].logs[h.start]?.photo)
        let url = root.appendingPathComponent("Photos").appendingPathComponent(name)
        for bytes in [Data(), Data([0xff, 0xd8, 0xff, 0xd9]), Data(jpeg().dropLast(2))] {
            try bytes.write(to: url)
            XCTAssertThrowsError(try repo.export()) { error in
                guard let failure = error as? GardenFailure,
                      case let .unreadablePhoto(habit, day) = failure
                else { return XCTFail("Unexpected failure: \(error)") }
                XCTAssertEqual(habit, h.name)
                XCTAssertEqual(day, h.start)
            }
            let bad = Backup(garden: local, photos: [name: bytes])
            XCTAssertThrowsError(try repo.restore(bad, expectedRevision: local.revision))
            XCTAssertEqual(try repo.read(), local)
        }
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try repo.export())
    }

    @MainActor
    func testFailedPhotoTransactionsRollbackOnlyNewFiles() async throws {
        let root = folder()
        let repo = Repository(root: root)
        let photos = root.appendingPathComponent("Photos")
        let bytes = jpeg()
        let h = Habit(name: "Walk", start: "2026-01-01")
        let original = try repo.update(photo: bytes) { data, name in
            data.habits = [h]
            data.habits[0].logs[h.start] = DayLog(count: 1, photo: name)
        }
        try repo.snapshot()
        let saved = try XCTUnwrap(repo.snapshotNames().first)
        var backup = try repo.export()
        for day in ["2026-01-02", "2026-01-03"] {
            let filename = UUID().uuidString + ".jpg"
            backup.garden.habits[0].logs[day] = DayLog(count: 1, photo: filename)
            backup.photos[filename] = bytes
        }
        try backup.validate()
        let latest = try repo.update { $0.habits = [] }
        let originalFile = try XCTUnwrap(original.photoNames.first)
        func verify() throws {
            XCTAssertEqual(try repo.read(), latest)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: photos.path), [originalFile])
            XCTAssertEqual(try repo.export(snapshot: saved).photos[originalFile], bytes)
            XCTAssertTrue(try repo.recoveryNames().isEmpty)
        }
        let failSecondPhoto = Repository(root: root) { data, url in
            if url.pathExtension == "jpg", try FileManager.default.contentsOfDirectory(atPath: photos.path).count > 1 {
                throw GardenFailure.save
            }
            try data.write(to: url, options: .atomic)
        }
        XCTAssertThrowsError(try failSecondPhoto.restore(backup, expectedRevision: latest.revision))
        try verify()
        let failCommit = Repository(root: root) { data, url in
            if url.lastPathComponent == "garden.json" { throw GardenFailure.save }
            try data.write(to: url, options: .atomic)
        }
        XCTAssertThrowsError(try failCommit.restore(backup, expectedRevision: latest.revision))
        try verify()
        XCTAssertThrowsError(try failCommit.update(photo: bytes) { data, name in
            data.habits = [h]
            data.habits[0].logs[h.start] = DayLog(count: 1, photo: name)
        })
        try verify()
        XCTAssertThrowsError(try repo.update(photo: bytes) { _, _ in throw GardenFailure.limit })
        try verify()
    }

    func testCSVQuotesTextAndEscapesSpreadsheetFormulas() {
        var h = Habit(name: "=a,\"b\"", start: "2026-09-01")
        h.record(1, key: h.start)
        h.logs["2026-09-02"] = DayLog(target: 8)
        let bytes = Transfers.csv(GardenData(habits: [h]))
        XCTAssertTrue(bytes.starts(with: [0xef, 0xbb, 0xbf]))
        let text = String(decoding: bytes, as: UTF8.self)
        XCTAssertTrue(text.contains("\"'=a,\"\"b\"\"\""))
        XCTAssertTrue(text.contains("\"2026-09-01\""))
        XCTAssertFalse(text.contains("2026-09-02"))
    }

    func testReminderPlanSkipsPastLeaveAndCompletionAndCapsPending() throws {
        let cal = Day.calendar(firstWeekday: 2)
        let today = try XCTUnwrap(Day.date("2026-01-05", cal))
        let noon = try XCTUnwrap(cal.date(byAdding: .hour, value: 12, to: today))
        var habit = Habit(name: "Tea", reminders: [480, 780, 1200], start: "2026-01-01")
        habit.markLeave(true, key: "2026-01-06")
        habit.record(1, key: "2026-01-07")
        var data = GardenData(habits: [habit])
        let pending = Reminders.plan(data, from: noon)
        XCTAssertEqual(pending.count, 64)
        XCTAssertEqual(Set(pending.map(\.name)).count, pending.count)
        XCTAssertTrue(pending.allSatisfy { $0.fire > noon })
        XCTAssertEqual(Day.key(pending[2].fire, cal), "2026-01-08")
        data.remindersEnabled = false
        XCTAssertTrue(Reminders.plan(data, from: noon).isEmpty)
        data.habits[0].reminders = [1, 2, 3, 4]
        XCTAssertThrowsError(try data.validate())
        data.habits[0].reminders = [480, 480]
        XCTAssertThrowsError(try data.validate())
    }

    func testWeeklyQuotaSuppressesFurtherReminderDatesThisWeek() throws {
        let cal = Day.calendar(firstWeekday: 2)
        let date = try XCTUnwrap(Day.date("2026-01-06", cal))
        var h = Habit(name: "Walk", frequency: .weekly(1), reminders: [480], start: "2026-01-05")
        h.record(1, key: h.start)
        let next = Reminders.plan(GardenData(habits: [h]), from: date, limit: 1)
        XCTAssertEqual(Day.key(try XCTUnwrap(next.first?.fire), cal), "2026-01-12")
    }
}
