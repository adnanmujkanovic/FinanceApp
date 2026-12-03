import Foundation
import SwiftData

/// ATM withdrawals move money from a bank account to the cash wallet; they are not spending.
/// For each withdrawal this marks the expense as a transfer and adds a matching income to the "Cash wallet"
/// account. The income gets the same id as the expense, so every device creates the same single row.
@MainActor
enum CashTransfer {
    static let walletName = "Cash wallet"
    static let marker = "transfer"

    static func looksLikeWithdrawal(_ e: Expense, cashCategoryID: UUID?) -> Bool {
        if let cashCategoryID, e.categoryID == cashCategoryID { return true }
        let t = TextNormalizer.normalize(e.item)
        if t.contains("petrol") || t.contains("gas") { return false }
        return t.contains("atm") || t.contains("isplata got") || t.contains("cash withdrawal")
    }

    static func sync(in context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        guard let wallet = accounts.first(where: { TextNormalizer.normalize($0.name) == TextNormalizer.normalize(walletName) }) else { return }
        let cats = (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? []
        let cashCat = cats.first { TextNormalizer.normalize($0.name) == "cash withdrawal" }
        let expenses = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { !$0.deleted }))) ?? []
        let incomes = (try? context.fetch(FetchDescriptor<Income>())) ?? []
        let existing = Set(incomes.map(\.id))
        var changed = false

        for e in expenses where e.accountID != wallet.id && looksLikeWithdrawal(e, cashCategoryID: cashCat?.id) {
            if !e.isTransfer {
                e.labels.append(marker)
                if let cashCat { e.categoryID = cashCat.id }
                e.updatedAt = .now; e.needsSync = true
                changed = true
            }
            if !existing.contains(e.id) {
                let i = Income(id: e.id, receivedAt: e.occurredAt, source: "Cash from ATM",
                               amountFening: e.amountFening, accountID: wallet.id, memberID: e.memberID, note: marker)
                i.oneOff = true
                context.insert(i)
                changed = true
            }
        }
        if changed { try? context.save() }
    }
}
