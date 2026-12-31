import SwiftUI
import UIKit
import XCTest
@testable import HabitGarden

final class ArtTests: XCTestCase {
    @MainActor
    func testEveryGardenImageIsInApplicationBundle() async throws {
        struct Sheet: Decodable {
            let names: [String]
        }
        let manifest = try XCTUnwrap(Bundle(for: ArtTests.self)
            .url(forResource: "ArtManifest", withExtension: "json"))
        let sheets = try JSONDecoder().decode([String: Sheet].self, from: Data(contentsOf: manifest))
        let originals = sheets.values.flatMap(\.names)
        let thumbnails = originals.filter { $0.hasPrefix("plant_") || $0.hasPrefix("pot_") || $0.hasPrefix("sill_") }
            .map { $0 + "_small" }
        let names = Set(originals + thumbnails)
        XCTAssertEqual(names.count, originals.count + thumbnails.count)
        XCTAssertEqual(originals.count, 135)
        XCTAssertEqual(thumbnails.count, 74)
        XCTAssertTrue(Set(["shelf_greenhouse", "flower_token", "reward_flowers"]).isSubset(of: names))
        for pot in PotKind.allCases {
            XCTAssertNotNil(PlantAnchors.pots[pot])
            for small in [false, true] {
                let asset = GardenPhotos.pot(pot, small: small)
                XCTAssertTrue(names.contains(asset), asset)
            }
        }
        XCTAssertTrue(Set(HabitBadge.assets.values).isSubset(of: names))
        for kind in PlantKind.allCases {
            XCTAssertEqual(PlantAnchors.plants[kind]?.count, 5)
            for stage in 0...4 {
                for small in [false, true] {
                    let asset = GardenPhotos.plant(kind, stage, small: small)
                    XCTAssertTrue(names.contains(asset), asset)
                }
            }
        }
        for name in names.sorted() {
            autoreleasepool {
                guard let cg = UIImage(named: name, in: .main, compatibleWith: nil)?.cgImage else {
                    XCTFail("Missing image: \(name)")
                    return
                }
                if name == "hero_garden" {
                    XCTAssertEqual(cg.width, 1512, name)
                    XCTAssertEqual(cg.height, 1008, name)
                } else if name == "shelf_greenhouse" {
                    XCTAssertEqual(cg.width, 1024, name)
                    XCTAssertEqual(cg.height, 1536, name)
                } else if name.hasPrefix("plant_") || name.hasPrefix("pot_") {
                    let side = name.hasSuffix("_small") ? 192 : 512
                    XCTAssertEqual(cg.width, side, name)
                    XCTAssertEqual(cg.height, side, name)
                } else if name.hasPrefix("sill_") {
                    XCTAssertEqual(cg.width, name.hasSuffix("_small") ? 600 : 1200, name)
                    XCTAssertEqual(cg.height, name.hasSuffix("_small") ? 400 : 800, name)
                }
            }
        }
    }

    func testDemoIncludesEveryPlantAndAllGrowthStages() throws {
        let sample = Demo.make()
        try sample.validate()
        XCTAssertEqual(Set(sample.habits.map(\.plant)), Set(PlantKind.allCases))
        XCTAssertEqual(Set(sample.habits.map(\.stage)), Set(0...4))
        XCTAssertEqual(sample.groups.count, 1)
        let day = Day.key(Demo.date, sample.calendar)
        let scheduled = sample.habits.filter { $0.due(on: Demo.date, calendar: sample.calendar) }
        XCTAssertEqual(scheduled.filter { $0.logs[day]?.finished($0.goal) == true }.count, 5)
        XCTAssertEqual(scheduled.filter { $0.logs[day]?.leave != true }.count, 11)
        let run = try XCTUnwrap(sample.habits.first { $0.frequency == .weekly(3) })
        XCTAssertEqual(run.weekCount(on: Demo.date, calendar: sample.calendar), 2)
        XCTAssertTrue(run.pending(on: Demo.date, calendar: sample.calendar))
        XCTAssertTrue(sample.habits.contains { $0.logs[day]?.leave == true })
        XCTAssertTrue(sample.habits.contains { $0.goal == 8 && $0.logs[day]?.count == 5 })
        XCTAssertTrue(sample.habits.contains { $0.frequency == .weekly(3) && $0.due(on: Demo.date, calendar: sample.calendar) })
        XCTAssertFalse(sample.photoNames.isEmpty)
    }

    @MainActor
    func testPlantRendersFiveDistinctStagesPerSpecies() async throws {
        for kind in PlantKind.allCases {
            var pictures = Set<Data>()
            for stage in 0..<5 {
                let view = PlantArt(kind: kind, stage: stage).frame(width: 128, height: 128)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                let output = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(output.size, CGSize(width: 128, height: 128))
                pictures.insert(try XCTUnwrap(output.pngData()))
            }
            XCTAssertEqual(pictures.count, 5, kind.rawValue)
        }
    }

    @MainActor
    func testSharedGardenIncludesRowsBeyondFirstScreen() async throws {
        let sample = Demo.make()
        @MainActor func height(_ habits: [Habit]) throws -> Int {
            let content = GardenScene(habits: habits)
                .frame(width: 350).environment(\.dynamicTypeSize, .large)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.uiImage?.cgImage)
            XCTAssertEqual(image.width, 350)
            return image.height
        }
        let short = try height(Array(sample.habits.prefix(3)))
        let full = try height(sample.habits)
        XCTAssertEqual(full, short)
        XCTAssertEqual(full, 525)
        let all = try height(sample.habits + [Habit(name: "Thirteenth")])
        XCTAssertGreaterThan(all, short + 240)
        XCTAssertEqual(all, full * 2 + 12)
    }
}
