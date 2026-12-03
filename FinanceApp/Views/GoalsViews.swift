import SwiftUI
import SwiftData

// MARK: - Look of a goal

enum GoalStyle {
    static let colors: [(name: String, color: Color)] = [
        ("green", .green), ("blue", .blue), ("orange", .orange), ("pink", .pink),
        ("purple", .purple), ("teal", .teal), ("red", .red), ("yellow", .yellow),
    ]
    static let icons = [
        "target", "airplane", "house.fill", "car.fill", "graduationcap.fill", "gift.fill",
        "beach.umbrella.fill", "laptopcomputer", "heart.fill", "bag.fill", "camera.fill", "figure.and.child.holdinghands",
    ]

    static func color(_ name: String) -> Color {
        colors.first { $0.name == name }?.color ?? .green
    }
}

/// A rounded tile that fills from the bottom with colour as `progress` goes from 0 to 1.
struct GoalFill: View {
    let progress: Double
    let tint: Color
    var cornerRadius: CGFloat = 24

    var body: some View {
        let p = max(0, min(1, progress))
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Rectangle().fill(tint.opacity(0.14))
                Rectangle()
                    .fill(LinearGradient(colors: [tint.opacity(0.7), tint], startPoint: .top, endPoint: .bottom))
                    .frame(height: geo.size.height * p)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .animation(.easeOut(duration: 0.8), value: p)
        .accessibilityHidden(true)
    }
}

enum GoalMath {
    static func progress(_ pot: Pot) -> Double {
        guard pot.targetFening > 0 else { return 0 }
        return Double(pot.balanceFening) / Double(pot.targetFening)
    }

    /// Month the goal is reached at the planned monthly contribution, or nil without a plan.
    static func projectedFinish(_ pot: Pot, now: Date = .now, calendar: Calendar = .current) -> Date? {
        let left = pot.targetFening - pot.balanceFening
        if left <= 0 { return now }
        guard pot.monthlyContributionFening > 0 else { return nil }
        let months = Int((Double(left) / Double(pot.monthlyContributionFening)).rounded(.up))
        return calendar.date(byAdding: .month, value: months, to: now)
    }

    /// What to put aside each month to reach the deadline, or nil without one.
    static func neededPerMonth(_ pot: Pot, now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let deadline = pot.deadline else { return nil }
        let left = pot.targetFening - pot.balanceFening
        if left <= 0 { return 0 }
        let comps = calendar.dateComponents([.month], from: now, to: deadline)
        let months = max(1, (comps.month ?? 0) + 1)
        return Int((Double(left) / Double(months)).rounded(.up))
    }
}

// MARK: - All goals

struct GoalsView: View {
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]

    @State private var adding = false

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private var creditAccounts: [Account] {
        accounts.filter { $0.type == .credit || $0.type == .overdraft }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if pots.isEmpty {
                    ContentUnavailableView {
                        Label("No goals yet", systemImage: "target")
                    } description: {
                        Text("Japan, Greece, a new sofa. Add a goal and watch it fill up.")
                    } actions: {
                        Button("Add a goal") { adding = true }.buttonStyle(.borderedProminent)
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(pots) { pot in
                            NavigationLink { GoalDetailView(pot: pot) } label: { GoalTile(pot: pot) }
                                .buttonStyle(.plain)
                        }
                    }
                }

                EmergencyFundCard()

                if !creditAccounts.isEmpty || !loans.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Debts and credit").font(.headline)
                        ForEach(creditAccounts) { a in
                            let bal = MonthStats.balance(of: a, expenses: expenses, incomes: incomes)
                            let owed = max(0, -bal)
                            DebtBar(
                                title: a.name,
                                subtitle: a.overdraftLimitFening > 0
                                    ? "\(Money.format(fening: owed)) used of \(Money.format(fening: a.overdraftLimitFening))"
                                    : Money.format(fening: owed),
                                progress: a.overdraftLimitFening > 0 ? Double(owed) / Double(a.overdraftLimitFening) : 0,
                                usedMeansBad: true
                            )
                        }
                        ForEach(loans) { l in
                            DebtBar(
                                title: l.name,
                                subtitle: "\(Money.format(fening: l.balanceFening)) left of \(Money.format(fening: l.originalFening))",
                                progress: LoanMath.paidFraction(original: l.originalFening, balance: l.balanceFening),
                                usedMeansBad: false
                            )
                        }
                    }
                    .card()
                }
            }
            .padding(16)
            .readableWidth()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Goals")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add goal")
            }
        }
        .sheet(isPresented: $adding) { PotEditor(pot: nil) }
    }
}

