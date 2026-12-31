import AppIntents
import WidgetKit
import Foundation

struct HabitOption: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "习惯"
    static var defaultQuery = HabitQuery()
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ habit: Habit) {
        id = habit.id.uuidString
        name = habit.icon + " " + habit.name
    }
}

struct HabitQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HabitOption] {
        let items = try await suggestedEntities()
        return identifiers.compactMap { key in items.first { $0.id == key } }
    }

    func suggestedEntities() async throws -> [HabitOption] {
        let garden = try Repository.shared().read()
        let pro = AccessCache.unlocked
        return garden.habits.filter { garden.canTrack($0.id, pro: pro) }.map(HabitOption.init)
    }
}

struct GardenConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "选择置顶习惯"
    @Parameter(title: "习惯") var habit: HabitOption?
}

struct WidgetDayChange: LocalizedError {
    var errorDescription: String? { L("日期已更新，请重试。") }

    static subscript(small: Bool) -> Date? {
        get { defaults?.object(forKey: key(small)) as? Date }
        set { defaults?.set(newValue, forKey: key(small)) }
    }
    private static let defaults = UserDefaults(suiteName: Repository.group)
    private static func key(_ small: Bool) -> String { small ? "smallRetryUntil" : "mediumRetryUntil" }
}

struct WaterHabit: AppIntent {
    static var title: LocalizedStringResource = "小组件打卡"
    static var openAppWhenRun = false
    static var isDiscoverable: Bool { false }
    @Parameter(title: "习惯") var identifier: String
    @Parameter(title: "日期") var day: String
    @Parameter(title: "小号组件") var small: Bool

    init() {}
    init(id: UUID, day: String, small: Bool) {
        self.identifier = id.uuidString
        self.day = day
        self.small = small
    }

    func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        guard let id = UUID(uuidString: identifier),
              Limits.canUseWidget(small: small, pro: AccessCache.unlocked) else { return .result() }
        let repo = try Repository.shared()
        var awarded = false
        try repo.update { garden in
            let now = Date()
            guard Day.key(now, garden.calendar) == day else {
                WidgetDayChange[small] = now.addingTimeInterval(60)
                throw WidgetDayChange()
            }
            let pro = AccessCache.unlocked
            guard garden.canTrack(id, pro: pro),
                  garden.habits.first(where: { $0.id == id })?.pending(on: now, calendar: garden.calendar) == true
            else { return }
            garden.check(id: id, on: now)
            awarded = garden.claimFlowers(for: day, now: now, pro: pro)
        }
        if awarded { WidgetFlowerNotice.post(day: day, id: id) }
        WidgetDayChange[small] = nil
        try? repo.snapshot()
        _ = try? await Reminders.refresh()
        return .result()
    }
}
