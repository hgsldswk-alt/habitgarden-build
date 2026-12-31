import SwiftUI
import UIKit
import WidgetKit
import StoreKit
import UserNotifications

struct ProgressEntry: Equatable {
    let id: UUID
    let key: String
    let original: DayLog?
    let goal: Int
    let unit: GoalUnit

    init(_ habit: Habit, key: String) {
        id = habit.id
        self.key = key
        original = habit.logs[key]
        goal = habit.logs[key]?.target ?? habit.goal
        unit = habit.unit
    }

    var count: Int { original?.count ?? 0 }
}

struct PhotoTarget {
    let id: UUID
    let key: String
    let expectedName: String?
    let complete: Bool
}

struct GroupCheckIn {
    struct Entry {
        let id: UUID
        let before: DayLog?
        let after: DayLog
    }

    let groupID: UUID?
    let key: String
    let issuedDay: String
    let revision: UUID
    let entries: [Entry]

    func available(in garden: GardenData, on selected: Date, now: Date, pro: Bool) -> Bool {
        matchingIndices(in: garden, on: selected, now: now, pro: pro) != nil
    }

    private func matchingIndices(in garden: GardenData, on selected: Date, now: Date, pro: Bool) -> [Int]? {
        let cal = garden.calendar
        guard revision == garden.revision, !entries.isEmpty,
              key == Day.key(selected, cal), issuedDay == Day.key(now, cal), key <= issuedDay else { return nil }
        let positions = Dictionary(uniqueKeysWithValues: garden.habits.enumerated().map { ($0.element.id, $0.offset) })
        var indices: [Int] = []
        for entry in entries {
            guard let i = positions[entry.id],
                  garden.habits[i].groupID == groupID, garden.canTrack(entry.id, pro: pro),
                  garden.habits[i].logs[key] == entry.after else { return nil }
            indices.append(i)
        }
        return indices
    }

    func restore(in garden: inout GardenData, on selected: Date, now: Date, pro: Bool) throws {
        guard let indices = matchingIndices(in: garden, on: selected, now: now, pro: pro) else {
            throw EditFailure.changed
        }
        for (i, entry) in zip(indices, entries) { garden.habits[i].logs[key] = entry.before }
    }
}

private enum EditFailure: LocalizedError {
    case changed, unit
    var errorDescription: String? {
        switch self {
        case .changed: return L("记录已变化，请重新加载后再试。")
        case .unit: return L("已有记录，不能更改目标类型。")
        }
    }
}

extension GardenData {
    func allowsGroup(_ id: UUID?, keeping original: UUID?, pro: Bool) -> Bool {
        guard let id else { return true }
        return groups.contains { $0.id == id } && (pro || id == original || id == groups.first?.id)
    }
}

extension View {
    func writeAlert(_ issue: Binding<String?>) -> some View {
        alert(L("提示"), isPresented: Binding(get: { issue.wrappedValue != nil },
                                              set: { if !$0 { issue.wrappedValue = nil } })) {
            Button(L("好"), role: .cancel) { issue.wrappedValue = nil }
        } message: { Text(issue.wrappedValue ?? "") }
    }
}

@MainActor
final class GardenStore: ObservableObject {
    typealias SavedChange = @MainActor (Habit, Habit) -> Void

    @Published private(set) var data = GardenData()
    @Published private(set) var today = Date()
    @Published private(set) var isPro = false
    @Published var showPaywall = false
    @Published var problem: String?
    @Published var backupNames: [String] = []
    @Published var notificationsDenied = false
    @Published var product: Product?
    @Published var purchaseMessage: String?
    @Published var purchasing = false
    @Published var retryVerification = false
    @Published var flowerReward: UUID?

    let demo: String?
    var isDemo: Bool { demo != nil }
    var habits: [Habit] { data.habits }
    var groups: [HabitGroup] { data.groups }
    var calendar: Calendar { data.calendar }
    var accent: Color { Palette.colors[data.theme] }

