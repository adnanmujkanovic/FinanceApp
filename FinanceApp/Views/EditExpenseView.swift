import SwiftUI
import SwiftData

struct EditExpenseView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]

    let expense: Expense

    @State private var item = ""
    @State private var amountText = ""
    @State private var date = Date()
    @State private var categoryID: UUID?
    @State private var accountID: UUID?
    @State private var memberID: UUID?
    @State private var labelsText = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Item", text: $item)
                    TextField("Amount (KM)", text: $amountText)
                        .keyboardType(.decimalPad)
                    DatePicker("Date", selection: $date)
                }
                Section {
                    Picker("Category", selection: $categoryID) {
                        Text("Uncategorized").tag(UUID?.none)
                        ForEach(categories.filter { !$0.archived }) { c in
                            Text(c.name).tag(UUID?.some(c.id))
                        }
                    }
                    Picker("Account", selection: $accountID) {
                        Text("None").tag(UUID?.none)
                        ForEach(accounts) { a in Text(a.name).tag(UUID?.some(a.id)) }
                    }
                    Picker("Logged by", selection: $memberID) {
                        Text("Unknown").tag(UUID?.none)
                        ForEach(members) { m in Text(m.name).tag(UUID?.some(m.id)) }
                    }
                }
                Section {
                    TextField("Labels (comma separated)", text: $labelsText)
                    TextField("Note", text: $note)
                }
            }
            .navigationTitle("Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(Money.parseFening(amountText) == nil)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        item = expense.item
        amountText = Money.csv(fening: expense.amountFening).replacingOccurrences(of: ".", with: ",")
        date = expense.occurredAt
        categoryID = expense.categoryID
        accountID = expense.accountID
        memberID = expense.memberID
        labelsText = expense.labels.joined(separator: ", ")
        note = expense.note
    }

    private func save() {
        guard let fening = Money.parseFening(amountText) else { return }
        expense.item = item.trimmingCharacters(in: .whitespacesAndNewlines)
        expense.amountFening = fening
        expense.occurredAt = date
        expense.accountID = accountID
        expense.memberID = memberID
        expense.note = note
        expense.labels = labelsText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if categoryID != expense.categoryID, let id = categoryID,
           let cat = categories.first(where: { $0.id == id }) {
            // A manual category change also teaches the memory tier.
            ExpenseStore.setCategory(expense, to: cat, in: context)
        } else if categoryID == nil {
            expense.categoryID = nil
            expense.categorySource = .none
            expense.confidence = nil
        }
        ExpenseStore.touch(expense)
        try? context.save()
        ExpenseStore.reloadWidgets()
        dismiss()
    }
}
