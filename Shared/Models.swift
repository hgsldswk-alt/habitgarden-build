import Foundation

enum Day {
    static func calendar(firstWeekday: Int, zone: TimeZone = .current) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = .current
        cal.timeZone = zone
        cal.firstWeekday = firstWeekday
        cal.minimumDaysInFirstWeek = 1
        return cal
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard key.utf8.count == 10, parts.count == 3, (1900...9999).contains(parts[0]),
              let value = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              self.key(value, calendar) == key else { return nil }
        return calendar.startOfDay(for: value)
    }

    static func next(_ date: Date, _ calendar: Calendar) -> Date? {
        guard let end = calendar.dateInterval(of: .day, for: date)?.end else { return nil }
        let next = calendar.startOfDay(for: end)
        return next > date ? next : nil
    }

    private static let utc = calendar(firstWeekday: 2, zone: TimeZone(secondsFromGMT: 0)!)

    static func distance(from first: String, to last: String) -> Int? {
        guard let start = date(first, utc), let end = date(last, utc) else { return nil }
        return utc.dateComponents([.day], from: start, to: end).day
    }

    static func week(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}

enum Frequency: Hashable, Codable {
    case daily, weekdays(Set<Int>), weekly(Int), interval(Int)

    var valid: Bool {
        switch self {
        case .daily: return true
        case .weekdays(let days): return !days.isEmpty && days.isSubset(of: Set(1...7))
        case .weekly(let n): return (1...7).contains(n)
        case .interval(let n): return (1...365).contains(n)
        }
    }
}

enum GoalUnit: String, CaseIterable, Codable, Hashable {
    case times, minutes
}

struct DayLog: Hashable, Codable {
    static let noteLimit = 200

    var count = 0
    var leave = false
    var photo: String?
    var target: Int?
    var priorMinutes: Int?
    var note: String?

    var hasActivity: Bool { count > 0 || leave || photo != nil || note != nil }
    func finished(_ goal: Int) -> Bool { !leave && count >= (target ?? goal) }

    static func cleanNote(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(noteLimit))
    }
}

struct HabitGroup: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
}

struct Habit: Identifiable, Hashable, Codable {
    var id = UUID()
    var name = ""
    var icon = "🌱"
    var tint = 0
    var plant: PlantKind = .sunflower
    var pot: PotKind?
    var frequency: Frequency = .daily
    var goal = 1
    var unit: GoalUnit = .times
    var reminders: [Int] = []
    var groupID: UUID?
    var start = ""
    var logs: [String: DayLog] = [:]
    var frequencyHistory: [String: Frequency] = [:]

    var total: Int { logs.values.lazy.filter { $0.finished(goal) }.count }

    static let growthThresholds = [0, 3, 10, 30, 100]

    var stage: Int {
        let days = total
        return Self.growthThresholds.lastIndex { days >= $0 } ?? 0
    }

    func pot(at index: Int) -> PotKind {
        pot ?? PotKind.starters[index % PotKind.starters.count]
    }

    func log(on date: Date, calendar: Calendar) -> DayLog {
        logs[Day.key(date, calendar)] ?? DayLog()
    }

    mutating func preserveHistory(from old: Habit, effectiveOn key: String) {
        start = old.start
        logs = old.logs
        pot = old.pot
        frequencyHistory = old.frequencyHistory
        if old.goal != goal, var entry = logs[key] {
            entry.target = goal
            if let prior = entry.priorMinutes, prior >= goal || entry.count < goal {
                entry.priorMinutes = nil
            }
            logs[key] = entry
        }
        guard old.frequency != frequency else { return }
        let effective = max(start, key)
        if frequencyHistory.isEmpty { frequencyHistory[start] = old.frequency }
        frequencyHistory = frequencyHistory.filter { $0.key < effective }
        if let previous = frequencyHistory.keys.max(), frequencyHistory[previous] == frequency {
            return
        }
        frequencyHistory[effective] = frequency
    }

    private func rule(on key: String) -> (since: String, frequency: Frequency) {
        guard !frequencyHistory.isEmpty,
              let since = frequencyHistory.keys.lazy.filter({ $0 <= key }).max(),
              let value = frequencyHistory[since] else { return (start, frequency) }
        return (since, value)
    }

    func frequency(on date: Date, calendar: Calendar) -> Frequency {
        rule(on: Day.key(date, calendar)).frequency
    }

    func scheduled(on date: Date, calendar: Calendar) -> Bool {
        let key = Day.key(date, calendar)
        guard key >= start else { return false }
        let rule = self.rule(on: key)
        switch rule.frequency {
        case .daily, .weekly: return true
        case .weekdays(let weekdays): return weekdays.contains(calendar.component(.weekday, from: date))
        case .interval(let n):
            guard n > 0, let days = Day.distance(from: rule.since, to: key)
            else { return false }
            return days.isMultiple(of: n)
        }
    }

    struct WeekProgress {
        let completed: Int
        let required: Int
        let end: Date
        var remaining: Int { self.required - completed }
    }

