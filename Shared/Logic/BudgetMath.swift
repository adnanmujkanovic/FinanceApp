import Foundation

enum BudgetMath {
    /// Days left in the month including `today`.
    static func daysRemaining(in month: Date, today: Date, calendar: Calendar = .current) -> Int {
        guard let range = calendar.range(of: .day, in: .month, for: today) else { return 1 }
        let day = calendar.component(.day, from: today)
        return max(1, range.count - day + 1)
    }

    /// Today's allowance: what is left of the month budget before today, spread over the remaining days.
    static func dailyAllowance(budgetFening: Int, spentBeforeTodayFening: Int, daysRemaining: Int) -> Int {
        guard daysRemaining > 0 else { return 0 }
        return (budgetFening - spentBeforeTodayFening) / daysRemaining
    }

    /// "Left today": today's allowance minus what was already spent today. Can go negative.
    static func leftToday(budgetFening: Int, spentBeforeTodayFening: Int, spentTodayFening: Int, daysRemaining: Int) -> Int {
        dailyAllowance(budgetFening: budgetFening, spentBeforeTodayFening: spentBeforeTodayFening, daysRemaining: daysRemaining)
            - spentTodayFening
    }
}

struct FrequentItem: Identifiable, Equatable {
    var id: String { normalized }
    let normalized: String
    let displayName: String
    let count: Int
    let lastAmountFening: Int
    let lastCategoryID: UUID?
    /// True when the last two entries had the same amount, so a widget button can save in one tap.
    let isFixedPrice: Bool
}

enum FrequentItems {
    /// Top items by use count; ties broken by most recent use. Entries without item text are ignored.
    static func top(from expenses: [Expense], limit: Int = 6) -> [FrequentItem] {
        let live = expenses
            .filter { !$0.deleted && !TextNormalizer.normalize($0.item).isEmpty }
            .sorted { $0.occurredAt > $1.occurredAt }

        var groups: [String: [Expense]] = [:]
        var order: [String] = []
        for e in live {
            let key = TextNormalizer.normalize(e.item)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(e)
        }

        let items = order.map { key -> FrequentItem in
            let list = groups[key]!   // newest first
            let last = list[0]
            let fixed = list.count >= 2 && list[0].amountFening == list[1].amountFening
            return FrequentItem(
                normalized: key,
                displayName: last.item.trimmingCharacters(in: .whitespaces),
                count: list.count,
                lastAmountFening: last.amountFening,
                lastCategoryID: last.categoryID,
                isFixedPrice: fixed
            )
        }

        // `order` is newest-first, and sort is stable in practice via explicit index tiebreak.
        return items.enumerated()
            .sorted { a, b in
                if a.element.count != b.element.count { return a.element.count > b.element.count }
                return a.offset < b.offset
            }
            .prefix(limit)
            .map(\.element)
    }
}
