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

/// Everyday things for the widget and quick add, used until you pin your own.
enum StandardItems {
    static let suggestions = ["Coffee", "Bread", "Groceries", "Chicken", "Milk", "Fruit and veg", "Fuel", "Pharmacy", "Lunch", "Pocket money"]
    static let defaults = ["Coffee", "Bread", "Groceries", "Chicken", "Fuel"]

    /// The pinned list from Settings, or the everyday defaults when none was ever set.
    static var pinned: [String] {
        AppGroup.defaults.stringArray(forKey: "pinnedItems") ?? defaults
    }
}

enum FrequentItems {
    /// Bank statement lines ("KORPA D.O.O. SARAJEVO", "ATM 090009") are not things you would tap on a widget.
    static func looksLikeShopName(_ name: String) -> Bool {
        let letters = name.filter(\.isLetter)
        let digits = name.filter(\.isNumber).count
        if digits >= 3 || name.count > 28 { return true }
        guard letters.count >= 4 else { return false }
        let upper = letters.filter(\.isUppercase).count
        return Double(upper) / Double(letters.count) > 0.6
    }

    /// Top items by use count; ties broken by most recent use. Entries without item text are ignored.
    /// `pinned` item names (set in Settings) come first, in the order given, then the most used.
    static func top(from expenses: [Expense], limit: Int = 6, pinned: [String] = []) -> [FrequentItem] {
        let all = ranked(from: expenses)
        guard !pinned.isEmpty else { return Array(all.prefix(limit)) }

        var result: [FrequentItem] = []
        for name in pinned {
            let key = TextNormalizer.normalize(name)
            guard !key.isEmpty, !result.contains(where: { $0.normalized == key }) else { continue }
            if let hit = all.first(where: { $0.normalized == key }) {
                result.append(hit)
            } else {
                result.append(FrequentItem(normalized: key, displayName: name, count: 0, lastAmountFening: 0,
                                           lastCategoryID: nil, isFixedPrice: false))
            }
        }
        for item in all where !result.contains(where: { $0.normalized == item.normalized }) {
            result.append(item)
        }
        return Array(result.prefix(limit))
    }

    private static func ranked(from expenses: [Expense]) -> [FrequentItem] {
        let live = expenses
            .filter { !$0.deleted && !TextNormalizer.normalize($0.item).isEmpty && !looksLikeShopName($0.item) }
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

        // `order` is newest-first; the explicit index makes the tiebreak deterministic.
        return items.enumerated()
            .sorted { a, b in
                if a.element.count != b.element.count { return a.element.count > b.element.count }
                return a.offset < b.offset
            }
            .map(\.element)
    }
}
