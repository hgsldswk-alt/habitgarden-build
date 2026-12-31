import Foundation

enum PotKind: String, CaseIterable, Codable, Hashable {
    case porcelain, blue, rattan, violet, enamel, crystal, wood, cat, celadon

    static let starters: [Self] = [.porcelain, .rattan, .wood]

    var price: Int {
        switch self {
        case .porcelain, .rattan, .wood: return 0
        case .violet, .celadon: return 20
        case .blue, .crystal: return 40
        case .enamel, .cat: return 60
        }
    }
}

struct FlowerLedger: Codable, Equatable {
    static let dailyReward = 3
    var claimedDays: [String] = []
    var purchases: [PotKind] = []

    var balance: Int {
        claimedDays.count * Self.dailyReward - purchases.reduce(0) { $0 + $1.price }
    }

    func owns(_ pot: PotKind) -> Bool {
        pot.price == 0 || purchases.contains(pot)
    }

    func validate(calendar: Calendar) throws {
        guard Set(claimedDays).count == claimedDays.count,
              claimedDays.allSatisfy({ Day.date($0, calendar) != nil }),
              Set(purchases).count == purchases.count,
              purchases.allSatisfy({ $0.price > 0 }), balance >= 0 else {
            throw GardenFailure.invalid
        }
    }
}

extension GardenData {
    var ledger: FlowerLedger { flowers ?? FlowerLedger() }

    func pot(for habit: Habit) -> PotKind {
        habit.pot(at: habits.firstIndex { $0.id == habit.id } ?? habits.count)
    }

    mutating func claimFlowers(for key: String, now: Date, pro: Bool) -> Bool {
        let cal = calendar
        guard key == Day.key(now, cal), !ledger.claimedDays.contains(key) else { return false }
        var completed = false
        for habit in habits where canTrack(habit.id, pro: pro) {
            if habit.pending(on: now, calendar: cal) { return false }
            if habit.logs[key]?.finished(habit.goal) == true && habit.scheduled(on: now, calendar: cal) {
                completed = true
            }
        }
        guard completed else { return false }
        if flowers == nil { flowers = FlowerLedger() }
        flowers?.claimedDays.append(key)
        return true
    }

    mutating func equip(_ pot: PotKind, for id: UUID) -> Bool {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return false }
        if !ledger.owns(pot) {
            guard var paid = flowers, paid.balance >= pot.price else { return false }
            paid.purchases.append(pot)
            flowers = paid
        }
        habits[index].pot = pot
        return true
    }
}
