import SwiftUI

enum Demo {
    static let calendar = Day.calendar(firstWeekday: 7)
    static let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 15))!
    static let recentPhoto = "5BDBDF11-E8FE-4753-8F7D-599B4BC05B55.jpg"
    static let earlierPhoto = "93BDF25B-5921-4136-8477-C7B1A19212F6.jpg"

    static func make() -> GardenData {
        let morning = HabitGroup(name: L("晨间"))
        let names = [L("阅读"), L("喝水"), L("晨跑"), L("吃早餐"), L("冥想"), L("背单词"),
                     L("散步"), L("写日记"), L("拉伸"), L("练字"), L("浇花"), L("画速写")]
        let icons = ["📚","💧","🏃","🍳","🍃","📝","👟","📔","🧘","🖋️","🪴","🎨"]
        let ages = [6, 5, 11, 158, 58, 48, 8, 42, 22, 2, 14, 5]
        var garden = GardenData(groups: [morning], weekStart: calendar.firstWeekday)
        for (i, plant) in PlantKind.allCases.enumerated() {
            let behind = ages[i]
            let start = calendar.date(byAdding: .day, value: -behind, to: date) ?? date
            var h = Habit(name: names[i], icon: icons[i], tint: i % 8, plant: plant,
                          frequency: i == 2 ? .weekly(3) : .daily, goal: i == 1 ? 8 : (i == 0 ? 20 : 1),
                          unit: i == 0 ? .minutes : .times, groupID: i < 3 ? morning.id : nil,
                          start: Day.key(start, calendar))
            for offset in 0...behind {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: date) else { continue }
                let key = Day.key(day, calendar)
                if i == 2 {
                    if [7, 1, 5].contains(calendar.component(.weekday, from: day)) { h.record(1, key: key) }
                } else if offset == 0 {
                    if i == 1 { h.record(5, key: key) }
                    else if [0, 3, 5, 7, 10].contains(i) { h.record(h.goal, key: key) }
                    else if i == 4 { h.markLeave(true, key: key) }
                } else if offset == 4 && i % 2 == 0 {
                    h.markLeave(true, key: key)
                } else if (offset + 3 * i).isMultiple(of: 13) || (i > 0 && (i + offset).isMultiple(of: 6)) {
                    continue
                } else {
                    h.record(i == 0 && offset > 1 ? 10 : h.goal, key: key)
                    if i == 0 && offset == 1 { h.logs[key]?.photo = recentPhoto }
                    if i == 0 && offset == 6 { h.logs[key]?.photo = earlierPhoto }
                }
            }
            if i == 0 { h.setNote(L("读完第三章"), key: Day.key(date, calendar)) }
            garden.habits.append(h)
        }
        return garden
    }

    static func withFlowers(showcase: Bool) -> GardenData {
        var garden = make()
        if !showcase { garden.habits = Array(garden.habits.prefix(3)) }
        let pots = showcase ? PotKind.allCases.filter { $0.price > 0 } : []
        let days = (36 + pots.reduce(0) { $0 + $1.price }) / FlowerLedger.dailyReward
        let keys = (1...days).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: date).map { Day.key($0, calendar) }
        }
        garden.flowers = FlowerLedger(claimedDays: keys, purchases: pots)
        if showcase {
            for (index, pot) in PotKind.allCases.enumerated() { garden.habits[index].pot = pot }
        }
        return garden
    }

    @MainActor static func picture(_ name: String) -> Data? {
        let recent = name == recentPhoto
        let view = ZStack(alignment: .bottom) {
            GardenBackdrop(month: calendar.component(.month, from: date))
            HStack {
                PlantArt(kind: recent ? .rose : .cherry, stage: 3)
                PlantArt(kind: recent ? .sunflower : .lily, stage: 3)
            }.padding(12)
        }.frame(width: 320, height: 240).environment(\.colorScheme, recent ? .light : .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.uiImage?.jpegData(compressionQuality: 0.86)
    }
}
