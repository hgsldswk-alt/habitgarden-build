import SwiftUI

struct FlowerBalance: View {
    @EnvironmentObject private var store: GardenStore

    var body: some View {
        HStack(spacing: 5) {
            GardenImage("flower_token").scaledToFit().frame(width: 29, height: 29)
            Text(LF("小花 %d", store.data.ledger.balance))
                .font(.headline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.67)
                .foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 11).padding(.vertical, 5)
        .gardenSurface(radius: 32)
        .layoutPriority(1)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("flowers.balance")
    }
}

private struct GardenAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var outlined = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title2, design: .rounded, weight: .heavy))
            .lineLimit(2).minimumScaleFactor(0.72)
            .foregroundStyle(outlined ? Palette.leaf : Color.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background {
                if outlined {
                    Capsule().strokeBorder(Palette.leaf, lineWidth: 1.6)
                } else {
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 0.61, green: 0.69, blue: 0.32),
                                                       Color(red: 0.39, green: 0.51, blue: 0.12),
                                                       Color(red: 0.27, green: 0.36, blue: 0.06)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay { Capsule().strokeBorder(.white.opacity(0.27), lineWidth: 2) }
                        .shadow(color: .brown.opacity(0.28), radius: 3, y: 3)
                }
            }
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.55)
    }
}

struct PotPicker: View {
    let id: UUID
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection: PotKind?
    @State private var issue: String?

    var body: some View {
        GeometryReader { proxy in
            if let habit = store.habits.first(where: { $0.id == id }) {
                let pot = selection ?? store.data.pot(for: habit)
                let width = max(1, min(490, proxy.size.width - 22))
                let side = max(50, min(width * 0.19, (proxy.size.height - 364) / 4))
                VStack(spacing: 8) {
                    header
                    ScrollView {
                        VStack(spacing: 12) {
                            preview(habit, pot: pot, height: min(width * 0.49, side * 2.45))
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8),
                                                     count: 3), spacing: 8) {
                                ForEach(PotKind.allCases, id: \.self) { item in
                                    choice(item, selected: item == pot, side: side)
                                }
                            }
                            .padding(.horizontal, 3)
                        }
                        .padding(.vertical, 4).padding(.horizontal, 4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    confirm(pot)
                }
                .frame(width: width)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)
            }
        }
        .foregroundStyle(Palette.ink)
        .gardenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .writeAlert($issue)
        .onChange(of: store.habits.contains { $0.id == id }, initial: true) { _, present in
            if !present { dismiss() }
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.title2.bold()).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("返回"))
            .accessibilityIdentifier("pot.back")
            Text(L("换花盆"))
                .font(.system(.title, design: .rounded, weight: .heavy))
                .minimumScaleFactor(0.65).lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 2)
            FlowerBalance().padding(.trailing, 4)
        }
    }

    private func preview(_ habit: Habit, pot: PotKind, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        return ZStack(alignment: .bottom) {
            Color.clear.overlay { GardenImage("sill_summer").scaledToFill() }
            PlantArt(kind: habit.plant, stage: habit.stage, pot: pot)
                .frame(width: height * 0.96, height: height * 0.96)
                .padding(.bottom, 2)
                .accessibilityLabel([habit.name, habit.plant.title, pot.title].joined(separator: ", "))
                .accessibilityIdentifier("pot.preview")
        }
        .frame(height: height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Palette.edge, lineWidth: 2) }
        .shadow(color: .brown.opacity(0.26), radius: 4, y: 3)
    }

    private func choice(_ pot: PotKind, selected: Bool, side: CGFloat) -> some View {
        let owned = store.data.ledger.owns(pot)
        let status = owned ? L("已拥有") : LF("小花 %d", pot.price)
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return Button { selection = pot } label: {
            VStack(spacing: 1) {
                GardenImage(GardenPhotos.pot(pot, small: true)).scaledToFit()
                    .frame(width: side, height: side)
                    .shadow(color: .brown.opacity(0.28), radius: 2, x: 1, y: 2)
                Text(pot.title).font(.subheadline.bold()).foregroundStyle(Palette.ink)
                Text(status).font(.caption.bold()).foregroundStyle(owned ? Palette.leaf : Palette.muted)
            }
            .multilineTextAlignment(.center)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.64)
            .padding(.vertical, 6).padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .gardenSurface(radius: 15)
            .overlay { shape.strokeBorder(selected ? Palette.leaf : .clear, lineWidth: 2) }
            .overlay(alignment: .topTrailing) {
                if selected {
                    GardenImage("action_done").scaledToFit().frame(width: 23, height: 23).padding(4)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pot.title)
        .accessibilityValue(status)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("pot." + pot.rawValue)
    }

    private func confirm(_ pot: PotKind) -> some View {
        let ledger = store.data.ledger
        let cost = ledger.owns(pot) ? 0 : pot.price
        let missing = max(0, cost - ledger.balance)
        return Button {
            if store.equip(pot, for: id, issue: $issue) { dismiss() }
        } label: {
            Text(missing > 0 ? LF("还差 %d 朵", missing) : L("换上这只"))
        }
        .buttonStyle(GardenAction())
        .disabled(missing > 0)
        .accessibilityHint(cost > 0 && missing == 0 ? LF("花费 %d 朵小花购买并换上", cost) : "")
        .accessibilityIdentifier("pot.confirm")
        .padding(.horizontal, 5)
    }
}

struct FlowerRewardView: View {
    let collect: () -> Void
    let choosePot: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, min(proxy.size.width * 0.85, 382, proxy.size.height * 0.64))
            ZStack {
                Color.black.opacity(0.39).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 13) {
                        Color.clear.frame(height: width * 0.65)
                            .overlay(alignment: .bottom) {
                                PlantArt(kind: .sunflower, stage: 0)
                                    .frame(width: width * 0.68, height: width * 0.68)
                            }
                            .overlay(alignment: .top) {
                                GardenImage("reward_flowers").scaledToFit()
                                    .frame(width: width * 0.81).offset(y: -width * 0.13)
                            }
                            .accessibilityHidden(true)
                        VStack(spacing: 6) {
                            title
                            Text(L("攒小花换花盆")).font(.title3.bold()).foregroundStyle(Palette.muted)
                        }
                        .multilineTextAlignment(.center).padding(.horizontal, 6)
                        VStack(spacing: 12) {
                            Button(L("收下"), action: collect)
                                .buttonStyle(GardenAction())
                                .accessibilityIdentifier("flowers.collect")
                            Button(L("去换花盆"), action: choosePot)
                                .buttonStyle(GardenAction(outlined: true))
                                .accessibilityIdentifier("flowers.pots")
                        }.padding(.horizontal, width * 0.08)
                    }
                    .padding(.bottom, 24)
                    .frame(width: width)
                    .gardenSurface(radius: 30)
                    .shadow(color: .black.opacity(0.28), radius: 16, y: 12)
                    .padding(.top, width * 0.155).padding(.bottom, 24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    private var title: some View {
        let text = LF("领到 %d 朵小花", FlowerLedger.dailyReward)
        var styled = AttributedString(text)
        if let number = styled.range(of: String(FlowerLedger.dailyReward)) {
            styled[number].foregroundColor = Color(red: 0.89, green: 0.52, blue: 0.03)
            styled[number].font = Font.system(size: 56, weight: .heavy, design: .rounded)
        }
        return Text(styled)
            .font(.system(size: 35, weight: .heavy, design: .rounded))
            .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("flowers.reward")
    }
}
