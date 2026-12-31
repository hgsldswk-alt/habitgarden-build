import Foundation
import UIKit
import XCTest
@testable import HabitGarden

final class SnapshotTransportTests: XCTestCase {
    private let first = "2026-12-22"
    private let selected = "2026-12-23"
    private let later = "2026-12-24"

    private struct Sample {
        let source: Repository
        let file: URL
        let saved: Habit
        let firstPhoto: Data
        let selectedPhoto: Data
    }

    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func date(_ day: String) throws -> Date {
        try XCTUnwrap(Day.date(day, Day.calendar(firstWeekday: 2)))
    }

    @MainActor
    private func jpeg(_ color: UIColor) throws -> Data {
        let size = CGSize(width: 16, height: 12)
        let png = UIGraphicsImageRenderer(size: size).pngData { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return try XCTUnwrap(PhotoCodec.jpeg(png))
    }

    private func export(_ name: String, from repo: Repository, to url: URL) throws {
        let file = try Transfers.prepare(.snapshot(name), in: repo, today: later)
        try file.bytes.write(to: url, options: .atomic)
    }

    @MainActor
    private func exportedDay() throws -> Sample {
        let source = Repository(root: try directory())
        let red = try jpeg(.red), blue = try jpeg(.blue), green = try jpeg(.green)
        XCTAssertEqual(Set([red, blue, green]).count, 3)
        var habit = Habit(name: "Water", goal: 8, start: first)
        habit.record(8, key: first)
        try source.update(photo: red) { data, name in
            habit.logs[first]?.photo = name
            data.habits = [habit]
        }
        try source.snapshot(now: date(first))
        let saved = try source.update(photo: blue) { data, name in
            data.habits[0].record(3, key: selected)
            data.habits[0].logs[selected]?.photo = name
            data.theme = 4
        }
        try source.snapshot(now: date(selected))
        try source.update(photo: green) { data, name in
            data.habits[0].complete(key: selected)
            data.habits[0].logs[selected]?.photo = name
            data.habits[0].record(1, key: later)
            data.theme = 6
        }
        try source.snapshot(now: date(later))
        let file = try directory().appendingPathComponent("Offline.json")
        try export(selected + ".json", from: source, to: file)
        return Sample(source: source, file: file, saved: try XCTUnwrap(saved.habits.first),
                      firstPhoto: red, selectedPhoto: blue)
    }

    private func checkSelectedDay(_ sample: Sample, at root: URL) throws {
        let reopened = Repository(root: root)
        let data = try reopened.read()
        XCTAssertEqual(data.theme, 4)
        XCTAssertEqual(data.habits.map(\.id), [sample.saved.id])
        let habit = try XCTUnwrap(data.habits.first)
        XCTAssertEqual(habit.logs[first]?.count, 8)
        XCTAssertEqual(habit.logs[selected]?.count, 3)
        XCTAssertEqual(habit.logs[selected]?.target, 8)
        XCTAssertNil(habit.logs[later])
        let timeline = PhotoStamp.entries(for: habit, calendar: data.calendar)
        XCTAssertEqual(timeline.map(\.key), [selected, first])
        XCTAssertEqual(try timeline.map { try reopened.photo($0.name) }, [sample.selectedPhoto, sample.firstPhoto])
    }

    @MainActor
    func testFreshDeviceRestoresAfterSourceExpiryAndPreviewFileRemoval() async throws {
        let sample = try exportedDay()
        let oldPhoto = try XCTUnwrap(sample.saved.logs[selected]?.photo)
        for day in 25...30 {
            try sample.source.snapshot(now: date("2026-12-\(day)"))
        }
        XCTAssertFalse(try sample.source.snapshotNames().contains(selected + ".json"))
        XCTAssertThrowsError(try sample.source.photo(oldPhoto))

        let root = try directory()
        let target = Repository(root: root)
        let preview = try Transfers.read(sample.file)
        let revision = try target.restoreRevision()
        try FileManager.default.removeItem(at: sample.file)
        _ = try target.restore(preview, expectedRevision: revision)
        try checkSelectedDay(sample, at: root)
        let before = try XCTUnwrap(target.recoveryNames().first)
        XCTAssertEqual(try target.export(snapshot: before).garden, GardenData())
    }

    @MainActor
    func testMixedPhotoCollisionsKeepLocalDailyAndPortableBeforeRestoreCopyDistinct() async throws {
        let sample = try exportedDay()
        let root = try directory()
        let target = Repository(root: root)
        _ = try target.read()
        let common = try XCTUnwrap(sample.saved.logs[first]?.photo)
        let conflict = try XCTUnwrap(sample.saved.logs[selected]?.photo)
        let localPhoto = try jpeg(.purple)
        XCTAssertNotEqual(localPhoto, sample.selectedPhoto)
        let photos = root.appendingPathComponent("Photos")
        try sample.firstPhoto.write(to: photos.appendingPathComponent(common), options: .withoutOverwriting)
        try localPhoto.write(to: photos.appendingPathComponent(conflict), options: .withoutOverwriting)
        let daily = try target.update { data in
            var walk = Habit(name: "Walk", goal: 5, start: first)
            walk.logs[first] = DayLog(count: 5, photo: common, target: 5)
            walk.logs[selected] = DayLog(count: 1, photo: conflict, target: 5)
            data.habits = [walk]
        }
        try target.snapshot(now: date(selected))
        let original = try target.update { $0.habits[0].record(2, key: selected) }

        let imported = try Transfers.read(sample.file)
        _ = try target.restore(imported, expectedRevision: target.restoreRevision())
        try target.snapshot(now: date(later))
        try checkSelectedDay(sample, at: root)
        let localDay = try target.export(snapshot: selected + ".json")
        XCTAssertEqual(localDay.garden, daily)
        XCTAssertEqual(localDay.photos, [common: sample.firstPhoto, conflict: localPhoto])

        let copy = try XCTUnwrap(target.recoveryNames().first)
        let file = try directory().appendingPathComponent("Before.json")
        try export(copy, from: target, to: file)
        let undo = try Transfers.read(file)
        XCTAssertEqual(undo.garden, original)
        XCTAssertEqual(undo.photos, localDay.photos)
        _ = try target.restore(undo, expectedRevision: target.restoreRevision())
        let reopened = Repository(root: root)
        XCTAssertEqual(try reopened.read().habits, original.habits)
        XCTAssertEqual(try reopened.export().photos, localDay.photos)
    }

    private func files(at root: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) {
            let url = root.appendingPathComponent(path)
            if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                result[path] = try Data(contentsOf: url)
            }
        }
        return result
    }

    @MainActor
    func testDiscardedPreviewAndFailedReselectionsDoNotStageDataForTheNextFile() async throws {
        let sample = try exportedDay()
        let root = try directory()
        let target = Repository(root: root)
        let local = try target.update { $0.habits = [Habit(name: "Run", start: first)] }
        let before = try files(at: root)
        XCTAssertEqual(try Transfers.read(sample.file).photos.count, 2)
        XCTAssertEqual(try target.restoreRevision(), local.revision)
        XCTAssertEqual(try files(at: root), before)

        let bytes = try Data(contentsOf: sample.file)
        try FileManager.default.removeItem(at: sample.file)
        XCTAssertThrowsError(try Transfers.read(sample.file))
        try Data(bytes.prefix(bytes.count / 2)).write(to: sample.file)
        XCTAssertThrowsError(try Transfers.read(sample.file)) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertEqual(try files(at: root), before)

        try export(first + ".json", from: sample.source, to: sample.file)
        let retry = try Transfers.read(sample.file)
        _ = try target.restore(retry, expectedRevision: target.restoreRevision())
        let active = try target.export()
        XCTAssertNil(active.garden.habits.first?.logs[selected])
        XCTAssertEqual(Array(active.photos.values), [sample.firstPhoto])
        let copies = try target.recoveryNames()
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(try target.export(snapshot: XCTUnwrap(copies.first)).garden, local)
        XCTAssertEqual(try files(at: root).keys.filter { $0.hasSuffix(".jpg") }.count, 1)
    }

    @MainActor
    func testLaterPhotoSetCannotReplaceOrSupplementSelectedDayOnFirstImport() async throws {
        let sample = try exportedDay()
        let selectedDay = try Transfers.read(sample.file)
        try export(later + ".json", from: sample.source, to: sample.file)
        let nextDay = try Transfers.read(sample.file)
        XCTAssertEqual(nextDay.photos.count, selectedDay.photos.count)
        XCTAssertEqual(Set(nextDay.photos.keys).intersection(selectedDay.photos.keys).count, 1)

        let root = try directory()
        let target = Repository(root: root)
        let revision = try target.restoreRevision()
        let before = try files(at: root)
        var mixed = selectedDay
        mixed.photos = nextDay.photos
        try JSONEncoder().encode(mixed).write(to: sample.file, options: .atomic)
        XCTAssertThrowsError(try Transfers.read(sample.file)) { error in
            guard let failure = error as? GardenFailure, case let .unreadablePhoto(habit, day) = failure
            else { return XCTFail("Unexpected failure: \(error)") }
            XCTAssertEqual(habit, sample.saved.name)
            XCTAssertEqual(day, self.selected)
        }
        XCTAssertThrowsError(try target.restore(mixed, expectedRevision: revision))
        XCTAssertEqual(try files(at: root), before)

        mixed.photos.merge(selectedDay.photos) { _, saved in saved }
        try JSONEncoder().encode(mixed).write(to: sample.file, options: .atomic)
        XCTAssertThrowsError(try Transfers.read(sample.file)) { error in
            guard let failure = error as? GardenFailure, case .missingPhoto = failure
            else { return XCTFail("Unexpected failure: \(error)") }
        }
        XCTAssertThrowsError(try target.restore(mixed, expectedRevision: revision))
        XCTAssertEqual(try files(at: root), before)
    }

    private enum ShortWrite: Error, Equatable { case recovery, secondPhoto }

    @MainActor
    func testPartialRecoveryOrPhotoWriteRollsBackAndSameConfirmationCanRetry() async throws {
        let sample = try exportedDay()
        let backup = try Transfers.read(sample.file)
        let root = try directory()
        let target = Repository(root: root)
        let original = try target.update(photo: jpeg(.orange)) { data, name in
            var habit = Habit(name: "Read", start: first)
            habit.logs[first] = DayLog(count: 1, photo: name, target: 1)
            data.habits = [habit]
        }
        let existingPhoto = try XCTUnwrap(original.photoNames.first)
        try target.snapshot(now: date(first))
        let revision = try target.restoreRevision()
        let before = try files(at: root)
        for stop in [ShortWrite.recovery, .secondPhoto] {
            let interrupted = Repository(root: root) { bytes, url in
                let folder = url.deletingLastPathComponent()
                let matches: Bool
                switch stop {
                case .recovery:
                    matches = url.lastPathComponent.hasPrefix("before-")
                case .secondPhoto:
                    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                    matches = url.pathExtension == "jpg" && files.contains {
                        $0.hasSuffix(".jpg") && $0 != existingPhoto
                    }
                }
                if matches {
                    try Data(bytes.prefix(12)).write(to: url, options: .withoutOverwriting)
                    throw stop
                }
                try bytes.write(to: url, options: .atomic)
            }
            XCTAssertThrowsError(try interrupted.restore(backup, expectedRevision: revision)) {
                XCTAssertEqual($0 as? ShortWrite, stop)
            }
            XCTAssertEqual(try files(at: root), before)
        }
        _ = try target.restore(backup, expectedRevision: revision)
        try checkSelectedDay(sample, at: root)
        XCTAssertEqual(try target.recoveryNames().count, 1)
    }
}
