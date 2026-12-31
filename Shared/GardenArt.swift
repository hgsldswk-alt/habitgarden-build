import SwiftUI

struct GardenScene: View {
    let habits: [Habit]
    var onSelect: ((Habit) -> Void)?
    @Environment(\.colorScheme) private var scheme

    static let capacity = 12
    private static let shelfCenters: [CGFloat] = [0.356, 0.602, 0.861]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: habits.count, by: Self.capacity)), id: \.self) { start in
                greenhouse(start)
            }
        }
    }

    private func greenhouse(_ start: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return Color.clear.aspectRatio(2.0 / 3, contentMode: .fit)
            .overlay {
                GardenImage("shelf_greenhouse")
                    .overlay(Color.black.opacity(scheme == .dark ? 0.20 : 0))
            }
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let height = proxy.size.height
                    let end = min(habits.count, start + Self.capacity)
                    ForEach(start..<end, id: \.self) { index in
                        let row = (index - start) / 4
                        let column = (index - start) % 4
                        let y = height * Self.shelfCenters[row]
                        let x = width * (0.155 + 0.23 * CGFloat(column))
                        let side = width * 0.355
                        plot(index, side: side, width: width)
                            .position(x: x, y: y - side * (PlantGeometry.bottom / 512 - 0.5) + width * 0.029)
                    }
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Palette.edge, lineWidth: 2) }
            .shadow(color: .brown.opacity(0.21), radius: 5, y: 5)
    }

    @ViewBuilder private func plot(_ index: Int, side: CGFloat, width: CGFloat) -> some View {
        let habit = habits[index]
        let pot = habit.pot(at: index)
        let label = [habit.name, habit.plant.title, Habit.stageTitles[habit.stage], pot.title].joined(separator: ", ")
        let plant = VStack(spacing: 0) {
            PlantArt(kind: habit.plant, stage: habit.stage, pot: pot)
                .frame(width: side, height: side)
                .allowsHitTesting(false)
            Text(verbatim: habit.name)
                .font(.system(size: min(19, width * 0.038), weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(1).minimumScaleFactor(0.65)
                .padding(.horizontal, 8)
                .frame(minWidth: width * 0.14, maxWidth: width * 0.21, minHeight: width * 0.058)
                .fixedSize(horizontal: false, vertical: true)
                .background(Palette.card, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.brown.opacity(0.54), lineWidth: 1) }
                .overlay {
                    HStack {
                        Circle().frame(width: 3, height: 3)
                        Spacer()
                        Circle().frame(width: 3, height: 3)
                    }.padding(.horizontal, 4).foregroundStyle(.brown)
                }
                .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
        }
        .frame(width: width * 0.23, height: side + width * 0.058)
        .contentShape(Rectangle())

        if let onSelect {
            Button { onSelect(habit) } label: { plant }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityIdentifier("garden.plant.\(index)")
        } else {
            plant.accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }
}

struct GardenBackdrop: View {
    enum Placement {
        case single
        case widget(rows: Int)
    }

    let month: Int
    var placement: Placement = .single
    @Environment(\.colorScheme) private var scheme

    private var sill: String {
        switch month {
        case 3...5: return "sill_spring"
        case 6...8: return "sill_summer"
        case 9...11: return "sill_autumn"
        default: return "sill_winter"
        }
    }

    private var suffix: String {
        if case .widget = placement { return "_small" }
        return ""
    }

    private func windowHeight(in size: CGSize) -> CGFloat {
        switch placement {
        case .single:
            return size.height
        case .widget(let rows):
            return size.height * (0.3 + 0.7 / CGFloat(max(1, rows)))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let top = windowHeight(in: size)
            let more = size.height > top + 1
            let overlap = min(24, top * 0.14)
            ZStack(alignment: .top) {
                if more {
                    wood(width: size.width, height: size.height - top + overlap)
                        .offset(y: top - overlap)
                }
                GardenImage(sill + suffix)
                    .scaledToFill()
                    .frame(width: size.width, height: more ? top : size.height)
                    .clipped()
                    .mask {
                        if more {
                            LinearGradient(stops: [
                                .init(color: .white, location: 0),
                                .init(color: .white, location: 1 - overlap / max(1, top)),
                                .init(color: .clear, location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                        } else {
                            Color.white
                        }
                    }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipped()
            .overlay(Color.black.opacity(scheme == .dark ? 0.23 : 0))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func wood(width: CGFloat, height: CGFloat) -> some View {
        let tile = max(120, width * 2 / 3)
        let count = max(1, Int(ceil(height / tile)))
        return VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { row in
                GardenImage("sill_wood" + suffix)
                    .scaledToFill()
                    .frame(width: width, height: tile)
                    .clipped()
                    .scaleEffect(x: 1, y: row.isMultiple(of: 2) ? 1 : -1)
            }
        }
    }
}
