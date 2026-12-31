import SwiftUI

struct HabitEditor: View {
    let habit: Habit
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HabitForm(habit: habit, isNew: false) { dismiss() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("取消")) { dismiss() }
                    }
                }
        }
    }
}

private enum EditorSheet: Int, Identifiable {
    case groups, paywall
    var id: Int { rawValue }
}

struct HabitForm: View {
    private let original: Habit
    private let isNew: Bool
    private let onFinish: () -> Void
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: Habit
    @State private var sheet: EditorSheet?
    @State private var confirmingDelete = false
    @State private var issue: String?

    private var unitLocked: Bool {
        !isNew && !(store.habits.first { $0.id == original.id } ?? original).logs.isEmpty
    }

    private func allowsGroup(_ id: UUID?) -> Bool {
        store.data.allowsGroup(id, keeping: isNew ? nil : original.groupID, pro: store.isPro)
    }

    init(habit: Habit, isNew: Bool, onFinish: @escaping () -> Void) {
        original = habit
        self.isNew = isNew
        self.onFinish = onFinish
        _draft = State(initialValue: habit)
    }

    private var cleanName: String {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        guard !cleanName.isEmpty, cleanName.count <= 60, (1...1440).contains(draft.goal) else { return false }
        return Set(draft.reminders).count == draft.reminders.count
    }

