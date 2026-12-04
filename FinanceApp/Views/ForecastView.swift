import SwiftUI
import SwiftData
import Charts

/// The next 12 months at a glance: where the free money is heading, including the lumpy months.
struct ForecastView: View {
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }) private var bills: [PlannedPayment]
    @Query(filter: #Predicate<Expectation> { !$0.deleted }) private var expectations: [Expectation]

    private var start: Int {
        accounts.reduce(0) { $0 + MonthStats.balance(of: $1, expenses: expenses, incomes: incomes) }
    }
    private var variable: Int { Forecast.variableAverage(expenses: expenses, loans: loans, now: .now) }
    private var months: [Forecast.Month] {
        Forecast.months(now: .now, startFening: start, sources: sources, bills: bills, loans: loans,
                        expectations: expectations, variableFening: variable)
    }

    var body: some View {
        let list = months
        List {
            Section {
                Chart(list) { m in
                    BarMark(x: .value("Month", m.start, unit: .month), y: .value("Free money", Double(m.endFening) / 100))
                        .foregroundStyle(m.endFening < 0 ? Color.red : Color.blue)
                }
                .frame(height: 160)
            } footer: {
                Text("Free money = accounts minus cards, at the end of each month.")
            }
            Section("Month by month") {
                ForEach(list) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(m.start.formatted(.dateTime.month(.wide).year())).bold()
                            Spacer()
                            Text(Money.format(fening: m.endFening)).monospacedDigit().bold()
                                .foregroundStyle(m.endFening < 0 ? .red : .primary)
                        }
                        Text("In \(Money.format(fening: m.inFening)) · out \(Money.format(fening: m.outFening))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                LabeledContent("Usual spending per month", value: Money.format(fening: variable))
            } footer: {
                Text("A rough estimate. Based on income and bills you entered, loan payments, expected money like the profit share, and your average spending over the last three months (bills and loans left out, since they are counted separately).")
            }
        }
        .navigationTitle("Next 12 months")
        .navigationBarTitleDisplayMode(.inline)
    }
}
