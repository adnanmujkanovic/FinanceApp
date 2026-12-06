import AppIntents
import Foundation
import SwiftData
import WidgetKit

/// "Add task to Danai" / "Add chore to Zoe". Siri asks for the person and the text.
/// In the Shortcuts app both can be filled in directly.
private enum TaskCreation {
    @MainActor
    static func create(person: String, title: String, due: Date?) -> String {
        let context = AskContext.context
        let who = person.trimmingCharacters(in: .whitespaces)
        let what = title.trimmingCharacters(in: .whitespaces)
        guard !what.isEmpty else { return "I did not catch what the task is." }
        // Use the spelling the family already uses for that person.
        let known = HouseholdStore.people(in: context)
        let name = known.first { $0.lowercased() == who.lowercased() } ?? who
        let t = FamilyTask(title: what)
        t.assignee = name
        t.dueAt = due
        context.insert(t)
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        return name.isEmpty ? "Added \(what)." : "Added \(what) for \(name)."
    }
}

struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a task for someone"
    static var description = IntentDescription("Adds a to-do for a family member. They are notified when it syncs.")

    @Parameter(title: "Who", requestValueDialog: "Who is it for?") var person: String
    @Parameter(title: "Task", requestValueDialog: "What is the task?") var task: String
    @Parameter(title: "Due", default: .today) var day: DayChoice

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let due: Date? = day == .tomorrow
            ? Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))
            : Calendar.current.startOfDay(for: .now)
        let text = TaskCreation.create(person: person, title: task, due: due)
        let dialog: IntentDialog = "\(text)"
        return .result(dialog: dialog)
    }
}

struct AddChoreIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a chore for a child"
    static var description = IntentDescription("Adds a chore for one of the girls, due today.")

    @Parameter(title: "Who", requestValueDialog: "Which child?") var person: String
    @Parameter(title: "Chore", requestValueDialog: "What is the chore?") var chore: String

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = TaskCreation.create(person: person, title: chore, due: Calendar.current.startOfDay(for: .now))
        let dialog: IntentDialog = "\(text)"
        return .result(dialog: dialog)
    }
}
