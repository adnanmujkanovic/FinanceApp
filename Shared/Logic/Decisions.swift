import Foundation

/// Repay a loan early, or invest the money instead? Plain arithmetic on the user's own numbers.
enum RepayVsInvest {
    struct Result: Equatable {
        /// Interest not paid because the loan is smaller (same monthly payment, so it ends sooner).
        let interestSavedFening: Int
        /// Months saved on the loan.
        let monthsSaved: Int
        /// What the same money would earn invested over the loan's remaining life, at the chosen return.
        let investedGainFening: Int
        /// Months compared (the loan's remaining life without the lump sum).
        let horizonMonths: Int
        var repayingWins: Bool { interestSavedFening >= investedGainFening }
    }

    /// `expectedReturnPercent` is a yearly guess; `taxPercent` is taken off the investment gain.
    static func compare(
        balance: Int, aprPercent: Double, payment: Int, lumpSum: Int,
        expectedReturnPercent: Double, taxPercent: Double = 0
    ) -> Result? {
        guard lumpSum > 0, lumpSum <= balance,
              let before = LoanMath.payoff(balance: balance, aprPercent: aprPercent, payment: payment),
              let after = LoanMath.payoff(balance: balance - lumpSum, aprPercent: aprPercent, payment: payment)
        else { return nil }
        let monthly = expectedReturnPercent / 100 / 12
        let grown = Double(lumpSum) * pow(1 + monthly, Double(before.months))
        let gross = grown - Double(lumpSum)
        let net = gross > 0 ? gross * (1 - taxPercent / 100) : gross
        return Result(
            interestSavedFening: before.totalInterestFening - after.totalInterestFening,
            monthsSaved: before.months - after.months,
            investedGainFening: Int(net.rounded()),
            horizonMonths: before.months
        )
    }
}

/// How much to keep for a rainy day: a few months of what the household must pay.
enum EmergencyFund {
    /// Average monthly spending over the last three complete months, plus every active loan instalment.
    /// Loan repayments already logged as spending are left out of the average so they are not counted twice.
    static func monthlyEssentials(expenses: [Expense], loans: [Loan], now: Date = .now, calendar: Calendar = .current) -> Int {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let from = calendar.date(byAdding: .month, value: -3, to: thisMonth) else { return 0 }
        let spent = expenses
            .filter { !$0.deleted && $0.occurredAt >= from && $0.occurredAt < thisMonth && !$0.item.hasPrefix("Loan:") }
            .reduce(0) { $0 + $1.amountFening }
        let loanPayments = loans.filter(\.active).reduce(0) { $0 + $1.monthlyPaymentFening }
        return spent / 3 + loanPayments
    }

    static func target(monthlyEssentials: Int, months: Int = 3) -> Int { monthlyEssentials * months }
}

/// How the portfolio is spread across holdings.
enum PortfolioMath {
    struct Slice: Equatable, Identifiable {
        let symbol: String
        let valueCents: Int
        let share: Double
        var id: String { symbol }
    }

    static func slices(_ holdings: [(symbol: String, valueCents: Int)]) -> [Slice] {
        let total = holdings.reduce(0) { $0 + max(0, $1.valueCents) }
        guard total > 0 else { return [] }
        return holdings
            .filter { $0.valueCents > 0 }
            .sorted { $0.valueCents > $1.valueCents }
            .map { Slice(symbol: $0.symbol, valueCents: $0.valueCents, share: Double($0.valueCents) / Double(total)) }
    }

    /// A short plain warning when one holding dominates, nil when the spread looks reasonable.
    static func concentrationNote(_ slices: [Slice]) -> String? {
        guard let top = slices.first, slices.count > 0 else { return nil }
        let pct = Int((top.share * 100).rounded())
        if slices.count == 1 { return "Everything is in one holding (\(top.symbol))." }
        if top.share >= 0.4 { return "\(top.symbol) is \(pct)% of the portfolio. If it falls 30%, the whole portfolio falls about \(Int((top.share * 30).rounded()))%." }
        return nil
    }
}
