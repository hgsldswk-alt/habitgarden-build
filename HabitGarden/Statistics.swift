import Foundation
import SwiftUI

enum ReviewPeriod: CaseIterable, Hashable {
    case week, month, year

    var title: String {
        switch self {
        case .week: return L("周")
        case .month: return L("月")
        case .year: return L("年")
        }
    }

    var component: Calendar.Component {
        switch self {
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    func range(at date: Date, in calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    func label(_ range: DateInterval, in calendar: Calendar) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        switch self {
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start
            let firstLabel = range.start.formatted(style.year().month(.abbreviated).day())
            let sameYear = calendar.isDate(last, equalTo: range.start, toGranularity: .year)
            let endStyle = sameYear ? style.month(.abbreviated).day() : style.year().month(.abbreviated).day()
            let endLabel = last.formatted(endStyle)
            return firstLabel + " – " + endLabel
        case .month: return range.start.formatted(style.year().month(.wide))
        case .year: return range.start.formatted(style.year())
        }
    }
}

struct ReviewNavigator: View {
    let title: String
    let hasPrevious: Bool
    let hasNext: Bool
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            arrow(-1, enabled: hasPrevious)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            arrow(1, enabled: hasNext)
        }
    }

    private func arrow(_ step: Int, enabled: Bool) -> some View {
        Button { move(step) } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.bold())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(step < 0 ? L("上一时段") : L("下一时段"))
        .disabled(!enabled)
    }
}

struct ReviewSummary {
    struct Result: Identifiable {
        let habit: Habit
        let pot: PotKind
        let metrics: HabitMetrics
        var id: UUID { habit.id }
    }

    struct Point: Identifiable {
        let id: Date
        let caption: String
        let count: Int
        let future: Bool
    }

    let results: [Result]
    let points: [Point]
    let visits: Int
    let activeDays: Int
    let percent: String

    var best: Result? {
        results.first { $0.metrics.completed > 0 && $0.metrics.expected > 0 }
    }

    static func percent(_ metrics: HabitMetrics) -> String {
        metrics.expected > 0 ? metrics.rate.formatted(.percent.precision(.fractionLength(0))) : "—"
    }

    init(habits: [Habit], date: Date, period: ReviewPeriod, today: Date, calendar: Calendar) {
        let range = period.range(at: date, in: calendar)
        let last = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start
        let through = min(last, today)
        let firstKey = Day.key(range.start, calendar)
        let lastKey = Day.key(through, calendar)
        let monthly = period == .year
        var active = Set<String>()
        var counts = [String: Int]()
        var rows = [Result]()
        var completed = 0
        var expected = 0
        for (index, habit) in habits.enumerated() where habit.start <= lastKey {
            let metrics = HabitMetrics.evaluate(habit, from: range.start, through: through,
                                                calendar: calendar, periodEndExclusive: range.end)
            var snapshot = habit
            if range.end <= today { snapshot.logs = habit.logs.filter { $0.key <= lastKey } }
            rows.append(Result(habit: snapshot, pot: habit.pot(at: index), metrics: metrics))
            completed += metrics.completed
            expected += metrics.expected
            for (key, log) in habit.logs where key >= firstKey && key <= lastKey {
                guard log.finished(habit.goal) else { continue }
                active.insert(key)
                counts[monthly ? String(key.prefix(7)) : key, default: 0] += 1
            }
        }
        results = rows.sorted { lhs, rhs in
            if lhs.metrics.rate != rhs.metrics.rate { return lhs.metrics.rate > rhs.metrics.rate }
            return lhs.metrics.completed > rhs.metrics.completed
        }
        visits = counts.values.reduce(0, +)
        activeDays = active.count
        let ratio = Double(completed) / Double(max(1, expected))
        percent = expected > 0 ? ratio.formatted(.percent.precision(.fractionLength(0))) : "—"

        var ticks = [Point]()
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        var cursor = range.start
        while cursor < range.end {
            let key = Day.key(cursor, calendar)
            let caption = monthly ? cursor.formatted(style.month(.wide)) : cursor.formatted(style.month().day())
            let count = counts[monthly ? String(key.prefix(7)) : key, default: 0]
            ticks.append(Point(id: cursor, caption: caption, count: count, future: cursor > today))
            let next = monthly ? calendar.dateInterval(of: .month, for: cursor)?.end : Day.next(cursor, calendar)
            guard let next, next > cursor else { break }
            cursor = next
        }
        points = ticks
    }
}

