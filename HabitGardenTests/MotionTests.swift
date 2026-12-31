import Foundation
import XCTest
@testable import HabitGarden

final class MotionTests: XCTestCase {
    private let calendar = Demo.calendar
    private let day = Demo.date

    private func change(_ before: Habit, _ after: Habit) -> CheckInMotion {
        CheckInMotion(before: before, after: after, day: day, calendar: calendar, start: day)
    }

    func testPartialTapThenRingFillsBeforeTheCheckIsDrawn() {
        let key = Day.key(day, calendar)
        let empty = Habit(goal: 2, start: key)
        var half = empty
        half.record(1, key: key)
        let partial = change(empty, half)
        XCTAssertNil(partial.plant)
        XCTAssertEqual(partial.pose(at: 0.12).progress, 0.25, accuracy: 0.001)
        XCTAssertEqual(partial.pose(at: 1).stroke, 0)

        var full = half
        full.complete(key: key)
        let done = change(half, full)
        XCTAssertEqual(done.plant?.watering, true)
        XCTAssertEqual(done.pose(at: 0.12).progress, 0.75, accuracy: 0.001)
        XCTAssertEqual(done.pose(at: 0.24), RingPose(progress: 1, completion: 0))
        XCTAssertEqual(done.pose(at: 0.32).stroke, 0)
        let drawing = done.pose(at: 0.45)
        XCTAssertEqual(drawing.progress, 1)
        XCTAssertGreaterThan(drawing.stroke, 0)
        XCTAssertLessThan(drawing.stroke, 1)
        XCTAssertEqual(drawing.finish, 0)
        XCTAssertEqual(done.pose(at: done.duration).finish, 1)
    }

    func testUndoRetractsCheckBeforeReturningToPriorMinutes() {
        let key = Day.key(day, calendar)
        var full = Habit(goal: 30, unit: .minutes, start: key)
        full.record(12, key: key)
        full.complete(key: key)
        var undone = full
        undone.undo(key: key)
        let motion = change(full, undone)
        XCTAssertEqual(motion.plant?.watering, false)
        let retracting = motion.pose(at: 0.19)
        XCTAssertEqual(retracting.progress, 1)
        XCTAssertGreaterThan(retracting.stroke, 0)
        XCTAssertLessThan(retracting.stroke, 1)
        XCTAssertEqual(motion.pose(at: 0.38).stroke, 0)
        XCTAssertEqual(motion.pose(at: 0.50).progress, 0.7, accuracy: 0.001)
        XCTAssertEqual(motion.pose(at: 1), RingPose(progress: 0.4, completion: 0))
    }

    func testWeeklyRingAndHistoricalGoalUseTheActualSavedValues() {
        let key = Day.key(day, calendar)
        var weekly = Habit(frequency: .weekly(3), start: "2026-12-01")
        weekly.complete(key: "2026-12-27")
        var full = weekly
        full.complete(key: key)
        XCTAssertEqual(change(weekly, full).to.progress, 1)
        XCTAssertEqual(change(full, weekly).to.progress, 1.0 / 3, accuracy: 0.001)

        var extra = Habit(goal: 9, start: key)
        extra.logs[key] = DayLog(count: 5, target: 3)
        var less = extra
        less.undo(key: key)
        XCTAssertEqual(change(extra, less).duration, 0)
        XCTAssertNil(change(extra, less).plant)
    }

    func testImpactPrecedesCompressionReboundAndRestWithoutStageChange() throws {
        let animation = PlantMotion(from: 1, to: 1, start: day, watering: true)
        let soil = try XCTUnwrap(PlantGeometry(pot: .porcelain)).soil
        let halfway = animation.pose(at: 0.16)
        XCTAssertEqual(try XCTUnwrap(halfway.fall), 0.25, accuracy: 0.001)
        XCTAssertEqual(halfway.lower, CanopyPose(stage: 1))
        let landing = try XCTUnwrap(animation.pose(at: 0.31999).dropRect(soil: soil))
        XCTAssertEqual(landing.maxY, soil, accuracy: 0.1)
        let hit = animation.pose(at: 0.32)
        XCTAssertNil(hit.fall)
        XCTAssertEqual(try XCTUnwrap(hit.impact(soil: soil)).ripple.midY, soil)
        let pressed = animation.pose(at: 0.43)
        XCTAssertTrue(try XCTUnwrap(pressed.impact(soil: soil)).droplets.allSatisfy { $0.midY < soil })
        XCTAssertLessThan(pressed.lower.stem, 1)
        XCTAssertGreaterThan(pressed.lower.bend(height: 100), 0)
        let rebound = animation.pose(at: 0.59)
        XCTAssertGreaterThan(rebound.lower.stem, 1)
        XCTAssertLessThan(rebound.lower.bend(height: 100), 0)
        XCTAssertEqual(animation.pose(at: animation.duration), .still(1))
    }

