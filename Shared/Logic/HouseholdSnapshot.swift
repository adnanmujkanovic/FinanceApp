import Foundation
import SwiftData

/// What the household widgets show: today's events, tasks due, and what is left to buy. No money.
struct HouseholdSnapshot: Equatable {
    struct Event: Identifiable, Equatable {
        let id: String
        let title: String
        let when: String          // "17:00" or "All day"
        let symbol: String
        let who: String           // children it is for
    }

    struct TaskRow: Identifiable, Equatable {
        let id: String
        let title: String
        let assignee: String
        let overdue: Bool
        let mine: Bool
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let name: String
    }

    var events: [Event]
    var tasks: [TaskRow]
    var shopping: [Item]
    var shoppingCount: Int
    var taskCount: Int

    static let placeholder = HouseholdSnapshot(
        events: [
            Event(id: "1", title: "Volleyball", when: "17:00", symbol: "figure.volleyball", who: "Ema"),
            Event(id: "2", title: "Singing", when: "18:30", symbol: "mic.fill", who: "Lana"),
        ],
        tasks: [
            TaskRow(id: "1", title: "Call the dentist", assignee: "Adnan", overdue: false, mine: true),
            TaskRow(id: "2", title: "Sign school form", assignee: "", overdue: true, mine: false),
        ],
        shopping: [Item(id: "1", name: "Milk"), Item(id: "2", name: "Bread"), Item(id: "3", name: "Apples")],
        shoppingCount: 3, taskCount: 2
    )

    @MainActor
    static func load(in context: ModelContext, now: Date = .now, calendar: Calendar = .current) -> HouseholdSnapshot {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start

        let currentID = AppGroup.defaults.string(forKey: "currentMemberID").flatMap(UUID.init(uuidString:))
        let members = (try? context.fetch(FetchDescriptor<Member>())) ?? []
        let me = currentID.flatMap { id in members.first { $0.id == id }?.name } ?? ""

        let events = ((try? context.fetch(FetchDescriptor<FamilyEvent>(predicate: #Predicate { !$0.deleted }))) ?? [])
            .filter { $0.startsAt < end && ($0.endsAt ?? $0.startsAt) >= start && ($0.endsAt ?? $0.startsAt.addingTimeInterval(3600)) >= now.addingTimeInterval(-3600) }
            .sorted { $0.startsAt < $1.startsAt }
            .prefix(6)
            .map { e in
                Event(
                    id: e.id.uuidString, title: e.title,
                    when: e.allDay ? "All day" : e.startsAt.formatted(date: .omitted, time: .shortened),
                    symbol: EventStyle.symbol(title: e.title, kind: EventKind.from(e.kind), picked: e.icon),
                    who: e.kidNames.joined(separator: ", ")
                )
            }

        let allTasks = ((try? context.fetch(FetchDescriptor<FamilyTask>(predicate: #Predicate { !$0.deleted && !$0.done }))) ?? [])
            .filter { ($0.dueAt ?? .distantFuture) < end }
            .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        let tasks = allTasks
            .map { t in
                TaskRow(id: t.id.uuidString, title: t.title, assignee: t.assignee,
                     overdue: (t.dueAt ?? now) < start,
                     mine: !me.isEmpty && t.assignee.caseInsensitiveCompare(me) == .orderedSame)
            }
            .sorted { ($0.mine ? 0 : 1, $0.overdue ? 0 : 1) < ($1.mine ? 0 : 1, $1.overdue ? 0 : 1) }

        let toBuy = ((try? context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { !$0.deleted && !$0.bought }))) ?? [])
            .sorted { $0.updatedAt > $1.updatedAt }

        return HouseholdSnapshot(
            events: Array(events),
            tasks: Array(tasks.prefix(6)),
            shopping: toBuy.prefix(8).map { Item(id: $0.id.uuidString, name: $0.name) },
            shoppingCount: toBuy.count,
            taskCount: tasks.count
        )
    }
}
