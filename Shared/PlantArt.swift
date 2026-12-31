import SwiftUI
import UIKit

enum PlantKind: String, Codable, CaseIterable, Hashable {
    case sunflower, tulip, daisy, rose, lavender, hydrangea
    case cactus, cherry, poppy, lotus, lily, cosmos
}

struct GardenImage: View {
    private let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        image.renderingMode(.original).resizable().accessibilityHidden(true)
    }

    private var image: Image {
        if let prepared = GardenPhotos.cache.object(forKey: name as NSString) {
            return Image(uiImage: prepared)
        }
        return Image(name, bundle: .main)
    }
}

enum GardenPhotos {
    static let cache: NSCache<NSString, UIImage> = {
        let images = NSCache<NSString, UIImage>()
        #if WIDGET_EXTENSION
        images.totalCostLimit = 3 * 1024 * 1024
        #else
        images.totalCostLimit = 20 * 1024 * 1024
        #endif
        return images
    }()

    static func plant(_ kind: PlantKind, _ stage: Int, small: Bool) -> String {
        let index = min(Habit.growthThresholds.count - 1, max(0, stage))
        return "plant_\(kind.rawValue)_\(index)" + (small ? "_small" : "")
    }

    static func pot(_ kind: PotKind, small: Bool) -> String {
        "pot_\(kind.rawValue)" + (small ? "_small" : "")
    }

    #if !WIDGET_EXTENSION
    @MainActor static func warm(_ habits: [Habit]) {
        var names = ["hero_garden", "paper_ivory", "action_done", "action_add", "badge_diary", "badge_moon",
                     "nav_today", "nav_garden", "nav_stats", "nav_settings", "action_drop", "action_run"]
        for (index, habit) in habits.prefix(8).enumerated() {
            names.append(plant(habit.plant, habit.stage, small: true))
            names.append(pot(habit.pot(at: index), small: true))
            if let badge = HabitBadge.assets[habit.icon] { names.append(badge) }
        }
        DispatchQueue.global(qos: .userInitiated).async { [names] in
            for name in names {
                autoreleasepool {
                    let key = name as NSString
                    guard cache.object(forKey: key) == nil,
                          let photo = UIImage(named: name)?.preparingForDisplay(),
                          let cg = photo.cgImage else { return }
                    cache.setObject(photo, forKey: key, cost: cg.bytesPerRow * cg.height)
                }
            }
        }
    }
    #endif
}

struct PlantArt: View {
    let kind: PlantKind
    let stage: Int
    var pot: PotKind = .porcelain
    var thumbnail = false
    #if !WIDGET_EXTENSION
    var feedback: PlantMotion? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var growth: PlantMotion?

    private var activeMotion: PlantMotion? {
        guard !reduceMotion else { return nil }
        let now = Date()
        if let feedback, feedback.to == stage, now.timeIntervalSince(feedback.start) < feedback.duration {
            return feedback
        }
        guard let growth, growth.to == stage, now.timeIntervalSince(growth.start) < growth.duration else { return nil }
        return growth
    }

    private struct Trigger: Equatable {
        let kind: PlantKind
        let stage: Int
        let savedAt: Date?
        let reduceMotion: Bool
    }
    #endif

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    if let geometry = PlantGeometry(pot: pot) {
                        let unit = proxy.size.width / 512
                        let shadow = geometry.contact(side: proxy.size.width)
                        Ellipse().fill(Color.brown.opacity(0.35))
                            .frame(width: shadow.width, height: shadow.height)
                            .blur(radius: shadow.height * 0.34)
                            .position(x: shadow.midX, y: shadow.midY)
                        layer(GardenPhotos.pot(pot, small: small), in: geometry.potFrame, unit: unit)
                        canopy(geometry, unit: unit)
                    }
                }
            }
            .shadow(color: .black.opacity(0.21), radius: 1.8, x: 1, y: 2)
            .transaction { $0.animation = nil }
            #if !WIDGET_EXTENSION
            .onChange(of: Trigger(kind: kind, stage: stage, savedAt: feedback?.start,
                                  reduceMotion: reduceMotion)) { old, new in
                guard !new.reduceMotion, old.kind == new.kind, old.stage != new.stage,
                      old.savedAt == new.savedAt || new.savedAt == nil else {
                    growth = nil
                    return
                }
                growth = PlantMotion(from: old.stage, to: new.stage, start: Date(), watering: false, previous: growth)
            }
            .onDisappear { growth = nil }
            #endif
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([kind.title, pot.title].joined(separator: ", "))
            .accessibilityAddTraits(.isImage)
    }

    private var small: Bool {
        #if WIDGET_EXTENSION
        true
        #else
        thumbnail
        #endif
    }

    private func layer(_ name: String, in rect: CGRect, unit: CGFloat) -> some View {
        GardenImage(name)
            .frame(width: rect.width * unit, height: rect.height * unit)
            .position(x: rect.midX * unit, y: rect.midY * unit)
    }

    @ViewBuilder private func canopy(_ geometry: PlantGeometry, unit: CGFloat) -> some View {
        #if WIDGET_EXTENSION
        still(geometry, unit: unit)
        #else
        if let motion = activeMotion {
            MotionFrames(start: motion.start, duration: motion.duration) { elapsed in
                if elapsed < motion.duration {
                    PlantFrame(kind: kind, small: small, geometry: geometry, pose: motion.pose(at: elapsed))
                } else {
                    still(geometry, unit: unit)
                }
            }
        } else {
            still(geometry, unit: unit)
        }
        #endif
    }

    @ViewBuilder private func still(_ geometry: PlantGeometry, unit: CGFloat) -> some View {
        if let frame = geometry.plantFrame(kind, stage: stage) {
            layer(GardenPhotos.plant(kind, stage, small: small), in: frame, unit: unit)
        }
    }
}
