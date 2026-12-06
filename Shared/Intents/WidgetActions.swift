import AppIntents
import Foundation
import SwiftData
import WidgetKit

/// Ticks a shopping item from the widget. The change syncs the next time the app opens.
struct BuyItemIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark as bought"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Item") var itemID: String

    init() {}
    init(itemID: String) { self.itemID = itemID }

    @MainActor
    func perform() async throws -> some IntentResult {
        let context = Persistence.makeContainer().mainContext
        if let id = UUID(uuidString: itemID),
           let item = (try? context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.id == id })))?.first {
            item.bought = true
            HouseholdStore.touch(item)
            try? context.save()
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Ticks a task from the widget.
struct DoneTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark task done"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Task") var taskID: String

    init() {}
    init(taskID: String) { self.taskID = taskID }

    @MainActor
    func perform() async throws -> some IntentResult {
        let context = Persistence.makeContainer().mainContext
        if let id = UUID(uuidString: taskID),
           let task = (try? context.fetch(FetchDescriptor<FamilyTask>(predicate: #Predicate { $0.id == id })))?.first {
            HouseholdStore.complete(task, in: context)
            try? context.save()
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
