import SwiftUI
import SwiftData

/// A money text field bound to integer fening. Parses on every edit; invalid text leaves the value alone.
struct MoneyField: View {
    let title: String
    @Binding var fening: Int
    /// Card and overdraft balances can be negative; the keyboard then includes a minus sign.
    var allowNegative = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(allowNegative ? .numbersAndPunctuation : .decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { text = fening == 0 ? "" : Money.csv(fening: fening).replacingOccurrences(of: ".", with: ",") }
            .onChange(of: text) { _, new in
                if new.isEmpty { fening = 0 }
                else if let v = allowNegative ? Money.parseSignedFening(new) : Money.parseFening(new) { fening = v }
            }
            .onChange(of: fening) { _, new in
                // External change (e.g. synced) while not typing.
                if !focused { text = new == 0 ? "" : Money.csv(fening: new).replacingOccurrences(of: ".", with: ",") }
            }
    }
}

struct BudgetView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(sort: \PlannedPayment.dayOfMonth) private var bills: [PlannedPayment]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }, sort: \Income.receivedAt, order: .reverse)
    private var incomes: [Income]
    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]

    @State private var editingPot: Pot?
    @State private var fundingPot: Pot?
    @State private var addingPot = false
    @State private var editingBill: PlannedPayment?
    @State private var addingBill = false
    @State private var editingIncome: Income?
    @State private var addingIncome = false

    private var active: [ExpenseCategory] { categories.filter { !$0.archived } }
    private var total: Int { active.reduce(0) { $0 + $1.monthlyBudgetFening } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        InvestmentsView()
                    } label: {
                        Label("Investments", systemImage: "chart.line.uptrend.xyaxis")
                    }
                } footer: { Text("Revolut stocks and robo-advisor, from your statement.") }

                BillInboxSection(title: "Bills to pay (from email)")
                incomeSection
                IncomeSourcesSection()
                LoansSection()

                fixedCostsSection

                Section {
                    LabeledContent("Monthly budget", value: Money.format(fening: total))
                    ForEach(CategoryGroup.allCases, id: \.self) { g in
                        let sum = active.filter { $0.group == g }.reduce(0) { $0 + $1.monthlyBudgetFening }
                        HStack {
                            Circle().fill(g.color).frame(width: 10, height: 10)
                            Text(g.rawValue)
                            Spacer()
                            Text(Money.format(fening: sum)).foregroundStyle(.secondary).monospacedDigit()
                            if total > 0 {
                                Text("\(Int((Double(sum) / Double(total) * 100).rounded()))%")
                                    .font(.caption).foregroundStyle(.tertiary).frame(width: 40, alignment: .trailing)
                            }
                        }
                    }
                } header: { Text("Overview") } footer: {
                    Text("Needs, wants and savings add up to your monthly budget. Left per day is calculated from it.")
                }

                ForEach(CategoryGroup.allCases, id: \.self) { g in
                    Section(g.rawValue) {
                        ForEach(active.filter { $0.group == g }) { c in
                            HStack {
                                Label(c.name, systemImage: c.icon)
                                MoneyField(title: "0 KM", fening: Binding(
                                    get: { c.monthlyBudgetFening },
                                    set: { c.monthlyBudgetFening = $0; c.updatedAt = .now; c.needsSync = true }
                                ))
                            }
                        }
                    }
                }

                potsSection
                billsSection
            }
            .navigationTitle("Budget")
            .readableWidth(720)
            .sheet(isPresented: $addingIncome) { IncomeEditor(income: nil) }
            .sheet(item: $editingIncome) { IncomeEditor(income: $0) }
            .sheet(isPresented: $addingPot) { PotEditor(pot: nil) }
            .sheet(item: $editingPot) { PotEditor(pot: $0) }
            .sheet(item: $fundingPot) { FundPotSheet(pot: $0) }
            .sheet(isPresented: $addingBill) { BillEditor(bill: nil) }
            .sheet(item: $editingBill) { BillEditor(bill: $0) }
            .onDisappear { try? context.save(); ExpenseStore.reloadWidgets() }
        }
        .floatingAddButton()
    }

    // MARK: Fixed costs

    /// Regular income, minus the bills and loan payments that happen no matter what, is what is left to spend.
    private var fixedCostsSection: some View {
        let fixed = FixedCosts.make(sources: sources, bills: bills, loans: loans)
        let income = fixed.incomeFening, billsPerMonth = fixed.billsFening, loanPayments = fixed.loanFening
        let available = fixed.availableFening
        let gap = available - total
        return Section {
            LabeledContent("Regular income", value: Money.format(fening: income))
            if fixed.savingsFening > 0 {
                LabeledContent("Set aside for saving (not counted)", value: Money.format(fening: fixed.savingsFening))
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Planned payments (yearly ones divided by 12)", value: "-" + Money.format(fening: billsPerMonth))
            if loanPayments > 0 { LabeledContent("Loan payments", value: "-" + Money.format(fening: loanPayments)) }
            LabeledContent("Left for spending") {
                Text(Money.format(fening: available)).bold().foregroundStyle(available < 0 ? .red : .primary)
            }
            LabeledContent("Category budgets add up to", value: Money.format(fening: total))
            LabeledContent(gap >= 0 ? "Room to spare" : "Budgets are more than you have") {
                Text(Money.format(fening: abs(gap))).bold().foregroundStyle(gap >= 0 ? .green : .red)
            }
        } header: { Text("Fixed costs and what is left") } footer: {
            Text("Loans taken from salary by the employer are already out of the income, so they are not subtracted again.")
        }
    }

    // MARK: Income

    private var incomeSection: some View {
        let thisMonth = MonthStats.incomes(incomes, in: .now)
        let total = thisMonth.reduce(0) { $0 + $1.amountFening }
        return Section {
            if thisMonth.isEmpty {
                Text("No income logged this month").foregroundStyle(.secondary)
            }
            ForEach(thisMonth) { i in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.source)
                        Text(incomeSubtitle(i)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("+" + Money.format(fening: i.amountFening))
                        .monospacedDigit().foregroundStyle(Color.green)
                }
                .contentShape(Rectangle())
                .onTapGesture { editingIncome = i }
            }
            .onDelete { idx in
                for n in idx {
                    thisMonth[n].deleted = true
                    thisMonth[n].updatedAt = .now
                    thisMonth[n].needsSync = true
                }
                try? context.save()
            }
            Button("Add income", systemImage: "plus.circle") { addingIncome = true }
        } header: {
            HStack { Text("Income this month"); Spacer(); if total > 0 { Text(Money.format(fening: total)).foregroundStyle(Color.green) } }
        } footer: {
            Text("Salary and other money in. It adds to the account's balance and shows against spending on the Month screen.")
        }
    }

    private func incomeSubtitle(_ i: Income) -> String {
        var parts = [i.receivedAt.formatted(.dateTime.day().month(.abbreviated))]
        if members.count > 1, let m = members.first(where: { $0.id == i.memberID }) { parts.append(m.name) }
        return parts.joined(separator: " · ")
    }

    // MARK: Pots

    private var potsSection: some View {
        Section {
            NavigationLink { GoalsView() } label: { Label("Savings goals", systemImage: "target") }
            NavigationLink { HomeBalanceView() } label: { Label("Home balance: what we have now", systemImage: "house.and.flag.fill") }
            NavigationLink { RepayVsInvestView() } label: { Label("Repay a loan or invest?", systemImage: "scale.3d") }
            NavigationLink { SharedCostsView() } label: { Label("Shared costs: who owes whom", systemImage: "arrow.left.arrow.right") }
            NavigationLink { MonthlyReviewView() } label: { Label("Monthly review", systemImage: "doc.text.magnifyingglass") }
            NavigationLink { SubscriptionsView() } label: { Label("Subscriptions", systemImage: "arrow.triangle.2.circlepath") }
            NavigationLink { JobScenarioView() } label: { Label("Extra job: is it worth it?", systemImage: "briefcase") }
            NavigationLink { SavingsView() } label: { Label("Savings: what we put aside", systemImage: "banknote.fill") }
            NavigationLink { ForecastView() } label: { Label("Next 12 months: where the money goes", systemImage: "chart.bar.xaxis") }
            NavigationLink { ProfitPlanView() } label: { Label("Expected money (profit share)", systemImage: "banknote") }
            NavigationLink { PropertiesView() } label: { Label("Properties and their value", systemImage: "building.2") }
            ForEach(pots) { p in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(p.name, systemImage: "target")
                        Spacer()
                        Button("Fund") { fundingPot = p }.buttonStyle(.bordered).controlSize(.small)
                    }
                    if p.targetFening > 0 {
                        BudgetBar(progress: Double(p.balanceFening) / Double(p.targetFening), tint: .green)
                    }
                    Text(p.targetFening > 0
                         ? "\(Money.format(fening: p.balanceFening)) of \(Money.format(fening: p.targetFening))"
                         : Money.format(fening: p.balanceFening))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { editingPot = p }
            }
            .onDelete { idx in
                for i in idx { pots[i].archived = true; pots[i].updatedAt = .now; pots[i].needsSync = true }
            }
            Button("Add savings pot", systemImage: "plus.circle") { addingPot = true }
        } header: { Text("Savings pots") } footer: {
            Text("Funding a pot logs a \"Savings transfer\" expense, so money moved to a goal is counted as spent from the month.")
        }
    }

    // MARK: Bills

    private var billsSection: some View {
        Section {
            ForEach(bills) { b in
                let paid = PlannedMath.isPaid(b, expenses: expenses, now: .now)
                HStack {
                    VStack(alignment: .leading) {
                        Text(b.name).strikethrough(!b.active)
                        Text("\(PlannedMath.cadence(b)) · \(Money.format(fening: b.amountFening))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if paid { Chip(text: "Paid", systemImage: "checkmark", tint: .green) }
                }
                .contentShape(Rectangle())
                .onTapGesture { editingBill = b }
            }
            .onDelete { idx in
                for i in idx { bills[i].active = false; bills[i].updatedAt = .now; bills[i].needsSync = true }
                Task { await Notifications.rescheduleBillReminders(in: context) }
            }
            Button("Add planned payment", systemImage: "plus.circle") { addingBill = true }
        } header: { Text("Planned payments") } footer: {
            Text("Rent, utilities, phone, kindergarten. Turn on reminders in Settings.")
        }
    }
}

// MARK: - Editors

struct PotEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let pot: Pot?

    @State private var name = ""
    @State private var target = 0
    @State private var monthly = 0
    @State private var owner = ""
    @State private var icon = "target"
    @State private var color = "green"
    @State private var hasDeadline = false
    @State private var deadline = Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Japan)", text: $name)
                TextField("For a child? Her name (pocket money)", text: $owner)
                LabeledContent("Target") { MoneyField(title: "0 KM", fening: $target) }
                LabeledContent("Monthly contribution") { MoneyField(title: "0 KM", fening: $monthly) }
                Section("Look") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(GoalStyle.icons, id: \.self) { i in
                                Image(systemName: i)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(icon == i ? GoalStyle.color(color).opacity(0.25) : Color.secondary.opacity(0.12)))
                                    .onTapGesture { icon = i }
                            }
                        }
                    }
                    HStack(spacing: 12) {
                        ForEach(GoalStyle.colors, id: \.name) { c in
                            Circle().fill(c.color).frame(width: 28, height: 28)
                                .overlay(Circle().stroke(Color.primary, lineWidth: color == c.name ? 3 : 0))
                                .onTapGesture { color = c.name }
                        }
                    }
                }
                Section {
                    Toggle("Deadline", isOn: $hasDeadline)
                    if hasDeadline { DatePicker("Reach it by", selection: $deadline, displayedComponents: .date) }
                }
            }
            .navigationTitle(pot == nil ? "New pot" : "Edit pot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let pot {
                    name = pot.name; target = pot.targetFening; monthly = pot.monthlyContributionFening
                    icon = pot.icon; color = pot.color; owner = pot.owner
                    if let d = pot.deadline { hasDeadline = true; deadline = d }
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let pot {
            pot.name = n; pot.targetFening = target; pot.monthlyContributionFening = monthly
            pot.icon = icon; pot.color = color; pot.owner = owner.trimmingCharacters(in: .whitespaces); pot.deadline = hasDeadline ? deadline : nil
            pot.updatedAt = .now; pot.needsSync = true
        } else {
            let p = Pot(name: n, targetFening: target, monthlyContributionFening: monthly)
            p.icon = icon; p.color = color; p.owner = owner.trimmingCharacters(in: .whitespaces); p.deadline = hasDeadline ? deadline : nil
            context.insert(p)
        }
        try? context.save()
        dismiss()
    }
}

