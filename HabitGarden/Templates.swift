import SwiftUI

enum HabitCategory: CaseIterable, Hashable {
    case health, learning, dailyLife, exercise, mood

    var title: String {
        switch self {
        case .health: return L("健康")
        case .learning: return L("学习")
        case .dailyLife: return L("生活")
        case .exercise: return L("运动")
        case .mood: return L("心情")
        }
    }

    var badge: String {
        switch self {
        case .health: return "🍎"
        case .learning: return "📚"
        case .dailyLife: return "🪴"
        case .exercise: return "👟"
        case .mood: return "☀️"
        }
    }

    var templates: [HabitTemplate] {
        switch self {
        case .health:
            return [
                .init(L("喝水"), "💧", 1, .tulip, 8),
                .init(L("早点睡"), "🌙", 4, .daisy),
                .init(L("吃早餐"), "🍳", 3, .sunflower),
                .init(L("吃水果"), "🍎", 2, .tulip, 2),
                .init(L("吃蔬菜"), "🥬", 0, .daisy, 2),
                .init(L("让眼睛休息"), "👀", 5, .daisy, 4),
                .init(L("用牙线"), "🦷", 7, .tulip),
                .init(L("涂防晒"), "☀️", 3, .sunflower),
                .init(L("少喝含糖饮料"), "🫗", 1, .daisy),
                .init(L("起床晒太阳"), "🌤️", 6, .sunflower, 10, .minutes)
            ]
        case .learning:
            return [
                .init(L("阅读"), "📚", 0, .sunflower, 20, .minutes),
                .init(L("背单词"), "📝", 2, .tulip, 10),
                .init(L("练听力"), "🎧", 4, .daisy, 15, .minutes),
                .init(L("练字"), "🖋️", 1, .tulip, 10, .minutes),
                .init(L("复习笔记"), "📒", 3, .sunflower),
                .init(L("练乐器"), "🎹", 7, .daisy, 30, .minutes, .weekly(4)),
                .init(L("学编程"), "💻", 1, .sunflower, 25, .minutes, .weekly(3)),
                .init(L("画速写"), "✏️", 6, .tulip),
                .init(L("练口语"), "💬", 5, .daisy, 10, .minutes),
                .init(L("看一节课"), "🎓", 0, .sunflower, 1, .times, .interval(2))
            ]
        case .dailyLife:
            return [
                .init(L("整理床铺"), "🛏️", 1, .daisy),
                .init(L("给植物浇水"), "🪴", 0, .sunflower, 1, .times, .interval(3)),
                .init(L("自己做饭"), "🍲", 2, .tulip, 1, .times, .weekly(3)),
                .init(L("随手记账"), "🧾", 3, .daisy),
                .init(L("整理桌面"), "🧹", 5, .sunflower),
                .init(L("遛狗"), "🐕", 6, .tulip, 2),
                .init(L("给家人打电话"), "☎️", 7, .tulip, 1, .times, .weekly(2)),
                .init(L("列明日计划"), "🗓️", 0, .daisy),
                .init(L("陪孩子玩"), "🧸", 4, .sunflower, 20, .minutes),
                .init(L("周末大扫除"), "🧽", 1, .daisy, 1, .times, .weekdays([7]))
            ]
        case .exercise:
            return [
                .init(L("散步"), "🚶", 0, .daisy, 20, .minutes),
                .init(L("跑步"), "🏃", 6, .sunflower, 30, .minutes, .weekly(3)),
                .init(L("拉伸"), "🙆", 4, .tulip, 5, .minutes),
                .init(L("骑车"), "🚲", 1, .daisy, 20, .minutes, .weekly(3)),
                .init(L("瑜伽"), "🧘", 5, .tulip, 15, .minutes),
                .init(L("游泳"), "🏊", 1, .sunflower, 30, .minutes, .weekly(2)),
                .init(L("深蹲"), "🏋️", 2, .tulip, 15),
                .init(L("跳绳"), "👟", 3, .sunflower, 5, .minutes),
                .init(L("打球"), "🏀", 6, .daisy, 30, .minutes, .weekly(2)),
                .init(L("爬楼梯"), "🪜", 7, .sunflower, 3)
            ]
        case .mood:
            return [
                .init(L("冥想"), "🪷", 4, .tulip, 5, .minutes),
                .init(L("写日记"), "📔", 0, .sunflower),
                .init(L("写下三件好事"), "🌟", 3, .daisy, 3),
                .init(L("深呼吸"), "🍃", 0, .tulip, 3),
                .init(L("听喜欢的歌"), "🎵", 5, .sunflower),
                .init(L("拍一张照片"), "📷", 7, .daisy),
                .init(L("夸夸自己"), "🌷", 2, .tulip),
                .init(L("放下手机"), "📵", 1, .daisy, 30, .minutes),
                .init(L("享受独处"), "☕️", 6, .sunflower, 15, .minutes),
                .init(L("和朋友聊天"), "🫶", 2, .tulip, 1, .times, .weekly(2))
            ]
        }
    }
}

