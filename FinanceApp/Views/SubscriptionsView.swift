import SwiftUI
import SwiftData

/// Everything that is paid on repeat: what is already planned, and what the history says comes back every month.
struct SubscriptionsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }, sort: \PlannedPayment.name) private var planned: [PlannedPayment]
    @State private var dismissed = Set<String>()

    private var candidates: [SubscriptionDetector.Candidate] {
        SubscriptionDetector.find(expenses: expenses, planned: planned).filter { !dismissed.contains($0.id) }
    }
    private var plannedMonthly: Int { planned.reduce(0) { $0 + PlannedMath.monthlyEquivalent($1) } }

    var body: some View {
        List {
            Section {
                LabeledContent("Planned payments per month", value: Money.format(fening: plannedMonthly))
                LabeledContent("Per year", value: Money.format(fening: plannedMonthly * 12))
            }

            Section {
                ForEach(candidates) { c in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(c.name).font(.body.weight(.medium))
                            Spacer()
                            Text(Money.format(fening: c.amountFening)).monospacedDigit()
                        }
                        Text("In \(c.months) of the last 6 months · about \(Money.format(fening: c.yearlyFening)) a year")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Add as planned payment") { add(c) }.buttonStyle(.borderedProminent).controlSize(.small)
                            Button("Not a subscription") { dismissed.insert(c.id) }.buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
                if candidates.isEmpty { Text("Nothing new found.").foregroundStyle(.secondary) }
            } header: { Text("Found in your spending") } footer: {
                Text("Items paid about once a month at nearly the same amount. Adding one makes it a planned payment, so it shows in your fixed costs and reminders.")
            }

            Section("Planned payments") {
                ForEach(planned) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                            Text(PlannedMath.cadence(p)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Money.format(fening: p.amountFening)).monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Subscriptions")
    }

    private func add(_ c: SubscriptionDetector.Candidate) {
        let p = PlannedPayment(name: c.name, amountFening: c.amountFening, categoryID: c.categoryID,
                               accountID: c.accountID, dayOfMonth: c.dayOfMonth, remindDaysBefore: 1)
        context.insert(p)
        try? context.save()
        Haptics.success()
    }
}
