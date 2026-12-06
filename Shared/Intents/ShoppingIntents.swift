import AppIntents
import Foundation
import SwiftData

/// "Hey Siri, add to the shopping list in Family": Siri asks what to add. No app launch.
struct AddShoppingItemIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to shopping list"
    static var description = IntentDescription("Adds something to the family shopping list.")

    @Parameter(title: "Item", requestValueDialog: "What should I add?") var item: String

    init() {}
    init(item: String) { self.item = item }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = Persistence.makeContainer().mainContext
        let memberID = AppGroup.defaults.string(forKey: "currentMemberID").flatMap(UUID.init(uuidString:))
        let added = HouseholdStore.addShopping(item, by: memberID, in: context)
        return .result(dialog: added.isEmpty ? "That is already on the list." : "Added \(added.map(\.name).joined(separator: ", ")).")
    }
}
