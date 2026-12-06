import Foundation

/// A one-page look back at a month: what came in, what went out, what was saved, where it went over.
struct MonthlyReview: Equatable {
    struct CategoryLine: Equatable, Identifiable {
        let name: String
        let spentFening: Int
        let budgetFening: Int
        var id: String { name }
        var overFening: Int { budgetFening > 0 ? max(spentFening - budgetFening, 0) : 0 }
    }

    var month: Date
    var incomeFening = 0
    var savedFening = 0
    var spentFening = 0
    var previousSpentFening = 0
    var topCategories: [CategoryLine] = []
    var overBudget: [CategoryLine] = []
    var uncategorizedCount = 0
    var uncategorizedFening = 0
    var billsPaid = 0
    var billsTotal = 0

    var leftFening: Int { incomeFening - spentFening }
    var spentChangeFening: Int { spentFening - previousSpentFening }

    static func make(
        month: Date, expenses: [Expense], incomes: [Income], categories: [ExpenseCategory],
        sources: [IncomeSource], planned: [PlannedPayment], calendar: Calendar = .current
    ) -> MonthlyReview {
        var r = MonthlyReview(month: month)
        let entries = MonthStats.entries(expenses, in: month, calendar: calendar)
        r.spentFening = entries.reduce(0) { $0 + $1.amountFening }
        let before = calendar.date(byAdding: .month, value: -1, to: month) ?? month
        r.previousSpentFening = MonthStats.entries(expenses, in: before, calendar: calendar).reduce(0) { $0 + $1.amountFening }

        let received = MonthStats.incomes(incomes, in: month, calendar: calendar)
        r.incomeFening = received.reduce(0) { $0 + $1.amountFening }
        let savingKeys = Set(sources.filter(\.savingsOnly).map { TextNormalizer.normalize($0.name) })
        r.savedFening = received.filter { savingKeys.contains(TextNormalizer.normalize($0.source)) }.reduce(0) { $0 + $1.amountFening }

        var spent: [UUID: Int] = [:]
        for e in entries {
            if let c = e.categoryID { spent[c, default: 0] += e.amountFening } else {
                r.uncategorizedCount += 1
                r.uncategorizedFening += e.amountFening
            }
        }
        let lines = categories.filter { !$0.archived }.compactMap { c -> CategoryLine? in
            guard let s = spent[c.id], s > 0 else { return nil }
            return CategoryLine(name: c.name, spentFening: s, budgetFening: c.monthlyBudgetFening)
        }
        r.topCategories = Array(lines.sorted { $0.spentFening > $1.spentFening }.prefix(5))
        r.overBudget = lines.filter { $0.overFening > 0 }.sorted { $0.overFening > $1.overFening }

        let due = planned.filter { $0.active && PlannedMath.occurs($0, inMonthOf: month, calendar: calendar) }
        r.billsTotal = due.count
        r.billsPaid = due.filter { PlannedMath.isPaid($0, expenses: expenses, now: month, calendar: calendar) }.count
        return r
    }

    /// Plain text for sharing.
    func text() -> String {
        var lines = ["Month review: " + month.formatted(.dateTime.month(.wide).year())]
        lines.append("In: \(Money.format(fening: incomeFening)) · spent: \(Money.format(fening: spentFening)) · left: \(Money.format(fening: leftFening))")
        if savedFening > 0 { lines.append("Put aside: \(Money.format(fening: savedFening))") }
        for c in topCategories { lines.append("- \(c.name): \(Money.format(fening: c.spentFening))") }
        for c in overBudget { lines.append("Over budget: \(c.name) by \(Money.format(fening: c.overFening))") }
        return lines.joined(separator: "\n")
    }
}
