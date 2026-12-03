import Foundation
import SwiftData
import WidgetKit

/// Writes for the shopping list, tasks and people names. Shared with the Siri intent.
@MainActor
enum HouseholdStore {
    // MARK: Shopping

    /// Adds one or several items ("milk, bread"). Items already waiting on the list are not added twice.
    @discardableResult
    static func addShopping(_ raw: String, by memberID: UUID?, in context: ModelContext) -> [ShoppingItem] {
        let names = raw
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !names.isEmpty else { return [] }

        var memberName = ""
        if let memberID {
            let found = (try? context.fetch(FetchDescriptor<Member>(predicate: #Predicate { $0.id == memberID })))?.first
            memberName = found?.name ?? ""
        }
        let waiting = (try? context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { !$0.deleted && !$0.bought }))) ?? []
        var added: [ShoppingItem] = []
        for n in names where !waiting.contains(where: { $0.name.lowercased() == n.lowercased() }) {
            let item = ShoppingItem(name: n, addedBy: memberName)
            context.insert(item)
            added.append(item)
        }
        try? context.save()
        return added
    }

    static func touch(_ item: ShoppingItem) {
        item.updatedAt = .now
        item.needsSync = true
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Tasks

    /// Marks a task done. A repeating task moves to its next due date and stays open; with a rotation the
    /// next turn goes to the next child. A reward is paid into the goal owned by whoever did it.
    static func complete(_ t: FamilyTask, in context: ModelContext, now: Date = .now, calendar: Calendar = .current) {
        if t.rewardFening > 0, !t.assignee.isEmpty {
            let who = t.assignee
            let pots = (try? context.fetch(FetchDescriptor<Pot>(predicate: #Predicate { !$0.archived }))) ?? []
            if let pot = pots.first(where: { $0.owner.lowercased() == who.lowercased() }) {
                pot.balanceFening += t.rewardFening
                pot.updatedAt = .now
                pot.needsSync = true
                context.insert(PocketEntry(child: pot.owner, amountFening: t.rewardFening, note: t.title, occurredAt: now))
            }
        }
        if t.repeats {
            t.dueAt = nextDue(from: t.dueAt ?? now, unit: t.repeatUnit, every: t.repeatEvery, now: now, calendar: calendar)
            t.done = false
            t.doneAt = now
            t.assignee = nextInRotation(t)
        } else {
            t.done = true
            t.doneAt = now
        }
        t.updatedAt = .now
        t.needsSync = true
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Whose turn comes after the current assignee; unchanged without a rotation.
    static func nextInRotation(_ t: FamilyTask) -> String {
        let names = t.rotationNames
        guard names.count > 1 else { return t.assignee }
        guard let i = names.firstIndex(where: { $0.lowercased() == t.assignee.lowercased() }) else { return names[0] }
        return names[(i + 1) % names.count]
    }

    static func reopen(_ t: FamilyTask) {
        t.done = false
        t.doneAt = nil
        t.updatedAt = .now
        t.needsSync = true
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The first due date after `now` that is a whole number of repeats after `due`.
    static func nextDue(from due: Date, unit: String, every: Int, now: Date, calendar: Calendar = .current) -> Date {
        let component: Calendar.Component
        switch unit {
        case "day": component = .day
        case "week": component = .weekOfYear
        case "month": component = .month
        default: component = .year
        }
        var d = due
        var guardCount = 0
        repeat {
            d = calendar.date(byAdding: component, value: max(1, every), to: d) ?? d.addingTimeInterval(86_400)
            guardCount += 1
        } while d <= now && guardCount < 2000
        return d
    }

    // MARK: People

    /// Everyone the family has named so far: parents, plus children from events, goals, tasks and documents.
    static func people(in context: ModelContext) -> [String] {
        var names = Set<String>()
        for m in (try? context.fetch(FetchDescriptor<Member>())) ?? [] { names.insert(m.name) }
        for e in (try? context.fetch(FetchDescriptor<FamilyEvent>(predicate: #Predicate { !$0.deleted }))) ?? [] { names.formUnion(e.kidNames) }
        for p in (try? context.fetch(FetchDescriptor<Pot>(predicate: #Predicate { !$0.archived }))) ?? [] where !p.owner.isEmpty { names.insert(p.owner) }
        for t in (try? context.fetch(FetchDescriptor<FamilyTask>(predicate: #Predicate { !$0.deleted }))) ?? [] where !t.assignee.isEmpty { names.insert(t.assignee) }
        for d in (try? context.fetch(FetchDescriptor<FamilyDocument>(predicate: #Predicate { !$0.deleted }))) ?? [] where !d.owner.isEmpty { names.insert(d.owner) }
        return names.filter { !$0.isEmpty }.sorted()
    }
}