    private var notices: Task<Void, Never>?
    private var dayKey = ""

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        if let index = arguments.firstIndex(of: "-demo"), arguments.indices.contains(index + 1) {
            demo = arguments[index + 1]
            today = Demo.date
            if demo == "garden" || demo == "flowers" {
                data = Demo.withFlowers(showcase: demo == "garden")
            } else {
                data = Demo.make()
            }
            isPro = demo != "paywall"
        } else {
            demo = nil
            isPro = AccessCache.unlocked
            do { data = try Repository.shared().read() }
            catch { problem = GardenFailure.unavailable.localizedDescription }
        }
    }

    func activate() {
        guard !isDemo else { return }
        today = Date()
        do {
            let repo = try Repository.shared()
            data = try repo.read()
            let key = Day.key(today, calendar)
            if dayKey != key {
                dayKey = key
                flowerReward = nil
                makeSnapshot()
            }
            if let id = WidgetFlowerNotice.take(day: key, garden: data) { flowerReward = id }
            reschedule()
        } catch {
            backupNames = (try? Repository.shared().snapshotNames()) ?? []
            problem = GardenFailure.unavailable.localizedDescription
        }
    }

    func makeSnapshot() {
        guard !isDemo else { return }
        Task {
            do {
                backupNames = try await Task.detached(priority: .utility) {
                    let repo = try Repository.shared()
                    try repo.snapshot()
                    return try repo.snapshotNames()
                }.value
            } catch { problem = L("自动备份失败，请检查可用空间。") }
        }
    }

    func canTrack(_ habit: Habit) -> Bool { data.canTrack(habit.id, pro: isPro) }

    func equip(_ pot: PotKind, for id: UUID, issue: Binding<String?>) -> Bool {
        let expected = data.revision
        return change(issue: issue) { garden in
            guard expected == garden.revision, garden.equip(pot, for: id) else { throw EditFailure.changed }
        }
    }

    private var rewardClock: Date { isDemo ? today : Date() }

    @discardableResult
    private func change(issue: Binding<String?>? = nil, _ body: (inout GardenData) throws -> Void) -> Bool {
        commit(photo: nil, issue: issue) { garden, _ in try body(&garden) }
    }

    private func commit(photo: Data?, issue: Binding<String?>?,
                        _ body: (inout GardenData, String?) throws -> Void) -> Bool {
        do {
            if isDemo {
                var copy = data
                let name = photo.map { _ in UUID().uuidString + ".jpg" }
                try body(&copy, name)
                if let name, let photo { demoPhotos[name] = photo }
                if copy != data { copy.revision = UUID() }
                data = copy
            } else {
                data = try Repository.shared().update(photo: photo, body)
                WidgetCenter.shared.reloadAllTimelines()
                if backupNames.isEmpty && !habits.isEmpty { makeSnapshot() }
            }
            return true
        } catch GardenFailure.limit where issue == nil {
            showPaywall = true
            return false
        } catch {
            if error is EditFailure, !isDemo, let latest = try? Repository.shared().read() { data = latest }
            if let issue {
                issue.wrappedValue = error.localizedDescription
            } else {
                problem = error.localizedDescription
            }
            return false
        }
    }

    private func edit(_ ids: [UUID], key: String, issue: Binding<String?>? = nil,
                      didSave: SavedChange? = nil, anyDay: Bool = false,
                      _ apply: (inout Habit, String) throws -> Void) -> Bool {
        let selected = Set(ids)
        let pro = isPro
        var changes: [(before: Habit, after: Habit)] = []
        var rewarded: UUID?
        let ok = change(issue: issue) { garden in
            let cal = garden.calendar
            guard key <= Day.key(self.today, cal), let date = Day.date(key, cal) else { throw EditFailure.changed }
            for i in garden.habits.indices where selected.contains(garden.habits[i].id) {
                var h = garden.habits[i]
                guard garden.canTrack(h.id, pro: pro) else {
                    if selected.count == 1 { throw GardenFailure.limit }
                    continue
                }
                guard h.scheduled(on: date, calendar: cal) || h.logs[key]?.hasActivity == true
                        || (anyDay && key >= h.start) else { continue }
                try apply(&h, key)
                guard h.logs[key] != garden.habits[i].logs[key] else { continue }
                changes.append((garden.habits[i], h))
                garden.habits[i] = h
            }
            guard !changes.isEmpty else { throw EditFailure.changed }
            if let last = changes.last(where: { item in
                let old = item.before.logs[key] ?? DayLog()
                let new = item.after.logs[key] ?? DayLog()
                return (!old.finished(item.before.goal) && new.finished(item.after.goal))
                    || (!old.leave && new.leave)
            }), garden.claimFlowers(for: key, now: self.rewardClock, pro: pro) {
                rewarded = last.after.id
            }
        }
        if ok {
            if let rewarded { flowerReward = rewarded }
            reschedule()
            if let didSave {
                for item in changes { didSave(item.before, item.after) }
            }
        }
        return ok
    }

    @discardableResult
    func check(_ id: UUID, on date: Date, didSave: SavedChange? = nil) -> Bool {
        edit([id], key: Day.key(date, calendar), didSave: didSave) { h, key in
            let log = h.logs[key] ?? DayLog()
            guard !log.leave, !log.finished(h.goal) else { return }
            if log.count + 1 == (log.target ?? h.goal) { h.complete(key: key) }
            else { h.record(log.count + 1, key: key) }
        }
    }

    @discardableResult
    func setCount(_ count: Int, for entry: ProgressEntry, issue: Binding<String?>? = nil) -> Bool {
        guard count != entry.count else { return true }
        return edit([entry.id], key: entry.key, issue: issue) { h, key in
            guard ProgressEntry(h, key: key) == entry, entry.original?.leave != true else {
                throw EditFailure.changed
            }
            if entry.count < entry.goal && count == entry.goal { h.complete(key: key) }
            else { h.record(count, key: key) }
        }
    }

    @discardableResult
    func setNote(_ text: String, for entry: ProgressEntry, issue: Binding<String?>? = nil) -> Bool {
        let note = DayLog.cleanNote(text)
        guard note != entry.original?.note else { return true }
        return edit([entry.id], key: entry.key, issue: issue, anyDay: true) { h, key in
            guard h.logs[key]?.note == entry.original?.note else { throw EditFailure.changed }
            h.setNote(note, key: key)
        }
    }

    @discardableResult
    func undo(_ id: UUID, on date: Date, didSave: SavedChange? = nil) -> Bool {
        edit([id], key: Day.key(date, calendar), didSave: didSave) { h, key in
            if h.logs[key]?.finished(h.goal) == true { h.undo(key: key) }
        }
    }

    @discardableResult
    func complete(_ ids: [UUID], on date: Date, didSave: SavedChange? = nil) -> Bool {
        edit(ids, key: Day.key(date, calendar), didSave: didSave) { h, key in
            if h.logs[key]?.leave != true { h.complete(key: key) }
        }
    }

    func completeGroup(_ ids: [UUID], in groupID: UUID?, on date: Date,
                       didSave: SavedChange? = nil) -> GroupCheckIn? {
        let key = Day.key(date, calendar)
        let issued = Day.key(today, calendar)
        let expected = data.revision
        let selected = Set(ids)
        var changed: [GroupCheckIn.Entry] = []
        var awarded = false
        let original = data
        guard change({ garden in
            let cal = garden.calendar
            guard expected == garden.revision, issued == Day.key(self.isDemo ? self.today : Date(), cal),
                  key <= issued, let day = Day.date(key, cal) else { throw EditFailure.changed }
            for i in garden.habits.indices {
                let habit = garden.habits[i]
                guard selected.contains(habit.id), habit.groupID == groupID,
                      garden.canTrack(habit.id, pro: self.isPro), habit.pending(on: day, calendar: cal) else { continue }
                garden.habits[i].complete(key: key)
                guard let saved = garden.habits[i].logs[key], saved != habit.logs[key] else { throw EditFailure.changed }
                changed.append(.init(id: habit.id, before: habit.logs[key], after: saved))
            }
            guard !changed.isEmpty else { throw EditFailure.changed }
            awarded = garden.claimFlowers(for: key, now: self.rewardClock, pro: self.isPro)
        }) else { return nil }
        if awarded { flowerReward = changed.last?.id }
        let receipt = GroupCheckIn(groupID: groupID, key: key, issuedDay: issued,
                                   revision: data.revision, entries: changed)
        notifyGroup(receipt, from: original, didSave: didSave)
        return receipt
    }

    @discardableResult
    func undoGroup(_ receipt: GroupCheckIn, on date: Date, didSave: SavedChange? = nil) -> Bool {
        let original = data
        guard change({ garden in
            try receipt.restore(in: &garden, on: date, now: self.isDemo ? self.today : Date(), pro: self.isPro)
        }) else { return false }
        notifyGroup(receipt, from: original, didSave: didSave)
        return true
    }

    private func notifyGroup(_ receipt: GroupCheckIn, from original: GardenData, didSave: SavedChange?) {
        reschedule()
        guard let didSave else { return }
        let changed = Set(receipt.entries.map(\.id))
        for (before, after) in zip(original.habits, data.habits) where changed.contains(after.id) {
            didSave(before, after)
        }
    }

    @discardableResult
    func setLeave(_ leave: Bool, for id: UUID, on date: Date, issue: Binding<String?>? = nil) -> Bool {
        let key = Day.key(date, calendar)
        let original = habits.first { $0.id == id }?.logs[key]
        return edit([id], key: key, issue: issue) { h, key in
            guard h.logs[key] == original else { throw EditFailure.changed }
            h.markLeave(leave, key: key)
        }
    }

    @discardableResult
    func setLeave(_ leave: Bool, for ids: [UUID], on date: Date, issue: Binding<String?>? = nil) -> Bool {
        edit(ids, key: Day.key(date, calendar), issue: issue) { h, key in
            if leave && h.logs[key]?.finished(h.goal) == true { return }
            h.markLeave(leave, key: key)
        }
    }

    private var demoPhotos: [String: Data] = [:]

    @discardableResult
    func setPhoto(_ bytes: Data?, for target: PhotoTarget, issue: Binding<String?>? = nil) -> Bool {
        let pro = isPro
        var awarded = false
        let ok = commit(photo: bytes, issue: issue) { garden, name in
            let key = target.key
            guard let i = garden.habits.firstIndex(where: { $0.id == target.id }),
                  garden.habits[i].logs[key]?.photo == target.expectedName else { throw EditFailure.changed }
            guard garden.canTrack(target.id, pro: pro) else { throw GardenFailure.limit }
            var h = garden.habits[i]
            if name != nil {
                let cal = garden.calendar
                guard let date = Day.date(key, cal), key <= Day.key(self.today, cal),
                      h.scheduled(on: date, calendar: cal), h.logs[key]?.leave != true else {
                    throw EditFailure.changed
                }
                if target.complete && target.expectedName == nil { h.complete(key: key) }
            }
            guard h.logs[key] != nil, name != nil || target.expectedName != nil else { throw EditFailure.changed }
            h.logs[key]?.photo = name
            let justFinished = garden.habits[i].logs[key]?.finished(h.goal) != true
                && h.logs[key]?.finished(h.goal) == true
            garden.habits[i] = h
            if justFinished { awarded = garden.claimFlowers(for: key, now: self.rewardClock, pro: pro) }
        }
        if ok && awarded { flowerReward = target.id }
        if ok { reschedule() }
        return ok
    }

    func photoData(_ name: String) -> Data? {
        if isDemo { return demoPhotos[name] ?? Demo.picture(name) }
        return try? Repository.shared().photo(name)
    }

    @discardableResult
    func save(_ habit: Habit, issue: Binding<String?>? = nil) -> Bool {
        let pro = isPro
        let key = Day.key(today, calendar)
        var awarded = false
        let ok = change(issue: issue) { garden in
            var h = habit
            let index = garden.habits.firstIndex { $0.id == h.id }
            if !Limits.canUse(h.plant, pro: pro) && index.map({ garden.habits[$0].plant }) != h.plant {
                throw GardenFailure.limit
            }
            let originalGroup = index.flatMap { garden.habits[$0].groupID }
            guard garden.allowsGroup(h.groupID, keeping: originalGroup, pro: pro) else { throw GardenFailure.limit }
            if let index {
                let old = garden.habits[index]
                guard old.logs.isEmpty || old.unit == h.unit else { throw EditFailure.unit }
                h.preserveHistory(from: old, effectiveOn: key)
                garden.habits[index] = h
                if old.goal != h.goal, old.logs[key]?.finished(old.goal) != true,
                   h.logs[key]?.finished(h.goal) == true, garden.canTrack(h.id, pro: pro) {
                    awarded = garden.claimFlowers(for: key, now: self.rewardClock, pro: pro)
                }
            } else {
                guard Limits.canAddHabit(count: garden.habits.count, pro: pro) else { throw GardenFailure.limit }
                h.start = key
                h.logs = [:]
                h.frequencyHistory = [:]
                garden.habits.append(h)
            }
        }
        if ok {
            if awarded { flowerReward = habit.id }
            reschedule(request: !habit.reminders.isEmpty)
        }
        return ok
    }

    @discardableResult
    func delete(_ id: UUID, issue: Binding<String?>? = nil) -> Bool {
        let ok = change(issue: issue) { garden in
            guard let index = garden.habits.firstIndex(where: { $0.id == id }) else { throw EditFailure.changed }
            garden.habits.remove(at: index)
        }
        if ok { reschedule() }
        return ok
    }

    @discardableResult
    func saveGroup(_ group: HabitGroup, issue: Binding<String?>? = nil) -> Bool {
        let pro = isPro
        return change(issue: issue) { garden in
            if let i = garden.groups.firstIndex(where: { $0.id == group.id }) {
                garden.groups[i] = group
            } else {
                guard Limits.canAddGroup(count: garden.groups.count, pro: pro) else { throw GardenFailure.limit }
                garden.groups.append(group)
            }
        }
    }

    @discardableResult
    func deleteGroup(_ id: UUID, issue: Binding<String?>? = nil) -> Bool {
        let ok = change(issue: issue) { garden in
            guard let index = garden.groups.firstIndex(where: { $0.id == id }) else { throw EditFailure.changed }
            garden.groups.remove(at: index)
            for i in garden.habits.indices where garden.habits[i].groupID == id {
                garden.habits[i].groupID = nil
            }
        }
        if ok { reschedule() }
        return ok
    }

    func setWeekStart(_ day: Int) {
        if change({ $0.weekStart = day }) { reschedule() }
    }

    func setTheme(_ index: Int) { change { $0.theme = index } }

    func setReminders(_ active: Bool) {
        if change({ $0.remindersEnabled = active }) { reschedule(request: active) }
    }

    func reschedule(request: Bool = false) {
        guard !isDemo else { return }
        notices?.cancel()
        notices = Task {
            do {
                if request && data.remindersEnabled {
                    let center = UNUserNotificationCenter.current()
                    if await center.notificationSettings().authorizationStatus == .notDetermined {
                        _ = try await center.requestAuthorization(options: [.alert, .sound])
                    }
                }
                let status = try await Reminders.refresh()
                if !Task.isCancelled { notificationsDenied = status == .denied }
            } catch {
                if !Task.isCancelled { problem = L("未能安排提醒，请检查通知设置。") }
            }
        }
    }

    func replace(with backup: Backup, expectedRevision: UUID) async throws {
        guard !isDemo else { return }
        data = try await Task.detached {
            try Repository.shared().restore(backup, expectedRevision: expectedRevision)
        }.value
        flowerReward = nil
        reschedule(request: data.habits.contains { !$0.reminders.isEmpty })
        makeSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setPro(_ value: Bool) {
        guard !isDemo else { return }
        isPro = value
        AccessCache.unlocked = value
        if value { showPaywall = false }
        reschedule()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
