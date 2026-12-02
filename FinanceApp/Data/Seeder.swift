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
        let count = (try? context.fetchCount(FetchDescriptor<ExpenseCategory>())) ?? 0
        guard count == 0 else { return }

        var byName: [String: ExpenseCategory] = [:]
        for (i, c) in categories.enumerated() {
            let cat = ExpenseCategory(name: c.name, group: c.group, icon: c.icon, sortOrder: i)
            context.insert(cat)
            byName[c.name] = cat
        }

        context.insert(Account(name: "Cash", type: .cash, sortOrder: 0))
        context.insert(Account(name: "BBI", type: .overdraft, sortOrder: 1))
        context.insert(Account(name: "Intesa", type: .current, sortOrder: 2))

        let me = Member(name: "Me")
        context.insert(me)
        if AppGroup.defaults.string(forKey: "currentMemberID") == nil {
            AppGroup.defaults.set(me.id.uuidString, forKey: "currentMemberID")
        }

        for (categoryName, keywords) in StarterRules.byCategoryName {
            guard let cat = byName[categoryName] else { continue }
            for k in keywords {
                context.insert(KeywordRule(keyword: TextNormalizer.normalize(k), categoryID: cat.id))
            }
        }
        try? context.save()
        ExpenseStore.reloadWidgets()
    }
}