    private func save() {
        guard canSave else { return }
        if isNew && !Limits.canAddHabit(count: store.habits.count, pro: store.isPro) {
            sheet = .paywall
            return
        }
        if !allows(draft.plant) || !allowsGroup(draft.groupID) {
            sheet = .paywall
            return
        }
        draft.name = cleanName
        let icon = draft.icon.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.icon = icon.isEmpty ? "🌱" : String(icon.prefix(1))
        draft.reminders.sort()
        if store.save(draft, issue: $issue) { onFinish() }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                identityCard
                frequencyCard
                goalCard
                groupCard
                reminderCard
                plantCard
                if !isNew {
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Label(L("删除习惯"), systemImage: "trash")
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                }
            }
            .frame(maxWidth: 650)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .gardenBackground()
        .navigationTitle(isNew ? L("种下习惯") : L("编辑习惯"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("保存"), action: save)
                    .disabled(!canSave).accessibilityIdentifier("saveHabit")
            }
        }
        .sheet(item: $sheet, onDismiss: validateGroup) { value in
            switch value {
            case .groups:
                GroupManager { id in if allowsGroup(id) { draft.groupID = id } }
                    .environmentObject(store)
            case .paywall:
                PaywallView().environmentObject(store)
            }
        }
        .writeAlert($issue)
        .onChange(of: unitLocked) { _, locked in
            if locked { draft.unit = original.unit }
        }
        .onChange(of: store.groups) { _, _ in validateGroup() }
        .confirmationDialog(L("删除这个习惯和所有记录？"), isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(L("删除习惯"), role: .destructive) {
                if store.delete(draft.id, issue: $issue) { onFinish() }
            }
            Button(L("取消"), role: .cancel) {}
        }
    }

    private var identityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                TextField("🌱", text: $draft.icon)
                    .font(.title).multilineTextAlignment(.center)
                    .frame(width: 56, height: 56)
                    .background(draft.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 17))
                    .onChange(of: draft.icon) { _, value in
                        if value.count > 1 { draft.icon = String(value.suffix(1)) }
                    }
                    .accessibilityLabel(L("表情图标"))
                TextField(L("习惯名称"), text: $draft.name)
                    .font(.title3.weight(.semibold)).submitLabel(.done)
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("habitName")
            }
            if cleanName.count > 60 {
                Text(L("名称最多 60 个字")).font(.footnote).foregroundStyle(.red)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(["🌱", "☀️", "💧", "🏃", "📖", "🍎", "🪴", "☕️", "🧘", "🌙", "✍️", "🎨"], id: \.self) { icon in
                        Button { draft.icon = icon } label: {
                            HabitBadge(icon: icon)
                                .frame(width: 28, height: 28)
                                .frame(width: 44, height: 44)
                                .background(draft.icon == icon ? draft.color.opacity(0.16) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 13))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(icon)
                        .accessibilityAddTraits(draft.icon == icon ? .isSelected : [])
                    }
                }
            }
            Divider()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 4)], spacing: 4) {
                ForEach(Palette.colors.indices, id: \.self) { index in
                    Button {
                        draft.tint = index
                    } label: {
                        Circle().fill(Palette.colors[index].gradient).frame(width: 30, height: 30)
                            .overlay {
                                if draft.tint == index {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Palette.card)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Palette.names[index])
                    .accessibilityAddTraits(draft.tint == index ? .isSelected : [])
                }
            }
        }
        .gardenCard()
    }

    private var scheduleChoice: Binding<Int> {
        Binding(get: {
            switch draft.frequency {
            case .daily: return 0
            case .weekdays: return 1
            case .weekly: return 2
            case .interval: return 3
            }
        }, set: { selection in
            switch selection {
            case 1: draft.frequency = .weekdays([2, 3, 4, 5, 6])
            case 2: draft.frequency = .weekly(3)
            case 3: draft.frequency = .interval(2)
            default: draft.frequency = .daily
            }
        })
    }

    private var frequencyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("频率"), systemImage: "calendar").font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Picker(L("频率"), selection: scheduleChoice) {
                    Text(L("每天")).tag(0)
                    Text(L("指定星期")).tag(1)
                    Text(L("每周几次")).tag(2)
                    Text(L("每隔几天")).tag(3)
                }
                .labelsHidden().pickerStyle(.menu)
            }
            switch draft.frequency {
            case .daily:
                EmptyView()
            case let .weekdays(days):
                weekdayButtons(days)
            case let .weekly(n):
                Stepper(draft.frequency.title, value: Binding(
                    get: { n }, set: { draft.frequency = .weekly($0) }
                ), in: 1...7)
                Text(L("任选几天完成，每周结算连续。"))
                    .font(.footnote).foregroundStyle(Palette.muted)
            case let .interval(n):
                Stepper(draft.frequency.title, value: Binding(
                    get: { n }, set: { draft.frequency = .interval($0) }
                ), in: 1...365)
            }
        }
        .gardenCard()
    }

    private func weekdayButtons(_ days: Set<Int>) -> some View {
        let cal = store.calendar
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 }
        return HStack(spacing: 2) {
            ForEach(order, id: \.self) { index in
                let active = days.contains(index + 1)
                Button {
                    var updated = days
                    if active {
                        if days.count > 1 { updated.remove(index + 1) }
                    } else {
                        updated.insert(index + 1)
                    }
                    draft.frequency = .weekdays(updated)
                } label: {
                    Text(cal.veryShortStandaloneWeekdaySymbols[index])
                        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(active ? Palette.card : Palette.ink)
                        .background(active ? store.accent : Palette.paper, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cal.weekdaySymbols[index])
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private var goalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L("每天的目标"), systemImage: "target").font(.headline).foregroundStyle(Palette.ink)
            Picker(L("目标类型"), selection: $draft.unit) {
                Text(L("次数")).tag(GoalUnit.times)
                Text(L("时长")).tag(GoalUnit.minutes)
            }
            .pickerStyle(.segmented)
            .disabled(unitLocked)
            if unitLocked {
                Text(L("已有记录，不能更改目标类型。")).font(.footnote).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 8) {
                TextField(L("目标值"), value: $draft.goal, format: .number)
                    .keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 100).multilineTextAlignment(.center)
                    .onChange(of: draft.goal) { _, value in
                        if !(1...1440).contains(value) { draft.goal = min(max(1, value), 1440) }
                    }
                Text(draft.unit.title)
                Spacer()
                Stepper(L("目标值"), value: $draft.goal, in: 1...1440).labelsHidden()
            }
        }
        .gardenCard()
    }

    private func validateGroup() {
        if let id = draft.groupID, !store.groups.contains(where: { $0.id == id }) {
            draft.groupID = nil
        }
    }

    private var groupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("分组"), systemImage: "folder").font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Picker(L("分组"), selection: $draft.groupID) {
                    Text(L("未分组")).tag(nil as UUID?)
                    ForEach(store.groups.filter { allowsGroup($0.id) }) { group in
                        Text(group.name).tag(Optional(group.id))
                    }
                }
                .labelsHidden().pickerStyle(.menu)
            }
            Button {
                sheet = .groups
            } label: {
                Label(L("新建或管理分组"), systemImage: "folder.badge.plus")
            }
        }
        .gardenCard()
    }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L("提醒时间"), systemImage: "bell").font(.headline).foregroundStyle(Palette.ink)
            ForEach(Array(draft.reminders.indices), id: \.self) { index in
                HStack {
                    DatePicker(LF("提醒 %d", index + 1), selection: reminder(index), displayedComponents: .hourAndMinute)
                    Button(role: .destructive) {
                        if draft.reminders.indices.contains(index) { draft.reminders.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle").frame(width: 42, height: 44)
                    }
                    .accessibilityLabel(L("移除提醒"))
                }
            }
            if Set(draft.reminders).count < draft.reminders.count {
                Text(L("请选择不同的提醒时间。")).font(.footnote).foregroundStyle(.red)
            }
            if draft.reminders.count < 3 {
                Button {
                    if let next = [8 * 60, 13 * 60, 20 * 60].first(where: { !draft.reminders.contains($0) }) {
                        draft.reminders.append(next)
                    }
                } label: {
                    Label(L("添加提醒"), systemImage: "plus.circle")
                }
            }
        }
        .gardenCard()
    }

    private func reminder(_ index: Int) -> Binding<Date> {
        let cal = store.calendar
        let reference = cal.date(from: DateComponents(year: 2024, month: 1, day: 15)) ?? store.today
        return Binding(get: {
            guard draft.reminders.indices.contains(index) else { return reference }
            return cal.date(byAdding: .minute, value: draft.reminders[index], to: reference) ?? reference
        }, set: { value in
            guard draft.reminders.indices.contains(index) else { return }
            draft.reminders[index] = cal.component(.hour, from: value) * 60 + cal.component(.minute, from: value)
        })
    }

    private func allows(_ plant: PlantKind) -> Bool {
        (!isNew && original.plant == plant) || Limits.canUse(plant, pro: store.isPro)
    }

    private var plantCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                GardenImage("nav_today").scaledToFit().frame(width: 26, height: 26)
                    .accessibilityHidden(true)
                Text(L("选择植物")).font(.headline).foregroundStyle(Palette.ink)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 125 : 79))], spacing: 12) {
                ForEach(PlantKind.allCases, id: \.self) { kind in
                    plantChoice(kind)
                }
            }
        }
        .gardenCard()
    }

    private func plantChoice(_ kind: PlantKind) -> some View {
        let active = kind == draft.plant
        let available = allows(kind)
        return Button {
            if available { draft.plant = kind } else { sheet = .paywall }
        } label: {
            VStack(spacing: 6) {
                PlantArt(kind: kind, stage: 3, pot: store.data.pot(for: draft), thumbnail: true)
                    .frame(height: 76)
                Text(kind.title).font(.caption.bold()).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4).padding(.vertical, 12).frame(maxWidth: .infinity)
            .foregroundStyle(Palette.ink)
            .background(active ? store.accent.opacity(0.12) : Palette.paper, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(active ? store.accent : Color.clear, lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                if !available {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.muted)
                        .frame(width: 24, height: 24).background(Palette.card, in: Circle()).padding(4)
                } else if active {
                    GardenImage("action_done").scaledToFit().frame(width: 23, height: 23).padding(4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(available ? kind.title : LF("%@，高级植物", kind.title))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct GroupManager: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: UUID?
    @State private var name = ""
    @State private var removing: HabitGroup?
    @State private var issue: String?
    @State private var showPaywall = false
    @FocusState private var focused: Bool
    let onSelect: ((UUID) -> Void)?

    init(onSelect: ((UUID) -> Void)? = nil) {
        self.onSelect = onSelect
    }

    private var cleanName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var duplicate: Bool {
        store.groups.contains { $0.id != editing && $0.name.localizedCaseInsensitiveCompare(cleanName) == .orderedSame }
    }

    private var canSave: Bool {
        !cleanName.isEmpty && cleanName.count <= 60 && !duplicate
    }

    private func save() {
        guard canSave else { return }
        if editing == nil && !Limits.canAddGroup(count: store.groups.count, pro: store.isPro) {
            showPaywall = true
            return
        }
        let item = HabitGroup(id: editing ?? UUID(), name: cleanName)
        guard store.saveGroup(item, issue: $issue) else { return }
        if editing == nil, let onSelect {
            onSelect(item.id)
            dismiss()
        }
        reset()
    }

    private func reset() {
        name = ""
        editing = nil
        focused = false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(editing == nil ? L("新建分组") : L("重命名分组")).font(.headline)
                            .foregroundStyle(Palette.ink)
                        TextField(L("例如晨间、睡前"), text: $name)
                            .textFieldStyle(.roundedBorder).focused($focused).submitLabel(.done)
                            .onSubmit(save)
                        if duplicate {
                            Text(L("已有同名分组")).foregroundStyle(.red).font(.footnote)
                        } else if cleanName.count > 60 {
                            Text(L("名称最多 60 个字")).foregroundStyle(.red).font(.footnote)
                        }
                        HStack {
                            if editing != nil {
                                Button(L("取消"), action: reset)
                            }
                            Spacer()
                            Button(editing == nil ? L("新建分组") : L("保存"), action: save)
                                .buttonStyle(.borderedProminent).disabled(!canSave)
                        }
                    }
                    .gardenCard()
                    ForEach(store.groups) { group in
                        row(group)
                    }
                }
                .frame(maxWidth: 630).padding(16)
                .frame(maxWidth: .infinity)
            }
            .gardenBackground()
            .navigationTitle(L("管理分组"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) { dismiss() }
                }
            }
            .writeAlert($issue)
            .sheet(isPresented: $showPaywall) { PaywallView().environmentObject(store) }
            .confirmationDialog(L("删除分组？其中的习惯会保留。"), isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { group in
                Button(L("删除分组"), role: .destructive) {
                    if store.deleteGroup(group.id, issue: $issue), editing == group.id { reset() }
                }
                Button(L("取消"), role: .cancel) {}
            }
        }
        .tint(store.accent)
    }

    private func row(_ group: HabitGroup) -> some View {
        HStack(spacing: 8) {
            if let onSelect, store.data.allowsGroup(group.id, keeping: nil, pro: store.isPro) {
                Button {
                    onSelect(group.id)
                    dismiss()
                } label: {
                    Label(group.name, systemImage: "folder").multilineTextAlignment(.leading)
                }
            } else {
                Label(group.name, systemImage: "folder")
            }
            Spacer()
            Button {
                name = group.name
                editing = group.id
                focused = true
            } label: {
                Image(systemName: "pencil").frame(width: 44, height: 44)
            }
            .accessibilityLabel(LF("重命名%@", group.name))
            Button(role: .destructive) {
                removing = group
            } label: {
                Image(systemName: "trash").frame(width: 44, height: 44)
            }
            .accessibilityLabel(LF("删除%@", group.name))
        }
        .gardenCard()
    }
}