struct HabitTemplate: Identifiable {
    let id: String
    let habit: Habit

    init(_ name: String, _ icon: String, _ tint: Int, _ plant: PlantKind,
         _ goal: Int = 1, _ unit: GoalUnit = .times, _ frequency: Frequency = .daily) {
        id = name
        var item = Habit()
        item.name = name
        item.icon = icon
        item.tint = tint
        item.plant = plant
        item.goal = goal
        item.unit = unit
        item.frequency = frequency
        habit = item
    }
}

struct TemplatesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var category: HabitCategory = .health

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 138), spacing: 12)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    custom
                    ViewThatFits(in: .horizontal) {
                        categories.fixedSize(horizontal: true, vertical: false)
                        ScrollView(.horizontal, showsIndicators: false) { categories }
                    }
                    .frame(maxWidth: .infinity)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(category.templates) { template in
                            let habit = template.habit
                            NavigationLink {
                                HabitForm(habit: habit, isNew: true) { dismiss() }
                            } label: {
                                tile(habit)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 770)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .gardenBackground()
            .navigationTitle(L("添加习惯"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }
                }
            }
        }
        .tint(store.accent)
    }

    private var custom: some View {
        NavigationLink {
            HabitForm(habit: Habit(), isNew: true) { dismiss() }
        } label: {
            HStack(spacing: 14) {
                PlantArt(kind: .sunflower, stage: 3, thumbnail: true)
                    .frame(width: 64, height: 68).accessibilityHidden(true)
                Text(L("自定义习惯")).font(.title3.bold())
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                GardenImage("action_add").scaledToFit()
                    .frame(width: 46, height: 46).accessibilityHidden(true)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .gardenSurface()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("customHabit")
    }

    private var categories: some View {
        HStack(spacing: 4) {
            ForEach(HabitCategory.allCases, id: \.self) { item in
                let active = category == item
                Button {
                    category = item
                } label: {
                    VStack(spacing: 6) {
                        HabitBadge(icon: item.badge)
                            .frame(width: 30, height: 30)
                            .accessibilityHidden(true)
                        Text(item.title).font(.caption.bold()).lineLimit(1)
                    }
                    .foregroundStyle(active ? store.accent : Palette.ink)
                    .padding(.horizontal, 6).padding(.vertical, 8)
                    .frame(minWidth: 50)
                    .background(active ? store.accent.opacity(0.11) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        if active { RoundedRectangle(cornerRadius: 12).strokeBorder(store.accent, lineWidth: 1.5) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(5)
        .gardenSurface(radius: 16)
    }

    private func tile(_ item: Habit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                HabitBadge(icon: item.icon).frame(width: 37, height: 37)
                    .accessibilityHidden(true)
                Spacer()
                Image(systemName: "plus").font(.subheadline.bold()).foregroundStyle(item.color)
                    .frame(width: 28, height: 28)
                    .background(item.color.opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
            }
            Text(item.name).font(.headline).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.goal == 1 && item.unit == .times
                 ? item.frequency.title : "\(item.frequency.title) · \(item.goal) \(item.unit.title)")
                .font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .gardenCard()
        .accessibilityElement(children: .combine)
    }
}
