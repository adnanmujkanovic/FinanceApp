import Foundation

enum MonthStats {
    static func entries(_ expenses: [Expense], in month: Date, calendar: Calendar = .current) -> [Expense] {
        expenses.filter { !$0.deleted && calendar.isDate($0.occurredAt, equalTo: month, toGranularity: .month) }
    }

    /// Spent per category id (nil key = uncategorized) for one month.
    static func spentByCategory(_ expenses: [Expense], in month: Date, calendar: Calendar = .current) -> [UUID?: Int] {
        var out: [UUID?: Int] = [:]
        for e in entries(expenses, in: month, calendar: calendar) { out[e.categoryID, default: 0] += e.amountFening }
        return out
    }

    /// (day of month, total) for every day 1...lastDay, including zero days.
    static func dailyTotals(_ expenses: [Expense], in month: Date, calendar: Calendar = .current) -> [(day: Int, total: Int)] {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        var totals = Array(repeating: 0, count: count)
        for e in entries(expenses, in: month, calendar: calendar) {
            let d = calendar.component(.day, from: e.occurredAt)
            if d >= 1 && d <= count { totals[d - 1] += e.amountFening }
        }
        return totals.enumerated().map { ($0.offset + 1, $0.element) }
    }

    /// Opening balance plus income received, minus everything spent from the account.
    /// An overdraft account goes negative.
    static func balance(of account: Account, expenses: [Expense], incomes: [Income] = []) -> Int {
        let spent = expenses.filter { !$0.deleted && $0.accountID == account.id }.reduce(0) { $0 + $1.amountFening }
        let received = incomes.filter { !$0.deleted && $0.accountID == account.id }.reduce(0) { $0 + $1.amountFening }
        return account.openingBalanceFening + received - spent
    }

    static func incomes(_ list: [Income], in month: Date, calendar: Calendar = .current) -> [Income] {
        list.filter { !$0.deleted && calendar.isDate($0.receivedAt, equalTo: month, toGranularity: .month) }
    }

    static func incomeTotal(_ list: [Income], in month: Date, calendar: Calendar = .current) -> Int {
        incomes(list, in: month, calendar: calendar).reduce(0) { $0 + $1.amountFening }
    }

    /// Spent per member id (nil key = entries with no member) for one month.
    static func spentByMember(_ expenses: [Expense], in month: Date, calendar: Calendar = .current) -> [UUID?: Int] {
        var out: [UUID?: Int] = [:]
        for e in entries(expenses, in: month, calendar: calendar) { out[e.memberID, default: 0] += e.amountFening }
        return out
    }

    static func incomeByMember(_ list: [Income], in month: Date, calendar: Calendar = .current) -> [UUID?: Int] {
        var out: [UUID?: Int] = [:]
        for i in incomes(list, in: month, calendar: calendar) { out[i.memberID, default: 0] += i.amountFening }
        return out
    }

    /// 0...1+ share of the overdraft limit in use; nil when the account has no limit.
    static func overdraftUsage(balanceFening: Int, limitFening: Int) -> Double? {
        guard limitFening > 0 else { return nil }
        return Double(max(0, -balanceFening)) / Double(limitFening)
    }

    /// Percent of budget used, nil when there is no budget.
    static func progress(spent: Int, budget: Int) -> Double? {
        budget > 0 ? Double(spent) / Double(budget) : nil
    }
}

enum CSVExport {
    static let header = "date,item,category,amount_bam,account,member,labels,id,updated_at"

    /// Same columns, order and formats as the Supabase `expenses_csv` view, so the file the app
    /// exports and the daily mirror are interchangeable.
    static func make(
        expenses: [Expense],
        categories: [ExpenseCategory],
        accounts: [Account],
        members: [Member]
    ) -> String {
        let cat = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let acc = Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let mem = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })

        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "Europe/Sarajevo")
        day.dateFormat = "yyyy-MM-dd"
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = TimeZone(identifier: "UTC")
        stamp.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"

        let rows = expenses
            .filter { !$0.deleted }
            .sorted { ($0.occurredAt, $0.id.uuidString) < ($1.occurredAt, $1.id.uuidString) }
            .map { e -> String in
                [
                    day.string(from: e.occurredAt),
                    e.item,
                    e.categoryID.flatMap { cat[$0] } ?? "Uncategorized",
                    Money.csv(fening: e.amountFening),
                    e.accountID.flatMap { acc[$0] } ?? "",
                    e.memberID.flatMap { mem[$0] } ?? "",
                    e.labels.joined(separator: "|"),
                    e.id.uuidString.lowercased(),
                    stamp.string(from: e.updatedAt),
                ].map(escape).joined(separator: ",")
            }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(",") || field.contains("\"") || field.contains("\n") else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

enum PlannedMath {
    /// Day clamped to the month's length (a bill on the 31st falls on the 30th or 28th).
    static func dueDate(day: Int, inMonthOf date: Date, calendar: Calendar = .current) -> Date {
        let length = calendar.range(of: .day, in: .month, for: date)?.count ?? 28
        var c = calendar.dateComponents([.year, .month], from: date)
        c.day = min(max(day, 1), length)
        return calendar.startOfDay(for: calendar.date(from: c) ?? date)
    }

    /// The next due date today or later.
    static func nextDue(day: Int, from now: Date, calendar: Calendar = .current) -> Date {
        let thisMonth = dueDate(day: day, inMonthOf: now, calendar: calendar)
        if thisMonth >= calendar.startOfDay(for: now) { return thisMonth }
        let next = calendar.date(byAdding: .month, value: 1, to: now) ?? now
        return dueDate(day: day, inMonthOf: next, calendar: calendar)
    }

    static func isDueSoon(day: Int, within days: Int, now: Date, calendar: Calendar = .current) -> Bool {
        let due = nextDue(day: day, from: now, calendar: calendar)
        let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: due).day ?? 0
        return gap <= days
    }

    /// A bill counts as paid for the month when a live expense with the same name exists in it.
    static func isPaid(_ p: PlannedPayment, expenses: [Expense], now: Date, calendar: Calendar = .current) -> Bool {
        let key = TextNormalizer.normalize(p.name)
        return expenses.contains {
            !$0.deleted && TextNormalizer.normalize($0.item) == key
                && calendar.isDate($0.occurredAt, equalTo: now, toGranularity: .month)
        }
    }
}

enum NudgeMath {
    /// The highest threshold (100 or 80) newly crossed, or nil. `alreadySent` holds thresholds notified this month.
    static func newThreshold(spent: Int, budget: Int, alreadySent: Set<Int>) -> Int? {
        guard budget > 0 else { return nil }
        let pct = Double(spent) / Double(budget) * 100
        for t in [100, 80] where pct >= Double(t) && !alreadySent.contains(t) { return t }
        return nil
    }
}
