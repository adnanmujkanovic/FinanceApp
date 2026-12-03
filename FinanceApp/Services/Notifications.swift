import Foundation
import SwiftData
import UserNotifications

/// Local notifications only: over-budget nudges (80% and 100% per category) and bill reminders.
@MainActor
enum Notifications {
    static var nudgesEnabled: Bool {
        get { AppGroup.defaults.object(forKey: "nudgesEnabled") as? Bool ?? false }
        set { AppGroup.defaults.set(newValue, forKey: "nudgesEnabled") }
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: Budget nudges

    /// Call after expenses change. Sends at most one notification per category per threshold per month.
    static func evaluateNudges(in context: ModelContext, now: Date = .now) {
        guard nudgesEnabled else { return }
        let cal = Calendar.current
        let expenses = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { !$0.deleted }))) ?? []
        let categories = (try? context.fetch(FetchDescriptor<ExpenseCategory>(predicate: #Predicate { !$0.archived }))) ?? []
        let spent = MonthStats.spentByCategory(expenses, in: now, calendar: cal)
        let monthKey = "nudge.\(cal.component(.year, from: now))-\(cal.component(.month, from: now))"

        for c in categories where c.monthlyBudgetFening > 0 {
            let key = "\(monthKey).\(c.id.uuidString)"
            let sent = Set((AppGroup.defaults.array(forKey: key) as? [Int]) ?? [])
            guard let threshold = NudgeMath.newThreshold(
                spent: spent[c.id] ?? 0, budget: c.monthlyBudgetFening, alreadySent: sent
            ) else { continue }

            // Crossing 100% also covers 80%.
            var updated = sent.union([threshold])
            if threshold == 100 { updated.insert(80) }
            AppGroup.defaults.set(Array(updated), forKey: key)

            let content = UNMutableNotificationContent()
            content.title = threshold >= 100 ? "\(c.name): over budget" : "\(c.name): \(threshold)% of budget used"
            content.body = "\(Money.format(fening: spent[c.id] ?? 0)) of \(Money.format(fening: c.monthlyBudgetFening)) this month."
            content.sound = .default
            let req = UNNotificationRequest(identifier: "\(key).\(threshold)", content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req)
        }
    }

    // MARK: Bill reminders

    /// Rebuilds the monthly repeating reminders for active planned payments.
    /// Reminders fire at 09:00 on (due day - remind days), capped at the 28th so every month has the date.
    static func rescheduleBillReminders(in context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("bill.") })

        guard nudgesEnabled else { return }
        let payments = (try? context.fetch(FetchDescriptor<PlannedPayment>(predicate: #Predicate { $0.active }))) ?? []
        for p in payments {
            let day = min(28, max(1, p.dayOfMonth - p.remindDaysBefore))
            var comps = DateComponents()
            comps.day = day
            comps.hour = 9

            let content = UNMutableNotificationContent()
            content.title = p.remindDaysBefore == 0 ? "\(p.name) is due today" : "\(p.name) is due soon"
            content.body = "\(Money.format(fening: p.amountFening)) on day \(p.dayOfMonth) of the month."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "bill.\(p.id.uuidString)", content: content, trigger: trigger))
        }
    }

    // MARK: Family calendar reminders

    /// One reminder an hour before each upcoming family event (all-day events: 19:00 the evening before).
    /// Rebuilt from scratch each time; iOS keeps at most 64 pending, so only the next 50 events are scheduled.
    static func rescheduleEventReminders(in context: ModelContext, now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined { _ = await requestAuthorization() }

        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("event.") })

        let all = (try? context.fetch(FetchDescriptor<FamilyEvent>(predicate: #Predicate { !$0.deleted }, sortBy: [SortDescriptor(\.startsAt)]))) ?? []
        let members = (try? context.fetch(FetchDescriptor<Member>())) ?? []
        let cal = Calendar.current
        var scheduled = 0
        for e in all {
            var fire = e.startsAt.addingTimeInterval(-3600)
            if e.allDay {
                let dayBefore = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: e.startsAt)) ?? e.startsAt
                fire = cal.date(bySettingHour: 19, minute: 0, second: 0, of: dayBefore) ?? dayBefore
            }
            guard fire > now else { continue }
            if scheduled >= 50 { break }

            let content = UNMutableNotificationContent()
            content.title = e.allDay ? "Tomorrow: \(e.title)" : "In 1 hour: \(e.title)"
            var parts: [String] = []
            if !e.allDay { parts.append(e.startsAt.formatted(date: .omitted, time: .shortened)) }
            if !e.kidNames.isEmpty { parts.append(e.kidNames.joined(separator: ", ")) }
            if !e.location.isEmpty { parts.append(e.location) }
            if let d = e.driverMemberID, let name = members.first(where: { $0.id == d })?.name { parts.append("\(name) takes them") }
            content.body = parts.joined(separator: " · ")
            content.sound = .default
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "event.\(e.id.uuidString)", content: content, trigger: trigger))
            scheduled += 1
        }
    }
}
