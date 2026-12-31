import Foundation

enum AccessCache {
    private static let defaults = UserDefaults(suiteName: Repository.group)
    static var unlocked: Bool {
        get { defaults?.bool(forKey: "gardenUnlocked") ?? false }
        set { defaults?.set(newValue, forKey: "gardenUnlocked") }
    }
}

enum WidgetFlowerNotice {
    private static let defaults = UserDefaults(suiteName: Repository.group)
    private static let key = "widgetFlowerNotice"

    static func post(day: String, id: UUID) {
        defaults?.set([day, id.uuidString], forKey: key)
    }

    static func take(day: String, garden: GardenData) -> UUID? {
        guard let notice = defaults?.stringArray(forKey: key) else { return nil }
        defaults?.removeObject(forKey: key)
        guard notice.count == 2, notice[0] == day, garden.ledger.claimedDays.contains(day),
              let id = UUID(uuidString: notice[1]), garden.habits.contains(where: { $0.id == id }) else { return nil }
        return id
    }
}
