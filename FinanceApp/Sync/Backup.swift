import Foundation
import SwiftData
import SwiftUI

/// A JSON copy of everything the family has entered, to keep somewhere safe.
@MainActor
enum Backup {
    static func make(in context: ModelContext, household: UUID) throws -> Data {
        func rows<M: PersistentModel, D: Encodable>(_ type: M.Type, _ map: (M) -> D) -> [D] {
            ((try? context.fetch(FetchDescriptor<M>())) ?? []).map(map)
        }
        let h = household
        let payload: [String: [any Encodable]] = [
            "members": rows(Member.self) { $0.dto(h) },
            "accounts": rows(Account.self) { $0.dto(h) },
            "categories": rows(ExpenseCategory.self) { $0.dto(h) },
            "pots": rows(Pot.self) { $0.dto(h) },
            "expenses": rows(Expense.self) { $0.dto(h) },
            "incomes": rows(Income.self) { $0.dto(h) },
            "loans": rows(Loan.self) { $0.dto(h) },
            "planned_payments": rows(PlannedPayment.self) { $0.dto(h) },
            "family_events": rows(FamilyEvent.self) { $0.dto(h) },
            "shopping_items": rows(ShoppingItem.self) { $0.dto(h) },
            "family_tasks": rows(FamilyTask.self) { $0.dto(h) },
            "meal_entries": rows(MealEntry.self) { $0.dto(h) },
            "family_documents": rows(FamilyDocument.self) { $0.dto(h) },
            "shared_costs": rows(SharedCost.self) { $0.dto(h) },
            "properties": rows(Property.self) { $0.dto(h) },
            "pocket_entries": rows(PocketEntry.self) { $0.dto(h) },
            "expectations": rows(Expectation.self) { $0.dto(h) },
            "income_sources": rows(IncomeSource.self) { $0.dto(h) },
            "bill_inbox": rows(BillInboxItem.self) { $0.dto(h) },
            "family_records": rows(FamilyRecord.self) { $0.dto(h) },
            "routines": rows(Routine.self) { $0.dto(h) },
        ]
        let wrapped = payload.mapValues { $0.map(AnyEncodable.init) }
        var encoder = SyncCoding.encoder
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Envelope(exportedAt: .now, version: 1, tables: wrapped))
    }

    /// Writes the backup to a temporary file and returns it, ready to share.
    static func file(in context: ModelContext, household: UUID) throws -> URL {
        let data = try make(in: context, household: household)
        let name = "family-backup-\(Date.now.formatted(.iso8601.year().month().day())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    private struct Envelope: Encodable {
        let exportedAt: Date
        let version: Int
        let tables: [String: [AnyEncodable]]
    }

    private struct AnyEncodable: Encodable {
        let value: any Encodable
        init(_ v: any Encodable) { value = v }
        func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
    }
}