/// Moves money into a pot: adds to its balance and logs a "Savings transfer" expense.
struct FundPotSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @AppStorage("lastAccountID", store: AppGroup.defaults) private var lastAccountID = ""

    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    let pot: Pot
    @State private var amount = 0
    @State private var accountID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Amount") { MoneyField(title: "0 KM", fening: $amount) }
                    Picker("From account", selection: $accountID) {
                        ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                } footer: {
                    if pot.monthlyContributionFening > 0 {
                        Button("Use monthly contribution (\(Money.format(fening: pot.monthlyContributionFening)))") {
                            amount = pot.monthlyContributionFening
                        }
                    }
                }
            }
            .navigationTitle("Fund \(pot.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fund", action: fund).disabled(amount <= 0) }
            }
            .onAppear { accountID = UUID(uuidString: lastAccountID) ?? accounts.first?.id }
        }
        .presentationDetents([.medium])
    }

    private func fund() {
        let e = ExpenseStore.add(
            item: "Pot: \(pot.name)", amountFening: amount,
            accountID: accountID, memberID: UUID(uuidString: currentMemberID), labels: ["pot"], in: context
        )
        if let savings = categories.first(where: { $0.name == "Savings transfer" }) {
            e.categoryID = savings.id
            e.categorySource = .manual
            ExpenseStore.touch(e)
        }
        pot.balanceFening += amount
        pot.updatedAt = .now
        pot.needsSync = true
        try? context.save()
        Haptics.success()
        dismiss()
    }
}

