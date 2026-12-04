import Foundation
import SwiftData

/// "Home display" mode for a shared tablet: calendar, tasks, chores, shopping, meals. No money at all.
/// The tablet does not just hide the money screens: it stops downloading money tables and removes the local copy,
/// so nothing about bank statements or spending is on the device.
enum HomeMode {
    static let key = "homeMode"

    static var enabled: Bool {
        get { AppGroup.defaults.bool(forKey: key) }
        set { AppGroup.defaults.set(newValue, forKey: key) }
    }

    /// Tables that carry money. Skipped by sync while home mode is on.
    static let moneyTables: Set<String> = [
        "accounts", "categories", "category_memory", "expenses", "incomes", "income_sources", "loans",
        "planned_payments", "bill_inbox", "shared_costs", "properties", "expectations",
    ]

    /// Deletes the local copy of everything financial and forgets the pull positions, so turning home mode off
    /// later downloads it again from the start.
    @MainActor
    static func purgeMoney(in context: ModelContext, household: UUID?) {
        for e in (try? context.fetch(FetchDescriptor<Expense>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<Income>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<IncomeSource>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<Loan>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<SharedCost>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<Property>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<Expectation>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<BillInboxItem>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<PlannedPayment>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<Account>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<CategoryMemory>())) ?? [] { context.delete(e) }
        for e in (try? context.fetch(FetchDescriptor<KeywordRule>())) ?? [] { context.delete(e) }
        try? context.save()
        if let household {
            for table in moneyTables {
                AppGroup.defaults.removeObject(forKey: "pull.\(household.uuidString).\(table)")
            }
        }
    }
}
