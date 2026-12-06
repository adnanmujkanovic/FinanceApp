import SwiftUI
import SwiftData

// MARK: - Income sources (salary, rent from tenants)

/// Recurring expected income. "Mark received" logs an Income entry for this month.
struct IncomeSourcesSection: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @Query(sort: \IncomeSource.dayOfMonth) private var sources: [IncomeSource]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]

    @State private var editing: IncomeSource?
    @State private var adding = false

    private var active: [IncomeSource] { sources.filter { $0.active } }

    var body: some View {
        Section {
            ForEach(active) { s in
                let received = IncomeBreakdown.isReceived(s, incomes: incomes, now: .now)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name)
                        Text("Day \(s.dayOfMonth) · \(Money.format(fening: s.amountFening))" + (s.savingsOnly ? " · savings" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if received {
                        Chip(text: "Received", systemImage: "checkmark", tint: .green)
                    } else {
                        Button("Mark received") { markReceived(s) }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { editing = s }
            }
            .onDelete { idx in
                for i in idx { active[i].active = false; active[i].updatedAt = .now; active[i].needsSync = true }
                try? context.save()
            }
            Button("Add expected income", systemImage: "plus.circle") { adding = true }
        } header: { Text("Expected income") } footer: {
            Text("Salary, and rent from each tenant. Tap Mark received when the money arrives and it is logged as income on the account you choose.")
        }
        .sheet(isPresented: $adding) { IncomeSourceEditor(source: nil) }
        .sheet(item: $editing) { IncomeSourceEditor(source: $0) }
    }

    private func markReceived(_ s: IncomeSource) {
        IncomeReceiver.receive(s, memberID: UUID(uuidString: currentMemberID), in: context)
        Haptics.success()
    }
}

struct IncomeSourceEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]

    let source: IncomeSource?
    @State private var name = ""
    @State private var amount = 0
    @State private var day = 1
    @State private var accountID: UUID?
    @State private var memberID: UUID?
    @State private var savingsOnly = false
    @State private var goalID: UUID?
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Salary, Rent: flat 1)", text: $name)
                LabeledContent("Amount") { MoneyField(title: "0 KM", fening: $amount) }
                Stepper("Expected on day \(day)", value: $day, in: 1...31)
                Picker("Paid into", selection: $accountID) {
                    Text("None").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Picker("Whose", selection: $memberID) {
                    Text("Unassigned").tag(UUID?.none)
                    ForEach(members) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Section {
                    Toggle("Savings only", isOn: $savingsOnly)
                    if savingsOnly {
                        Picker("Save into goal", selection: $goalID) {
                            Text("No goal").tag(UUID?.none)
                            ForEach(pots) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                } footer: {
                    Text("For money you want to keep, like rent. It still counts as money we have, but not as money to spend: it is left out of \"free to spend\".")
                }
            }
            .navigationTitle(source == nil ? "New expected income" : "Edit expected income")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || amount <= 0)
                }
            }
            .onAppear {
                if let s = source {
                    name = s.name; amount = s.amountFening; day = s.dayOfMonth
                    accountID = s.accountID; memberID = s.memberID; savingsOnly = s.savingsOnly; goalID = s.savingsGoalID
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let s = source {
            s.name = n; s.amountFening = amount; s.dayOfMonth = day
            s.accountID = accountID; s.memberID = memberID; s.active = true; s.savingsOnly = savingsOnly; s.savingsGoalID = savingsOnly ? goalID : nil
            s.updatedAt = .now; s.needsSync = true
        } else {
            let created = IncomeSource(name: n, amountFening: amount, dayOfMonth: day,
                                       accountID: accountID, memberID: memberID)
            created.savingsOnly = savingsOnly
            created.savingsGoalID = savingsOnly ? goalID : nil
            context.insert(created)
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Loans

@MainActor
enum LoanStore {
    static let categoryName = "Loan repayment"

    /// Logs the payment as an expense (so it counts in the month and hits the account) and lowers the loan
    /// balance by the principal part only. The category is created on first use.
    static func recordPayment(_ loan: Loan, amountFening: Int, memberID: UUID?, in context: ModelContext) {
        let principal = LoanMath.principalPortion(payment: amountFening, balance: loan.balanceFening, aprPercent: loan.aprPercent)
        let e = ExpenseStore.addManual(
            item: "Loan: \(loan.name)", amountFening: amountFening,
            accountID: loan.accountID, memberID: memberID, labels: ["loan"], in: context
        ).expense
        let cats = (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? []
        let category = cats.first { $0.name == categoryName } ?? {
            let c = ExpenseCategory(name: categoryName, group: .needs, icon: "building.columns", sortOrder: cats.count)
            context.insert(c)
            return c
        }()
        e.categoryID = category.id
        e.categorySource = .manual
        e.confidence = nil
        ExpenseStore.touch(e)

        loan.balanceFening = max(0, loan.balanceFening - principal)
        loan.updatedAt = .now
        loan.needsSync = true
        try? context.save()
        ExpenseStore.reloadWidgets()
    }

    static func isPaid(_ loan: Loan, expenses: [Expense], now: Date, calendar: Calendar = .current) -> Bool {
        let key = TextNormalizer.normalize("Loan: \(loan.name)")
        return expenses.contains {
            !$0.deleted && TextNormalizer.normalize($0.item) == key
                && calendar.isDate($0.occurredAt, equalTo: now, toGranularity: .month)
        }
    }
}

struct LoansSection: View {
    @Query(sort: \Loan.name) private var loans: [Loan]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Environment(\.modelContext) private var context

    @State private var editing: Loan?
    @State private var paying: Loan?
    @State private var adding = false

    private var active: [Loan] { loans.filter { $0.active } }

    var body: some View {
        Section {
            ForEach(active) { l in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.name).font(.body.weight(.medium))
                            if !l.lender.isEmpty { Text(l.lender).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if LoanStore.isPaid(l, expenses: expenses, now: .now) {
                            Chip(text: "Paid this month", systemImage: "checkmark", tint: .green)
                        } else if l.balanceFening > 0 {
                            Button("Record payment") { paying = l }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                    BudgetBar(progress: LoanMath.paidFraction(original: l.originalFening, balance: l.balanceFening), tint: .green)
                    HStack {
                        Text("\(Money.format(fening: l.balanceFening)) left of \(Money.format(fening: l.originalFening))")
                        Spacer()
                        Text(payoffText(l))
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { editing = l }
            }
            .onDelete { idx in
                for i in idx { active[i].active = false; active[i].updatedAt = .now; active[i].needsSync = true }
                try? context.save()
            }
            Button("Add loan", systemImage: "plus.circle") { adding = true }
        } header: { Text("Loans") } footer: {
            Text("Recording a payment logs it as spending and lowers the balance by the principal part (the payment minus that month's interest). If your bank's balance differs, edit the loan and correct it.")
        }
        .sheet(isPresented: $adding) { LoanEditor(loan: nil) }
        .sheet(item: $editing) { LoanEditor(loan: $0) }
        .sheet(item: $paying) { LoanPaymentSheet(loan: $0) }
    }

    private func payoffText(_ l: Loan) -> String {
        if l.balanceFening <= 0 { return "Paid off" }
        guard l.monthlyPaymentFening > 0 else { return "No payment set" }
        guard let p = LoanMath.payoff(balance: l.balanceFening, aprPercent: l.aprPercent, payment: l.monthlyPaymentFening) else {
            return "Payment below interest"
        }
        let end = Calendar.current.date(byAdding: .month, value: p.months, to: .now) ?? .now
        return "Done \(end.formatted(.dateTime.month(.abbreviated).year()))"
    }
}

struct LoanEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    let loan: Loan?
    @State private var name = ""
    @State private var lender = ""
    @State private var original = 0
    @State private var balance = 0
    @State private var apr = ""
    @State private var payment = 0
    @State private var day = 1
    @State private var accountID: UUID?

    @State private var fromSalary = false

    private var aprValue: Double { Double(apr.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Car loan)", text: $name)
                    TextField("Lender (e.g. Raiffeisen)", text: $lender)
                }
                Section {
                    LabeledContent("Original amount") { MoneyField(title: "0 KM", fening: $original) }
                    LabeledContent("Still owed") { MoneyField(title: "0 KM", fening: $balance) }
                    LabeledContent("Interest rate (% a year)") {
                        TextField("0", text: $apr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    LabeledContent("Monthly payment") { MoneyField(title: "0 KM", fening: $payment) }
                    Stepper("Due on day \(day)", value: $day, in: 1...31)
                    Toggle("Taken from my salary before it arrives", isOn: $fromSalary)
                    Picker("Paid from", selection: $accountID) {
                        Text("None").tag(UUID?.none)
                        ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                } footer: {
                    if let p = LoanMath.payoff(balance: balance, aprPercent: aprValue, payment: payment), balance > 0 {
                        Text("At this payment it is paid off in \(p.months) months, with about \(Money.format(fening: p.totalInterestFening)) of interest still to pay.")
                    } else if balance > 0 && payment > 0 {
                        Text("This payment does not even cover the monthly interest.")
                    }
                }
            }
            .navigationTitle(loan == nil ? "New loan" : "Edit loan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || balance < 0)
                }
            }
            .onAppear {
                if let l = loan {
                    name = l.name; lender = l.lender; original = l.originalFening; balance = l.balanceFening
                    apr = l.aprPercent == 0 ? "" : String(l.aprPercent); payment = l.monthlyPaymentFening
                    day = l.dayOfMonth; accountID = l.accountID; fromSalary = l.paidFromSalary
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let orig = max(original, balance) // never show more than 100% paid
        if let l = loan {
            l.name = n; l.lender = lender; l.originalFening = orig; l.balanceFening = balance
            l.aprPercent = aprValue; l.monthlyPaymentFening = payment; l.dayOfMonth = day
            l.accountID = accountID; l.active = true; l.paidFromSalary = fromSalary
            l.updatedAt = .now; l.needsSync = true
        } else {
            let created = Loan(name: n, lender: lender, originalFening: orig, balanceFening: balance,
                               aprPercent: aprValue, monthlyPaymentFening: payment, dayOfMonth: day, accountID: accountID)
            created.paidFromSalary = fromSalary
            context.insert(created)
        }
        try? context.save()
        dismiss()
    }
}

struct LoanPaymentSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    let loan: Loan
    @State private var amount = 0

    private var interest: Int { LoanMath.interestPortion(balance: loan.balanceFening, aprPercent: loan.aprPercent) }
    private var principal: Int { LoanMath.principalPortion(payment: amount, balance: loan.balanceFening, aprPercent: loan.aprPercent) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Payment") { MoneyField(title: "0 KM", fening: $amount) }
                    if loan.monthlyPaymentFening > 0 {
                        Button("Use monthly payment (\(Money.format(fening: loan.monthlyPaymentFening)))") {
                            amount = loan.monthlyPaymentFening
                        }
                    }
                } footer: {
                    if amount > 0 {
                        Text("Interest this month about \(Money.format(fening: min(interest, amount))). Takes \(Money.format(fening: principal)) off the balance, leaving \(Money.format(fening: max(0, loan.balanceFening - principal))).")
                    }
                }
            }
            .navigationTitle("Pay \(loan.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Record") {
                        LoanStore.recordPayment(loan, amountFening: amount, memberID: UUID(uuidString: currentMemberID), in: context)
                        Haptics.success()
                        dismiss()
                    }.disabled(amount <= 0)
                }
            }
            .onAppear { if loan.monthlyPaymentFening > 0 { amount = loan.monthlyPaymentFening } }
        }
        .presentationDetents([.medium])
    }
}
