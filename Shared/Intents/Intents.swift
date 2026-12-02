import AppIntents
import Foundation
import SwiftData
import WidgetKit

/// Deep links used by widgets: financeapp://add or financeapp://add?item=Fuel&amount=60
enum DeepLink {
    static let scheme = "financeapp"

    static func add(item: String? = nil) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "add"
        if let item, !item.isEmpty { c.queryItems = [URLQueryItem(name: "item", value: item)] }
        return c.url ?? URL(string: "\(scheme)://add")!
    }
}

/// Shared by the intents: the account and member the app last used.
private enum IntentDefaults {
    static var accountID: UUID? { AppGroup.defaults.string(forKey: "lastAccountID").flatMap(UUID.init(uuidString:)) }
    static var memberID: UUID? { AppGroup.defaults.string(forKey: "currentMemberID").flatMap(UUID.init(uuidString:)) }
}

/// Home-screen widget button for a fixed-price repeat item: saves immediately, no app launch.
struct QuickLogItemIntent: AppIntent {
    static var title: LocalizedStringResource = "Log repeat expense"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Item") var item: String
    @Parameter(title: "Amount (fening)") var amountFening: Int

    init() {}
    init(item: String, amountFening: Int) {
        self.item = item
        self.amountFening = amountFening
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let context = Persistence.makeContainer().mainContext
        let e = ExpenseStore.add(
            item: item, amountFening: amountFening,
            accountID: IntentDefaults.accountID, memberID: IntentDefaults.memberID,
            in: context
        )
        LastLogged.record(id: e.id, name: item)
        ExpenseStore.reloadWidgets()
        return .result()
    }
}

/// The "Saved, tap to undo" button shown for 3 seconds after a widget save.
struct UndoLastLogIntent: AppIntent {
    static var title: LocalizedStringResource = "Undo last expense"
    static var isDiscoverable: Bool { false }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        if let last = LastLogged.recent() {
            let context = Persistence.makeContainer().mainContext
            let id = last.id
            if let e = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.id == id })))?.first {
                ExpenseStore.softDelete(e, in: context)
            }
        }
        LastLogged.clear()
        ExpenseStore.reloadWidgets()
        return .result()
    }
}

/// Control Center, lock-screen control and Action button: open the app on the quick-add sheet.
struct OpenQuickAddIntent: AppIntent {
    static var title: LocalizedStringResource = "Log expense"
    static var description = IntentDescription("Opens quick add with the keypad ready.")
    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppGroup.defaults.set(true, forKey: "pendingQuickAdd")
        return .result()
    }
}

/// Siri and Shortcuts: "Log expense" asks for amount and item, saves without opening the app.
struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Log expense"
    static var description = IntentDescription("Saves an expense. The category is filled in by the app's rules.")

    @Parameter(title: "Amount (KM)", requestValueDialog: "How much?")
    var amount: Double

    @Parameter(title: "Item", requestValueDialog: "What was it for?")
    var item: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) KM for \(\.$item)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let fening = Int((amount * 100).rounded())
        guard fening > 0 else {
            return .result(dialog: "The amount has to be more than zero.")
        }
        let context = Persistence.makeContainer().mainContext
        let e = ExpenseStore.add(
            item: item, amountFening: fening,
            accountID: IntentDefaults.accountID, memberID: IntentDefaults.memberID,
            in: context
        )
        LastLogged.record(id: e.id, name: item)
        let category = ExpenseStore.categoryName(for: e, in: context)
        let summary = Money.format(fening: fening) + (category.map { " · \($0)" } ?? "")
        return .result(dialog: "Logged \(summary)")
    }
}
