import Foundation
import SwiftData

struct WidgetItem: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let amountFening: Int
    /// Fixed-price items save in one tap; others open quick add.
    let isFixedPrice: Bool
}

/// Everything the widgets display, computed from the shared store.
struct WidgetSnapshot: Equatable {
    var hasBudget: Bool
    var leftTodayFening: Int
    var allowanceFening: Int
    var spentTodayFening: Int
    var spentMonthFening: Int
    var budgetFening: Int
    var monthName: String
    var items: [WidgetItem]

    static let placeholder = WidgetSnapshot(
        hasBudget: true, leftTodayFening: 3_800, allowanceFening: 6_500,
        spentTodayFening: 2_700, spentMonthFening: 124_000, budgetFening: 200_000,
        monthName: "December",
        items: [
            WidgetItem(name: "Coffee", amountFening: 1_500, isFixedPrice: true),
            WidgetItem(name: "Bread", amountFening: 150, isFixedPrice: true),
            WidgetItem(name: "Groceries", amountFening: 0, isFixedPrice: false),
            WidgetItem(name: "Fuel", amountFening: 0, isFixedPrice: false),
            WidgetItem(name: "Pharmacy", amountFening: 0, isFixedPrice: false),
        ]
    )

    @MainActor
    static func load(in context: ModelContext, now: Date = .now, calendar: Calendar = .current) -> WidgetSnapshot {
        let expenses = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { !$0.deleted }))) ?? []
        let categories = (try? context.fetch(FetchDescriptor<ExpenseCategory>(predicate: #Predicate { !$0.archived }))) ?? []

        let budget = categories.reduce(0) { $0 + $1.monthlyBudgetFening }
        let month = expenses.filter { calendar.isDate($0.occurredAt, equalTo: now, toGranularity: .month) }
        let today = month.filter { calendar.isDate($0.occurredAt, inSameDayAs: now) }
        let spentMonth = month.reduce(0) { $0 + $1.amountFening }
        let spentToday = today.reduce(0) { $0 + $1.amountFening }

        let days = BudgetMath.daysRemaining(in: now, today: now, calendar: calendar)
        let before = spentMonth - spentToday
        let allowance = BudgetMath.dailyAllowance(budgetFening: budget, spentBeforeTodayFening: before, daysRemaining: days)

        let items = FrequentItems.top(from: expenses, limit: 5, pinned: AppGroup.defaults.stringArray(forKey: "pinnedItems") ?? []).map {
            WidgetItem(
                name: $0.displayName,
                amountFening: $0.isFixedPrice ? $0.lastAmountFening : 0,
                isFixedPrice: $0.isFixedPrice
            )
        }

        let f = DateFormatter()
        f.dateFormat = "LLLL"
        return WidgetSnapshot(
            hasBudget: budget > 0,
            leftTodayFening: allowance - spentToday,
            allowanceFening: allowance,
            spentTodayFening: spentToday,
            spentMonthFening: spentMonth,
            budgetFening: budget,
            monthName: f.string(from: now),
            items: items
        )
    }
}
