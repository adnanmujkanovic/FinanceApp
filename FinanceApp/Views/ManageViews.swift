import SwiftUI
import SwiftData

// MARK: - Accounts

struct AccountsSettings: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]
    @State private var newName = ""
    @State private var newType: AccountType = .current

    var body: some View {
        Form {
            ForEach(accounts) { a in
                Section {
                    TextField("Name", text: bind(a, \.name))
                    Picker("Type", selection: bind(a, \.type)) {
                        Text("Cash").tag(AccountType.cash)
                        Text("Current account").tag(AccountType.current)
                        Text("Overdraft account").tag(AccountType.overdraft)
                        Text("Credit card").tag(AccountType.credit)
                    }
                    LabeledContent("Balance today") {
                        MoneyField(title: "0 KM", fening: balanceToday(a), allowNegative: true)
                    }
                    if a.type == .overdraft || a.type == .credit {
                        LabeledContent(a.type == .credit ? "Credit limit" : "Overdraft limit") {
                            MoneyField(title: "0 KM", fening: bind(a, \.overdraftLimitFening))
                        }
                        LabeledContent("Interest per year (%)") {
                            TextField("0", value: bind(a, \.aprPercent), format: .number)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
                        }
                    }
                }
            }
            Section {
                TextField("New account or card", text: $newName)
                Picker("Type", selection: $newType) {
                    Text("Cash").tag(AccountType.cash)
                    Text("Current account").tag(AccountType.current)
                    Text("Overdraft account").tag(AccountType.overdraft)
                    Text("Credit card").tag(AccountType.credit)
                }
                Button("Add") {
                    let n = newName.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty else { return }
                    context.insert(Account(name: n, type: newType, sortOrder: accounts.count))
                    newName = ""
                }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: {
                Text("Type the balance exactly as your bank or card shows it today, with a minus if you are in the red (for example -520 on a card). From then on income raises it and spending lowers it. If you pay a card from another account, type the new balance on both, or tell me and I will add transfers.")
            }
        }
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bind<T>(_ a: Account, _ path: ReferenceWritableKeyPath<Account, T>) -> Binding<T> {
        Binding(get: { a[keyPath: path] }, set: { a[keyPath: path] = $0; a.updatedAt = .now; a.needsSync = true })
    }

    /// Edits the balance as the bank shows it (negative for a card or overdraft in the red).
    /// Internally it moves the opening balance so that opening + income - spent equals what you typed.
    private func balanceToday(_ a: Account) -> Binding<Int> {
        Binding(
            get: { MonthStats.balance(of: a, expenses: expenses, incomes: incomes) },
            set: { target in
                let delta = target - MonthStats.balance(of: a, expenses: expenses, incomes: incomes)
                guard delta != 0 else { return }
                a.openingBalanceFening += delta
                a.updatedAt = .now
                a.needsSync = true
            }
        )
    }
}

// MARK: - Categories

struct CategoriesSettings: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @State private var merging: ExpenseCategory?
    @State private var newName = ""
    @State private var newGroup: CategoryGroup = .wants

    private var active: [ExpenseCategory] { categories.filter { !$0.archived } }
    private var archived: [ExpenseCategory] { categories.filter { $0.archived } }

    var body: some View {
        Form {
            ForEach(CategoryGroup.allCases, id: \.self) { g in
                Section(g.rawValue) {
                    ForEach(active.filter { $0.group == g }) { c in
                        HStack {
                            Image(systemName: c.icon).foregroundStyle(g.color).frame(width: 24)
                            TextField("Name", text: Binding(
                                get: { c.name },
                                set: { c.name = $0; touch(c) }
                            ))
                        }
                        .swipeActions {
                            Button("Merge") { merging = c }.tint(.indigo)
                            Button("Archive", role: .destructive) { c.archived = true; touch(c) }
                        }
                        .contextMenu {
                            Picker("Group", selection: Binding(get: { c.group }, set: { c.group = $0; touch(c) })) {
                                ForEach(CategoryGroup.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            Button("Merge into another…", systemImage: "arrow.triangle.merge") { merging = c }
                        }
                    }
                }
            }
            Section {
                TextField("New category", text: $newName)
                Picker("Group", selection: $newGroup) {
                    ForEach(CategoryGroup.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Button("Add category") {
                    let n = newName.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty, !categories.contains(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) else { return }
                    context.insert(ExpenseCategory(name: n, group: newGroup, sortOrder: categories.count))
                    newName = ""
                }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: {
                Text("Swipe a category to merge it into another: every entry moves, so you never end up with duplicates. Long-press to change its group.")
            }
            if !archived.isEmpty {
                Section("Archived") {
                    ForEach(archived) { c in
                        HStack {
                            Text(c.name).foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore") { c.archived = false; touch(c) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $merging) { source in
            MergeSheet(source: source)
        }
    }

    private func touch(_ c: ExpenseCategory) { c.updatedAt = .now; c.needsSync = true }
}

struct MergeSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    let source: ExpenseCategory

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(categories.filter { !$0.archived && $0.id != source.id }) { target in
                        Button {
                            ExpenseStore.mergeCategory(source, into: target, in: context)
                            dismiss()
                        } label: {
                            Label(target.name, systemImage: target.icon)
                        }
                    }
                } footer: {
                    Text("All entries, learned items and budget from \"\(source.name)\" move to the category you pick. \"\(source.name)\" is then archived.")
                }
            }
            .navigationTitle("Merge \(source.name) into…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Keyword rules

struct RulesSettings: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \KeywordRule.keyword) private var rules: [KeywordRule]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @State private var keyword = ""
    @State private var categoryID: UUID?

    var body: some View {
        Form {
            Section {
                TextField("Keyword (e.g. Konzum)", text: $keyword)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("Category", selection: $categoryID) {
                    Text("Choose…").tag(UUID?.none)
                    ForEach(categories.filter { !$0.archived }) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                Button("Add rule") {
                    let k = TextNormalizer.normalize(keyword)
                    guard !k.isEmpty, let categoryID else { return }
                    if let existing = rules.first(where: { $0.keyword == k }) { existing.categoryID = categoryID }
                    else { context.insert(KeywordRule(keyword: k, categoryID: categoryID)) }
                    keyword = ""
                }
                .disabled(TextNormalizer.normalize(keyword).isEmpty || categoryID == nil)
            } footer: {
                Text("If an item contains a keyword, it gets that category with no network call. The longest matching keyword wins, and anything the family already corrected takes priority.")
            }

            Section("Rules (\(rules.count))") {
                ForEach(rules) { r in
                    HStack {
                        Text(r.keyword)
                        Spacer()
                        Text(categories.first { $0.id == r.categoryID }?.name ?? "—").foregroundStyle(.secondary)
                    }
                }
                .onDelete { idx in for i in idx { context.delete(rules[i]) } }
            }
        }
        .navigationTitle("Keyword rules")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Widget items

/// Pinned items always appear first on the widget, ahead of the most frequent ones.
struct WidgetItemsSettings: View {
    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]

    @State private var pinned: [String] = StandardItems.pinned
    @State private var newItem = ""

    private var suggestions: [String] {
        StandardItems.suggestions.filter { s in !pinned.contains { TextNormalizer.normalize($0) == TextNormalizer.normalize(s) } }
    }

    var body: some View {
        Form {
            Section {
                ForEach(pinned, id: \.self) { Text($0) }
                    .onDelete { pinned.remove(atOffsets: $0); save() }
                    .onMove { pinned.move(fromOffsets: $0, toOffset: $1); save() }
                if pinned.count < 5 {
                    HStack {
                        TextField("Pin an item (e.g. Coffee)", text: $newItem)
                        Button("Pin") { pin(newItem); newItem = "" }
                            .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            } header: { Text("Pinned (max 5)") } footer: {
                Text("The medium widget shows pinned items first, then your most frequent. Items whose price never changes save in one tap; others open the keypad.")
            }

            if !suggestions.isEmpty && pinned.count < 5 {
                Section("Everyday items") {
                    ForEach(suggestions, id: \.self) { name in
                        Button { pin(name) } label: {
                            HStack { Text(name); Spacer(); Image(systemName: "plus.circle").foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Widget items")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func pin(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, pinned.count < 5, !pinned.contains(where: { TextNormalizer.normalize($0) == TextNormalizer.normalize(n) }) else { return }
        pinned.append(n)
        save()
    }

    private func save() {
        AppGroup.defaults.set(pinned, forKey: "pinnedItems")
        ExpenseStore.reloadWidgets()
    }
}

// MARK: - Recently deleted

/// Deletes are soft (so sync and the CSV never lose history); this is where they can be brought back.
struct RecentlyDeletedView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Expense> { $0.deleted }, sort: \Expense.updatedAt, order: .reverse)
    private var deleted: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    var body: some View {
        List {
            ForEach(deleted) { e in
                HStack {
                    VStack(alignment: .leading) {
                        Text(e.item.isEmpty ? "Expense" : e.item)
                        Text(e.occurredAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Money.format(fening: e.amountFening)).monospacedDigit()
                    Button("Restore") {
                        e.deleted = false
                        ExpenseStore.touch(e)
                        try? context.save()
                        ExpenseStore.reloadWidgets()
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
        .overlay {
            if deleted.isEmpty {
                ContentUnavailableView("Nothing deleted", systemImage: "trash.slash",
                                       description: Text("Deleted entries show up here so you can restore them."))
            }
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
    }
}
