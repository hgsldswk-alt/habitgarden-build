import SwiftUI
import AppIntents
import WidgetKit

private struct GardenEntry: TimelineEntry {
    let date: Date
    let garden: GardenData
    let pin: String?
    let pro: Bool
    var retry = false

    var calendar: Calendar { garden.calendar }
    var key: String { Day.key(date, calendar) }
    var accent: Color { Palette.colors[garden.theme] }
    func visible(_ habit: Habit) -> Bool {
        done(habit) ? habit.due(on: date, calendar: calendar) : habit.pending(on: date, calendar: calendar)
    }
    var active: [Habit] {
        var list = garden.habits.filter { garden.canTrack($0.id, pro: pro) && visible($0) }
        if let index = list.firstIndex(where: { $0.id.uuidString == pin }) {
            let first = list.remove(at: index)
            list.insert(first, at: 0)
        }
        return list
    }

    func done(_ h: Habit) -> Bool { h.logs[key]?.finished(h.goal) == true }
    var count: Int { active.filter { done($0) }.count }
    var progress: Double { active.isEmpty ? 0 : Double(count) / Double(active.count) }
    var ratio: String { "\(count)/\(active.count)" }
    var caption: String { LF("已完成 %d，共 %d", count, active.count) }
    var pinned: Habit? {
        garden.habits.first { $0.id.uuidString == pin && garden.canTrack($0.id, pro: pro) } ?? active.first
    }
}

private struct GardenProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GardenEntry {
        let now = Date()
        var garden = GardenData()
        let cal = garden.calendar
        let examples = [L("阅读"), L("喝水"), L("散步"), L("写日记"), L("冥想"), L("拉伸")]
        for (i, name) in examples.enumerated() {
            let start = cal.date(byAdding: .day, value: -45, to: now) ?? now
            var h = Habit(name: name, tint: i, plant: PlantKind.allCases[i], goal: i == 1 ? 8 : 1,
                          start: Day.key(start, cal))
            for n in 1...35 {
                if let day = cal.date(byAdding: .day, value: -n, to: now) {
                    h.record(h.goal, key: Day.key(day, cal))
                }
            }
            if i < 2 { h.record(i == 1 ? 5 : 1, key: Day.key(now, cal)) }
            garden.habits.append(h)
        }
        return GardenEntry(date: now, garden: garden, pin: nil, pro: true)
    }

    func snapshot(for configuration: GardenConfiguration, in context: Context) async -> GardenEntry {
        if context.isPreview { return placeholder(in: context) }
        let data = (try? Repository.shared().read()) ?? GardenData()
        return GardenEntry(date: Date(), garden: data, pin: configuration.habit?.id, pro: AccessCache.unlocked)
    }

    func timeline(for configuration: GardenConfiguration, in context: Context) async -> Timeline<GardenEntry> {
        let entry = await snapshot(for: configuration, in: context)
        let midnight = Day.next(entry.date, entry.calendar)
        var entries = [entry]
        if context.family == .systemSmall || context.family == .systemMedium,
           let until = WidgetDayChange[context.family == .systemSmall], until > entry.date {
            entries[0].retry = true
            if until < (midnight ?? .distantFuture) {
                entries.append(GardenEntry(date: until, garden: entry.garden, pin: entry.pin, pro: entry.pro))
            }
        }
        if let midnight {
            entries.append(GardenEntry(date: midnight, garden: entry.garden, pin: entry.pin, pro: entry.pro))
        }
        return Timeline(entries: entries, policy: .after(midnight ?? entry.date.addingTimeInterval(1800)))
    }
}

private struct GardenWidgetView: View {
    let entry: GardenEntry
    @Environment(\.widgetFamily) private var family

    private var locked: Bool { !Limits.canUseWidget(small: family == .systemSmall, pro: entry.pro) }
    private var columns: Int { entry.garden.habits.count <= 6 ? 3 : 4 }
    private var rows: Int { (min(12, entry.garden.habits.count) + columns - 1) / columns }

    private var destination: URL? {
        if locked { return URL(string: "habitgarden://unlock") }
        if family == .systemLarge { return URL(string: "habitgarden://garden") }
        if family == .systemSmall, let h = entry.pinned {
            return URL(string: "habitgarden://habit/" + h.id.uuidString)
        }
        return URL(string: "habitgarden://today")
    }

