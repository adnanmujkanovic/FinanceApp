import Foundation

/// The household's money position at one moment: what is on hand, what is owed, and what it adds up to.
struct HomeBalance: Equatable {
    struct Line: Equatable, Identifiable {
        let name: String
        let fening: Int
        var id: String { name }
    }

    /// Money in cash, current accounts and prepaid cards (balances above zero).
    var onHand: [Line] = []
    /// Credit cards and overdrafts that are in use.
    var cardDebt: [Line] = []
    /// Loans still to repay.
    var loans: [Line] = []
    /// Investments, converted to BAM.
    var investmentsFening: Int = 0
    /// Homes and apartments at their estimated value (size x price per m2).
    var properties: [Line] = []
    /// What the household expects to receive each month (salaries and other regular sources).
    var monthlyIncomeFening: Int = 0
    /// Set aside in savings goals (already inside the accounts above, shown for information).
    var earmarkedFening: Int = 0
    /// What the cards in use cost per month in interest, from each card's yearly rate (0 where no rate is set).
    var monthlyInterestFening: Int = 0

    var onHandFening: Int { onHand.reduce(0) { $0 + $1.fening } }
    var cardDebtFening: Int { cardDebt.reduce(0) { $0 + $1.fening } }
    var loanFening: Int { loans.reduce(0) { $0 + $1.fening } }
    var debtFening: Int { cardDebtFening + loanFening }

    /// Cash left if every card were paid off today. Loans are long-term and not counted here.
    var freeAfterCardsFening: Int { onHandFening - cardDebtFening }
    var assetsFening: Int { onHandFening + investmentsFening }
    /// Money, investments, minus cards and loans. Property is not included.
    var netWorthFening: Int { assetsFening - debtFening }
    var propertyFening: Int { properties.reduce(0) { $0 + $1.fening } }
    /// Everything we own including property, minus everything we owe.
    var totalWorthFening: Int { netWorthFening + propertyFening }

    static func make(
        accounts: [Account], expenses: [Expense], incomes: [Income], loans: [Loan],
        sources: [IncomeSource], pots: [Pot], investmentsEurCents: Int, properties: [Property] = []
    ) -> HomeBalance {
        var b = HomeBalance()
        for a in accounts {
            let bal = MonthStats.balance(of: a, expenses: expenses, incomes: incomes)
            if bal >= 0 {
                if bal > 0 { b.onHand.append(Line(name: a.name, fening: bal)) }
            } else {
                b.cardDebt.append(Line(name: a.name, fening: -bal))
                b.monthlyInterestFening += Int((Double(-bal) * a.aprPercent / 100 / 12).rounded())
            }
        }
        b.loans = loans.filter(\.active).map { Line(name: $0.name, fening: $0.balanceFening) }
        b.properties = properties.filter { !$0.deleted }.map { Line(name: $0.name, fening: $0.valueFening) }
        b.investmentsFening = Money.bamFening(euroCents: investmentsEurCents)
        b.monthlyIncomeFening = sources.filter(\.active).reduce(0) { $0 + $1.amountFening }
        b.earmarkedFening = pots.filter { !$0.archived }.reduce(0) { $0 + $1.balanceFening }
        return b
    }
}
