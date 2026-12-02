import SwiftUI
import SwiftData

struct EntriesView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    @State private var search = ""
    @State private var editing: Expense?

    private var filtered: [Expense] {
        let q = TextNormalizer.normalize(search)
        guard !q.isEmpty else { return expenses }
        return expenses.filter { e in
            let categoryName = categories.first { $0.id == e.categoryID }?.name ?? ""
            return TextNormalizer.normalize(e.item).contains(q)
                || TextNormalizer.normalize(categoryName).contains(q)
        }
    }

    private var days: [(day: Date, entries: [Expense])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.occurredAt) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.entries) { e in
                            ExpenseRow(expense: e, categories: categories, accounts: accounts)
                                .contentShape(Rectangle())
                                .onTapGesture { editing = e }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        ExpenseStore.softDelete(e, in: context)
                                    } label: { Label("Delete", systemImage: "trash") }
                                    Button { editing = e } label: { Label("Edit", systemImage: "pencil") }
                                        .tint(.blue)
                                }
                        }
                    } header: {
                        HStack {
                            Text(group.day.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text(Money.format(fening: group.entries.reduce(0) { $0 + $1.amountFening }))
                        }
                    }
                }
            }
            .overlay {
                if expenses.isEmpty {
                    ContentUnavailableView("No entries yet", systemImage: "tray",
                                           description: Text("Tap + to log your first spend."))
                }
            }
            .searchable(text: $search, prompt: "Search item or category")
            .navigationTitle("Entries")
            .sheet(item: $editing) { e in
                EditExpenseView(expense: e)
            }
        }
    }
}
