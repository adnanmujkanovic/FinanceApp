import Foundation
import SwiftData

/// First-launch data: the fixed category list, three accounts, a default member, keyword rules.
/// Mirrors create_household() in supabase/migrations/0001_init.sql.
@MainActor
enum Seeder {
    private static let categories: [(name: String, group: CategoryGroup, icon: String)] = [
        ("Groceries", .needs, "cart"),
        ("Eating out/coffee", .wants, "cup.and.saucer"),
        ("Fuel and transport", .needs, "fuelpump"),
        ("Utilities", .needs, "bolt"),
        ("Housing", .needs, "house"),
        ("Phone and internet", .needs, "wifi"),
        ("Kids and school", .needs, "backpack"),
        ("Health", .needs, "cross.case"),
        ("Household", .needs, "washer"),
        ("Clothing", .wants, "tshirt"),
        ("Personal care", .wants, "comb"),
        ("Gifts", .wants, "gift"),
        ("Entertainment", .wants, "popcorn"),
        ("Car", .needs, "car"),
        ("Fees and interest", .needs, "percent"),
        ("Savings transfer", .savings, "banknote"),
        ("Other", .wants, "ellipsis.circle"),
    ]

    static func seedIfNeeded(in context: ModelContext) {
        guard !HomeMode.enabled else { return }
        let count = (try? context.fetchCount(FetchDescriptor<ExpenseCategory>())) ?? 0
        guard count == 0 else { return }

        for (i, c) in categories.enumerated() {
            context.insert(ExpenseCategory(name: c.name, group: c.group, icon: c.icon, sortOrder: i))
        }

        context.insert(Account(name: "Cash", type: .cash, sortOrder: 0))
        context.insert(Account(name: "BBI", type: .overdraft, sortOrder: 1))
        context.insert(Account(name: "Intesa", type: .current, sortOrder: 2))

        let me = Member(name: "Me")
        context.insert(me)
        if AppGroup.defaults.string(forKey: "currentMemberID") == nil {
            AppGroup.defaults.set(me.id.uuidString, forKey: "currentMemberID")
        }

        try? context.save() // so the rules below can look categories up by name
        seedKeywordRules(in: context)
        try? context.save()
        ExpenseStore.reloadWidgets()
    }

    /// Starter keyword rules, matched to categories by name. Idempotent; also used after joining a household.
    static func seedKeywordRules(in context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<KeywordRule>())) ?? 0) == 0 else { return }
        let cats = (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? []
        let byName = Dictionary(cats.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for (categoryName, keywords) in StarterRules.byCategoryName {
            guard let cat = byName[categoryName] else { continue }
            for k in keywords {
                context.insert(KeywordRule(keyword: TextNormalizer.normalize(k), categoryID: cat.id))
            }
        }
    }
}
