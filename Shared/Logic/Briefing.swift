import Foundation

/// Plain-language answers for Siri: "what is on my to-do today", "what is on the calendar", and so on.
/// Pure functions over the stored rows, so they are easy to test.
enum Briefing {
    private static func list(_ parts: [String]) -> String {
        switch parts.count {
        case 0: return ""
        case 1: return parts[0]
        default: return parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
        }
    }

    /// Open tasks that are overdue or due today, for one person (or everybody when `person` is empty).
    static func tasks(person: String?, tasks: [FamilyTask], now: Date = .now, calendar: Calendar = .current) -> String {
        let who = (person ?? "").trimmingCharacters(in: .whitespaces)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let startOfToday = calendar.startOfDay(for: now)

        let mine = tasks.filter { t in
            !t.deleted && !t.done && (who.isEmpty || t.assignee.caseInsensitiveCompare(who) == .orderedSame)
        }
        let due = mine.filter { ($0.dueAt ?? .distantFuture) < endOfToday }
            .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        let anytime = mine.filter { $0.dueAt == nil }.count
        let subject = who.isEmpty ? "the family" : who

        if due.isEmpty {
            var s = "Nothing is due today for \(subject)."
            if anytime > 0 { s += " \(anytime) task\(anytime == 1 ? "" : "s") without a date." }
            return s
        }
        let names = due.prefix(6).map { t -> String in
            let overdue = (t.dueAt ?? now) < startOfToday
            return overdue ? "\(t.title), overdue" : t.title
        }
        var s = "\(who.isEmpty ? "The family has" : "\(who) has") \(due.count) thing\(due.count == 1 ? "" : "s") to do today: " + list(names) + "."
        if due.count > 6 { s += " And \(due.count - 6) more." }
        return s
    }

    /// Events on one day (offset 0 is today) or over the next seven days when `days` is 7.
    static func calendar(
        dayOffset: Int, days: Int = 1, events: [FamilyEvent], members: [Member],
        now: Date = .now, calendar: Calendar = .current
    ) -> String {
        let start = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now)) ?? now
        let end = calendar.date(byAdding: .day, value: days, to: start) ?? start
        let inRange = events
            .filter { !$0.deleted && $0.startsAt < end && ($0.endsAt ?? $0.startsAt) >= start }
            .sorted { $0.startsAt < $1.startsAt }

        let label: String
        if days > 1 { label = "In the next \(days) days" }
        else if dayOffset == 0 { label = "Today" }
        else if dayOffset == 1 { label = "Tomorrow" }
        else { label = start.formatted(.dateTime.weekday(.wide)) }

        if inRange.isEmpty { return "\(label) the calendar is empty." }

        func name(_ id: UUID?) -> String? { id.flatMap { i in members.first { $0.id == i }?.name } }
        let lines = inRange.prefix(8).map { e -> String in
            var s = e.title
            if !e.kidNames.isEmpty { s += " for " + list(e.kidNames) }
            if !e.allDay { s += " at " + e.startsAt.formatted(date: .omitted, time: .shortened) }
            if days > 1 { s = e.startsAt.formatted(.dateTime.weekday(.wide)) + ": " + s }
            if let d = name(e.driverMemberID) { s += ", \(d) takes them" }
            if let d = name(e.pickupMemberID) { s += ", \(d) brings them home" }
            if !e.location.isEmpty { s += ", at " + e.location }
            return s
        }
        return "\(label) you have \(inRange.count) thing\(inRange.count == 1 ? "" : "s"): " + lines.joined(separator: "; ") + "."
    }

    static func shopping(_ items: [ShoppingItem]) -> String {
        let open = items.filter { !$0.deleted && !$0.bought }.map(\.name)
        if open.isEmpty { return "The shopping list is empty." }
        let shown = Array(open.prefix(12))
        var s = "\(open.count) thing\(open.count == 1 ? "" : "s") to buy: " + list(shown) + "."
        if open.count > shown.count { s += " And \(open.count - shown.count) more." }
        return s
    }

    static func meals(dayOffset: Int = 0, meals: [MealEntry], now: Date = .now, calendar: Calendar = .current) -> String {
        let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now)) ?? now
        let todays = meals.filter { !$0.deleted && calendar.isDate($0.dayAt, inSameDayAs: day) }
        let when = dayOffset == 0 ? "today" : dayOffset == 1 ? "tomorrow" : "that day"
        let dinner = todays.first { $0.slot == "dinner" }?.meal
        let lunch = todays.first { $0.slot == "lunch" }?.meal
        switch (lunch, dinner) {
        case (nil, nil): return "Nothing is planned to eat \(when)."
        case let (l?, nil): return "Lunch \(when) is \(l)."
        case let (nil, d?): return "Dinner \(when) is \(d)."
        case let (l?, d?): return "Lunch \(when) is \(l), and dinner is \(d)."
        }
    }
}
