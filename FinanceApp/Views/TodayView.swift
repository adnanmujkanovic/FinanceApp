import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    @State private var editing: Expense?

    private var calendar: Calendar { .current }

    private var todays: [Expense] {
        let list = expenses.filter { calendar.isDateInToday($0.occurredAt) }
        // "Check" entries first, then newest.
        return list.sorted { a, b in
            if a.needsCheck != b.needsCheck { return a.needsCheck }
            return a.occurredAt > b.occurredAt
        }
    }

    private var monthEntries: [Expense] {
        expenses.filter { calendar.isDate($0.occurredAt, equalTo: .now, toGranularity: .month) }
    }

    private var monthBudget: Int {
        categories.filter { !$0.archived }.reduce(0) { $0 + $1.monthlyBudgetFening }
    }

    private var spentToday: Int { todays.reduce(0) { $0 + $1.amountFening } }
    private var spentMonth: Int { monthEntries.reduce(0) { $0 + $1.amountFening } }

    private var leftToday: Int {
        BudgetMath.leftToday(
            budgetFening: monthBudget,
            spentBeforeTodayFening: spentMonth - spentToday,
            spentTodayFening: spentToday,
            daysRemaining: BudgetMath.daysRemaining(in: .now, today: .now)
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        if monthBudget > 0 {
                            Text("Left today")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text(Money.format(fening: leftToday))
                                .font(.system(size: 34, weight: .semibold, design: .rounded))
                                .foregroundStyle(leftToday < 0 ? Color.red : Color.primary)
                        } else {
                            Text("Spent today")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text(Money.format(fening: spentToday))
                                .font(.system(size: 34, weight: .semibold, design: .rounded))
                            Text("Set category budgets to see what is left per day.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Today") {
                    if todays.isEmpty {
                        Text("Nothing logged yet. Tap + to add a spend.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(todays) { e in
                        ExpenseRow(expense: e, categories: categories, accounts: accounts)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = e }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    ExpenseStore.softDelete(e, in: context)
                                } label: { Label("Delete", systemImage: "trash") }
                                Button { editing = e } label: { Label("Edit", systemImage: "pencil") }
                                    .tint(.blue)
                            }
                    }
                }
            }
            .navigationTitle("Today")
            .sheet(item: $editing) { e in
                EditExpenseView(expense: e)
            }
        }
    }
}
