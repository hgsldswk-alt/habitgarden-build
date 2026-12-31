import Foundation

struct HabitMetrics: Equatable {
    private(set) var current = 0
    private(set) var longest = 0
    private(set) var currentIsWeekly = false
    private(set) var longestIsWeekly = false
    private(set) var completed = 0
    private(set) var expected = 0

    var rate: Double { expected > 0 ? Double(completed) / Double(expected) : 0 }

    private mutating func score(done: Int, target: Int, open: Bool) {
        guard target > 0 else { return }
        completed += min(done, target)
        expected += target
        if done >= target {
            current += 1
            if current > longest {
                longest = current
                longestIsWeekly = currentIsWeekly
            }
        } else if !open {
            current = 0
        }
    }

    static func evaluate(_ habit: Habit, from: Date? = nil, through: Date, calendar: Calendar,
                         periodEndExclusive: Date? = nil) -> Self {
        var result = Self()
        guard let first = Day.date(habit.start, calendar) else { return result }
        let end = calendar.startOfDay(for: through)
        let lower = max(first, calendar.startOfDay(for: from ?? first))
        guard lower <= end else { return result }
        var date = lower
        while date <= end && date < (periodEndExclusive ?? .distantFuture) {
            let weekly: Bool
            if case .weekly = habit.frequency(on: date, calendar: calendar) { weekly = true }
            else { weekly = false }
            if weekly != result.currentIsWeekly {
                result.current = 0
                result.currentIsWeekly = weekly
                if result.longest == 0 { result.longestIsWeekly = weekly }
            }
            if weekly {
                let progress = habit.weekProgress(on: date, calendar: calendar, from: lower,
                                                  through: end, periodEndExclusive: periodEndExclusive)
                guard progress.end > date else { break }
                result.score(done: progress.completed, target: progress.required, open: end < progress.end)
                date = progress.end
            } else {
                if habit.scheduled(on: date, calendar: calendar) {
                    let log = habit.log(on: date, calendar: calendar)
                    if !log.leave {
                        result.score(done: log.finished(habit.goal) ? 1 : 0, target: 1, open: date == end)
                    }
                }
                guard let next = Day.next(date, calendar) else { break }
                date = next
            }
        }
        return result
    }
}
