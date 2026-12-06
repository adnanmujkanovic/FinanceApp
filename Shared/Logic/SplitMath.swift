import Foundation

/// Who owes whom for costs one adult paid for the family, split equally between the adults.
enum SplitMath {
    struct Balance: Equatable {
        let memberID: UUID
        /// Positive: the others owe this person. Negative: this person owes the others.
        let netFening: Int
    }

    struct Transfer: Equatable {
        let from: UUID
        let to: UUID
        let fening: Int
    }

    static func balances(costs: [SharedCost], members: [UUID]) -> [Balance] {
        guard members.count > 1 else { return members.map { Balance(memberID: $0, netFening: 0) } }
        var net = Dictionary(uniqueKeysWithValues: members.map { ($0, 0) })
        for c in costs where !c.settled && !c.deleted {
            guard let payer = c.paidBy, net[payer] != nil else { continue }
            let share = c.amountFening / members.count
            // The payer covers everyone else's share; any odd fening stays with the payer.
            net[payer, default: 0] += share * (members.count - 1)
            for m in members where m != payer { net[m, default: 0] -= share }
        }
        return members.map { Balance(memberID: $0, netFening: net[$0] ?? 0) }
    }

    /// The fewest payments that square everything up.
    static func settleUp(_ balances: [Balance]) -> [Transfer] {
        var owing = balances.filter { $0.netFening < 0 }.map { ($0.memberID, -$0.netFening) }
        var owed = balances.filter { $0.netFening > 0 }.map { ($0.memberID, $0.netFening) }
        var out: [Transfer] = []
        var i = 0, j = 0
        while i < owing.count && j < owed.count {
            let pay = min(owing[i].1, owed[j].1)
            if pay > 0 { out.append(Transfer(from: owing[i].0, to: owed[j].0, fening: pay)) }
            owing[i].1 -= pay
            owed[j].1 -= pay
            if owing[i].1 == 0 { i += 1 }
            if owed[j].1 == 0 { j += 1 }
        }
        return out
    }
}