struct StatsView: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var period: ReviewPeriod = .month
    @State private var focus: Date?
    @State private var showReport = false

    var body: some View {
        let date = min(focus ?? store.today, store.today)
        let range = period.range(at: date, in: store.calendar)
        let summary = ReviewSummary(habits: store.habits, date: date, period: period,
                                    today: store.today, calendar: store.calendar)
        ScrollView {
            VStack(spacing: 16) {
                Picker(L("统计周期"), selection: $period) {
                    ForEach(ReviewPeriod.allCases, id: \.self) { value in
                        Text(value.title).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: period) { _, _ in focus = nil }

                if store.habits.isEmpty {
                    empty
                } else {
                    overview(summary, range: range)
                    if period == .month { reportButton }
                    if let best = summary.best { champion(best) }
                    if !summary.results.isEmpty { breakdown(summary) }
                }
            }
            .padding(16)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .gardenBackground()
        .foregroundStyle(Palette.ink)
        .navigationTitle(L("统计"))
        .toolbar {
            if range.end <= store.today {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("回到当前")) { focus = nil }
                }
            }
        }
        .sheet(isPresented: $showReport) { MonthlyReportView(date: date) }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            PlantArt(kind: .sunflower, stage: 1)
                .frame(width: 150, height: 150)
                .accessibilityHidden(true)
            Text(L("花园在等第一颗种子")).font(.title3.bold())
            Text(L("添加一个习惯，就能在这里回顾成长。"))
                .font(.subheadline).foregroundStyle(Palette.muted)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 48)
    }

    private func overview(_ summary: ReviewSummary, range: DateInterval) -> some View {
        let firstKey = Day.key(range.start, store.calendar)
        return VStack(spacing: 14) {
            ReviewNavigator(title: period.label(range, in: store.calendar),
                            hasPrevious: store.habits.contains { $0.start < firstKey },
                            hasNext: range.end <= store.today) { step in
                focus = store.calendar.date(byAdding: period.component, value: step, to: range.start)
            }
            ReviewMetrics {
                ReviewMetric(value: summary.percent, title: L("完成率"), color: store.accent)
                ReviewMetric(value: String(summary.visits), title: L("完成次数"), color: Palette.ink)
                ReviewMetric(value: String(summary.activeDays), title: L("打卡天数"), color: Palette.ink)
            }
            Divider()
            ReviewChart(points: summary.points, period: period, accent: store.accent)
                .id(range)
        }
        .gardenCard()
    }

    private var reportButton: some View {
        Button {
            if Limits.canShareReport(pro: store.isPro) || store.isDemo { showReport = true }
            else { store.showPaywall = true }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.up")
                Text(L("分享花园月报")).fontWeight(.semibold)
                Spacer()
                Image(systemName: store.isPro || store.isDemo ? "chevron.right" : "lock.fill")
                    .font(.footnote.bold())
            }
            .padding(.horizontal, 4).padding(.vertical, 5)
            .foregroundStyle(Palette.paper)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 18))
        .controlSize(.large)
        .accessibilityIdentifier("stats.report")
    }

    private var detailDate: Date {
        let range = period.range(at: focus ?? store.today, in: store.calendar)
        let end = store.calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start
        return min(store.today, end)
    }

    private func champion(_ result: ReviewSummary.Result) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        return NavigationLink {
            DetailView(id: result.id, date: detailDate)
        } label: {
            layout {
                PlantArt(kind: result.habit.plant, stage: result.habit.stage, pot: result.pot, thumbnail: true)
                    .frame(width: 80, height: 88)
                    .accessibilityHidden(true)
                VStack(alignment: large ? .center : .leading, spacing: 5) {
                    Text(L("最稳的习惯"))
                        .font(.subheadline.bold()).foregroundStyle(store.accent)
                    Text(result.habit.name).font(.title3.bold())
                    Text(LF("达成目标 %@，共完成 %d 次", ReviewSummary.percent(result.metrics),
                            result.metrics.completed))
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                .multilineTextAlignment(large ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
                if !large {
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                        .accessibilityHidden(true)
                }
            }
            .gardenCard()
        }
        .buttonStyle(.plain)
    }

    private func breakdown(_ summary: ReviewSummary) -> some View {
        let caption = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                GardenImage("nav_stats").scaledToFit().frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                Text(L("习惯完成率")).font(.headline).accessibilityAddTraits(.isHeader)
            }
            ForEach(summary.results) { result in
                NavigationLink {
                    DetailView(id: result.id, date: detailDate)
                } label: {
                    HStack(spacing: 12) {
                        HabitBadge(icon: result.habit.icon).frame(width: 36, height: 36).accessibilityHidden(true)
                        VStack(spacing: 7) {
                            caption {
                                Text(result.habit.name).font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(ReviewSummary.percent(result.metrics))
                                    .font(.subheadline.bold()).monospacedDigit().fixedSize()
                            }
                            ProgressView(value: result.metrics.rate)
                                .tint(result.habit.color).accessibilityHidden(true)
                        }
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .gardenCard()
    }
}

struct ReviewMetrics<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout { content() }
    }
}

