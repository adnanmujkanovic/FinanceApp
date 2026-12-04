import Foundation

/// What is left each month after the costs that happen no matter what.
struct FixedCosts: Equatable {
    var incomeFening = 0
    /// Income marked "savings only" (such as rent): kept, not counted as money to spend.
    var savingsFening = 0
    var billsFening = 0
    var loanFening = 0
    var availableFening: Int { incomeFening - billsFening - loanFening }

    /// Yearly bills count 1/12. Loans the employer takes from salary are already out of the income.
    static func make(sources: [IncomeSource], bills: [PlannedPayment], loans: [Loan]) -> FixedCosts {
        FixedCosts(
            incomeFening: sources.filter { $0.active && !$0.savingsOnly }.reduce(0) { $0 + $1.amountFening },
            savingsFening: sources.filter { $0.active && $0.savingsOnly }.reduce(0) { $0 + $1.amountFening },
            billsFening: bills.filter(\.active).reduce(0) { $0 + PlannedMath.monthlyEquivalent($1) },
            loanFening: loans.filter { $0.active && !$0.paidFromSalary && $0.balanceFening > 0 }.reduce(0) { $0 + $1.monthlyPaymentFening }
        )
    }
}

/// A rough 12-month look ahead of the money that is free (accounts minus cards).
enum Forecast {
    struct Month: Identifiable, Equatable {
        let start: Date
        let inFening: Int
        let outFening: Int
        let endFening: Int
        var id: Date { start }
    }

    /// Average monthly spending over the last three full months, leaving out transfers, bills and loan payments
    /// (those are counted on their own).
    static func variableAverage(expenses: [Expense], loans: [Loan], now: Date, calendar: Calendar = .current) -> Int {
        let loanKeys = loans.map { TextNormalizer.normalize($0.name) }.filter { !$0.isEmpty }
        var total = 0
        for back in 1...3 {
            guard let month = calendar.date(byAdding: .month, value: -back, to: now) else { continue }
            for e in MonthStats.entries(expenses, in: month, calendar: calendar) {
                let labels = e.labels.map { $0.lowercased() }
                if labels.contains("bill") || labels.contains("loan") { continue }
                let item = TextNormalizer.normalize(e.item)
                if loanKeys.contains(where: { item.contains($0) }) { continue }
                total += e.amountFening
            }
        }
        return total / 3
    }

    static func months(
        now: Date, startFening: Int, sources: [IncomeSource], bills: [PlannedPayment], loans: [Loan],
        expectations: [Expectation], variableFening: Int, count: Int = 12, calendar: Calendar = .current
    ) -> [Month] {
        var balance = startFening
        var out: [Month] = []
        let today = calendar.component(.day, from: now)
        let daysInThis = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        for offset in 0..<count {
            guard let month = calendar.date(byAdding: .month, value: offset, to: now),
                  let start = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) else { continue }
            let first = offset == 0
            var incoming = 0
            var outgoing = 0
            for s in sources where s.active && (!first || s.dayOfMonth >= today) { incoming += s.amountFening }
            for p in bills where p.active && PlannedMath.occurs(p, inMonthOf: month, calendar: calendar) && (!first || p.dayOfMonth >= today) {
                outgoing += p.amountFening
            }
            for l in loans where l.active && !l.paidFromSalary && l.balanceFening > 0 && (!first || l.dayOfMonth >= today) {
                outgoing += min(l.monthlyPaymentFening, l.balanceFening)
            }
            for x in expectations where !x.deleted && !x.received {
                if let d = x.expectedAt, calendar.isDate(d, equalTo: month, toGranularity: .month) { incoming += x.amountFening }
            }
            let remaining = first ? Double(daysInThis - today + 1) / Double(daysInThis) : 1
            outgoing += Int((Double(variableFening) * remaining).rounded())
            balance += incoming - outgoing
            out.append(Month(start: start, inFening: incoming, outFening: outgoing, endFening: balance))
        }
        return out
    }
}