struct BillEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    let bill: PlannedPayment?
    @State private var name = ""
    @State private var amount = 0
    @State private var day = 1
    @State private var remind = 1
    @State private var categoryID: UUID?
    @State private var accountID: UUID?
    @State private var everyMonths = 1
    @State private var anchorMonth = 1

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Rent)", text: $name)
                LabeledContent("Amount") { MoneyField(title: "0 KM", fening: $amount) }
                Picker("Repeats", selection: $everyMonths) {
                    Text("Every month").tag(1)
                    Text("Every 3 months").tag(3)
                    Text("Every 6 months").tag(6)
                    Text("Once a year").tag(12)
                }
                if everyMonths > 1 {
                    Picker(everyMonths == 12 ? "In" : "First in", selection: $anchorMonth) {
                        ForEach(1...12, id: \.self) { Text(Calendar.current.monthSymbols[$0 - 1]).tag($0) }
                    }
                }
                Stepper("Due on day \(day)", value: $day, in: 1...31)
                Stepper(remind == 0 ? "Remind on the day" : "Remind \(remind) day\(remind == 1 ? "" : "s") before", value: $remind, in: 0...14)
                Picker("Category", selection: $categoryID) {
                    Text("None").tag(UUID?.none)
                    ForEach(categories.filter { !$0.archived }) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Picker("Account", selection: $accountID) {
                    Text("None").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
            .navigationTitle(bill == nil ? "New planned payment" : "Edit planned payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || amount <= 0)
                }
            }
            .onAppear {
                if let b = bill {
                    name = b.name; amount = b.amountFening; day = b.dayOfMonth; remind = b.remindDaysBefore
                    everyMonths = b.everyMonths; anchorMonth = b.anchorMonth
                    categoryID = b.categoryID; accountID = b.accountID
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let b = bill {
            b.name = n; b.amountFening = amount; b.dayOfMonth = day; b.remindDaysBefore = remind
            b.everyMonths = everyMonths; b.anchorMonth = anchorMonth
            b.categoryID = categoryID; b.accountID = accountID; b.active = true
            b.updatedAt = .now; b.needsSync = true
        } else {
            let bill = PlannedPayment(name: n, amountFening: amount, categoryID: categoryID,
                                      accountID: accountID, dayOfMonth: day, remindDaysBefore: remind)
            bill.everyMonths = everyMonths; bill.anchorMonth = anchorMonth
            context.insert(bill)
        }
        try? context.save()
        Task { await Notifications.rescheduleBillReminders(in: context) }
        dismiss()
    }
}

struct IncomeEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @AppStorage("lastAccountID", store: AppGroup.defaults) private var lastAccountID = ""

    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]

    let income: Income?
    @State private var source = "Salary"
    @State private var amount = 0
    @State private var date = Date()
    @State private var accountID: UUID?
    @State private var memberID: UUID?
    @State private var note = ""
    @State private var oneOff = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $oneOff) {
                        Text("Regular (every month)").tag(false)
                        Text("One-time").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if oneOff {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(["Bonus", "Profit share", "Gift", "Refund", "Sale"], id: \.self) { name in
                                    Button(name) { source = name }.buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                    TextField("Source (e.g. Salary)", text: $source)
                    LabeledContent("Amount") { MoneyField(title: "0 KM", fening: $amount) }
                    DatePicker("Received", selection: $date, displayedComponents: .date)
                }
                Section {
                    Picker("Paid into", selection: $accountID) {
                        Text("None").tag(UUID?.none)
                        ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    Picker("Whose", selection: $memberID) {
                        Text("Unassigned").tag(UUID?.none)
                        ForEach(members) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    TextField("Note", text: $note)
                } footer: {
                    Text("Pick the account the money lands in so its balance stays right.")
                }
            }
            .navigationTitle(income == nil ? "Add income" : "Edit income")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(amount <= 0 || source.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let i = income {
                    source = i.source; amount = i.amountFening; date = i.receivedAt; oneOff = i.oneOff
                    accountID = i.accountID; memberID = i.memberID; note = i.note
                } else {
                    accountID = UUID(uuidString: lastAccountID) ?? accounts.first?.id
                    memberID = UUID(uuidString: currentMemberID)
                }
            }
        }
    }

    private func save() {
        let s = source.trimmingCharacters(in: .whitespaces)
        if let i = income {
            i.source = s; i.amountFening = amount; i.receivedAt = date
            i.accountID = accountID; i.memberID = memberID; i.note = note; i.oneOff = oneOff
            i.updatedAt = .now; i.needsSync = true
        } else {
            let created = Income(receivedAt: date, source: s, amountFening: amount,
                                 accountID: accountID, memberID: memberID, note: note)
            created.oneOff = oneOff
            context.insert(created)
        }
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
