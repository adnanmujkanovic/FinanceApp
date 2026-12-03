import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(SyncEngine.self) private var sync
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }, sort: \PlannedPayment.dayOfMonth)
    private var bills: [PlannedPayment]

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

    private var monthBudget: Int {
        categories.filter { !$0.archived }.reduce(0) { $0 + $1.monthlyBudgetFening }
    }
    private var spentToday: Int { todays.reduce(0) { $0 + $1.amountFening } }
    private var spentMonth: Int { MonthStats.entries(expenses, in: .now).reduce(0) { $0 + $1.amountFening } }
    private var daysLeft: Int { BudgetMath.daysRemaining(in: .now, today: .now) }

    private var allowance: Int {
        BudgetMath.dailyAllowance(budgetFening: monthBudget, spentBeforeTodayFening: spentMonth - spentToday, daysRemaining: daysLeft)
    }
    private var leftToday: Int { allowance - spentToday }

    /// Unpaid bills due in the next 7 days.
    private var dueBills: [PlannedPayment] {
        bills.filter {
            PlannedMath.isDueSoon(day: $0.dayOfMonth, within: 7, now: .now)
                && !PlannedMath.isPaid($0, expenses: expenses, now: .now)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { hero.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }

                BillInboxSection()

                if !dueBills.isEmpty {
                    Section("Bills due soon") {
                        ForEach(dueBills) { b in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(b.name)
                                    Text("Day \(b.dayOfMonth) · \(Money.format(fening: b.amountFening))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Mark paid") {
                                    BillStore.markPaid(b, memberID: UUID(uuidString: currentMemberID), in: context)
                                    Haptics.success()
                                }
                                .buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }
                }

                Section("Today") {
                    if todays.isEmpty {
                        ContentUnavailableView {
                            Label("Nothing logged today", systemImage: "tray")
                        } description: {
                            Text("Tap + to add a spend. Repeat items take one tap from the widget.")
                        }
                        .listRowBackground(Color.clear)
                    }
                    ForEach(todays) { e in
                        ExpenseRow(expense: e, categories: categories, accounts: accounts, members: members)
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
            .refreshable { await sync.syncNow() }
            .sheet(item: $editing) { EditExpenseView(expense: $0) }
        }
        .floatingAddButton()
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            if monthBudget > 0 {
                Text("Left today").font(.subheadline).foregroundStyle(.secondary)
                Text(Money.format(fening: leftToday))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(leftToday < 0 ? Color.red : Color.primary)
                    .minimumScaleFactor(0.6).lineLimit(1)
                if allowance > 0 {
                    BudgetBar(progress: Double(spentToday) / Double(allowance))
                }
                Text("\(Money.format(fening: spentToday)) of \(Money.format(fening: max(allowance, 0))) today")
                    .font(.footnote).foregroundStyle(.secondary)
                Divider()
                Text("\(Money.format(fening: spentMonth)) of \(Money.format(fening: monthBudget)) this month · \(daysLeft) days left")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Spent today").font(.subheadline).foregroundStyle(.secondary)
                Text(Money.format(fening: spentToday))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("Set category budgets in the Budget tab to see what is left per day.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

/// Planned-payment actions.
@MainActor
enum BillStore {
    static func markPaid(_ bill: PlannedPayment, memberID: UUID?, in context: ModelContext) {
        let e = ExpenseStore.addManual(
            item: bill.name, amountFening: bill.amountFening,
            accountID: bill.accountID, memberID: memberID, labels: ["bill"], in: context
        ).expense
        if let cat = bill.categoryID {
            e.categoryID = cat
            e.categorySource = .manual
            e.confidence = nil
            ExpenseStore.touch(e)
            ExpenseStore.remember(item: bill.name, categoryID: cat, in: context)
            try? context.save()
        }
    }
}
