import Foundation

struct RingPose: Equatable {
    let progress: Double
    let completion: Double
    var fill: Double { MotionCurve.ease(completion, from: 0, to: 0.28) }
    var stroke: Double { MotionCurve.ease(completion, from: 0.26, to: 0.86) }
    var finish: Double { MotionCurve.ease(completion, from: 0.86, to: 1) }

    static func saved(_ habit: Habit, on date: Date, calendar: Calendar) -> RingPose {
        let log = habit.log(on: date, calendar: calendar)
        if log.finished(habit.goal) { return RingPose(progress: 1, completion: 1) }
        let goal = log.target ?? habit.goal
        let progress: Double
        if goal == 1, habit.unit == .times,
           case .weekly = habit.frequency(on: date, calendar: calendar) {
            let week = habit.weekProgress(on: date, calendar: calendar)
            progress = Double(week.completed) / Double(max(1, week.required))
        } else {
            progress = Double(log.count) / Double(max(1, goal))
        }
        return RingPose(progress: min(1, max(0, progress)), completion: 0)
    }
}

struct CheckInMotion {
    let day: Date
    let start: Date
    let from: RingPose
    let to: RingPose
    let plant: PlantMotion?

    init(before: Habit, after: Habit, day: Date, calendar: Calendar, start: Date,
         previous: CheckInMotion? = nil) {
        let old = RingPose.saved(before, on: day, calendar: calendar)
        self.day = day
        self.start = start
        to = RingPose.saved(after, on: day, calendar: calendar)
        let prior = previous?.day == day && previous?.to == old ? previous : nil
        if let prior {
            from = prior.pose(at: start.timeIntervalSince(prior.start))
        } else {
            from = old
        }
        if old.completion != to.completion {
            plant = PlantMotion(from: before.stage, to: after.stage, start: start,
                                watering: to.completion == 1, previous: prior?.plant)
        } else {
            plant = nil
        }
    }

    private var ringTime: TimeInterval { from.progress == to.progress ? 0 : 0.24 }
    private var checkTime: TimeInterval { 0.38 * abs(to.completion - from.completion) }
    var duration: TimeInterval { ringTime + checkTime }

    func pose(at elapsed: TimeInterval, reduceMotion: Bool = false) -> RingPose {
        guard !reduceMotion, elapsed < duration else { return to }
        guard elapsed > 0 else { return from }
        let undo = to.completion < from.completion
        let ringStart = undo ? checkTime : 0
        let checkStart = undo ? 0 : ringTime
        let ring = ringTime == 0 ? 1 : MotionCurve.ease(elapsed, from: ringStart, to: ringStart + ringTime)
        let check = checkTime == 0 ? 1 : MotionCurve.ease(elapsed, from: checkStart, to: checkStart + checkTime)
        return RingPose(progress: from.progress + (to.progress - from.progress) * ring,
                        completion: from.completion + (to.completion - from.completion) * check)
    }
}
