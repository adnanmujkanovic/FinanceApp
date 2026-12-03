import AppIntents
import Foundation
import SwiftData

enum DayChoice: String, AppEnum {
    case today, tomorrow, thisWeek

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Day")
    static var caseDisplayRepresentations: [DayChoice: DisplayRepresentation] = [
        .today: "today", .tomorrow: "tomorrow", .thisWeek: "this week",
    ]
}

/// Questions Siri can answer from the family data, with no money in any answer.
@MainActor
private enum AskContext {
    static var context: ModelContext { Persistence.makeContainer().mainContext }

    static var currentMemberName: String? {
        guard let id = AppGroup.defaults.string(forKey: "currentMemberID").flatMap(UUID.init(uuidString:)) else { return nil }
        let found = (try? context.fetch(FetchDescriptor<Member>(predicate: #Predicate { $0.id == id })))?.first
        return found?.name
    }
}

/// "What is on my to-do today in Family" / "Any tasks on me".
struct MyTasksIntent: AppIntent {
    static var title: LocalizedStringResource = "What is on my to-do"
    static var description = IntentDescription("Reads the tasks that are due today or overdue for you.")

    @Parameter(title: "Whose tasks (leave empty for you)") var person: String?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let who = (person?.isEmpty == false) ? person : AskContext.currentMemberName
        let tasks = (try? AskContext.context.fetch(FetchDescriptor<FamilyTask>())) ?? []
        let text = Briefing.tasks(person: who, tasks: tasks)
        let dialog: IntentDialog = "\(text)"
        return .result(dialog: dialog)
    }
}

/// "What is on the calendar today / tomorrow / this week".
struct CalendarQueryIntent: AppIntent {
    static var title: LocalizedStringResource = "What is on the calendar"
    static var description = IntentDescription("Reads the family events for today, tomorrow or the coming week.")

    @Parameter(title: "Day", default: .today) var day: DayChoice

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let events = (try? AskContext.context.fetch(FetchDescriptor<FamilyEvent>())) ?? []
        let members = (try? AskContext.context.fetch(FetchDescriptor<Member>())) ?? []
        let text: String
        switch day {
        case .today: text = Briefing.calendar(dayOffset: 0, events: events, members: members)
        case .tomorrow: text = Briefing.calendar(dayOffset: 1, events: events, members: members)
        case .thisWeek: text = Briefing.calendar(dayOffset: 0, days: 7, events: events, members: members)
        }
        let dialog: IntentDialog = "\(text)"
        return .result(dialog: dialog)
    }
}

/// "What is on the shopping list".
struct ReadShoppingListIntent: AppIntent {
    static var title: LocalizedStringResource = "What is on the shopping list"
    static var description = IntentDescription("Reads what is still to buy.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let items = (try? AskContext.context.fetch(FetchDescriptor<ShoppingItem>())) ?? []
        let dialog: IntentDialog = "\(Briefing.shopping(items))"
        return .result(dialog: dialog)
    }
}

/// "What is for dinner".
struct WhatsForDinnerIntent: AppIntent {
    static var title: LocalizedStringResource = "What is for dinner"
    static var description = IntentDescription("Reads today's planned meals.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let meals = (try? AskContext.context.fetch(FetchDescriptor<MealEntry>())) ?? []
        let dialog: IntentDialog = "\(Briefing.meals(meals: meals))"
        return .result(dialog: dialog)
    }
}
