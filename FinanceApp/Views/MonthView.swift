import SwiftUI
import SwiftData
import Charts

struct MonthView: View {
    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(filter: #Predicate<Loan> { $0.active }, sort: \Loan.name) private var loans: [Loan]

    @State private var month = Date()

    private let cal = Calendar.current

    private var isCurrentMonth: Bool { cal.isDate(month, equalTo: .now, toGranularity: .month) }
    private var active: [ExpenseCategory] { categories.filter { !$0.archived } }
    private var spent: [UUID?: Int] { MonthStats.spentByCategory(expenses, in: month) }
    private var totalSpent: Int { spent.values.reduce(0, +) }
    private var totalBudget: Int { active.reduce(0) { $0 + $1.monthlyBudgetFening } }
    private var monthIncome: Int { MonthStats.incomeTotal(incomes, in: month) }

    /// Percent change in total spend against the previous month; nil when there is nothing to compare.
    private var changeVsLastMonth: Int? {
        guard let prev = cal.date(byAdding: .month, value: -1, to: month) else { return nil }
        let prevTotal = MonthStats.entries(expenses, in: prev).reduce(0) { $0 + $1.amountFening }
        guard prevTotal > 0 else { return nil }
        return Int((Double(totalSpent - prevTotal) / Double(prevTotal) * 100).rounded())
    }

    private var leftPerDay: Int? {
        guard isCurrentMonth, totalBudget > 0 else { return nil }
        return (totalBudget - totalSpent) / BudgetMath.daysRemaining(in: .now, today: .now)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    monthSwitcher
                    summary
                    whoCard
                    dailyChart
                    incomeSourcesCard
                    accountsCard
                    debtCard
                    ForEach(CategoryGroup.allCases, id: \.self) { group in groupCard(group) }
                    uncategorizedRow
                }
                .padding()
                .readableWidth(720)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Month")
            .navigationBarTitleDisplayMode(.inline)
        }
        .floatingAddButton()
    }

    // MARK: Pieces

    private var monthSwitcher: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous month")
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year())).font(.title3.weight(.semibold))
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
                .disabled(isCurrentMonth)
                .accessibilityLabel("Next month")
        }
        .padding(.horizontal, 4)
    }

    private func shift(_ by: Int) {
        if let d = cal.date(byAdding: .month, value: by, to: month) { month = d }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Spent").font(.subheadline).foregroundStyle(.secondary)
            Text(Money.format(fening: totalSpent))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .minimumScaleFactor(0.6).lineLimit(1)
            if let change = changeVsLastMonth {
                Text("\(change >= 0 ? "+" : "")\(change)% vs \(cal.date(byAdding: .month, value: -1, to: month)!.formatted(.dateTime.month(.wide)))")
                    .font(.footnote).foregroundStyle(change > 0 ? Color.orange : Color.green)
            }
            if monthIncome > 0 {
                let net = monthIncome - totalSpent
                HStack {
                    Text("Income \(Money.format(fening: monthIncome))").foregroundStyle(Color.green)
                    Spacer()
                    Text("\(net >= 0 ? "Left" : "Over by") \(Money.format(fening: abs(net)))")
                        .foregroundStyle(net >= 0 ? Color.secondary : Color.red)
                }
                .font(.footnote.weight(.medium))
            }
            if totalBudget > 0 {
                BudgetBar(progress: Double(totalSpent) / Double(totalBudget))
                HStack {
                    Text("of \(Money.format(fening: totalBudget)) budget")
                    Spacer()
                    if let leftPerDay {
                        Text("\(Money.format(fening: leftPerDay)) left per day")
                            .foregroundStyle(leftPerDay < 0 ? Color.red : Color.secondary)
                    }
                }
                .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("No budgets set yet. Add them in the Budget tab.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    /// Who spent what this month. Shown once the household has more than one member.
    @ViewBuilder
    private var whoCard: some View {
        let spentBy = MonthStats.spentByMember(expenses, in: month)
        let earnedBy = MonthStats.incomeByMember(incomes, in: month)
        let rows = whoRows(spentBy: spentBy, earnedBy: earnedBy)
        if members.count > 1, totalSpent > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Text("Who spent what").font(.subheadline).foregroundStyle(.secondary)
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label(r.name, systemImage: "person.fill")
                            Spacer()
                            Text(Money.format(fening: r.spent)).monospacedDigit().font(.body.weight(.medium))
                        }
                        BudgetBar(progress: totalSpent > 0 ? Double(r.spent) / Double(totalSpent) : 0, tint: .teal)
                        HStack {
                            Text("\(totalSpent > 0 ? Int((Double(r.spent) / Double(totalSpent) * 100).rounded()) : 0)% of spending")
                            if r.earned > 0 { Spacer(); Text("Earned \(Money.format(fening: r.earned))").foregroundStyle(Color.green) }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .card()
        }
    }

    /// Where this month's income came from (salary, each tenant's rent), largest first.
    @ViewBuilder
    private var incomeSourcesCard: some View {
        let rows = IncomeBreakdown.bySource(incomes, in: month)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Where income comes from").font(.subheadline).foregroundStyle(.secondary)
                ForEach(rows, id: \.source) { r in
                    HStack {
                        Text(r.source)
                        Spacer()
                        Text("+" + Money.format(fening: r.total)).monospacedDigit().foregroundStyle(Color.green)
                    }
                }
            }
            .card()
        }
    }

    /// What the household owes: cards and overdrafts in the red, plus loan balances.
    @ViewBuilder
    private var debtCard: some View {
        let owedOnAccounts = accounts
            .filter { $0.type == .credit || $0.type == .overdraft }
            .reduce(0) { $0 + max(0, -MonthStats.balance(of: $1, expenses: expenses, incomes: incomes)) }
        let loanTotal = loans.reduce(0) { $0 + $1.balanceFening }
        if owedOnAccounts + loanTotal > 0 {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("What you owe").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text(Money.format(fening: owedOnAccounts + loanTotal))
                        .font(.headline).monospacedDigit().foregroundStyle(Color.red)
                }
                if owedOnAccounts > 0 {
                    HStack { Text("Cards and overdrafts"); Spacer(); Text(Money.format(fening: owedOnAccounts)).monospacedDigit() }
                        .font(.subheadline)
                }
                ForEach(loans.filter { $0.balanceFening > 0 }) { l in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(l.name); Spacer()
                            Text(Money.format(fening: l.balanceFening)).monospacedDigit()
                        }
                        .font(.subheadline)
                        BudgetBar(progress: LoanMath.paidFraction(original: l.originalFening, balance: l.balanceFening), tint: .green)
                        Text("\(Int((LoanMath.paidFraction(original: l.originalFening, balance: l.balanceFening) * 100).rounded()))% paid back")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .card()
        }
    }

    private struct WhoRow: Identifiable {
        let id: String
        let name: String
        let spent: Int
        let earned: Int
    }

    private func whoRows(spentBy: [UUID?: Int], earnedBy: [UUID?: Int]) -> [WhoRow] {
        var rows = members.map { m in
            WhoRow(id: m.id.uuidString, name: m.name, spent: spentBy[m.id] ?? 0, earned: earnedBy[m.id] ?? 0)
        }
        let unassigned = spentBy[Optional<UUID>.none] ?? 0
        if unassigned > 0 { rows.append(WhoRow(id: "unassigned", name: "Unassigned", spent: unassigned, earned: 0)) }
        return rows
    }

    private var dailyChart: some View {
        let data = MonthStats.dailyTotals(expenses, in: month)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Day by day").font(.subheadline).foregroundStyle(.secondary)
            Chart(data, id: \.day) { d in
                BarMark(x: .value("Day", d.day), y: .value("KM", Double(d.total) / 100))
                    .foregroundStyle(Color.accentColor.gradient)
            }
            .chartXScale(domain: 1...max(data.count, 28))
            .chartXAxis { AxisMarks(values: [1, 8, 15, 22, 29]) }
            .frame(height: 120)
            .accessibilityLabel("Daily spending for the month")
        }
        .card()
    }

    @ViewBuilder
    private var accountsCard: some View {
        if !accounts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Accounts").font(.subheadline).foregroundStyle(.secondary)
                ForEach(accounts) { a in
                    let bal = MonthStats.balance(of: a, expenses: expenses, incomes: incomes)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label(a.name, systemImage: a.type == .cash ? "banknote" : "creditcard")
                                .accessibilityLabel("\(a.name), \(a.type.rawValue)")
                            Spacer()
                            Text(Money.format(fening: bal))
                                .monospacedDigit()
                                .foregroundStyle(bal < 0 ? Color.red : Color.primary)
                        }
                        if a.type == .overdraft || a.type == .credit,
                           let use = MonthStats.overdraftUsage(balanceFening: bal, limitFening: a.overdraftLimitFening) {
                            BudgetBar(progress: use, tint: .orange)
                            Text("\(a.type == .credit ? "Credit" : "Overdraft") \(Money.format(fening: max(0, -bal))) of \(Money.format(fening: a.overdraftLimitFening)) used")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .card()
        }
    }

    private func groupCard(_ group: CategoryGroup) -> some View {
        let cats = active.filter { $0.group == group }
        let groupSpent = cats.reduce(0) { $0 + (spent[$1.id] ?? 0) }
        let groupBudget = cats.reduce(0) { $0 + $1.monthlyBudgetFening }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(group.rawValue).font(.headline).foregroundStyle(group.color)
                Spacer()
                Text(groupBudget > 0 ? "\(Money.format(fening: groupSpent)) of \(Money.format(fening: groupBudget))" : Money.format(fening: groupSpent))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            ForEach(cats) { c in
                NavigationLink {
                    CategoryEntriesView(category: c, month: month)
                } label: {
                    categoryRow(c, groupColor: group.color)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func categoryRow(_ c: ExpenseCategory, groupColor: Color) -> some View {
        let s = spent[c.id] ?? 0
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(c.name, systemImage: c.icon).font(.subheadline)
                Spacer()
                Text(c.monthlyBudgetFening > 0 ? "\(Money.format(fening: s)) / \(Money.format(fening: c.monthlyBudgetFening))" : Money.format(fening: s))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
            if let p = MonthStats.progress(spent: s, budget: c.monthlyBudgetFening) {
                BudgetBar(progress: p, tint: groupColor)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var uncategorizedRow: some View {
        if let s = spent[Optional<UUID>.none], s > 0 {
            HStack {
                Label("Uncategorized", systemImage: "questionmark.circle")
                Spacer()
                Text(Money.format(fening: s)).monospacedDigit()
            }
            .card()
        }
    }
}

struct CategoryEntriesView: View {
    @Environment(\.modelContext) private var context
    let category: ExpenseCategory
    let month: Date

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]
    @State private var editing: Expense?

    private var entries: [Expense] {
        MonthStats.entries(expenses, in: month).filter { $0.categoryID == category.id }
    }

    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView("No entries", systemImage: "tray",
                                       description: Text("Nothing in \(category.name) this month."))
            }
            ForEach(entries) { e in
                ExpenseRow(expense: e, categories: categories, accounts: accounts, members: members)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = e }
                    .swipeActions {
                        Button(role: .destructive) { ExpenseStore.softDelete(e, in: context) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
        }
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { EditExpenseView(expense: $0) }
    }
}