    var body: some View {
        Group {
            if locked {
                VStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                    Text(L("高级版")).font(.caption.bold()).minimumScaleFactor(0.65)
                }
            } else {
                content
            }
        }
        .widgetURL(destination)
        .containerBackground(for: .widget) {
            if family == .systemLarge && !locked && rows > 0 {
                GardenBackdrop(month: entry.calendar.component(.month, from: entry.date),
                               placement: .widget(rows: rows))
            } else { Palette.card }
        }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .systemSmall:
            if let habit = entry.pinned { small(habit) } else { empty }
        case .systemMedium:
            if entry.active.isEmpty { empty } else { checklist }
        case .systemLarge:
            if entry.garden.habits.isEmpty { empty } else { garden }
        case .accessoryCircular:
            Gauge(value: entry.progress) {
                leaf
            } currentValueLabel: {
                Text(entry.ratio).minimumScaleFactor(0.5)
            }.gaugeStyle(.accessoryCircular).accessibilityLabel(entry.caption)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    leaf
                    Text(L("今日进度") + " " + entry.ratio)
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.65)
                }
                if let h = entry.active.first(where: { !entry.done($0) }) {
                    Text(h.name).lineLimit(1)
                } else { Text(entry.active.isEmpty ? L("休息日") : L("已完成")) }
                ProgressView(value: entry.progress)
            }
        default: empty
        }
    }

    private var leaf: some View {
        GardenImage("nav_today").scaledToFit()
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func illustration(_ habit: Habit?) -> some View {
        if entry.retry {
            Text(L("日期已更新，请重试。"))
                .font(.caption.bold()).multilineTextAlignment(.center)
                .minimumScaleFactor(0.75).foregroundStyle(Palette.ink)
        } else {
            PlantArt(kind: habit?.plant ?? .sunflower, stage: habit?.stage ?? 1,
                     pot: habit.map { entry.garden.pot(for: $0) } ?? .porcelain)
        }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            illustration(nil).frame(height: 64)
            Text(entry.garden.habits.isEmpty ? L("添加习惯") : L("休息日")).font(.headline)
        }.foregroundStyle(Palette.ink)
    }

    private func small(_ habit: Habit) -> some View {
        VStack(spacing: 3) {
            Text(habit.name).font(.headline).foregroundStyle(Palette.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            illustration(habit).frame(maxHeight: 72)
            if !entry.visible(habit) {
                Text(L("休息日")).font(.caption)
            } else {
                HStack {
                    Text(amount(habit)).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
                    checkButton(habit, small: true)
                }
            }
        }.foregroundStyle(Palette.ink)
    }

    private var checklist: some View {
        let active = entry.active
        let sorted = active.filter { !entry.done($0) } + active.filter { entry.done($0) }
        return HStack(spacing: 14) {
            VStack(spacing: 4) {
                illustration(sorted.first).frame(width: 70, height: 70)
                Text(entry.ratio).font(.title3.bold()).foregroundStyle(entry.accent)
                    .accessibilityLabel(entry.caption)
            }
            VStack(spacing: 4) {
                ForEach(sorted.prefix(3)) { habit in
                    HStack(spacing: 6) {
                        Text(habit.name).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 1)
                        if (habit.logs[entry.key]?.target ?? habit.goal) > 1 {
                            Text(amount(habit)).font(.caption2.monospacedDigit()).lineLimit(1)
                        }
                        checkButton(habit, small: false)
                    }
                }
            }.foregroundStyle(Palette.ink)
        }
    }

    private func amount(_ habit: Habit) -> String {
        let log = habit.logs[entry.key]
        return "\(log?.count ?? 0)/\(log?.target ?? habit.goal)" + (habit.unit == .minutes ? " " + L("分钟") : "")
    }

    private func checkButton(_ h: Habit, small: Bool) -> some View {
        let finished = entry.done(h)
        return Button(intent: WaterHabit(id: h.id, day: entry.key, small: small)) {
            GardenImage(finished ? "action_done" : "action_add")
                .scaledToFit().frame(width: 31, height: 31)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(finished)
        .accessibilityLabel(h.name + " " + (finished ? L("已完成") : (h.unit == .minutes ? L("达到目标") : L("增加一次"))))
        .accessibilityValue(amount(h))
    }

    private var garden: some View {
        VStack(spacing: 4) {
            HStack {
                GardenImage("nav_garden").scaledToFit()
                    .frame(width: 24, height: 24).accessibilityHidden(true)
                Text(L("我的花园")).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Text(entry.ratio).font(.subheadline.bold()).foregroundStyle(entry.accent)
                    .accessibilityLabel(entry.caption)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Palette.card, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
            Spacer(minLength: 10)
            Grid(horizontalSpacing: 5, verticalSpacing: 2) {
                let habits = entry.garden.habits
                ForEach(Array(stride(from: 0, to: min(12, habits.count), by: columns)), id: \.self) { index in
                    GridRow {
                        ForEach(habits[index..<min(index + columns, habits.count)]) { h in
                            PlantArt(kind: h.plant, stage: h.stage, pot: entry.garden.pot(for: h))
                                .frame(maxWidth: 110, maxHeight: 110)
                                .accessibilityLabel(h.name + " " + h.plant.title)
                        }
                    }
                }
            }
        }
    }
}

@main
struct HabitGardenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HabitGarden", intent: GardenConfiguration.self, provider: GardenProvider()) {
            GardenWidgetView(entry: $0)
        }
        .configurationDisplayName(Text(L("打卡小花园")))
        .description(Text(L("直接打卡，查看今天的进度和花园。")))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}
