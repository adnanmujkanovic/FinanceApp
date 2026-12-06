import SwiftUI
import SwiftData

/// Logs an expected income as received. Savings-only income (rent, say) also fills its savings goal.
@MainActor
enum IncomeReceiver {
    static func receive(_ s: IncomeSource, memberID: UUID?, in context: ModelContext) {
        var note = ""
        if s.savingsOnly, let goalID = s.savingsGoalID {
            let pots = (try? context.fetch(FetchDescriptor<Pot>())) ?? []
            if let pot = pots.first(where: { $0.id == goalID && !$0.archived }) {
                pot.balanceFening += s.amountFening
                pot.updatedAt = .now
                pot.needsSync = true
                note = "Saved to \(pot.name)"
            }
        }
        context.insert(Income(source: s.name, amountFening: s.amountFening, accountID: s.accountID,
                              memberID: s.memberID ?? memberID, note: note))
        try? context.save()
    }
}

/// What the household puts aside: income marked "savings only", where it goes, and how long goals take.
struct SavingsView: View {
    @Query(filter: #Predicate<IncomeSource> { $0.active }, sort: \IncomeSource.name) private var sources: [IncomeSource]
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]

    private var saving: [IncomeSource] { sources.filter(\.savingsOnly) }
    private var perMonth: Int { saving.reduce(0) { $0 + $1.amountFening } }

    private func savedThisYear(_ s: IncomeSource) -> Int {
        let key = TextNormalizer.normalize(s.name)
        return incomes.filter {
            TextNormalizer.normalize($0.source) == key
                && Calendar.current.isDate($0.receivedAt, equalTo: .now, toGranularity: .year)
        }.reduce(0) { $0 + $1.amountFening }
    }

    /// Months until a goal is full if everything that feeds it keeps arriving.
    private func monthsToGoal(_ pot: Pot) -> Int? {
        let feed = saving.filter { $0.savingsGoalID == pot.id }.reduce(0) { $0 + $1.amountFening }
        guard feed > 0, pot.targetFening > pot.balanceFening else { return nil }
        let left = pot.targetFening - pot.balanceFening
        return (left + feed - 1) / feed
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Put aside every month").font(.subheadline).foregroundStyle(.secondary)
                    Text(Money.format(fening: perMonth))
                        .font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.green)
                    Text("About \(Money.format(fening: perMonth * 12)) a year")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(saving) { s in
                    let goal = pots.first { $0.id == s.savingsGoalID }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(s.name); Spacer(); Text(Money.format(fening: s.amountFening)).monospacedDigit() }
                        Text((goal.map { "Goes to \($0.name)" } ?? "Not tied to a goal") + " · saved this year \(Money.format(fening: savedThisYear(s)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if saving.isEmpty {
                    Text("Nothing is marked as savings yet. Open an expected income (Budget → Expected income), for example a rent, and turn on Savings only.")
                        .foregroundStyle(.secondary)
                }
            } header: { Text("What is saved") }

            if !pots.isEmpty {
                Section("Goals") {
                    ForEach(pots) { pot in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(pot.name); Spacer(); Text(Money.format(fening: pot.balanceFening)).monospacedDigit() }
                            if pot.targetFening > 0 {
                                BudgetBar(progress: Double(pot.balanceFening) / Double(pot.targetFening), tint: .green)
                                if let m = monthsToGoal(pot) {
                                    Text("Target \(Money.format(fening: pot.targetFening)) · about \(m) month\(m == 1 ? "" : "s") at this pace")
                                        .font(.caption).foregroundStyle(.secondary)
                                } else {
                                    Text("Target \(Money.format(fening: pot.targetFening))").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Savings")
    }
}
