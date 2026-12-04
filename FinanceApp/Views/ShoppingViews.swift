import SwiftUI
import SwiftData

struct ShoppingListView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @Query(filter: #Predicate<ShoppingItem> { !$0.deleted }, sort: \ShoppingItem.name) private var items: [ShoppingItem]

    @State private var text = ""
    @State private var logging = false
    @FocusState private var focused: Bool

    private var open: [ShoppingItem] { items.filter { !$0.bought } }
    private var inBasket: [ShoppingItem] { items.filter { $0.bought } }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add item (milk, bread…)", text: $text)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: { Text("Tip: say \"Hey Siri, add to the shopping list in Family\".") }

            if items.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("Nothing to buy", systemImage: "cart")
                    } description: { Text("Add an item above. Both phones see the same list.") }
                }
            }

            if !open.isEmpty {
                Section("To buy (\(open.count))") {
                    ForEach(open) { row($0) }
                        .onDelete { idx in remove(idx.map { open[$0] }) }
                }
            }
            if !inBasket.isEmpty {
                Section("In the basket (\(inBasket.count))") {
                    ForEach(inBasket) { row($0) }
                        .onDelete { idx in remove(idx.map { inBasket[$0] }) }
                    Button { logging = true } label: {
                        Label("Log what you paid", systemImage: "banknote")
                    }
                    Button("Clear the basket", role: .destructive) { remove(inBasket) }
                }
            }
        }
        .navigationTitle("Shopping")
        .sheet(isPresented: $logging) { LogShoppingSheet(basket: inBasket) }
    }

    private func row(_ item: ShoppingItem) -> some View {
        Button {
            item.bought.toggle()
            HouseholdStore.touch(item)
            try? context.save()
            Haptics.tap()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.bought ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.bought ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).strikethrough(item.bought).foregroundStyle(item.bought ? Color.secondary : Color.primary)
                    if !item.addedBy.isEmpty {
                        Text("added by \(item.addedBy)").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    private func add() {
        let memberID = UUID(uuidString: currentMemberID)
        HouseholdStore.addShopping(text, by: memberID, in: context)
        text = ""
        focused = true
        Haptics.tap()
    }

    private func remove(_ list: [ShoppingItem]) {
        for i in list {
            i.deleted = true
            HouseholdStore.touch(i)
        }
        try? context.save()
    }
}

/// One tap from the basket to a grocery expense: enter the receipt total and the account.
struct LogShoppingSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @AppStorage("lastAccountID", store: AppGroup.defaults) private var lastAccountID = ""

    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    let basket: [ShoppingItem]
    @State private var amount = 0
    @State private var accountID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Receipt total") { MoneyField(title: "0 KM", fening: $amount) }
                    Picker("Paid from", selection: $accountID) {
                        ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                } footer: {
                    Text(basket.map(\.name).joined(separator: ", "))
                }
            }
            .navigationTitle("Log purchase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(amount <= 0) }
            }
            .onAppear { accountID = UUID(uuidString: lastAccountID) ?? accounts.first?.id }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let names = basket.map(\.name).joined(separator: ", ")
        let e = ExpenseStore.add(
            item: "Groceries: " + names, amountFening: amount,
            accountID: accountID, memberID: UUID(uuidString: currentMemberID), labels: ["shopping"], in: context
        )
        if let groceries = categories.first(where: { $0.name == "Groceries" }) {
            e.categoryID = groceries.id
            e.categorySource = .manual
            ExpenseStore.touch(e)
        }
        for i in basket {
            i.deleted = true
            HouseholdStore.touch(i)
        }
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
