import SwiftUI
import SwiftData

/// Money we expect but do not have yet (company profit share, a bonus) and a suggested way to spend it.
struct ProfitPlanView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Expectation> { !$0.deleted }, sort: \Expectation.expectedAt) private var items: [Expectation]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]

    @State private var editing: Expectation?
    @State private var adding = false

    private var open: [Expectation] { items.filter { !$0.received } }
    private var expectedFening: Int { open.reduce(0) { $0 + $1.amountFening } }

    private var cardDebt: Int {
        accounts.map { MonthStats.balance(of: $0, expenses: expenses, incomes: incomes) }.filter { $0 < 0 }.reduce(0) { $0 - $1 }
    }
    private var monthlyOut: Int { max(sources.reduce(0) { $0 + $1.amountFening } / 2, 0) }

    /// Cards first, then a buffer of three months of living costs, then the rest to the loan and investing.
    private var plan: [(String, Int, String)] {
        var left = expectedFening
        var out: [(String, Int, String)] = []
        func take(_ name: String, _ want: Int, _ why: String) {
            let amount = min(max(want, 0), left)
            if amount > 0 { out.append((name, amount, why)); left -= amount }
        }
        take("Pay off the cards", cardDebt, "Cards cost the most in interest.")
        take("Emergency buffer", monthlyOut * 3, "About three months of living costs, kept in cash.")
        let loanBalance = loans.reduce(0) { $0 + $1.balanceFening }
        take("Pay down the loan", min(loanBalance, left / 2), "Half of what is left. Guaranteed saving.")
        take("Invest", left, "The rest, long term.")
        return out
    }

    var body: some View {
        List {
            Section {
                ForEach(items) { x in
                    Button { editing = x } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.title).foregroundStyle(.primary)
                                if let d = x.expectedAt {
                                    Text("Expected \(d.formatted(date: .abbreviated, time: .omitted))" + (x.received ? " · received" : ""))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(Money.format(fening: x.amountFening)).monospacedDigit()
                                .foregroundStyle(x.received ? .secondary : .primary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { x.deleted = true; touch(x) } label: { Label("Delete", systemImage: "trash") }
                        if !x.received { Button { x.received = true; touch(x) } label: { Label("Received", systemImage: "checkmark") }.tint(.green) }
                    }
                }
                if items.isEmpty { Text("Nothing expected yet.").foregroundStyle(.secondary) }
            } header: { Text("Expected") } footer: {
                Text("After tax. Swipe right to mark one as received (then add it as income on the account it landed in).")
            }

            if expectedFening > 0 {
                Section {
                    ForEach(plan, id: \.0) { step in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(step.0).bold(); Spacer(); Text(Money.format(fening: step.1)).monospacedDigit() }
                            Text(step.2).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Suggested use of \(Money.format(fening: expectedFening))") } footer: {
                    Text("A starting point from what you owe today, not advice. Change the order if your priorities differ.")
                }
            }
        }
        .navigationTitle("Expected money")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add expected money") } }
        .sheet(isPresented: $adding) { ExpectationEditor(item: nil) }
        .sheet(item: $editing) { ExpectationEditor(item: $0) }
    }

    private func touch(_ x: Expectation) { x.updatedAt = .now; x.needsSync = true; try? context.save() }
}

struct ExpectationEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let item: Expectation?

    @State private var title = ""
    @State private var amount = 0
    @State private var hasDate = true
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                TextField("What (e.g. Company profit share)", text: $title)
                LabeledContent("Amount after tax") { MoneyField(title: "0 KM", fening: $amount) }
                Toggle("Expected date", isOn: $hasDate)
                if hasDate { DatePicker("Date", selection: $date, displayedComponents: .date) }
            }
            .navigationTitle(item == nil ? "Expected money" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || amount <= 0)
                }
            }
            .onAppear {
                guard let x = item else { return }
                title = x.title; amount = x.amountFening
                hasDate = x.expectedAt != nil; date = x.expectedAt ?? .now
            }
        }
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces)
        if let x = item {
            x.title = t; x.amountFening = amount; x.expectedAt = hasDate ? date : nil
            x.updatedAt = .now; x.needsSync = true
        } else {
            context.insert(Expectation(title: t, amountFening: amount, expectedAt: hasDate ? date : nil))
        }
        try? context.save()
        dismiss()
    }
}