/// Bar for debts: for a card, a full bar is bad (limit used); for a loan, a full bar is good (paid back).
struct DebtBar: View {
    let title: String
    let subtitle: String
    let progress: Double
    let usedMeansBad: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int((max(0, min(1, progress)) * 100).rounded()))%")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if usedMeansBad {
                BudgetBar(progress: progress)
            } else {
                BudgetBar(progress: min(progress, 0.79), tint: .green)
            }
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct GoalTile: View {
    let pot: Pot

    var body: some View {
        let tint = GoalStyle.color(pot.color)
        let p = GoalMath.progress(pot)
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                GoalFill(progress: p, tint: tint, cornerRadius: 18)
                VStack(spacing: 4) {
                    Image(systemName: pot.icon).font(.title2)
                    if pot.targetFening > 0 {
                        Text("\(Int((min(1, max(0, p)) * 100).rounded()))%")
                            .font(.title3.weight(.bold).monospacedDigit())
                    }
                }
                .foregroundStyle(p > 0.55 ? Color.white : tint)
            }
            .frame(height: 120)
            Text(pot.owner.isEmpty ? pot.name : "\(pot.owner): \(pot.name)").font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(pot.targetFening > 0
                 ? "\(Money.format(fening: pot.balanceFening)) of \(Money.format(fening: pot.targetFening))"
                 : Money.format(fening: pot.balanceFening))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .card()
    }
}

// MARK: - One goal

struct GoalDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var pot: Pot

    @State private var funding = false
    @State private var editing = false

    var body: some View {
        let tint = GoalStyle.color(pot.color)
        let p = GoalMath.progress(pot)
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    GoalFill(progress: p, tint: tint, cornerRadius: 32)
                    VStack(spacing: 6) {
                        Image(systemName: pot.icon).font(.system(size: 44))
                        Text(pot.targetFening > 0 ? "\(Int((min(1, max(0, p)) * 100).rounded()))%" : "–")
                            .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(Money.format(fening: pot.balanceFening)
                             + (pot.targetFening > 0 ? " of \(Money.format(fening: pot.targetFening))" : ""))
                            .font(.headline)
                    }
                    .foregroundStyle(p > 0.5 ? Color.white : tint)
                    .shadow(color: p > 0.5 ? .black.opacity(0.2) : .clear, radius: 3)
                }
                .frame(height: 340)

                Button { funding = true } label: {
                    Label("Add money", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).tint(tint)

                VStack(alignment: .leading, spacing: 10) {
                    if pot.targetFening > 0 {
                        row("Still to save", Money.format(fening: max(0, pot.targetFening - pot.balanceFening)))
                    }
                    if pot.monthlyContributionFening > 0 {
                        row("Planned each month", Money.format(fening: pot.monthlyContributionFening))
                    }
                    if let d = pot.deadline {
                        row("Deadline", d.formatted(date: .abbreviated, time: .omitted))
                        if let need = GoalMath.neededPerMonth(pot) {
                            row("Needed each month", Money.format(fening: need))
                        }
                    }
                    if let finish = GoalMath.projectedFinish(pot), pot.balanceFening < pot.targetFening {
                        row("At the planned pace", finish.formatted(.dateTime.month(.wide).year()))
                    }
                    if pot.targetFening > 0 && pot.balanceFening >= pot.targetFening {
                        Label("Goal reached", systemImage: "party.popper.fill").foregroundStyle(tint)
                    }
                }
                .card()
            }
            .padding(16)
            .readableWidth()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(pot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $funding) { FundPotSheet(pot: pot) }
        .sheet(isPresented: $editing) { PotEditor(pot: pot) }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.subheadline)
    }
}
