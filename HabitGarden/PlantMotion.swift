import Foundation

struct CanopyPose: Equatable {
    let stage: Int
    var stem = 1.0
    var leaves = 1.0
    var petals = 1.0
    var lean = 0.0

    func spread(height: Double) -> Double {
        let leaf = MotionCurve.ease(height, from: 0, to: 46)
        let crown = MotionCurve.ease(height, from: 35, to: 126)
        return 1 + (leaves - 1) * leaf + (petals - 1) * crown
    }

    func bend(height: Double) -> Double {
        lean * MotionCurve.ease(height, from: 0, to: 86)
    }
}

struct PlantPose: Equatable {
    var lower: CanopyPose
    var upper: CanopyPose?
    var mix = 0.0
    var fall: Double?
    var splash: Double?

    static func still(_ stage: Int) -> Self { Self(lower: CanopyPose(stage: stage)) }

    func dropRect(soil: CGFloat) -> CGRect? {
        guard let fall else { return nil }
        let t = CGFloat(fall)
        let bottom = 64 + (soil - 64) * t
        let height = 72 + 16 * t
        return CGRect(x: 121 + 37 * t, y: bottom - height, width: 50, height: height)
    }

    func impact(soil: CGFloat) -> (ripple: CGRect, droplets: [CGRect])? {
        guard let splash else { return nil }
        let t = CGFloat(splash)
        let radius = 12 + 54 * t
        let ripple = CGRect(x: 183 - radius, y: soil - radius / 4, width: 2 * radius, height: radius / 2)
        let y = soil - 155 * t * (1 - t)
        return (ripple, [ripple.minX, ripple.maxX].map { CGRect(x: $0 - 9, y: y - 11, width: 18, height: 22) })
    }
}

struct PlantMotion {
    let from: Int
    let to: Int
    let start: Date
    let watering: Bool
    private let initialProgress: Double

    init(from: Int, to: Int, start: Date, watering: Bool, previous: PlantMotion? = nil) {
        self.from = from
        self.to = to
        self.start = start
        self.watering = watering
        if let previous, previous.from == to, previous.to == from, from != to {
            initialProgress = 1 - previous.progress(at: start.timeIntervalSince(previous.start))
        } else {
            initialProgress = 0
        }
    }

    private var growthStart: Double { watering ? 0.43 : 0 }
    var duration: TimeInterval {
        let growth = from == to ? 0 : growthStart + 0.9 * (1 - initialProgress)
        return max(watering ? 0.86 : 0, growth)
    }

    private func progress(at elapsed: TimeInterval) -> Double {
        min(1, initialProgress + max(0, elapsed - growthStart) / 0.9)
    }

    func pose(at elapsed: TimeInterval, reduceMotion: Bool = false) -> PlantPose {
        guard !reduceMotion, elapsed < duration else { return .still(to) }
        let time = max(0, elapsed)
        var result = PlantPose.still(from)
        var press = 0.0
        if watering {
            if time < 0.32 {
                let fraction = time / 0.32
                result.fall = fraction * fraction
            } else if time < 0.53 {
                result.splash = (time - 0.32) / 0.21
            }
            press = MotionCurve.ease(time, from: 0.32, to: 0.43)
                - 1.38 * MotionCurve.ease(time, from: 0.43, to: 0.59)
                + 0.47 * MotionCurve.ease(time, from: 0.59, to: 0.73)
                - 0.09 * MotionCurve.ease(time, from: 0.73, to: 0.86)
        }

        result.lower.stem -= 0.19 * press
        result.lower.leaves += 0.08 * press
        result.lower.lean = 14 * press
        guard from != to, time >= growthStart || initialProgress > 0 else { return result }

        let phase = progress(at: time)
        let t = from < to ? phase : 1 - phase
        let next = max(from, to)
        let rise = MotionCurve.ease(t, from: 0, to: 0.55)
        let unfurl = MotionCurve.ease(t, from: 0.22, to: 0.76)
        let open = MotionCurve.ease(t, from: 0.44, to: 0.94)
        let settle = MotionCurve.ease(t, from: 0.75, to: 1)
        let lift = next >= 3 ? 0.03 : 0.18
        result.lower = CanopyPose(stage: min(from, to),
                                  stem: 1 + lift * rise - 0.19 * press,
                                  leaves: 1 - 0.11 * rise + 0.08 * press, lean: 14 * press)
        let folded = next >= 3 ? 0.51 : (next == 2 ? 0.25 : 0)
        result.upper = CanopyPose(stage: next,
                                  stem: 1 - (next >= 3 ? 0.17 : 0.5) * (1 - rise) + 0.025 * (unfurl - settle),
                                  leaves: 1 - (next >= 3 ? 0.17 : 0.4) * (1 - unfurl),
                                  petals: 1 - folded * (1 - open),
                                  lean: -13 * (1 - unfurl) + 5 * (unfurl - settle))
        result.mix = MotionCurve.ease(t, from: 0.13, to: 0.48)
        return result
    }
}
