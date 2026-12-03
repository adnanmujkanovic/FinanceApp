import Foundation
import SwiftData
import WidgetKit

enum AppGroup {
    /// Shared with the widget extension (week 2). Must match the entitlement in project.yml.
    /// Comes from the `AppGroupID` Info.plist key (built from BUNDLE_PREFIX in Config/Local.xcconfig), so the app,
    /// the widgets and the entitlement always agree. The fallback only matters for tests.
    static let identifier: String = {
        if let id = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String, !id.isEmpty, !id.hasPrefix("$(") {
            return id
        }
        return "group.com.example.financeapp"
    }()

    /// Defaults shared by the app, widgets and intents (standard defaults are per process).
    static let defaults = UserDefaults(suiteName: identifier) ?? .standard
}

/// The most recent widget/Siri save, so a widget can show "Saved, tap to undo" for 3 seconds.
enum LastLogged {
    static let undoWindow: TimeInterval = 3

    static func record(id: UUID, name: String, at date: Date = .now) {
        AppGroup.defaults.set(id.uuidString, forKey: "lastLoggedID")
        AppGroup.defaults.set(name, forKey: "lastLoggedName")
        AppGroup.defaults.set(date.timeIntervalSince1970, forKey: "lastLoggedAt")
    }

    static func clear() {
        AppGroup.defaults.removeObject(forKey: "lastLoggedID")
        AppGroup.defaults.removeObject(forKey: "lastLoggedName")
        AppGroup.defaults.removeObject(forKey: "lastLoggedAt")
    }

    static func recent(now: Date = .now) -> (id: UUID, name: String, at: Date)? {
        let t = AppGroup.defaults.double(forKey: "lastLoggedAt")
        guard t > 0,
              let idString = AppGroup.defaults.string(forKey: "lastLoggedID"),
              let id = UUID(uuidString: idString) else { return nil }
        let at = Date(timeIntervalSince1970: t)
        guard now.timeIntervalSince(at) < undoWindow else { return nil }
        return (id, AppGroup.defaults.string(forKey: "lastLoggedName") ?? "", at)
    }
}

enum Persistence {
    static let schema = Schema([
        Expense.self, ExpenseCategory.self, Account.self, Member.self,
        Pot.self, CategoryMemory.self, KeywordRule.self, PlannedPayment.self, Income.self, IncomeSource.self, Loan.self, BillInboxItem.self,
    ])

    /// Opens the store, trying the shared App Group location first (so the widgets can read it), then the app's own
    /// private store (builds signed with a free Apple ID have no App Group), and in-memory only as a last resort.
    /// It never crashes the app: a failure leaves a visible note in `lastStoreProblem` and in the log.
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        if inMemory, let c = try? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]) {
            return c
        }
        let attempts: [(String, ModelConfiguration)] = [
            ("App Group store", ModelConfiguration(schema: schema, groupContainer: .identifier(AppGroup.identifier))),
            ("private store", ModelConfiguration(schema: schema, groupContainer: .none)),
        ]
        for (name, config) in attempts {
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                lastStoreProblem = "\(name) failed: \(error)"
                print("[FinanceApp] \(lastStoreProblem ?? "")")
            }
        }
        // Keeps the app usable for this session; data entered now is lost on quit. The log line above says why.
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        } catch {
            fatalError("Could not create any ModelContainer: \(error)")
        }
    }

    static var lastStoreProblem: String?
}

/// All writes go through here so updatedAt / needsSync / category memory stay consistent.
@MainActor
enum ExpenseStore {
    @discardableResult
    static func add(
        item: String,
        amountFening: Int,
        accountID: UUID?,
        memberID: UUID?,
        occurredAt: Date = .now,
        labels: [String] = [],
        note: String = "",
        in context: ModelContext
    ) -> Expense {
        let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = Categorizer.resolve(
            item: trimmed,
            memory: memoryMap(in: context),
            rules: ruleList(in: context)
        )
        let expense = Expense(
            occurredAt: occurredAt,
            item: trimmed,
            amountFening: amountFening,
            categoryID: result.categoryID,
            accountID: accountID,
            memberID: memberID,
            labels: labels,
            note: note,
            categorySource: result.source,
            confidence: result.confidence
        )
        context.insert(expense)
        try? context.save()
        reloadWidgets()
        return expense
    }

    /// A manual fix: overwrites the entry's category and the memory for its item text.
    static func setCategory(_ expense: Expense, to category: ExpenseCategory, in context: ModelContext) {
        expense.categoryID = category.id
        expense.categorySource = .manual
        expense.confidence = nil
        touch(expense)
        remember(item: expense.item, categoryID: category.id, in: context)
        try? context.save()
        reloadWidgets()
    }

    static func softDelete(_ expense: Expense, in context: ModelContext) {
        expense.deleted = true
        touch(expense)
        try? context.save()
        reloadWidgets()
    }

    /// Widget data must refresh within 1 second of a save.
    static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func categoryName(for expense: Expense, in context: ModelContext) -> String? {
        guard let id = expense.categoryID else { return nil }
        let d = FetchDescriptor<ExpenseCategory>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(d))?.first?.name
    }

    static func touch(_ expense: Expense) {
        expense.updatedAt = .now
        expense.needsSync = true
    }

    static func remember(item: String, categoryID: UUID, in context: ModelContext) {
        let key = TextNormalizer.normalize(item)
        guard !key.isEmpty else { return }
        let descriptor = FetchDescriptor<CategoryMemory>(predicate: #Predicate { $0.normalizedItem == key })
        if let existing = (try? context.fetch(descriptor))?.first {
            existing.categoryID = categoryID
            existing.hits += 1
            existing.updatedAt = .now
            existing.needsSync = true
        } else {
            context.insert(CategoryMemory(normalizedItem: key, categoryID: categoryID))
        }
    }

    /// Merge `source` into `target`: every entry and memory/rule pointing at source moves, source is archived.
    static func mergeCategory(_ source: ExpenseCategory, into target: ExpenseCategory, in context: ModelContext) {
        let sid = source.id
        let tid = target.id
        if let entries = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.categoryID == sid })) {
            for e in entries { e.categoryID = tid; touch(e) }
        }
        if let mems = try? context.fetch(FetchDescriptor<CategoryMemory>(predicate: #Predicate { $0.categoryID == sid })) {
            for m in mems { m.categoryID = tid; m.updatedAt = .now; m.needsSync = true }
        }
        if let rules = try? context.fetch(FetchDescriptor<KeywordRule>(predicate: #Predicate { $0.categoryID == sid })) {
            for r in rules { r.categoryID = tid }
        }
        target.monthlyBudgetFening += source.monthlyBudgetFening
        target.updatedAt = .now
        target.needsSync = true
        source.archived = true
        source.updatedAt = .now
        source.needsSync = true
        try? context.save()
        reloadWidgets()
    }

    // MARK: - Lookups

    private static func memoryMap(in context: ModelContext) -> [String: UUID] {
        let all = (try? context.fetch(FetchDescriptor<CategoryMemory>())) ?? []
        return Dictionary(all.map { ($0.normalizedItem, $0.categoryID) }, uniquingKeysWith: { a, _ in a })
    }

    private static func ruleList(in context: ModelContext) -> [(keyword: String, categoryID: UUID)] {
        let all = (try? context.fetch(FetchDescriptor<KeywordRule>())) ?? []
        return all.map { ($0.keyword, $0.categoryID) }
    }
}
