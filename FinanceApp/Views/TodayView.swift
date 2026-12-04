import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(SyncEngine.self) private var sync
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @AppStorage("hideMoney", store: AppGroup.defaults) private var hideMoney = false

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }, sort: \PlannedPayment.dayOfMonth)
    private var bills: [PlannedPayment]

    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var incomeSources: [IncomeSource]

    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var familyEvents: [FamilyEvent]
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted && !$0.done }, sort: \FamilyTask.title) private var openTasks: [FamilyTask]
    @Query(filter: #Predicate<ShoppingItem> { !$0.deleted && !$0.bought }, sort: \ShoppingItem.name) private var toBuy: [ShoppingItem]

    @State private var editing: Expense?
    @State private var phone = PhoneCalendars()

    private var calendar: Calendar { .current }

    private var todays: [Expense] {
        let list = expenses.filter { calendar.isDateInToday($0.occurredAt) && !$0.isTransfer }
        // "Check" entries first, then newest.
        return list.sorted { a, b in
            if a.needsCheck != b.needsCheck { return a.needsCheck }
            return a.occurredAt > b.occurredAt
        }
    }

    private var monthBudget: Int {
        categories.filter { !$0.archived }.reduce(0) { $0 + $1.monthlyBudgetFening }
    }
    private var spentToday: Int { todays.reduce(0) { $0 + $1.amountFening } }
    private var spentMonth: Int { MonthStats.entries(expenses, in: .now).reduce(0) { $0 + $1.amountFening } }
    /// Income minus bills and loans, minus what was spent so far this month. Nil until income is entered.
    private var freeToSpend: Int? {
        let fixed = FixedCosts.make(sources: incomeSources, bills: bills, loans: loans)
        guard fixed.incomeFening > 0 else { return nil }
        // Bills and loan payments are already inside the fixed costs, so leave them out of what was spent.
        let fixedKeys = bills.map { TextNormalizer.normalize($0.name) } + loans.map { TextNormalizer.normalize($0.name) }
        let variable = MonthStats.entries(expenses, in: .now).filter { e in
            let labels = e.labels.map { $0.lowercased() }
            if labels.contains("bill") || labels.contains("loan") { return false }
            let item = TextNormalizer.normalize(e.item)
            return !fixedKeys.contains { !$0.isEmpty && item.contains($0) }
        }.reduce(0) { $0 + $1.amountFening }
        return fixed.availableFening - variable
    }
    private var daysLeft: Int { BudgetMath.daysRemaining(in: .now, today: .now) }

    private var allowance: Int {
        BudgetMath.dailyAllowance(budgetFening: monthBudget, spentBeforeTodayFening: spentMonth - spentToday, daysRemaining: daysLeft)
    }
    private var leftToday: Int { allowance - spentToday }

    /// Unpaid bills due in the next 7 days.
    private var dueBills: [PlannedPayment] {
        bills.filter {
            PlannedMath.isDueSoon($0, within: 7, now: .now)
                && !PlannedMath.isPaid($0, expenses: expenses, now: .now)
        }
    }

    // MARK: Family day

    private var startOfToday: Date { calendar.startOfDay(for: .now) }
    private var endOfToday: Date { calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday }

    /// Everything on today: our own events plus the phone calendars the family chose.
    private var todaysEvents: [CalItem] {
        var all = familyEvents
            .filter { $0.startsAt < endOfToday && ($0.endsAt ?? $0.startsAt) >= startOfToday }
            .map { CalItem(own: $0, members: members) }
        all += phone.events(from: startOfToday, to: endOfToday)
        return all.sorted { a, b in
            if a.allDay != b.allDay { return a.allDay }
            return a.start < b.start
        }
    }

    /// Open tasks, the ones due today or late first.
    private var tasksToShow: [FamilyTask] {
        openTasks.sorted { a, b in
            let da = a.dueAt ?? .distantFuture, db = b.dueAt ?? .distantFuture
            return da == db ? a.title < b.title : da < db
        }
    }
    private var dueNowCount: Int { openTasks.filter { ($0.dueAt ?? .distantFuture) < endOfToday }.count }

    private func eventTime(_ i: CalItem) -> String {
        i.allDay ? "All day" : i.start.formatted(date: .omitted, time: .shortened)
    }

    // MARK: Timeline

    /// Today's events in time order, then the bills due soon, each on one line with its own action.
    @ViewBuilder private var dayTimeline: some View {
        Section {
            if todaysEvents.isEmpty && (hideMoney || dueBills.isEmpty) {
                TimelineRow(time: "Today") {
                    Label("Nothing planned today", systemImage: "calendar").foregroundStyle(Palette.muted)
                }
                .listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
            }
            ForEach(todaysEvents) { i in
                TimelineRow(time: i.allDay ? "All day" : i.start.formatted(date: .omitted, time: .shortened), tint: i.tint) {
                    NavigationLink { FamilyCalendarView() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: i.symbol).foregroundStyle(i.tint).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(i.title).font(.subheadline.weight(.bold))
                                    ForEach(i.kids, id: \.self) { MemberDot(name: $0, size: 18) }
                                }
                                let detail = [i.kids.joined(separator: ", "), i.driver.map { "\($0) takes them" } ?? "", i.pickup.map { "\($0) brings them home" } ?? "", i.location]
                                    .filter { !$0.isEmpty }.joined(separator: " · ")
                                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(2) }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
            }
            if !hideMoney {
                ForEach(dueBills) { b in
                    TimelineRow(time: "Due", tint: Palette.terracotta) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.name).font(.subheadline.weight(.bold))
                                Text("\(PlannedMath.cadence(b)) · \(Money.format(fening: b.amountFening))")
                                    .font(.caption).foregroundStyle(Palette.muted)
                            }
                            Spacer(minLength: 4)
                            Button {
                                BillStore.markPaid(b, memberID: UUID(uuidString: currentMemberID), in: context)
                                Haptics.success()
                            } label: {
                                Text("Paid").font(.footnote.weight(.heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .glassSurface(Capsule(), tint: Palette.terracotta, interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                }
            }
        } header: { Label("Your day", systemImage: "clock").foregroundStyle(Palette.muted) }
    }

    @ViewBuilder private var familyDay: some View {
        dayTimeline

        Section {
            if openTasks.isEmpty {
                NavigationLink { FamilyTasksView() } label: {
                    Label("No tasks pending", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                }
            }
            ForEach(tasksToShow.prefix(4)) { t in
                NavigationLink { FamilyTasksView() } label: {
                    HStack {
                        Text(t.title)
                        Spacer()
                        if !t.assignee.isEmpty { HStack(spacing: 4) { MemberDot(name: t.assignee, size: 16); Text(t.assignee).font(.caption).foregroundStyle(.secondary) } }
                        if let due = t.dueAt, due < startOfToday {
                            Text("late").font(.caption2.weight(.bold)).foregroundStyle(.red)
                        }
                    }
                }
            }
            if openTasks.count > 4 {
                NavigationLink { FamilyTasksView() } label: {
                    Text("\(openTasks.count - 4) more").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Label(openTasks.isEmpty ? "Tasks" : "Tasks · \(openTasks.count) pending" + (dueNowCount > 0 ? " · \(dueNowCount) due" : ""),
                  systemImage: "checklist")
        }

        Section {
            NavigationLink { ShoppingListView() } label: {
                if toBuy.isEmpty {
                    Label("Nothing to buy", systemImage: "cart").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(toBuy.count) to buy").font(.body.weight(.semibold))
                        Text(toBuy.prefix(6).map(\.name).joined(separator: ", ") + (toBuy.count > 6 ? " …" : ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        } header: { Label("Shopping", systemImage: "cart") }
    }

    var body: some View {
        NavigationStack {
            List {
                if !hideMoney { Section { hero.listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16)).listRowBackground(Color.clear) } }

                familyDay

                EveningSection()

                if !hideMoney { BillInboxSection() }

                RoutinesTodaySection()

                if !hideMoney { PaydaySection() }

                if !hideMoney { Section("Today") {
                    if todays.isEmpty {
                        ContentUnavailableView {
                            Label("Nothing logged today", systemImage: "tray")
                        } description: {
                            Text("Tap + to add a spend. Repeat items take one tap from the widget.")
                        }
                        .listRowBackground(Color.clear)
                    }
                    ForEach(todays) { e in
                        ExpenseRow(expense: e, categories: categories, accounts: accounts, members: members)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = e }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    ExpenseStore.softDelete(e, in: context)
                                } label: { Label("Delete", systemImage: "trash") }
                                Button { editing = e } label: { Label("Edit", systemImage: "pencil") }
                                    .tint(.blue)
                            }
                    }
                } }
            }
            .navigationTitle("Today")
            .sandBackground()
            .task { phone.refreshStatus() }
            .refreshable { await sync.syncNow() }
            .sheet(item: $editing) { EditExpenseView(expense: $0) }
        }
    }

    private var hero: some View {
        HStack(spacing: 16) {
            RingGauge(progress: allowance > 0 ? Double(spentToday) / Double(allowance) : 0,
                      centerTop: "\(daysLeft)", centerBottom: daysLeft == 1 ? "day left" : "days left",
                      accessibilityText: monthBudget > 0 ? "\(Money.format(fening: spentToday)) of \(Money.format(fening: allowance)) spent today, \(daysLeft) days left" : "\(daysLeft) days left")
            VStack(alignment: .leading, spacing: 4) {
                Text(monthBudget > 0 ? "Left to spend today" : "Spent today")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
                Text(Money.format(fening: monthBudget > 0 ? leftToday : spentToday))
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    .foregroundStyle(monthBudget > 0 && leftToday < 0 ? Palette.terracotta : Palette.ink)
                    .lineLimit(1).minimumScaleFactor(0.5)
                if monthBudget > 0 {
                    Text("\(Money.format(fening: spentToday)) spent today")
                        .font(.caption).foregroundStyle(Palette.muted)
                    if let free = freeToSpend {
                        Text(free >= 0 ? "About \(Money.format(fening: free)) free this month after fixed costs"
                                       : "\(Money.format(fening: -free)) over what is free after fixed costs")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(free >= 0 ? Palette.forest : Palette.terracotta)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

/// Planned-payment actions.
@MainActor
enum BillStore {
    static func markPaid(_ bill: PlannedPayment, memberID: UUID?, in context: ModelContext) {
        let e = ExpenseStore.addManual(
            item: bill.name, amountFening: bill.amountFening,
            accountID: bill.accountID, memberID: memberID, labels: ["bill"], in: context
        ).expense
        if let cat = bill.categoryID {
            e.categoryID = cat
            e.categorySource = .manual
            e.confidence = nil
            ExpenseStore.touch(e)
            ExpenseStore.remember(item: bill.name, categoryID: cat, in: context)
            try? context.save()
        }
    }
}
