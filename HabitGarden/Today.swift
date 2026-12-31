import SwiftUI

private enum TodaySheet: Identifiable {
    case templates, groups, date, leave, edit(Habit), progress(ProgressEntry), note(ProgressEntry), paywall

    var id: String {
        switch self {
        case .templates: return "templates"
        case .groups: return "groups"
        case .date: return "date"
        case .leave: return "leave"
        case .edit(let habit): return "edit-" + habit.id.uuidString
        case .progress(let entry): return "progress-" + entry.id.uuidString + entry.key
        case .note(let entry): return "note-" + entry.id.uuidString + entry.key
        case .paywall: return "paywall"
        }
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleScale: CGFloat = 1
    @State private var selected: Date?
    @State private var sheet: TodaySheet?
    @State private var groupFeedback = 0
    @State private var groupUndo: GroupCheckIn?
    @State private var feedback: [UUID: CheckInMotion] = [:]

    private var calendar: Calendar { store.calendar }
    private var date: Date { calendar.startOfDay(for: min(selected ?? store.today, store.today)) }
    private var isToday: Bool { calendar.isDate(date, inSameDayAs: store.today) }
    private var due: [Habit] { store.habits.filter { $0.due(on: date, calendar: calendar) } }
    private var dateTitle: String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style.month(.abbreviated).day())
    }

    private func addHabit() {
        sheet = Limits.canAddHabit(count: store.habits.count, pro: store.isPro) ? .templates : .paywall
    }

    private func select(_ day: Date) {
        let normalized = calendar.startOfDay(for: day)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            selected = normalized >= calendar.startOfDay(for: store.today) ? nil : normalized
        }
    }

    var body: some View {
        let scheduled = due
        let trackable = scheduled.filter { store.canTrack($0) }
        GeometryReader { proxy in
            let width = min(560, proxy.size.width * (typeSize.isAccessibilitySize ? 0.92 : 0.84))
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 5) {
                        header(trackable, width: width)
                        DayGarden(habits: trackable, date: date, isToday: isToday)
                    }
                    .padding(.bottom, 4)
                    if store.habits.isEmpty {
                        firstHabit
                    } else {
                        if scheduled.isEmpty {
                            restDay
                        } else {
                            groups(scheduled)
                        }
                        HStack(spacing: 14) {
                            if !trackable.isEmpty { leaveButton(trackable) }
                            Button(action: addHabit) {
                                Label(L("添加习惯"), systemImage: "plus")
                                    .font(.subheadline.bold()).frame(minHeight: 44)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: width)
                .padding(.top, 10).padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
        }
        .gardenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $sheet) { item in
            sheetContent(item).environmentObject(store)
        }
        .sensoryFeedback(.success, trigger: groupFeedback)
        .onChange(of: date) { feedback.removeAll(); groupUndo = nil }
        .onChange(of: Day.key(store.today, calendar)) { groupUndo = nil }
        .onChange(of: store.data.revision) {
            if groupUndo?.revision != store.data.revision { groupUndo = nil }
        }
        .onChange(of: store.isPro) {
            if let receipt = groupUndo, !receipt.available(in: store.data, on: date, now: store.today, pro: store.isPro) {
                groupUndo = nil
            }
        }
        .onChange(of: reduceMotion) { feedback.removeAll() }
        .onDisappear { feedback.removeAll(); groupUndo = nil }
    }

    private func header(_ habits: [Habit], width: CGFloat) -> some View {
        let size = min(55, min(width / 8, 47) * titleScale)
        return VStack(spacing: 0) {
            Text(L("打卡小花园"))
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.62)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)

            if isToday && !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        groupButton.frame(width: 88, alignment: .leading)
                        Spacer(minLength: 0)
                        dateButton.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        headerActions(habits).frame(width: 88, alignment: .trailing)
                    }
                    stackedControls(habits)
                }
            } else {
                stackedControls(habits)
            }
        }
        .buttonStyle(.plain)
    }

    private func stackedControls(_ habits: [Habit]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !isToday {
                    Button(L("今天")) { select(store.today) }
                        .font(.subheadline.bold())
                        .lineLimit(1).minimumScaleFactor(0.68)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(L("回到今天"))
                }
                dateButton
            }
            HStack(spacing: 8) {
                groupButton
                Spacer(minLength: 0)
                headerActions(habits)
            }
        }
    }

    private var dateButton: some View {
        Button { sheet = .date } label: {
            HStack(spacing: 5) {
                if !isToday { Text(L("补记")) }
                Text(dateTitle)
            }
            .font(.title3.bold())
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 17)
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.muted).accessibilityHidden(true)
            }
            .foregroundStyle(Palette.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityHint(L("选择补记日期"))
        .simultaneousGesture(DragGesture(minimumDistance: 26).onEnded { value in
            let move = value.translation
            guard abs(move.width) > max(abs(move.height), 28) else { return }
            if let other = calendar.date(byAdding: .day, value: move.width < 0 ? 7 : -7, to: date) {
                select(other)
            }
        })
    }

    private var groupButton: some View {
        Button { sheet = .groups } label: {
            HStack(spacing: 5) {
                GardenImage("badge_diary").scaledToFit().frame(width: 22, height: 22)
                Text(L("分组")).font(.subheadline.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Palette.muted)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(L("管理分组"))
    }

    private func headerActions(_ habits: [Habit]) -> some View {
        HStack(spacing: 0) {
            if !habits.isEmpty {
                Button { sheet = .leave } label: {
                    GardenImage("badge_moon").scaledToFit()
                        .frame(width: 23, height: 23)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(leaveTitle(habits))
            }
            Button(action: addHabit) {
                GardenImage("action_add").scaledToFit()
                    .frame(width: 28, height: 28)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L("添加习惯"))
            .accessibilityIdentifier("addHabit")
        }
    }

    private func leaveTitle(_ habits: [Habit]) -> String {
        let away = habits.filter { $0.log(on: date, calendar: calendar).leave }.count
        return away == 0 ? L("请假不断签") : LF("请假 %d 项 · 不断签", away)
    }

    private func leaveButton(_ habits: [Habit]) -> some View {
        Button { sheet = .leave } label: {
            Label(leaveTitle(habits), systemImage: "moon.zzz")
                .font(.subheadline.bold()).frame(minHeight: 44)
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: TodaySheet) -> some View {
        switch item {
        case .templates: TemplatesView()
        case .groups: GroupManager()
        case .leave: LeaveView(date: date)
        case .edit(let habit): HabitEditor(habit: habit)
        case .progress(let entry): CheckInEditor(entry: entry)
        case .note(let entry): NoteEditor(entry: entry)
        case .paywall: PaywallView()
        case .date:
            NavigationStack {
                ScrollView {
                    VStack(spacing: 12) {
                        WeekStrip(selected: date, select: select)
                        DatePicker(L("选择补记日期"), selection: Binding(get: { date }, set: select),
                                   in: ...store.today, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .environment(\.calendar, calendar)
                        if !isToday {
                            Button(L("回到今天")) { select(store.today) }
                                .frame(minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .gardenBackground()
                .navigationTitle(L("选择日期"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("完成")) { sheet = nil }
                    }
                }
            }
            .presentationDetents([.large])
        }
    }

    @ViewBuilder
    private func groups(_ habits: [Habit]) -> some View {
        let grouped = Dictionary(grouping: habits, by: \.groupID)
        ForEach(store.groups) { group in
            if let items = grouped[group.id] {
                section(items, title: group.name)
            }
        }
        if let items = grouped[nil] {
            section(items, title: store.groups.isEmpty ? nil : L("未分组"))
        }
    }

    private func section(_ items: [Habit], title: String?) -> some View {
        let available = items.filter { store.canTrack($0) }
        let remaining = available.filter { $0.pending(on: date, calendar: calendar) }
        let excused = available.allSatisfy { $0.log(on: date, calendar: calendar).leave }
        let action = excused ? L("已请假") : (remaining.isEmpty ? L("已完成") : L("全部完成"))
        return LazyVStack(spacing: 11) {
            if let title {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundStyle(store.accent)
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 2)
                    if !available.isEmpty { batchButton(action, excused: excused, remaining: remaining) }
                }
                .padding(.horizontal, 4)
                undoControl(for: items.first?.groupID)
            }
            ForEach(items) { habit in
                CheckInRow(habit: habit, date: date, sheet: $sheet,
                           feedback: feedback[habit.id], didSave: didSave)
            }
            if title == nil && available.count > 1 {
                batchButton(action, excused: excused, remaining: remaining)
                undoControl(for: nil)
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private func didSave(_ before: Habit, _ after: Habit) {
        guard !reduceMotion else { return }
        feedback[after.id] = CheckInMotion(before: before, after: after, day: date,
                                          calendar: calendar, start: Date(), previous: feedback[after.id])
    }

    private func batchButton(_ action: String, excused: Bool, remaining: [Habit]) -> some View {
        Button {
            guard let first = remaining.first,
                  let receipt = store.completeGroup(remaining.map(\.id), in: first.groupID, on: date, didSave: didSave) else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { groupUndo = receipt }
            groupFeedback += 1
        } label: {
            Label(action, systemImage: excused ? "moon.fill" : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(store.accent.opacity(0.11), in: Capsule())
                .frame(minHeight: 44)
        }
        .disabled(remaining.isEmpty)
        .accessibilityIdentifier("completeGroup")
    }

    @ViewBuilder
    private func undoControl(for groupID: UUID?) -> some View {
        if let receipt = groupUndo, receipt.groupID == groupID,
           receipt.available(in: store.data, on: date, now: store.today, pro: store.isPro) {
            Button {
                if store.undoGroup(receipt, on: date, didSave: didSave) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { groupUndo = nil }
                    groupFeedback += 1
                }
            } label: {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(LF("本次打卡 %d 项", receipt.entries.count)).font(.subheadline)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 2) }
                    Label(L("撤销本次"), systemImage: "arrow.uturn.backward").font(.subheadline.bold())
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(store.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("恢复刚才这组习惯原来的进度"))
            .accessibilityIdentifier("undoGroup")
            .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
        }
    }

    private var firstHabit: some View {
        VStack(spacing: 14) {
            Text(L("种下第一个习惯")).font(.title2.bold()).foregroundStyle(Palette.ink)
            Text(L("每次打卡，植物都会长大一点。"))
                .foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            Button(action: addHabit) {
                Label(L("添加习惯"), systemImage: "plus")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }

    private var restDay: some View {
        VStack(spacing: 12) {
            Label(L("这天没有安排"), systemImage: "cup.and.saucer.fill")
                .font(.headline).foregroundStyle(Palette.ink)
            if !isToday {
                Button(L("回到今天")) { select(store.today) }
            }
        }
        .frame(maxWidth: .infinity).gardenCard()
    }
}

private struct WeekStrip: View {
    let selected: Date
    let select: (Date) -> Void
    @EnvironmentObject private var store: GardenStore

    private var calendar: Calendar { store.calendar }

    private var dates: [Date] {
        let start = Day.week(selected, calendar)
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { calendar.startOfDay(for: $0) }
        }
    }

    private func step(_ days: Int) {
        if let next = calendar.date(byAdding: .day, value: days, to: selected) {
            select(min(next, store.today))
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(dates, id: \.self) { day in
                dayButton(day)
            }
        }
        .padding(.top, 6)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 26).onEnded { gesture in
            let move = gesture.translation
            guard abs(move.width) > max(abs(move.height), 28) else { return }
            step(move.width < 0 ? 7 : -7)
        })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(L("上一周"))) { step(-7) }
        .accessibilityAction(named: Text(L("下一周"))) { step(7) }
    }

    private func dayButton(_ day: Date) -> some View {
        let active = calendar.isDate(day, inSameDayAs: selected)
        let future = day > store.today
        let checked = !future && store.habits.contains { $0.log(on: day, calendar: calendar).finished($0.goal) }
        let symbol = calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: day) - 1]
        return Button {
            select(day)
        } label: {
            VStack(spacing: 4) {
                Text(symbol).font(.caption.weight(.medium))
                Text(String(calendar.component(.day, from: day))).font(.headline.monospacedDigit())
                Circle().fill(checked ? (active ? Palette.card : store.accent) : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .lineLimit(1).minimumScaleFactor(0.55)
            .padding(.vertical, 7).frame(maxWidth: .infinity)
            .foregroundStyle(active ? Palette.card : Palette.ink)
            .background(active ? store.accent : Color.clear, in: RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain).disabled(future).opacity(future ? 0.32 : 1)
        .accessibilityLabel(day.formatted(.dateTime.year().month().day().weekday()))
        .accessibilityValue(checked ? L("有打卡记录") : "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct DayGarden: View {
    let habits: [Habit]
    let date: Date
    let isToday: Bool
    @EnvironmentObject private var store: GardenStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .headline) var labelSize: CGFloat = 19

    var body: some View {
        let active = habits.filter {
            $0.log(on: date, calendar: store.calendar).finished($0.goal) ||
                $0.pending(on: date, calendar: store.calendar)
        }
        Color.clear
            .aspectRatio(3.0 / 2, contentMode: .fit)
            .overlay {
                GardenImage("hero_garden").scaledToFill()
                    .overlay(Color.black.opacity(scheme == .dark ? 0.14 : 0))
            }
            .overlay(alignment: .bottomTrailing) {
                if !active.isEmpty { plaque(active) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .padding(8)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Palette.edge.opacity(0.72), lineWidth: 1)
            }
            .shadow(color: .brown.opacity(0.23), radius: 5, x: 6, y: 9)
            .shadow(color: .black.opacity(0.09), radius: 1.5, x: 1, y: 2)
    }

    private func plaque(_ active: [Habit]) -> some View {
        let count = active.filter { $0.log(on: date, calendar: store.calendar).finished($0.goal) }.count
        let size = min(27, labelSize)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(isToday ? L("今日") : L("补记"))
                .font(.system(size: size, weight: .bold))
                .padding(.trailing, 5)
            Text(verbatim: "\(count)")
                .font(.system(size: size * 1.57, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(verbatim: "/\(active.count)")
                .font(.system(size: size * 1.19, weight: .bold, design: .rounded))
        }
        .lineLimit(1).minimumScaleFactor(0.55)
        .foregroundStyle(Palette.leaf)
        .padding(.leading, 16).padding(.trailing, 6).padding(.top, 5).padding(.bottom, 2)
        .background(Palette.card, in: UnevenRoundedRectangle(topLeadingRadius: 23, style: .continuous))
        .animation(reduceMotion ? nil : .snappy, value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LF("已完成 %d，共 %d", count, active.count))
    }
}

private struct CheckInRow: View {
    let habit: Habit
    let date: Date
    @Binding var sheet: TodaySheet?
    let feedback: CheckInMotion?
    let didSave: GardenStore.SavedChange
    @EnvironmentObject private var store: GardenStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var taps = 0
    private var available: Bool { store.canTrack(habit) }
    private var entry: ProgressEntry { ProgressEntry(habit, key: Day.key(date, store.calendar)) }

    private var log: DayLog { habit.log(on: date, calendar: store.calendar) }
    private var goal: Int { log.target ?? habit.goal }
    private var done: Bool { log.finished(habit.goal) }
    private var weekly: Habit.WeekProgress? {
        guard case .weekly = habit.frequency(on: date, calendar: store.calendar) else { return nil }
        return habit.weekProgress(on: date, calendar: store.calendar)
    }

    private var adjustable: Bool {
        available && !log.leave && (goal > 1 || log.count > goal || habit.unit == .minutes)
    }

    private var quantity: String {
        if habit.unit == .minutes {
            return log.count == goal ? LF("%d分钟", goal) : LF("%d/%d分钟", log.count, goal)
        }
        return LF("%d/%d次", log.count, goal)
    }

    private var motion: CheckInMotion? {
        guard !reduceMotion, !log.leave, let feedback, feedback.day == date,
              feedback.to == RingPose.saved(habit, on: date, calendar: store.calendar) else { return nil }
        return feedback
    }

    private var schedule: String {
        if log.leave { return L("已请假") }
        if let weekly { return LF("本周 %d/%d 次", weekly.completed, weekly.required) }
        let frequency = habit.frequency(on: date, calendar: store.calendar)
        if case .weekdays = frequency { return L("指定星期") }
        return frequency.title
    }

    private var secondary: String? {
        if log.leave { return schedule }
        switch habit.frequency(on: date, calendar: store.calendar) {
        case .daily: return nil
        case .weekly where goal == 1 && habit.unit == .times: return nil
        default: return schedule
        }
    }

    private var checkTitle: String {
        if log.leave { return L("取消请假") }
        if done { return L("撤销打卡") }
        if habit.unit == .minutes { return L("达到目标") }
        return L("打卡")
    }

    private func check() {
        let saved: Bool
        if log.leave {
            saved = store.setLeave(false, for: habit.id, on: date)
        } else if done {
            saved = store.undo(habit.id, on: date, didSave: didSave)
        } else if habit.unit == .minutes {
            saved = store.complete([habit.id], on: date, didSave: didSave)
        } else {
            saved = store.check(habit.id, on: date, didSave: didSave)
        }
        if saved { taps += 1 }
    }

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                           : AnyLayout(HStackLayout(spacing: 10))
        layout {
            HStack(spacing: 12) {
                NavigationLink {
                    DetailView(id: habit.id, date: date)
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        PlantArt(kind: habit.plant, stage: habit.stage, pot: store.data.pot(for: habit),
                                 thumbnail: true, feedback: motion?.plant)
                            .frame(width: 58, height: 58)
                            .scaleEffect(1.08, anchor: .bottom)
                            .offset(x: -4)
                        HabitBadge(icon: habit.icon)
                            .frame(width: 21, height: 21)
                            .offset(x: 2, y: 1)
                    }
                    .frame(width: 60, height: 58)
                    .contentShape(Rectangle())
                }
                .accessibilityHidden(true)
                rowText
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if available {
                if log.leave || done || habit.pending(on: date, calendar: store.calendar) { ring }
            } else {
                Button { sheet = .paywall } label: {
                    Label(L("只读"), systemImage: "lock.fill")
                        .font(.caption.bold()).foregroundStyle(store.accent)
                        .frame(minHeight: 44)
                }
                .accessibilityHint(L("升级高级版"))
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 8)
        .gardenSurface(radius: 17)
        .contextMenu {
            if available && !log.leave {
                Button { sheet = .progress(entry) } label: {
                    Label(L("调整进度"), systemImage: "slider.horizontal.3")
                }
            }
            if available && !done {
                Button { store.setLeave(!log.leave, for: habit.id, on: date) } label: {
                    Label(log.leave ? L("取消请假") : L("请假"), systemImage: "moon.fill")
                }
            }
            if available {
                Button { sheet = .note(entry) } label: {
                    Label(log.note == nil ? L("写备注") : L("修改备注"), systemImage: "text.bubble")
                }
            }
            Button { sheet = .edit(habit) } label: {
                Label(L("编辑习惯"), systemImage: "pencil")
            }
        }
    }

    private var rowText: some View {
        VStack(alignment: .leading, spacing: 2) {
            if adjustable {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        detailLink
                        amountButton
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 0) {
                        detailLink
                        amountButton
                    }
                }
            } else {
                detailLink
            }
            if let secondary {
                Text(secondary).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
            }
        }
        .font(.system(.title3, design: .default, weight: .bold))
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.leading)
    }

    private var detailLink: some View {
        NavigationLink {
            DetailView(id: habit.id, date: date)
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: habit.name)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .minimumScaleFactor(0.82)
                if !adjustable && !log.leave, let weekly, goal == 1, habit.unit == .times {
                    Text(LF("%d/%d次", weekly.completed, weekly.required))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                if log.photo != nil {
                    Image(systemName: "photo.fill").font(.caption)
                        .foregroundStyle(Palette.muted).accessibilityLabel(L("有照片"))
                }
                if log.note != nil {
                    Image(systemName: "text.bubble.fill").font(.caption)
                        .foregroundStyle(Palette.muted).accessibilityLabel(L("有备注"))
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityHint(L("查看习惯详情"))
        .accessibilityValue(habit.plant.title + ", " + schedule)
    }

    private var amountButton: some View {
        Button { sheet = .progress(entry) } label: {
            Text(quantity).lineLimit(1).minimumScaleFactor(0.72)
                .monospacedDigit().frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityHint(habit.unit == .minutes ? L("记录时长") : L("调整进度"))
    }

    private var ring: some View {
        Button(action: check) {
            ZStack {
                if log.leave {
                    Circle().fill(Palette.muted.opacity(0.12))
                    HabitBadge(icon: "🌙").frame(width: 26, height: 26)
                } else if let motion, Date().timeIntervalSince(motion.start) < motion.duration {
                    MotionFrames(start: motion.start, duration: motion.duration) { elapsed in
                        ringFace(motion.pose(at: elapsed))
                    }
                } else {
                    ringFace(.saved(habit, on: date, calendar: store.calendar))
                }
            }
            .frame(width: 52, height: 52)
            .contentShape(Circle())
            .transaction { $0.animation = nil }
        }
        .accessibilityLabel(Text(verbatim: "\(habit.name) · \(checkTitle)"))
        .accessibilityValue(log.leave || (weekly != nil && goal == 1 && habit.unit == .times) ? schedule : quantity)
        .sensoryFeedback(.selection, trigger: taps)
    }

    private func ringFace(_ pose: RingPose) -> some View {
        ZStack {
            if pose.fill < 1 {
                Circle().strokeBorder(Palette.track, lineWidth: 5.5)
                Circle().inset(by: 2.75).trim(from: 0, to: CGFloat(pose.progress))
                    .stroke(LinearGradient(colors: [Palette.leaf.opacity(0.72), Palette.leaf],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                centerMark
            }
            if pose.finish == 1 {
                GardenImage("action_done").scaledToFit()
                    .shadow(color: Palette.leaf.opacity(0.43), radius: 4, x: 2, y: 3)
            } else if pose.fill > 0 {
                GardenImage("action_done").scaledToFit()
                    .overlay { drawnCheck(pose) }
                    .mask { Circle().scaleEffect(CGFloat(pose.fill)) }
                    .shadow(color: Palette.leaf.opacity(0.43), radius: 4, x: 2, y: 3)
            }
        }
        .frame(width: 52, height: 52)
    }

    private func drawnCheck(_ pose: RingPose) -> some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [
                Color(red: 0.82, green: 0.88, blue: 0.57),
                Color(red: 0.63, green: 0.74, blue: 0.42)
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 35, height: 35)
            if pose.stroke > 0 {
                Path { path in
                    path.move(to: CGPoint(x: 17, y: 26.5))
                    path.addLine(to: CGPoint(x: 23, y: 33))
                    path.addLine(to: CGPoint(x: 35.5, y: 19))
                }
                .trim(from: 0, to: CGFloat(pose.stroke))
                .stroke(Color(red: 0.1, green: 0.22, blue: 0.1),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                .frame(width: 52, height: 52)
            }
        }
        .opacity(1 - pose.finish)
    }

    @ViewBuilder private var centerMark: some View {
        switch habit.icon {
        case "💧", "🏃":
            GardenImage(habit.icon == "💧" ? "action_drop" : "action_run")
                .scaledToFit().frame(width: 24, height: 24)
                .frame(width: 41, height: 41).background(Color(white: 0.99), in: Circle())
        default:
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.leaf)
        }
    }
}

private struct CheckInEditor: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @State private var entry: ProgressEntry
    @State private var amount: Int?
    @State private var issue: String?

    init(entry: ProgressEntry) {
        _entry = State(initialValue: entry)
    }

    private var habit: Habit? { store.habits.first { $0.id == entry.id } }

    private func save(_ value: Int) {
        if value == entry.count || store.setCount(value, for: entry, issue: $issue) {
            dismiss()
        }
    }

    var body: some View {
        let count = amount ?? entry.count
        let goal = entry.goal
        let upper = max(entry.count, goal)
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Text(habit?.name ?? L("调整进度")).font(.title3.bold()).multilineTextAlignment(.center)
                    if let habit, ProgressEntry(habit, key: entry.key) != entry {
                        Button(L("重新加载")) {
                            entry = ProgressEntry(habit, key: entry.key)
                            amount = nil
                        }
                        .disabled(habit.logs[entry.key]?.leave == true)
                    }
                    Stepper(value: Binding(get: { count }, set: { amount = $0 }), in: 0...upper) {
                        Text(verbatim: "\(count)/\(goal) \(entry.unit.title)")
                            .font(.title2.bold().monospacedDigit())
                    }
                    Slider(value: Binding(get: { Double(min(count, goal)) }, set: { amount = Int($0.rounded()) }),
                           in: 0...Double(goal), step: 1)
                        .accessibilityLabel(L("调整进度"))
                    Button {
                        save(max(entry.count, goal))
                    } label: {
                        Label(L("达到目标"), systemImage: "checkmark.circle.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    Button(L("清零"), role: .destructive) { save(0) }
                }
                .padding(22)
            }
            .gardenBackground()
            .navigationTitle(L("调整进度"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("保存")) { save(count) }
                }
            }
        }
        .writeAlert($issue)
        .tint(habit?.color ?? store.accent)
        .presentationDetents([.medium, .large])
    }
}

private struct LeaveView: View {
    let date: Date
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: GardenStore

    @State private var issue: String?
    @State private var showPaywall = false

    private var candidates: [Habit] {
        store.habits.filter { habit in
            habit.log(on: date, calendar: store.calendar).leave ||
                habit.pending(on: date, calendar: store.calendar)
        }
    }

    var body: some View {
        let due = candidates
        let items = due.filter { store.canTrack($0) }
        let locked = due.filter { !store.canTrack($0) }
        let allAway = items.allSatisfy { $0.log(on: date, calendar: store.calendar).leave }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(date.formatted(.dateTime.year().month().day().weekday()))
                        .font(.title2.bold())
                    Text(L("请假不打断连续，也不算完成。已完成的习惯保持原样。"))
                        .font(.subheadline).foregroundStyle(Palette.muted)
                    if due.isEmpty {
                        Label(L("这天的习惯都已完成"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(store.accent)
                    } else if !items.isEmpty {
                        Button(allAway ? L("全部取消请假") : L("全部请假")) {
                            store.setLeave(!allAway, for: items.map(\.id), on: date, issue: $issue)
                        }
                        .buttonStyle(.bordered)
                        ForEach(items) { habit in
                            Toggle(isOn: Binding(get: {
                                habit.log(on: date, calendar: store.calendar).leave
                            }, set: { value in
                                store.setLeave(value, for: habit.id, on: date, issue: $issue)
                            })) {
                                HStack {
                                    HabitBadge(icon: habit.icon).frame(width: 28, height: 28)
                                    Text(verbatim: habit.name)
                                }
                            }
                            .gardenCard()
                        }
                    }
                    ForEach(locked) { habit in
                        Button { showPaywall = true } label: {
                            HStack {
                                HabitBadge(icon: habit.icon).frame(width: 28, height: 28)
                                Text(verbatim: habit.name)
                                Spacer()
                                Label(L("只读"), systemImage: "lock.fill").font(.subheadline)
                            }
                            .gardenCard()
                        }
                        .accessibilityHint(L("升级高级版"))
                    }
                }
                .frame(maxWidth: 660, alignment: .leading).padding(16).frame(maxWidth: .infinity)
            }
            .gardenBackground()
            .navigationTitle(L("请假不断签"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) { dismiss() }
                }
            }
        }
        .tint(store.accent)
        .writeAlert($issue)
        .sheet(isPresented: $showPaywall) { PaywallView().environmentObject(store) }
    }
}