    func testGrowthAtEachThresholdKeepsTheRootFixedAndOpensInOrder() throws {
        for (stage, threshold) in [3, 10, 30, 100].enumerated() {
            var before = Habit(start: "2026-09-01")
            for index in 1..<threshold {
                let earlier = try XCTUnwrap(calendar.date(byAdding: .day, value: -index, to: day))
                before.complete(key: Day.key(earlier, calendar))
            }
            var after = before
            after.complete(key: Day.key(day, calendar))
            let growth = try XCTUnwrap(change(before, after).plant)
            XCTAssertEqual(growth.from, stage)
            XCTAssertEqual(growth.to, stage + 1)
            XCTAssertNil(growth.pose(at: 0.32).upper)
            let rising = growth.pose(at: 0.67)
            XCTAssertGreaterThan(rising.mix, 0)
            XCTAssertLessThan(rising.mix, 1)
            let early = try XCTUnwrap(rising.upper)
            let middle = try XCTUnwrap(growth.pose(at: 0.93).upper)
            XCTAssertEqual(early.spread(height: 0), 1)
            XCTAssertEqual(early.bend(height: 0), 0)
            XCTAssertGreaterThan(middle.stem, early.stem)
            XCTAssertGreaterThan(middle.leaves, early.leaves)
            if stage >= 2 {
                let open = try XCTUnwrap(growth.pose(at: 1.25).upper)
                XCTAssertLessThan(early.petals, middle.petals)
                XCTAssertLessThan(middle.petals, open.petals)
                XCTAssertGreaterThan(open.spread(height: 145), middle.spread(height: 145))
            }
            XCTAssertEqual(growth.pose(at: 2), .still(stage + 1))
        }
    }

    func testImmediateUndoContinuesTheRingAndNeverFlashesTheNextStage() throws {
        var before = Habit(start: "2026-12-01")
        before.complete(key: "2026-12-26")
        before.complete(key: "2026-12-27")
        var after = before
        after.complete(key: Day.key(day, calendar))
        let done = change(before, after)
        let undo = CheckInMotion(before: after, after: before, day: day, calendar: calendar,
                                 start: day.addingTimeInterval(0.25), previous: done)
        XCTAssertEqual(undo.from, done.pose(at: 0.25))
        XCTAssertEqual(try XCTUnwrap(undo.plant).pose(at: 0), .still(0))
        let growth = try XCTUnwrap(done.plant)
        let lateUndo = PlantMotion(from: 1, to: 0, start: day.addingTimeInterval(0.7),
                                   watering: false, previous: growth)
        XCTAssertEqual(lateUndo.pose(at: 0).mix, growth.pose(at: 0.7).mix, accuracy: 0.001)
        XCTAssertEqual(lateUndo.pose(at: 0.3), .still(0))
    }

    func testReduceMotionSkipsToResultIncludingUndo() {
        let initial = Habit(start: Day.key(day, calendar))
        var full = initial
        full.complete(key: initial.start)
        for motion in [change(initial, full), change(full, initial)] {
            XCTAssertEqual(motion.pose(at: 0, reduceMotion: true), motion.to)
        }
        for (from, to) in [(0, 0), (1, 2), (2, 3), (3, 2), (3, 4), (4, 3)] {
            let motion = PlantMotion(from: from, to: to, start: day, watering: to >= from)
            XCTAssertEqual(motion.pose(at: 0.16, reduceMotion: true), .still(to))
        }
    }

    func testEveryPotAlignsWithItsStationaryContactShadow() throws {
        for pot in PotKind.allCases {
            let geometry = try XCTUnwrap(PlantGeometry(pot: pot))
            let potAnchor = try XCTUnwrap(PlantAnchors.pots[pot])
            let potScale = geometry.potFrame.width / 512
            XCTAssertEqual(geometry.potFrame.minX + potAnchor.x * potScale, 256, accuracy: 0.001)
            XCTAssertEqual(geometry.potFrame.minY + potAnchor.y * potScale, geometry.soil, accuracy: 0.001)
            XCTAssertEqual(geometry.potFrame.minY + potAnchor.bounds.maxY * potScale, 495, accuracy: 0.001)
            for side: CGFloat in [92, 148, 512] {
                let shadow = geometry.contact(side: side)
                XCTAssertEqual(shadow.midY, side * 495 / 512, accuracy: 0.001)
                XCTAssertLessThan(shadow.maxY, side)
                XCTAssertGreaterThan(shadow.width, 5 * shadow.height)
                for kind in PlantKind.allCases {
                    let stages = try XCTUnwrap(PlantAnchors.plants[kind])
                    XCTAssertEqual(stages.count, 5)
                    for (stage, root) in stages.enumerated() {
                        let frame = try XCTUnwrap(geometry.plantFrame(kind, stage: stage))
                        let center = (frame.minX + root.x * frame.width / 512) * side / 512
                        XCTAssertEqual(center, shadow.midX, accuracy: 0.001)
                        XCTAssertEqual(frame.minY + root.y * frame.height / 512, geometry.soil, accuracy: 0.001)
                    }
                }
            }
        }
        let frame = try XCTUnwrap(PlantGeometry(pot: .porcelain)?.plantFrame(.sunflower, stage: 1))
        let root = try XCTUnwrap(PlantAnchors.plants[.sunflower]?[1])
        XCTAssertEqual(frame.midX - 256, (256 - root.x) * frame.width / 512, accuracy: 0.001)
    }
}
