import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showResult = false

    private func restorePurchase() {
        Task {
            await store.purchase(restore: true)
            showResult = store.purchaseMessage != nil
        }
    }

    var body: some View {
        List {
            Section {
                Button { if !store.isPro { store.showPaywall = true } } label: {
                    membership
                }
                .disabled(store.isPro)
                Button(action: restorePurchase) {
                    HStack {
                        Text(L("恢复购买"))
                        if store.purchasing { Spacer(); ProgressView() }
                    }
                }
                .disabled(store.isDemo || store.purchasing)
            }
            .listRowBackground(Palette.card)
            Section(L("外观与日历")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("主题色")).foregroundStyle(Palette.ink)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)]) {
                        ForEach(Palette.colors.indices, id: \.self) { index in
                            Button { store.setTheme(index) } label: {
                                Circle().fill(Palette.colors[index].gradient).frame(width: 34, height: 34)
                                    .overlay {
                                        if store.data.theme == index {
                                            Image(systemName: "checkmark").font(.headline).foregroundStyle(Palette.card)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Palette.names[index])
                            .accessibilityAddTraits(store.data.theme == index ? .isSelected : [])
                        }
                    }
                }
                Picker(L("每周开始于"), selection: Binding(get: { store.data.weekStart }, set: store.setWeekStart)) {
                    ForEach(1...7, id: \.self) { day in
                        Text(store.calendar.weekdaySymbols[day - 1]).tag(day)
                    }
                }
            }
            .listRowBackground(Palette.card)
            Section {
                Toggle(L("习惯提醒"), isOn: Binding(get: { store.data.remindersEnabled }, set: store.setReminders))
                    .foregroundStyle(Palette.ink)
                if store.notificationsDenied && store.data.remindersEnabled {
                    Text(L("通知已关闭，请在系统设置中允许通知。")).font(.footnote).foregroundStyle(Palette.muted)
                }
                ForEach(store.habits.filter { !$0.reminders.isEmpty }) { habit in
                    NavigationLink {
                        DetailView(id: habit.id)
                    } label: {
                        HStack(spacing: 14) {
                            HabitBadge(icon: habit.icon).frame(width: 36, height: 36)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(habit.name).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                                Text(habit.reminders.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }
                                    .joined(separator: "  ·  ")).font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } footer: { Text(L("在习惯的编辑页设置提醒，每个习惯最多 3 个时间。")) }
            .listRowBackground(Palette.card)
            Section {
                NavigationLink { BackupView() } label: {
                    Label(L("备份与恢复"), systemImage: "externaldrive")
                }
            } footer: { Text(L("数据只保存在本机，无需账号。")) }
            .listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden)
        .gardenBackground()
        .navigationTitle(L("设置"))
        .alert(L("恢复购买"), isPresented: $showResult) {
            if store.retryVerification { Button(L("重试"), action: restorePurchase) }
            Button(L("好"), role: .cancel) { showResult = false }
        } message: { Text(store.purchaseMessage ?? "") }
    }

    private var membership: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            PlantArt(kind: .hydrangea, stage: 3, thumbnail: true)
                .frame(width: 76, height: 80)
                .accessibilityHidden(true)
            VStack(alignment: large ? .center : .leading, spacing: 5) {
                Text(store.isPro ? L("已解锁高级版") : L("升级高级版"))
                    .foregroundStyle(Palette.ink).font(.headline)
                Text(L("永久使用，无订阅")).font(.subheadline).foregroundStyle(Palette.muted)
            }
            .multilineTextAlignment(large ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
            if store.isPro {
                GardenImage("action_done").scaledToFit().frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
