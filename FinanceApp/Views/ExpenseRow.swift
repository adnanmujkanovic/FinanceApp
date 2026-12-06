import SwiftUI
import SwiftData

/// One entry: item + amount, with an editable category chip, a "Check" badge that confirms
/// Claude's guess when tapped, and label chips.
struct ExpenseRow: View {
    @Environment(\.modelContext) private var context
    let expense: Expense
    let categories: [ExpenseCategory]
    let accounts: [Account]
    /// Pass the household's members; the person's name is shown only when there is more than one.
    var members: [Member] = []

    private var memberName: String? {
        guard members.count > 1 else { return nil }
        return members.first { $0.id == expense.memberID }?.name
    }

    private var category: ExpenseCategory? { categories.first { $0.id == expense.categoryID } }
    private var account: Account? { accounts.first { $0.id == expense.accountID } }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: category?.icon ?? "questionmark")
                .font(.callout)
                .foregroundStyle(category?.group.color ?? .secondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill((category?.group.color ?? .secondary).opacity(0.15)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(expense.item.isEmpty ? (category?.name ?? "Expense") : expense.item)
                    .font(.body)
                    .lineLimit(2)
                // Chips wrap instead of clipping on narrow screens and large Dynamic Type sizes.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { chips }
                    VStack(alignment: .leading, spacing: 4) { chips }
                }
            }
            Spacer(minLength: 8)
            Text(Money.format(fening: expense.amountFening))
                .font(.body.weight(.medium))
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var chips: some View {
        categoryChip
        if expense.needsCheck {
            Button {
                // Accepting teaches the memory tier, exactly like a manual fix.
                if let category { ExpenseStore.setCategory(expense, to: category, in: context) }
            } label: {
                Chip(text: "Check", systemImage: "checkmark.circle", tint: .orange)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Tap to confirm the suggested category")
        }
        if let memberName { Chip(text: memberName, systemImage: "person.fill", tint: .teal) }
        if let account { Text(account.name).font(.caption).foregroundStyle(.secondary) }
        ForEach(expense.labels, id: \.self) { Chip(text: $0, systemImage: "tag", tint: .purple) }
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
            Chip(text: category?.name ?? "Uncategorized", tint: category?.group.color ?? .secondary)
        }
    }
}
