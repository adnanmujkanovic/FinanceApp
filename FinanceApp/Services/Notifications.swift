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
            // Monthly bills repeat every month; others get one repeating reminder in each month they fall in.
            let months: [Int?] = p.everyMonths <= 1
                ? [nil]
                : (0..<(12 / p.everyMonths)).map { ((p.anchorMonth - 1 + $0 * p.everyMonths) % 12) + 1 }
            for month in months {
                var comps = DateComponents()
                comps.day = day
                comps.hour = 9
                comps.month = month

                let content = UNMutableNotificationContent()
                content.title = p.remindDaysBefore == 0 ? "\(p.name) is due today" : "\(p.name) is due soon"
                content.body = "\(Money.format(fening: p.amountFening)) · \(PlannedMath.cadence(p))."
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                let id = "bill.\(p.id.uuidString)" + (month.map { ".\($0)" } ?? "")
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }

    // MARK: Monthly backup reminder

    /// On the 1st of every month at 10:00: a nudge to save a backup file somewhere safe.
    static func scheduleBackupReminder() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["backup.monthly"])
        let content = UNMutableNotificationContent()
        content.title = "Monthly backup"
        content.body = "Settings → Data → Back up everything, then save the file to iCloud Drive."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 10), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: "backup.monthly", content: content, trigger: trigger))
    }

    /// On the 1st at 09:00: the monthly review of the month that just ended is ready.
    static func scheduleReviewReminder() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["review.monthly"])
        let content = UNMutableNotificationContent()
        content.title = "Last month in review"
        content.body = "See what came in, what went out and what to tidy up (Budget → Monthly review)."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 9), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: "review.monthly", content: content, trigger: trigger))
    }

    // MARK: Records (birthdays, health, car, school)

    /// 14 days and 1 day before each open record is due (birthdays also on the day), at 09:00. The next 40 only.
    static func rescheduleRecordReminders(in context: ModelContext, now: Date = .now) async {
        await clearPending(prefix: "record.")
        let cal = Calendar.current
        let all = (try? context.fetch(FetchDescriptor<FamilyRecord>(predicate: #Predicate { !$0.deleted && !$0.done }))) ?? []
        var requests: [(id: String, fire: Date, title: String, body: String)] = []
        for r in all where r.kind != "pack" {
            guard let due = r.nextDue(now: now, calendar: cal) else { continue }
            let who = r.person.isEmpty ? "" : " (\(r.person))"
            var offsets = [14, 1]
            if r.kind == "birthday" { offsets.append(0) }
            for days in offsets {
                guard let day = cal.date(byAdding: .day, value: -days, to: due),
                      let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { continue }
                let when = days == 0 ? "today" : (days == 1 ? "tomorrow" : "in \(days) days")
                requests.append(("record.\(r.id.uuidString).\(days)", fire, "\(r.title)\(who) \(when)",
                                 r.note.isEmpty ? "Due \(due.formatted(date: .abbreviated, time: .omitted))." : r.note))
            }
        }
        for q in requests.sorted(by: { $0.fire < $1.fire }).prefix(40) {
            await schedule(id: q.id, at: q.fire, title: q.title, body: q.body)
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
            if let d = e.pickupMemberID, let name = members.first(where: { $0.id == d })?.name { parts.append("\(name) brings them home") }
            content.body = parts.joined(separator: " · ")
            content.sound = .default
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "event.\(e.id.uuidString)", content: content, trigger: trigger))
            scheduled += 1
        }
    }

    // MARK: Tasks, documents and the Sunday week plan

    private static func clearPending(prefix: String) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
    }

    private static func schedule(id: String, at fire: Date, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// 09:00 on the due day of each open task (the next 20).
    static func rescheduleTaskReminders(in context: ModelContext, now: Date = .now) async {
        await clearPending(prefix: "task.")
        let cal = Calendar.current
        let all = (try? context.fetch(FetchDescriptor<FamilyTask>(predicate: #Predicate { !$0.deleted && !$0.done }))) ?? []
        let upcoming = all
            .compactMap { t -> (FamilyTask, Date)? in
                guard let due = t.dueAt, let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: due), fire > now else { return nil }
                return (t, fire)
            }
            .sorted { $0.1 < $1.1 }
            .prefix(20)
        for (t, fire) in upcoming {
            await schedule(id: "task.\(t.id.uuidString)", at: fire,
                           title: "Due today: \(t.title)",
                           body: t.assignee.isEmpty ? "A family task is due." : "\(t.assignee)'s task is due.")
        }
    }

    /// 60 and 14 days before each document expires, at 09:00.
    static func rescheduleDocumentReminders(in context: ModelContext, now: Date = .now) async {
        await clearPending(prefix: "doc.")
        let cal = Calendar.current
        let all = (try? context.fetch(FetchDescriptor<FamilyDocument>(predicate: #Predicate { !$0.deleted }))) ?? []
        var count = 0
        for d in all {
            guard let exp = d.expiresAt else { continue }
            for days in [60, 14] {
                guard count < 20,
                      let day = cal.date(byAdding: .day, value: -days, to: exp),
                      let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { continue }
                let who = d.owner.isEmpty ? "" : " (\(d.owner))"
                await schedule(id: "doc.\(d.id.uuidString).\(days)", at: fire,
                               title: "\(d.title)\(who) expires in \(days) days",
                               body: "Renew it in time. Expiry: \(exp.formatted(date: .abbreviated, time: .omitted)).")
                count += 1
            }
        }
    }

    /// 07:30 each morning for the next week: today's events and tasks in one quiet notification.
    /// Rebuilt every time the app opens; days with nothing planned get no notification.
    static func scheduleDailyDigest(in context: ModelContext, now: Date = .now) async {
        await clearPending(prefix: "digest.")
        let cal = Calendar.current
        let events = (try? context.fetch(FetchDescriptor<FamilyEvent>(predicate: #Predicate { !$0.deleted }))) ?? []
        let tasks = (try? context.fetch(FetchDescriptor<FamilyTask>(predicate: #Predicate { !$0.deleted && !$0.done }))) ?? []
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)),
                  let end = cal.date(byAdding: .day, value: 1, to: day),
                  let fire = cal.date(bySettingHour: 7, minute: 30, second: 0, of: day), fire > now else { continue }
            let todays = events.filter { $0.startsAt < end && ($0.endsAt ?? $0.startsAt) >= day }.sorted { $0.startsAt < $1.startsAt }
            let due = tasks.filter { ($0.dueAt ?? .distantFuture) < end }
            var parts: [String] = []
            if !todays.isEmpty {
                parts.append(todays.prefix(3).map { ($0.allDay ? "" : $0.startsAt.formatted(date: .omitted, time: .shortened) + " ") + $0.title }.joined(separator: " · "))
            }
            if !due.isEmpty { parts.append("\(due.count) task\(due.count == 1 ? "" : "s") due") }
            guard !parts.isEmpty else { continue }
            await schedule(id: "digest.\(offset)", at: fire, title: "Today in the family", body: parts.joined(separator: ". "))
        }
    }

    /// Sunday 19:00: the coming Monday to Sunday in one line. Rebuilt every time the app opens.
    static func rescheduleWeekPlan(in context: ModelContext, now: Date = .now) async {
        await clearPending(prefix: "weekplan")
        let cal = Calendar.current
        // The next Sunday 19:00 that is still ahead.
        guard let sunday = cal.nextDate(after: now, matching: DateComponents(hour: 19, minute: 0, weekday: 1), matchingPolicy: .nextTime),
              let monday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: sunday)) else { return }

        var plan = WeekPlan.build(
            from: monday,
            events: (try? context.fetch(FetchDescriptor<FamilyEvent>())) ?? [],
            tasks: (try? context.fetch(FetchDescriptor<FamilyTask>())) ?? [],
            payments: (try? context.fetch(FetchDescriptor<PlannedPayment>(predicate: #Predicate { $0.active }))) ?? [],
            bills: (try? context.fetch(FetchDescriptor<BillInboxItem>())) ?? [],
            meals: (try? context.fetch(FetchDescriptor<MealEntry>())) ?? [],
            budgetLeftFening: WeekPlan.budgetLeft(
                categories: (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? [],
                expenses: (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { !$0.deleted }))) ?? [],
                now: now),
            members: (try? context.fetch(FetchDescriptor<Member>())) ?? []
        )
        let all = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { !$0.deleted && $0.categoryID == nil }))) ?? []
        plan.uncategorizedCount = all.filter { !$0.isTransfer }.count
        await schedule(id: "weekplan", at: sunday, title: "Your week ahead", body: plan.summary)
    }
}
