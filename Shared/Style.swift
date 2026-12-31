import SwiftUI
import UIKit

func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

func LF(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: arguments)
}

extension Frequency {
    var title: String {
        switch self {
        case .daily: return L("每天")
        case .weekdays(let days):
            let symbols = Day.calendar(firstWeekday: 2).shortWeekdaySymbols
            return days.sorted().compactMap { symbols.indices.contains($0 - 1) ? symbols[$0 - 1] : nil }
                .joined(separator: " · ")
        case .weekly(let n): return LF("每周 %d 次", n)
        case .interval(let n): return LF("每 %d 天", n)
        }
    }
}

extension GoalUnit {
    var title: String { self == .times ? L("次") : L("分钟") }
}

extension PlantKind {
    var title: String {
        switch self {
        case .sunflower: return L("向日葵")
        case .tulip: return L("郁金香")
        case .daisy: return L("雏菊")
        case .rose: return L("玫瑰")
        case .lavender: return L("薰衣草")
        case .hydrangea: return L("绣球花")
        case .cactus: return L("仙人掌")
        case .cherry: return L("樱花")
        case .poppy: return L("虞美人")
        case .lotus: return L("荷花")
        case .lily: return L("百合")
        case .cosmos: return L("波斯菊")
        }
    }
}

extension PotKind {
    var title: String {
        switch self {
        case .porcelain: return L("白瓷描金")
        case .blue: return L("青花瓷")
        case .rattan: return L("藤编篮")
        case .violet: return L("雾紫陶")
        case .enamel: return L("绿珐琅")
        case .crystal: return L("水晶玻璃")
        case .wood: return L("原木盆")
        case .cat: return L("小猫盆")
        case .celadon: return L("青釉盆")
        }
    }
}

enum Palette {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
    static let paper = pair(0xF4ECE2, 0x201B17)
    static let card = pair(0xFFFCF7, 0x352D27)
    static let ink = pair(0x452C1E, 0xFFF4E3)
    static let muted = pair(0x785744, 0xD9C4AB)
    static let leaf = pair(0x466E2A, 0xB1DA89)
    static let edge = pair(0xFFFFFF, 0x615348)
    static let track = pair(0xE1EACF, 0x534F3D)
    static let colors: [Color] = [
        leaf, pair(0x27657E, 0x8DD0E7), pair(0x994622, 0xFFB080),
        pair(0x804B98, 0xDDB0F3), pair(0xA1375B, 0xFFA3BD),
        pair(0x82590D, 0xFBD375), pair(0x4D5B94, 0xB0BFFF),
        pair(0x576B23, 0xBCD88C)
    ]
    static var names: [String] {
        [L("松绿"), L("湖蓝"), L("杏橘"), L("紫藤"), L("蔷薇"), L("蜂蜜"), L("靛蓝"), L("青苔")]
    }
}

extension Habit {
    static var stageTitles: [String] { [L("幼芽"), L("生长"), L("花苞"), L("盛开"), L("满级")] }

    var color: Color { Palette.colors.indices.contains(tint) ? Palette.colors[tint] : Palette.colors[0] }
}


private struct GardenPaper: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Palette.paper
            .overlay {
                GardenImage("paper_ivory").scaledToFill()
                    .opacity(scheme == .dark ? 0.055 : 0.76)
            }
            .clipped()
            .overlay {
                LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.015 : 0.18),
                                        .clear, Color.brown.opacity(0.065)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

extension View {
    func gardenBackground() -> some View {
        background { GardenPaper() }
    }

    func gardenSurface(radius: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(Palette.card)
                .overlay {
                    shape.fill(LinearGradient(colors: [Palette.edge.opacity(0.18), .clear,
                                                       Color.brown.opacity(0.045)],
                                              startPoint: .top, endPoint: .bottom))
                }
                .overlay { shape.strokeBorder(Palette.edge.opacity(0.72), lineWidth: 0.9) }
                .shadow(color: .black.opacity(0.11), radius: 1.4, x: 1, y: 1.8)
                .shadow(color: .brown.opacity(0.15), radius: 5, x: 2, y: 5)
        }
    }

    func gardenCard() -> some View {
        padding(16).gardenSurface()
    }
}
