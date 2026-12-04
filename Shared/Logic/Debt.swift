import Foundation

enum LoanMath {
    static func monthlyRate(aprPercent: Double) -> Double { aprPercent / 100 / 12 }

    /// One month's interest on the outstanding balance, in fening.
    static func interestPortion(balance: Int, aprPercent: Double) -> Int {
        Int((Double(max(0, balance)) * monthlyRate(aprPercent: aprPercent)).rounded())
    }

    /// What a payment takes off the balance: the payment minus that month's interest, never below 0 or above the balance.
    static func principalPortion(payment: Int, balance: Int, aprPercent: Double) -> Int {
        let interest = interestPortion(balance: balance, aprPercent: aprPercent)
        return min(max(0, balance), max(0, payment - interest))
    }

    struct Payoff: Equatable {
        let months: Int
        let totalInterestFening: Int
    }

    /// Month-by-month simulation at a fixed payment. Nil when the payment never covers the interest.
    static func payoff(balance: Int, aprPercent: Double, payment: Int) -> Payoff? {
        guard balance > 0 else { return Payoff(months: 0, totalInterestFening: 0) }
        guard payment > 0 else { return nil }
        var b = balance
        var months = 0
        var interestTotal = 0
        while b > 0 && months < 1200 {
            let interest = interestPortion(balance: b, aprPercent: aprPercent)
            if payment <= interest { return nil }
            interestTotal += interest
            b = b + interest - min(payment, b + interest)
            months += 1
        }
        return b == 0 ? Payoff(months: months, totalInterestFening: interestTotal) : nil
    }

    /// Share already paid back, 0...1.
    static func paidFraction(original: Int, balance: Int) -> Double {
        guard original > 0 else { return 0 }
        return min(1, max(0, Double(original - balance) / Double(original)))
    }
}

enum IncomeBreakdown {
    /// Income per source name for a month, largest first. Names are matched ignoring case and spacing.
    static func bySource(_ list: [Income], in month: Date, calendar: Calendar = .current) -> [(source: String, total: Int)] {
        var totals: [String: (display: String, total: Int)] = [:]
        for i in MonthStats.incomes(list, in: month, calendar: calendar) {
            let key = TextNormalizer.normalize(i.source)
            let cur = totals[key] ?? (i.source.trimmingCharacters(in: .whitespaces), 0)
            totals[key] = (cur.display, cur.total + i.amountFening)
        }
        return totals.values.map { ($0.display, $0.total) }.sorted { $0.total > $1.total }
    }

    /// True when an income with the same name as the source was received in the month.
    static func isReceived(_ source: IncomeSource, incomes: [Income], now: Date, calendar: Calendar = .current) -> Bool {
        let key = TextNormalizer.normalize(source.name)
        return MonthStats.incomes(incomes, in: now, calendar: calendar)
            .contains { TextNormalizer.normalize($0.source) == key }
    }
}
