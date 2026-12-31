import SwiftUI
import PhotosUI

struct DetailView: View {
    let id: UUID
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection: Date?
    @State private var editing = false
    @State private var photo: PhotoStamp?

    init(id: UUID, date: Date? = nil) {
        self.id = id
        _selection = State(initialValue: date)
    }

    var body: some View {
        let habit = store.habits.first { $0.id == id }
        ScrollView {
            if let habit {
                let day = min(selection ?? store.today, store.today)
                LazyVStack(spacing: 16) {
                    summary(habit)
                    month(habit, day: day)
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
        }
        .gardenBackground()
        .foregroundStyle(Palette.ink)
        .navigationTitle(habit?.name ?? L("习惯详情"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("编辑")) { editing = true }
                    .accessibilityIdentifier("detail.edit")
            }
        }
        .sheet(isPresented: $editing, onDismiss: {
            if !store.habits.contains(where: { $0.id == id }) { dismiss() }
        }) {
            if let habit { HabitEditor(habit: habit) }
        }
        .sheet(item: $photo) { stamp in
            PhotoViewer(habitID: id, stamp: stamp)
        }
        .onChange(of: habit == nil, initial: true) { _, missing in
            if missing && !editing { dismiss() }
        }
    }

    private func summary(_ habit: Habit) -> some View {
        let metrics = HabitMetrics.evaluate(habit, through: store.today, calendar: store.calendar)
        let large = typeSize.isAccessibilitySize
        let header = large ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
        return VStack(spacing: 12) {
            header {
                VStack(spacing: 0) {
                    PlantArt(kind: habit.plant, stage: habit.stage, pot: store.data.pot(for: habit))
                        .frame(width: 110, height: 110)
                    NavigationLink {
                        PotPicker(id: id)
                    } label: {
                        Text(L("换花盆")).font(.subheadline.bold())
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .foregroundStyle(Palette.leaf)
                            .background(Palette.track, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("detail.pot")
                }
                VStack(alignment: large ? .center : .leading, spacing: 6) {
                    Text(habit.frequency.title)
                        .font(.subheadline.bold()).foregroundStyle(habit.color)
                    Text(LF("累计完成 %d 次", habit.total))
                        .font(.title2.bold()).monospacedDigit()
                    Text(growth(habit))
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
                .multilineTextAlignment(large ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
            }
            Divider()
            ReviewMetrics {
                ReviewMetric(value: streak(metrics.current, weekly: metrics.currentIsWeekly), title: L("当前连续"), color: store.accent)
                ReviewMetric(value: streak(metrics.longest, weekly: metrics.longestIsWeekly), title: L("最长连续"), color: Palette.ink)
                ReviewMetric(value: ReviewSummary.percent(metrics), title: L("完成率"), color: Palette.ink)
            }
            Divider()
            PhotoStrip(habit: habit)
        }
        .gardenCard()
    }

    private func growth(_ habit: Habit) -> String {
        let total = habit.total
        if let next = Habit.growthThresholds.first(where: { $0 > total }) {
            if next == Habit.growthThresholds.last {
                return LF("盛开 · 再完成 %d 次满级", next - total)
            }
            return LF("再完成 %d 次就能长大", next - total)
        }
        return L("满级")
    }

    private func streak(_ value: Int, weekly: Bool) -> String {
        if weekly { return LF("%d 周", value) }
        return LF("%d 天", value)
    }

    private func month(_ habit: Habit, day: Date) -> some View {
        let calendar = store.calendar
        let range = ReviewPeriod.month.range(at: day, in: calendar)
        return VStack(spacing: 10) {
            ReviewNavigator(title: ReviewPeriod.month.label(range, in: calendar),
                            hasPrevious: habit.start < Day.key(range.start, calendar),
                            hasNext: range.end <= store.today) { step in
                guard let date = calendar.date(byAdding: .month, value: step, to: day) else { return }
                selection = min(store.today, max(date, Day.date(habit.start, calendar) ?? date))
            }
            HeatMap(habit: habit, range: range, selected: day) { selection = $0 }
            Divider()
            DayActions(habit: habit, date: day) { photo = $0 }
        }
        .gardenCard()
    }
}

private struct HeatMap: View {
    let habit: Habit
    let range: DateInterval
    let selected: Date
    let select: (Date) -> Void
    @EnvironmentObject private var store: GardenStore
    @ScaledMetric(relativeTo: .body) private var cellHeight: CGFloat = 33

    var body: some View {
        let cal = store.calendar
        let leading = (cal.component(.weekday, from: range.start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: range.start)?.count ?? 0
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 5), count: 7)
        LazyVGrid(columns: columns, spacing: 5) {
            ForEach(0..<7, id: \.self) { index in
                let day = (cal.firstWeekday - 1 + index) % 7
                Text(cal.veryShortStandaloneWeekdaySymbols[day])
                    .font(.caption.bold()).foregroundStyle(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityLabel(cal.standaloneWeekdaySymbols[day])
            }
            ForEach(-leading..<count, id: \.self) { index in
                if index < 0 {
                    Color.clear.frame(height: 1)
                } else if let date = cal.date(byAdding: .day, value: index, to: range.start) {
                    dayCell(index + 1, date: cal.startOfDay(for: date)).id(date)
                }
            }
        }
    }

    private func dayCell(_ number: Int, date: Date) -> some View {
        let cal = store.calendar
        let log = habit.log(on: date, calendar: cal)
        let goal = log.target ?? habit.goal
        let chosen = cal.isDate(date, inSameDayAs: selected)
        let valid = date <= store.today && Day.key(date, cal) >= habit.start
        let scheduled = valid && habit.scheduled(on: date, calendar: cal)
        let finished = log.finished(habit.goal)
        let tint = store.accent
        let fill = log.leave ? Color.orange.opacity(0.20) : (finished ? tint : tint.opacity(scheduled ? 0.09 : 0))
        let progress = min(1, Double(log.count) / Double(max(1, goal)))
        return Button { select(date) } label: {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 10).fill(fill)
                if log.count > 0 && !log.leave && !finished {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(tint.opacity(0.38))
                        .frame(height: cellHeight * CGFloat(progress))
                }
                Text(String(number))
                    .font(.subheadline.weight(chosen || finished ? .bold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .foregroundStyle(finished ? Palette.card : (scheduled ? Palette.ink : Palette.muted))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if log.photo != nil || log.note != nil {
                    Circle().fill(finished ? Palette.card : tint).frame(width: 4, height: 4).padding(.bottom, 2)
                }
                if log.leave {
                    Image(systemName: "moon.fill").font(.system(size: 8)).foregroundStyle(.orange)
                        .padding(2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(height: cellHeight)
            .overlay {
                if chosen { RoundedRectangle(cornerRadius: 10).stroke(Palette.ink, lineWidth: 2) }
            }
            .contentShape(Rectangle())
            .opacity(valid ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!valid)
        .accessibilityLabel(date.formatted(date: .long, time: .omitted))
        .accessibilityValue(description(log, goal: goal, scheduled: scheduled))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func description(_ log: DayLog, goal: Int, scheduled: Bool) -> String {
        if log.leave { return L("请假") }
        if !scheduled && log.count == 0 { return L("休息日") }
        var parts = [LF("已完成 %d，共 %d", log.count, goal)]
        if log.photo != nil { parts.append(L("有照片")) }
        if log.note != nil { parts.append(L("有备注")) }
        return parts.joined(separator: " · ")
    }
}

private struct DayActions: View {
    let habit: Habit
    let date: Date
    let preview: (PhotoStamp) -> Void
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var item: PhotosPickerItem?
    @State private var picking = false
    @State private var photoTarget: PhotoTarget?
    @State private var failed = false
    @State private var completions = 0
    @State private var writing: ProgressEntry?

    var body: some View {
        let log = habit.log(on: date, calendar: store.calendar)
        let goal = log.target ?? habit.goal
        let scheduled = habit.scheduled(on: date, calendar: store.calendar)
        let available = store.canTrack(habit)
        VStack(spacing: 12) {
            HStack {
                Text(date.formatted(.dateTime.month().day().weekday()))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !available {
                    Label(L("只读"), systemImage: "lock.fill").font(.footnote)
                } else if scheduled || log.leave {
                    Button(log.leave ? L("取消请假") : L("请假")) {
                        store.setLeave(!log.leave, for: habit.id, on: date)
                    }
                    .font(.subheadline.weight(.semibold))
                } else {
                    Text(L("休息日")).font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            if log.leave {
                Label(L("这一天请假，不中断连续记录"), systemImage: "moon.fill")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            } else if scheduled && available {
                countControls(log, goal: goal)
            } else if log.count > 0 {
                Text(verbatim: "\(log.count) / \(goal) \(habit.unit.title)").font(.headline.monospacedDigit())
            }
            if (scheduled && available && !log.leave) || log.photo != nil {
                photoControls(log, scheduled: scheduled && available)
            }
            noteRow(log, available: available)
        }
        .sheet(item: $writing) { NoteEditor(entry: $0) }
        .sensoryFeedback(.success, trigger: completions)
        .disabled(item != nil)
        .photosPicker(isPresented: $picking, selection: $item, matching: .images)
        .task(id: item) {
            guard let picked = item, let target = photoTarget else { return }
            defer { item = nil; photoTarget = nil }
            do {
                let data = try await picked.loadTransferable(type: Data.self)
                let jpeg = await Task.detached(priority: .userInitiated) {
                    data.flatMap(PhotoCodec.jpeg)
                }.value
                guard !Task.isCancelled else { return }
                if let jpeg {
                    if store.setPhoto(jpeg, for: target), target.complete { completions += 1 }
                } else { failed = true }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .alert(L("无法读取照片，请换一张重试。"), isPresented: $failed) {
            Button(L("好"), role: .cancel) {}
        }
    }

    @ViewBuilder
    private func noteRow(_ log: DayLog, available: Bool) -> some View {
        let key = Day.key(date, store.calendar)
        if let note = log.note {
            Text(verbatim: note)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("detail.note")
        }
        if available && key >= habit.start {
            Button { writing = ProgressEntry(habit, key: key) } label: {
                Label(log.note == nil ? L("写备注") : L("修改备注"), systemImage: "text.bubble")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("detail.writeNote")
        }
    }

    private func countControls(_ log: DayLog, goal: Int) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 6) {
                Button {
                    store.setCount(log.count - 1, for: ProgressEntry(habit, key: Day.key(date, store.calendar)))
                } label: {
                    Image(systemName: "minus.circle.fill").font(.system(size: 32))
                        .foregroundStyle(store.accent)
                        .frame(width: 44, height: 44)
                        .opacity(log.count == 0 ? 0.45 : 1)
                }
                .disabled(log.count == 0)
                .accessibilityLabel(L("减少一次"))
                Text("\(log.count) / \(goal) " + habit.unit.title)
                    .font(.headline).monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Button {
                    if store.check(habit.id, on: date), log.count + 1 == goal { completions += 1 }
                } label: {
                    GardenImage(log.count >= goal ? "action_done" : "action_add")
                        .scaledToFit().frame(width: 34, height: 34)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .disabled(log.count >= goal)
                .accessibilityLabel(L("增加一次"))
            }
            if goal > 1 && log.count < goal {
                Button(L("完成")) {
                    if store.complete([habit.id], on: date) { completions += 1 }
                }
                .font(.subheadline.bold()).buttonStyle(.bordered)
            }
        }
    }

    private func photoControls(_ log: DayLog, scheduled: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if let name = log.photo {
                Button { preview(PhotoStamp(key: Day.key(date, store.calendar), name: name)) } label: {
                    Label(L("查看照片"), systemImage: "photo")
                }
            }
            if item != nil { ProgressView() }
            else if !log.leave && scheduled {
                Button {
                    photoTarget = PhotoTarget(id: habit.id, key: Day.key(date, store.calendar),
                                              expectedName: log.photo,
                                              complete: log.photo == nil && !log.finished(habit.goal))
                    picking = true
                } label: {
                    Label(pickerTitle(log), systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .font(.subheadline.weight(.medium))
    }

    private func pickerTitle(_ log: DayLog) -> String {
        if log.photo != nil { return L("更换照片") }
        return log.finished(habit.goal) ? L("添加照片") : L("选照片并完成打卡")
    }
}
