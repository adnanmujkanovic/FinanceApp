import Foundation

/// The next seven days in one list: activities, tasks, bills and meals. Used by the Week screen and the Sunday notification.
struct WeekPlan {
    struct Entry: Identifiable {
        let id = UUID()
        let day: Date
        let text: String
        let symbol: String
        let kind: Kind
    }

    enum Kind { case event, task, bill, meal }

    let start: Date
    let entries: [Entry]
    let billsTotalFening: Int
    let budgetLeftFening: Int?
    /// Expenses still without a category; mentioned in the Sunday summary so they get sorted.
    var uncategorizedCount = 0

    var eventCount: Int { entries.filter { $0.kind == .event }.count }
    var taskCount: Int { entries.filter { $0.kind == .task }.count }
    var billCount: Int { entries.filter { $0.kind == .bill }.count }

    /// One line for the notification body.
    var summary: String {
        var parts: [String] = []
        parts.append(eventCount == 1 ? "1 activity" : "\(eventCount) activities")
        if taskCount > 0 { parts.append(taskCount == 1 ? "1 task due" : "\(taskCount) tasks due") }
        if billCount > 0 { parts.append("\(billCount) bill\(billCount == 1 ? "" : "s") (\(Money.format(fening: billsTotalFening)))") }
        if let left = budgetLeftFening { parts.append("\(Money.format(fening: left)) left in the budget") }
        if uncategorizedCount > 0 { parts.append("\(uncategorizedCount) to categorize") }
        return parts.joined(separator: " · ")
    }

    static func build(
        from start: Date,
        days: Int = 7,
        events: [FamilyEvent],
        tasks: [FamilyTask],
        payments: [PlannedPayment],
        bills: [BillInboxItem],
        meals: [MealEntry],
        phoneEvents: [CalItem] = [],
        budgetLeftFening: Int?,
        members: [Member],
        calendar: Calendar = .current
    ) -> WeekPlan {
        let begin = calendar.startOfDay(for: start)
        let end = calendar.date(byAdding: .day, value: days, to: begin) ?? begin
        var out: [Entry] = []
        var billsTotal = 0

        func memberName(_ id: UUID?) -> String? { id.flatMap { i in members.first { $0.id == i }?.name } }

        for e in events where !e.deleted && e.startsAt < end && (e.endsAt ?? e.startsAt) >= begin {
            let kind = EventKind.from(e.kind)
            var text = e.title
            if !e.allDay { text = e.startsAt.formatted(date: .omitted, time: .shortened) + " " + text }
            if !e.kidNames.isEmpty { text += " (" + e.kidNames.joined(separator: ", ") + ")" }
            if let d = memberName(e.driverMemberID) { text += " · \(d) takes them" }
            if let d = memberName(e.pickupMemberID) { text += " · \(d) brings them home" }
            if !e.location.isEmpty { text += " · " + e.location }
            out.append(Entry(day: max(begin, calendar.startOfDay(for: e.startsAt)), text: text,
                             symbol: EventStyle.symbol(title: e.title, kind: kind, picked: e.icon), kind: .event))
        }

        // Events from the phone calendars the family chose (Apple or Google).
        for i in phoneEvents where i.start < end && (i.end ?? i.start) >= begin {
            var text = i.title
            if !i.allDay { text = i.start.formatted(date: .omitted, time: .shortened) + " " + text }
            if !i.location.isEmpty { text += " · " + i.location }
            out.append(Entry(day: max(begin, calendar.startOfDay(for: i.start)), text: text, symbol: i.symbol, kind: .event))
        }

        for t in tasks where !t.deleted && !t.done {
            guard let due = t.dueAt, due < end else { continue }
            var text = t.title
            if !t.assignee.isEmpty { text += " · " + t.assignee }
            let overdue = due < begin
            out.append(Entry(day: overdue ? begin : calendar.startOfDay(for: due),
                             text: overdue ? text + " (overdue)" : text, symbol: "checklist", kind: .task))
        }

        for p in payments where p.active {
            for offset in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: offset, to: begin) else { continue }
                let monthDays = calendar.range(of: .day, in: .month, for: day)?.count ?? 28
                if min(p.dayOfMonth, monthDays) == calendar.component(.day, from: day), PlannedMath.occurs(p, inMonthOf: day, calendar: calendar) {
                    out.append(Entry(day: day, text: "\(p.name) · \(Money.format(fening: p.amountFening))", symbol: "banknote", kind: .bill))
                    billsTotal += p.amountFening
                }
            }
        }

        for b in bills where b.status == "pending" {
            guard let due = b.dueAt, due < end else { continue }
            out.append(Entry(day: max(begin, calendar.startOfDay(for: due)),
                             text: "\(b.vendor) · \(Money.format(fening: b.amountFening))", symbol: "doc.text", kind: .bill))
            billsTotal += b.amountFening
        }

        for m in meals where !m.deleted && m.dayAt >= begin && m.dayAt < end {
            out.append(Entry(day: calendar.startOfDay(for: m.dayAt),
                             text: (m.slot == "lunch" ? "Lunch: " : "Dinner: ") + m.meal, symbol: "fork.knife", kind: .meal))
        }

        out.sort { ($0.day, $0.text) < ($1.day, $1.text) }
        return WeekPlan(start: begin, entries: out, billsTotalFening: billsTotal, budgetLeftFening: budgetLeftFening)
    }

    /// What is left of this month's category budgets, or nil when no budget is set.
    static func budgetLeft(categories: [ExpenseCategory], expenses: [Expense], now: Date = .now, calendar: Calendar = .current) -> Int? {
        let total = categories.filter { !$0.archived }.reduce(0) { $0 + $1.monthlyBudgetFening }
        guard total > 0 else { return nil }
        let spent = MonthStats.entries(expenses, in: now, calendar: calendar).reduce(0) { $0 + $1.amountFening }
        return total - spent
    }
}
