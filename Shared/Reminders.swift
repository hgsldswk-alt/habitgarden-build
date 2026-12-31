import Foundation
import UserNotifications

enum Reminders {
    struct Notice {
        let fire: Date
        let ids: [String]
        let title: String
        let body: String

        var name: String { "garden-\(Int(fire.timeIntervalSince1970))" }

        func request(calendar: Calendar) -> UNNotificationRequest {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = ["habits": ids]
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            parts.calendar = Calendar(identifier: .gregorian)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            return UNNotificationRequest(identifier: name, content: content, trigger: trigger)
        }
    }

    static func plan(_ garden: GardenData, from now: Date, limit: Int = 64,
                     calendar: Calendar? = nil) -> [Notice] {
        let active = garden.habits.filter { !$0.reminders.isEmpty }
        guard garden.remindersEnabled, !active.isEmpty, limit > 0 else { return [] }
        let cal = calendar ?? garden.calendar
        let capacity = min(64, limit)
        var groups: [Date: [Habit]] = [:]
        var day = cal.startOfDay(for: now)
        for _ in 0...366 {
            var parts = cal.dateComponents([.year, .month, .day], from: day)
            for habit in active where habit.pending(on: day, calendar: cal) {
                for minute in Set(habit.reminders) {
                    parts.hour = minute / 60
                    parts.minute = minute % 60
                    guard let fire = cal.date(from: parts), fire > now, cal.isDate(fire, inSameDayAs: day),
                          cal.component(.hour, from: fire) == minute / 60,
                          cal.component(.minute, from: fire) == minute % 60 else { continue }
                    groups[fire, default: []].append(habit)
                }
            }
            guard groups.count < capacity, let next = Day.next(day, cal) else { break }
            day = next
        }
        return groups.keys.sorted().prefix(capacity).compactMap { fire in
            guard let members = groups[fire], let first = members.first else { return nil }
            return Notice(fire: fire, ids: members.map { $0.id.uuidString },
                          title: members.count == 1 ? first.icon + " " + first.name : L("习惯提醒"),
                          body: members.count == 1 ? L("该给小花园添一片新叶了。") :
                              L("打开今天的清单，看看还有哪些习惯待打卡。"))
        }
    }

    static func shouldPresent(_ request: UNNotificationRequest, garden: GardenData, pro: Bool, now: Date) -> Bool {
        let cal = garden.calendar
        guard garden.remindersEnabled,
              let trigger = request.trigger as? UNCalendarNotificationTrigger,
              let fire = cal.date(from: trigger.dateComponents), fire <= now,
              cal.isDate(fire, inSameDayAs: now),
              let ids = request.content.userInfo["habits"] as? [String] else { return false }
        let minute = cal.component(.hour, from: fire) * 60 + cal.component(.minute, from: fire)
        let members = Set(ids)
        return garden.habits.contains {
            members.contains($0.id.uuidString) && $0.reminders.contains(minute) &&
                garden.canTrack($0.id, pro: pro) && $0.pending(on: now, calendar: cal)
        }
    }

    static func refresh() async throws -> UNAuthorizationStatus {
        try Task.checkCancellation()
        return try await Task.detached(priority: .utility) { try await reconcile() }.value
    }

    private static func reconcile() async throws -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        let repo = try Repository.shared()
        var retriedCancellation = false
        while true {
            let status = await center.notificationSettings().authorizationStatus
            let garden = try repo.read()
            let pro = AccessCache.unlocked
            let cal = garden.calendar
            var eligible = garden
            eligible.habits = garden.habits.filter { garden.canTrack($0.id, pro: pro) }
            let allowed = [UNAuthorizationStatus.authorized, .provisional, .ephemeral].contains(status)
            let notices = allowed ? plan(eligible, from: Date(), calendar: cal) : []
            let existing = await center.pendingNotificationRequests()
            guard try repo.read().revision == garden.revision, pro == AccessCache.unlocked else { continue }
            let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.identifier, $0) })
            let desired = Set(notices.map(\.name))
            let obsolete = byID.keys.filter { !desired.contains($0) }
            if desired.isEmpty {
                center.removeAllPendingNotificationRequests()
            } else if !obsolete.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: obsolete)
            }

            var failure: Error?
            do {
                for notice in notices {
                    let request = notice.request(calendar: cal)
                    if let old = byID[notice.name], old.content.title == notice.title,
                       old.content.body == notice.body, old.content.userInfo["habits"] as? [String] == notice.ids,
                       let trigger = old.trigger as? UNCalendarNotificationTrigger,
                       trigger.dateComponents == (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents {
                        continue
                    }
                    try await center.add(request)
                }
            } catch { failure = error }
            guard await center.notificationSettings().authorizationStatus == status,
                  try repo.read().revision == garden.revision, pro == AccessCache.unlocked,
                  cal.timeZone == TimeZone.current else { continue }
            if let failure {
                if failure is CancellationError && !retriedCancellation {
                    retriedCancellation = true
                    continue
                }
                throw failure
            }
            return status
        }
    }
}
