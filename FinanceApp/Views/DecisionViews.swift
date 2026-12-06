import SwiftUI
import SwiftData

/// "Should I repay this loan early, or invest the money?" with the household's real loans.
struct RepayVsInvestView: View {
    @Query(filter: #Predicate<Loan> { $0.active }, sort: \Loan.name) private var loans: [Loan]

    @State private var loanID: UUID?
    @State private var lump = 100_000          // fening
    @State private var returnText = "6"
    @State private var taxText = "0"

    private var loan: Loan? { loans.first { $0.id == loanID } ?? loans.first }
    private var ret: Double { Double(returnText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var tax: Double { Double(taxText.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        Form {
            if loans.isEmpty {
                Text("Add a loan first (Budget tab → Loans).").foregroundStyle(.secondary)
            } else if let l = loan {
                Section("The loan") {
                    Picker("Loan", selection: Binding(get: { loanID ?? l.id }, set: { loanID = $0 })) {
                        ForEach(loans) { Text($0.name).tag($0.id) }
                    }
                    LabeledContent("Still owed", value: Money.format(fening: l.balanceFening))
                    LabeledContent("Interest rate", value: String(format: "%.2f%% a year", l.aprPercent))
                    LabeledContent("Monthly payment", value: Money.format(fening: l.monthlyPaymentFening))
                }
                Section {
                    LabeledContent("Money to place") { MoneyField(title: "0 KM", fening: $lump) }
                    LabeledContent("Expected return (% a year)") {
                        TextField("6", text: $returnText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Tax on gains (%)") {
                        TextField("0", text: $taxText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } header: { Text("Your idea") } footer: {
                    Text("The return is a guess, and a real one can be negative. Paying off a loan is a sure \(String(format: "%.2f", l.aprPercent))% saved.")
                }
                Section("Result") { result(for: l) }
            }
        }
        .navigationTitle("Repay or invest?")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func result(for l: Loan) -> some View {
        if let r = RepayVsInvest.compare(balance: l.balanceFening, aprPercent: l.aprPercent, payment: l.monthlyPaymentFening,
                                         lumpSum: lump, expectedReturnPercent: ret, taxPercent: tax) {
            LabeledContent("Repay: interest you skip", value: Money.format(fening: r.interestSavedFening))
            LabeledContent("Repay: loan ends sooner by", value: "\(r.monthsSaved) months")
            LabeledContent("Invest: expected gain in \(r.horizonMonths) months", value: Money.format(fening: r.investedGainFening))
            Label(r.repayingWins
                  ? "Repaying comes out ahead, and it is guaranteed."
                  : "Investing could come out ahead, but only if the return is really reached. Repaying is the safe option.",
                  systemImage: r.repayingWins ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(r.repayingWins ? .green : .orange)
        } else {
            Text("Enter an amount that is more than 0 and not more than what you owe, and check the loan has a payment set.")
                .foregroundStyle(.secondary)
        }
    }
}

/// One-tap emergency fund goal, sized to what the household must pay each month.
struct EmergencyFundCard: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Pot> { !$0.archived }) private var pots: [Pot]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]

    @State private var months = 3

    private var existing: Pot? { pots.first { $0.name.lowercased().contains("emergency") } }

    var body: some View {
        let need = EmergencyFund.monthlyEssentials(expenses: expenses, loans: loans)
        let target = EmergencyFund.target(monthlyEssentials: need, months: months)
        VStack(alignment: .leading, spacing: 10) {
            Label("Emergency fund", systemImage: "shield.fill").font(.headline)
            if let pot = existing {
                Text("You have a goal for it: \(Money.format(fening: pot.balanceFening)) saved of \(Money.format(fening: pot.targetFening)).")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if need > 0 {
                Text("About \(Money.format(fening: need)) goes out each month on spending and loan payments. \(months) months of that is \(Money.format(fening: target)).")
                    .font(.subheadline)
                Stepper("Months to cover: \(months)", value: $months, in: 1...12)
                Button("Create the goal") {
                    let pot = Pot(name: "Emergency fund", targetFening: target)
                    pot.icon = "shield.fill"
                    pot.color = "blue"
                    context.insert(pot)
                    try? context.save()
                    Haptics.success()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Not enough spending history yet to size it.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

/// How the investments are spread, with a plain warning when one holding dominates.
struct AllocationSection: View {
    let positions: [InvestmentsService.Position]

    private var slices: [PortfolioMath.Slice] {
        PortfolioMath.slices(positions.map { ($0.symbol, $0.valueEurCents ?? $0.costEurCents) })
    }

    var body: some View {
        if slices.count > 0 {
            Section {
                ForEach(slices) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(s.symbol).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int((s.share * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                        }
                        BudgetBar(progress: s.share, tint: s.share >= 0.4 ? .orange : .blue)
                    }
                }
                if let note = PortfolioMath.concentrationNote(slices) {
                    Label(note, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.footnote)
                }
            } header: { Text("How it is spread") } footer: {
                Text("Spreading money over more holdings lowers the damage when one of them falls. This is general information, not advice to buy or sell.")
            }
        }
    }
}
