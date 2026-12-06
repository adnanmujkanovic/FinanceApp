import SwiftUI
import SwiftData

/// "Is the extra job worth it?" Put in the pay and the hours and see what it does to the household's money.
struct JobScenarioView: View {
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }) private var bills: [PlannedPayment]

    @AppStorage("job.amountEur") private var amountEur = 4000.0
    @AppStorage("job.afterTax") private var afterTax = false
    @AppStorage("job.taxPercent") private var taxPercent = 10.0
    @AppStorage("job.hoursPerWeek") private var hoursPerWeek = 20.0
    @AppStorage("job.monthlyCostsEur") private var costsEur = 0.0

    /// Net per month in euros: tax comes off a gross figure; costs (accountant, tools, travel) always come off.
    private var netEur: Double {
        let afterTaxEur = afterTax ? amountEur : amountEur * (1 - taxPercent / 100)
        return max(afterTaxEur - costsEur, 0)
    }
    private var netFening: Int { Int((netEur * Money.bamPerEuro * 100).rounded()) }
    private var hoursPerMonth: Double { hoursPerWeek * 52 / 12 }
    private var perHourEur: Double { hoursPerMonth > 0 ? netEur / hoursPerMonth : 0 }

    private var fixed: FixedCosts { FixedCosts.make(sources: sources, bills: bills, loans: loans) }

    var body: some View {
        Form {
            Section {
                LabeledContent("Pay per month (EUR)") {
                    TextField("0", value: $amountEur, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Toggle("That is already after tax", isOn: $afterTax)
                if !afterTax {
                    LabeledContent("Tax (%)") {
                        TextField("10", value: $taxPercent, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                }
                LabeledContent("Costs per month (EUR)") {
                    TextField("0", value: $costsEur, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Hours per week") {
                    TextField("20", value: $hoursPerWeek, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            } header: { Text("The job") } footer: {
                Text("Costs: accountant, tools, travel, anything you pay to do this work.")
            }

            Section("What you keep") {
                LabeledContent("Per month", value: "€" + netEur.formatted(.number.precision(.fractionLength(0))))
                LabeledContent("In KM", value: Money.format(fening: netFening))
                LabeledContent("Per year", value: Money.format(fening: netFening * 12))
                LabeledContent("Per hour worked", value: "€" + perHourEur.formatted(.number.precision(.fractionLength(1))))
            }

            Section {
                LabeledContent("Free to spend now", value: Money.format(fening: fixed.availableFening))
                LabeledContent("Free to spend with the job") {
                    Text(Money.format(fening: fixed.availableFening + netFening)).bold().foregroundStyle(.green)
                }
                let loanLeft = loans.reduce(0) { $0 + $1.balanceFening }
                if loanLeft > 0 && netFening > 0 {
                    let months = (loanLeft + netFening - 1) / netFening
                    LabeledContent("Months to clear all loans with it alone", value: "\(months)")
                }
            } header: { Text("What it changes at home") } footer: {
                Text("A comparison only. Whether it is worth it also depends on what the hours cost you: sleep, the girls, weekends. Compare the per-hour figure with what an hour at home is worth to you.")
            }
        }
        .navigationTitle("Extra job: worth it?")
        .navigationBarTitleDisplayMode(.inline)
    }
}