struct ReviewMetric: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let value: String
    let title: String
    let color: Color

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(spacing: 4))
        layout {
            Text(value)
                .font(.title2.bold())
                .lineLimit(1).minimumScaleFactor(0.55)
                .monospacedDigit().foregroundStyle(color)
            Text(title).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

private struct ReviewChart: View {
    let points: [ReviewSummary.Point]
    let period: ReviewPeriod
    let accent: Color
    @State private var selection: Date?

    var body: some View {
        let peak = points.map(\.count).max() ?? 0
        let total = points.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(period == .year ? L("每月完成次数") : L("每日完成次数"))
                    .font(.caption.weight(.medium))
                Spacer()
                if let selected = points.first(where: { $0.id == selection }) {
                    Text(selected.caption + " · " + LF("完成 %d 次", selected.count)).font(.caption.bold())
                } else {
                    Text(LF("最高 %d 次", peak)).font(.caption)
                }
            }
            HStack(alignment: .bottom, spacing: period == .month ? 3 : 7) {
                ForEach(points) { point in
                    let fraction = CGFloat(point.count) / CGFloat(max(1, peak))
                    let selected = selection == point.id
                    Button {
                        selection = selected ? nil : point.id
                    } label: {
                        Capsule()
                            .fill(accent.opacity(point.future ? 0.04 : 0.1))
                            .overlay(alignment: .bottom) {
                                if point.count > 0 {
                                    Capsule()
                                        .fill(accent.gradient)
                                        .frame(height: max(4, 86 * fraction))
                                }
                            }
                            .overlay {
                                if selected { Capsule().stroke(Palette.ink, lineWidth: 2) }
                            }
                            .frame(maxWidth: 20)
                            .frame(maxWidth: .infinity)
                            .frame(height: 86)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(point.future)
                    .accessibilityLabel(point.caption)
                    .accessibilityValue(LF("完成 %d 次", point.count))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityHidden(point.future)
                }
            }
            if total >= 3 {
                HStack {
                    Text(points[0].caption)
                    Spacer()
                    Text(points[total / 2].caption)
                    Spacer()
                    Text(points[total - 1].caption)
                }
                .font(.caption2)
                .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Palette.muted)
    }
}
