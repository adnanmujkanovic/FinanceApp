import SwiftUI
import SwiftData
import Charts

/// "How much do we have right now": accounts, debts, investments and the monthly income of the whole household.
struct HomeBalanceView: View {
    @Environment(InvestmentsService.self) private var investments
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]
    @Query(filter: #Predicate<Pot> { !$0.archived }) private var pots: [Pot]
    @Query(filter: #Predicate<Property> { !$0.deleted }, sort: \Property.name) private var properties: [Property]
    @State private var showProperties = false
    @Environment(AuthService.self) private var auth
    @State private var history: NetWorthHistory?

    private var balance: HomeBalance {
        HomeBalance.make(accounts: accounts, expenses: expenses, incomes: incomes, loans: loans,
                         sources: sources, pots: pots, investmentsEurCents: investments.totalValueEurCents, properties: properties)
    }

    var body: some View {
        let b = balance
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Together we are worth").font(.subheadline).foregroundStyle(.secondary)
                    Text(Money.format(fening: b.totalWorthFening))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(b.totalWorthFening < 0 ? Color.red : Color.primary)
                    Text("Without property: \(Money.format(fening: b.netWorthFening))\nProperty is an estimate (size x price per m²).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .card()
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }

            if let pts = history?.points, pts.count >= 2 {
                Section("Trend") {
                    Chart(pts) { p in
                        LineMark(x: .value("Day", p.date), y: .value("Worth", Double(p.totalFening) / 100))
                            .interpolationMethod(.monotone)
                        AreaMark(x: .value("Day", p.date), y: .value("Worth", Double(p.totalFening) / 100))
                            .foregroundStyle(.blue.opacity(0.12))
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 140)
                }
            }

            Section {
                LabeledContent("On hand in accounts", value: Money.format(fening: b.onHandFening))
                LabeledContent("Cards owed", value: "-" + Money.format(fening: b.cardDebtFening))
                LabeledContent("Free if the cards were paid off") {
                    Text(Money.format(fening: b.freeAfterCardsFening))
                        .foregroundStyle(b.freeAfterCardsFening < 0 ? Color.red : Color.green).bold()
                }
            } header: { Text("Right now") }

            Section("Each month the household receives") {
                ForEach(sources) { s in
                    LabeledContent(s.name, value: Money.format(fening: s.amountFening))
                }
                LabeledContent("Total regular income", value: Money.format(fening: b.monthlyIncomeFening)).bold()
            }

            if !b.onHand.isEmpty {
                Section("Accounts") {
                    ForEach(b.onHand) { LabeledContent($0.name, value: Money.format(fening: $0.fening)) }
                }
            }
            if !b.cardDebt.isEmpty {
                Section("Cards in use") {
                    ForEach(b.cardDebt) { LabeledContent($0.name, value: "-" + Money.format(fening: $0.fening)) }
                    if b.monthlyInterestFening > 0 {
                        LabeledContent("Interest cost per month", value: "≈ " + Money.format(fening: b.monthlyInterestFening))
                            .foregroundStyle(.orange)
                    }
                }
            }
            if !b.loans.isEmpty {
                Section("Loans") {
                    ForEach(b.loans) { LabeledContent($0.name, value: "-" + Money.format(fening: $0.fening)) }
                }
            }
            Section {
                ForEach(b.properties) { LabeledContent($0.name, value: Money.format(fening: $0.fening)) }
                LabeledContent("Property total", value: Money.format(fening: b.propertyFening)).bold()
                // A sheet, not a push: pushing PropertiesView from inside this list loops the navigation update and hangs.
                Button("Edit properties") { showProperties = true }
            } header: { Text("Property (estimated)") }

            Section {
                LabeledContent("Investments", value: Money.format(fening: b.investmentsFening))
                if b.earmarkedFening > 0 {
                    LabeledContent("Of the above, set aside in goals", value: Money.format(fening: b.earmarkedFening))
                }
            } footer: {
                Text("Balances follow what you entered and what the bank statements showed. Investments use the last statement value.")
            }
        }
        .navigationTitle("Home balance")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await investments.refresh()
            let h = history ?? NetWorthHistory(auth: auth)
            history = h
            await h.load()
            await h.record(balance)
        }
        .sheet(isPresented: $showProperties) {
            NavigationStack {
                PropertiesView()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showProperties = false } } }
            }
        }
    }
}

/// The card at the top of the Family tab.
struct HomeBalanceCard: View {
    @Environment(InvestmentsService.self) private var investments
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]
    @Query(filter: #Predicate<Pot> { !$0.archived }) private var pots: [Pot]
    @Query(filter: #Predicate<Property> { !$0.deleted }, sort: \Property.name) private var properties: [Property]

    var body: some View {
        let b = HomeBalance.make(accounts: accounts, expenses: expenses, incomes: incomes, loans: loans,
                                 sources: sources, pots: pots, investmentsEurCents: investments.totalValueEurCents, properties: properties)
        NavigationLink { HomeBalanceView() } label: {
            VStack(alignment: .leading, spacing: 10) {
                Label("Home balance", systemImage: "house.and.flag.fill").font(.headline)
                HStack(alignment: .firstTextBaseline) {
                    Text(Money.format(fening: b.onHandFening))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("on hand").font(.subheadline).foregroundStyle(.secondary)
                }
                HStack {
                    pill("Cards owed", "-" + Money.format(fening: b.cardDebtFening), .orange)
                    pill("After cards", Money.format(fening: b.freeAfterCardsFening), b.freeAfterCardsFening < 0 ? .red : .green)
                    pill("Per month in", Money.format(fening: b.monthlyIncomeFening), .blue)
                }
            }
            .card()
        }
        .buttonStyle(.plain)
        .task { await investments.refresh() }
    }

    private func pill(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
