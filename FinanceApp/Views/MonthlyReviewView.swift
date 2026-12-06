import SwiftUI
import SwiftData

struct MonthlyReviewView: View {
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }) private var planned: [PlannedPayment]

    /// 0 = this month, -1 = last month ...
    @State private var back = 1

    private var month: Date { Calendar.current.date(byAdding: .month, value: -back, to: .now) ?? .now }
    private var review: MonthlyReview {
        MonthlyReview.make(month: month, expenses: expenses, incomes: incomes, categories: categories, sources: sources, planned: planned)
    }

    var body: some View {
        let r = review
        List {
            Section {
                HStack {
                    Button { back += 1 } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                    Spacer()
                    Button { back = max(0, back - 1) } label: { Image(systemName: "chevron.right") }.disabled(back == 0)
                }
                .buttonStyle(.borderless)
            }

            Section {
                LabeledContent("Came in", value: Money.format(fening: r.incomeFening))
                LabeledContent("Spent", value: Money.format(fening: r.spentFening))
                LabeledContent("Left") {
                    Text(Money.format(fening: r.leftFening)).bold().foregroundStyle(r.leftFening < 0 ? .red : .green)
                }
                if r.savedFening > 0 { LabeledContent("Put aside", value: Money.format(fening: r.savedFening)) }
                if r.previousSpentFening > 0 {
                    let d = r.spentChangeFening
                    LabeledContent("Compared with the month before") {
                        Text((d >= 0 ? "+" : "-") + Money.format(fening: abs(d))).foregroundStyle(d > 0 ? .orange : .green)
                    }
                }
            }

            if !r.topCategories.isEmpty {
                Section("Where it went") {
                    ForEach(r.topCategories) { c in
                        HStack {
                            Text(c.name); Spacer()
                            Text(Money.format(fening: c.spentFening)).monospacedDigit()
                        }
                    }
                }
            }
            if !r.overBudget.isEmpty {
                Section("Over budget") {
                    ForEach(r.overBudget) { c in
                        HStack {
                            Text(c.name); Spacer()
                            Text("+" + Money.format(fening: c.overFening)).foregroundStyle(.red).monospacedDigit()
                        }
                    }
                }
            }
            Section("To tidy up") {
                if r.uncategorizedCount > 0 {
                    LabeledContent("Entries without a category", value: "\(r.uncategorizedCount) · \(Money.format(fening: r.uncategorizedFening))")
                }
                if r.billsTotal > 0 { LabeledContent("Planned payments paid", value: "\(r.billsPaid) of \(r.billsTotal)") }
                if r.uncategorizedCount == 0 && r.billsPaid == r.billsTotal { Text("All tidy.").foregroundStyle(.secondary) }
            }
            Section {
                ShareLink(item: r.text()) { Label("Share this review", systemImage: "square.and.arrow.up") }
            }
        }
        .navigationTitle("Monthly review")
        .navigationBarTitleDisplayMode(.inline)
    }
}
