import SwiftUI
import SwiftData

/// One entry: item + amount, with an editable category chip and a "Check" badge.
struct ExpenseRow: View {
    @Environment(\.modelContext) private var context
    let expense: Expense
    let categories: [ExpenseCategory]
    let accounts: [Account]

    private var category: ExpenseCategory? { categories.first { $0.id == expense.categoryID } }
    private var account: Account? { accounts.first { $0.id == expense.accountID } }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(expense.item.isEmpty ? (category?.name ?? "Expense") : expense.item)
                    .font(.body)
                HStack(spacing: 6) {
                    categoryChip
                    if expense.needsCheck {
                        Text("Check")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.25)))
                    }
                    if let account {
                        Text(account.name).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            Text(Money.format(fening: expense.amountFening))
                .monospacedDigit()
        }
    }

    private var categoryChip: some View {
        Menu {
            ForEach(categories.filter { !$0.archived }) { c in
                Button {
                    ExpenseStore.setCategory(expense, to: c, in: context)
                } label: {
                    Label(c.name, systemImage: c.icon)
                }
            }
        } label: {
            Text(category?.name ?? "Uncategorized")
                .font(.caption)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.accentColor.opacity(category == nil ? 0.08 : 0.18)))
        }
    }
}