    func weekProgress(on date: Date, calendar: Calendar, from lower: Date? = nil,
                      through upper: Date? = nil, periodEndExclusive: Date? = nil) -> WeekProgress {
        let key = Day.key(date, calendar)
        let rule = self.rule(on: key)
        guard case .weekly(let quota) = rule.frequency,
              let week = calendar.dateInterval(of: .weekOfYear, for: date) else {
            return WeekProgress(completed: 0, required: 0, end: date)
        }
        let nextRule = frequencyHistory.keys.lazy.filter { $0 > key }.min()
        var end = min(calendar.startOfDay(for: week.end), periodEndExclusive ?? .distantFuture)
        var day = calendar.startOfDay(for: week.start)
        var prior = 0, available = 0, done = 0, excused = 0
        while day < end {
            let dayKey = Day.key(day, calendar)
            if let nextRule, dayKey >= nextRule {
                end = day
                break
            }
            if dayKey >= rule.since {
                let entry = logs[dayKey] ?? DayLog()
                if let lower, day < lower {
                    if entry.leave || entry.finished(goal) { prior += 1 }
                } else {
                    available += 1
                    if day <= (upper ?? .distantFuture) {
                        if entry.leave { excused += 1 }
                        if entry.finished(goal) { done += 1 }
                    }
                }
            }
            guard let next = Day.next(day, calendar) else { break }
            day = next
        }
        let target = min(available, max(0, quota - prior))
        let completed = min(done, target)
        return WeekProgress(completed: completed, required: max(completed, target - excused), end: end)
    }

    func weekCount(on date: Date, calendar: Calendar) -> Int {
        weekProgress(on: date, calendar: calendar).completed
    }

    func due(on date: Date, calendar: Calendar) -> Bool {
        guard scheduled(on: date, calendar: calendar) else { return false }
        if log(on: date, calendar: calendar).hasActivity { return true }
        return hasQuota(on: date, calendar: calendar)
    }

    func pending(on date: Date, calendar: Calendar) -> Bool {
        let entry = log(on: date, calendar: calendar)
        guard !entry.leave, !entry.finished(goal), scheduled(on: date, calendar: calendar) else { return false }
        return hasQuota(on: date, calendar: calendar)
    }

    private func hasQuota(on date: Date, calendar: Calendar) -> Bool {
        guard case .weekly = frequency(on: date, calendar: calendar) else { return true }
        return weekProgress(on: date, calendar: calendar).remaining > 0
    }

    private mutating func save(_ entry: DayLog, key: String) {
        logs[key] = entry.hasActivity || entry.target != goal ? entry : nil
    }

    mutating func record(_ amount: Int, key: String) {
        var entry = logs[key] ?? DayLog()
        let target = entry.target ?? goal
        entry.count = min(max(0, amount), max(target, entry.count))
        entry.target = target
        entry.leave = false
        entry.priorMinutes = nil
        save(entry, key: key)
    }

    mutating func complete(key: String) {
        let entry = logs[key] ?? DayLog()
        guard !entry.leave, !entry.finished(goal) else { return }
        record(entry.target ?? goal, key: key)
        if unit == .minutes && entry.count > 0 { logs[key]?.priorMinutes = entry.count }
    }

    mutating func undo(key: String) {
        guard let entry = logs[key], entry.finished(goal) else { return }
        record(unit == .minutes ? (entry.priorMinutes ?? 0) : entry.count - 1, key: key)
    }

    mutating func markLeave(_ leave: Bool, key: String) {
        var entry = logs[key] ?? DayLog()
        entry.leave = leave
        entry.target = entry.target ?? goal
        save(entry, key: key)
    }

    mutating func setNote(_ note: String?, key: String) {
        var entry = logs[key] ?? DayLog()
        entry.note = note
        entry.target = entry.target ?? goal
        save(entry, key: key)
    }
}

enum Limits {
    static func canAddHabit(count: Int, pro: Bool) -> Bool { pro || count < 3 }
    static func canAddGroup(count: Int, pro: Bool) -> Bool { pro || count < 1 }
    static func canUse(_ plant: PlantKind, pro: Bool) -> Bool {
        pro || PlantKind.allCases.prefix(3).contains(plant)
    }
    static func canUseWidget(small: Bool, pro: Bool) -> Bool { pro || small }
    static func canShareReport(pro: Bool) -> Bool { pro }
}

struct GardenData: Codable, Equatable {
    var version = 1
    var revision = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    var habits: [Habit] = []
    var groups: [HabitGroup] = []
    var theme = 0
    var weekStart = 2
    var remindersEnabled = true
    var flowers: FlowerLedger?

    var calendar: Calendar { Day.calendar(firstWeekday: weekStart) }

    var photoNames: Set<String> {
        Set(habits.flatMap { $0.logs.values.compactMap(\.photo) })
    }

    func canTrack(_ id: UUID, pro: Bool) -> Bool {
        if pro { return true }
        guard let h = habits.prefix(3).first(where: { $0.id == id }) else { return false }
        return Limits.canUse(h.plant, pro: false) && (h.groupID == nil || h.groupID == groups.first?.id)
    }

    mutating func check(id: UUID, on date: Date) {
        let cal = calendar
        guard let index = habits.firstIndex(where: { $0.id == id }),
              habits[index].pending(on: date, calendar: cal) else { return }
        let key = Day.key(date, cal)
        if habits[index].unit == .minutes {
            habits[index].complete(key: key)
        } else {
            let count = habits[index].logs[key]?.count ?? 0
            habits[index].record(count + 1, key: key)
        }
    }
}
