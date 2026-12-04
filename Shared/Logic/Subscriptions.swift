import Foundation

/// Finds payments that come back every month (streaming, apps, phone plans) from the expense history.
enum SubscriptionDetector {
    struct Candidate: Identifiable, Equatable {
        let name: String            // the item as last written
        let amountFening: Int       // the latest amount
        let months: Int             // how many of the last six months it appeared in
        let dayOfMonth: Int         // day of the latest payment
        let accountID: UUID?
        let categoryID: UUID?
        var id: String { TextNormalizer.normalize(name) }
        var yearlyFening: Int { amountFening * 12 }
    }

    /// An item is a candidate when it appears in at least `minMonths` of the last six months, about once a month,
    /// at nearly the same amount (within 15%). Items already planned (by name) are left out.
    static func find(
        expenses: [Expense], planned: [PlannedPayment], now: Date = .now, minMonths: Int = 3, calendar: Calendar = .current
    ) -> [Candidate] {
        let plannedKeys = Set(planned.map { TextNormalizer.normalize($0.name) })
        let cutoff = calendar.date(byAdding: .month, value: -6, to: now) ?? now
        var byItem: [String: [Expense]] = [:]
        for e in expenses where !e.deleted && !e.isTransfer && e.occurredAt >= cutoff && e.amountFening > 0 {
            let key = TextNormalizer.normalize(e.item)
            if key.isEmpty || plannedKeys.contains(key) { continue }
            byItem[key, default: []].append(e)
        }
        var out: [Candidate] = []
        for (_, list) in byItem {
            let sorted = list.sorted { $0.occurredAt < $1.occurredAt }
            var perMonth: [String: [Expense]] = [:]
            for e in sorted {
                let c = calendar.dateComponents([.year, .month], from: e.occurredAt)
                perMonth["\(c.year ?? 0)-\(c.month ?? 0)", default: []].append(e)
            }
            // About once a month: never more than two entries in a month.
            guard perMonth.count >= minMonths, perMonth.values.allSatisfy({ $0.count <= 2 }) else { continue }
            guard let last = sorted.last else { continue }
            let amounts = sorted.map(\.amountFening)
            guard let lo = amounts.min(), let hi = amounts.max(), Double(hi) <= Double(lo) * 1.15 else { continue }
            out.append(Candidate(name: last.item, amountFening: last.amountFening, months: perMonth.count,
                                 dayOfMonth: calendar.component(.day, from: last.occurredAt),
                                 accountID: last.accountID, categoryID: last.categoryID))
        }
        return out.sorted { $0.amountFening > $1.amountFening }
    }
}
