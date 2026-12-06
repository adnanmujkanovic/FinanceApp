import SwiftUI
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers

/// The CSV share sheet payload. Generated lazily so the file is only written when shared.
struct CSVFile: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("expenses.csv")
            try Data(file.text.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

struct EntriesView: View {
    @Environment(\.modelContext) private var context
    @Environment(SyncEngine.self) private var sync

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Member.name) private var members: [Member]

    @State private var search = ""
    @State private var editing: Expense?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<UUID>()

    @State private var categoryFilter: UUID?
    @State private var accountFilter: UUID?
    @State private var memberFilter: UUID?
    @State private var labelFilter: String?

    private var allLabels: [String] { Array(Set(expenses.flatMap(\.labels))).sorted() }
    private var filtersActive: Bool {
        categoryFilter != nil || accountFilter != nil || memberFilter != nil || labelFilter != nil
    }

    private var filtered: [Expense] {
        let q = TextNormalizer.normalize(search)
        return expenses.filter { e in
            if let c = categoryFilter, e.categoryID != c { return false }
            if let a = accountFilter, e.accountID != a { return false }
            if let m = memberFilter, e.memberID != m { return false }
            if let l = labelFilter, !e.labels.contains(l) { return false }
            guard !q.isEmpty else { return true }
            let categoryName = categories.first { $0.id == e.categoryID }?.name ?? ""
            let amountQuery = search.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            return TextNormalizer.normalize(e.item).contains(q)
                || TextNormalizer.normalize(categoryName).contains(q)
                || (amountQuery.first?.isNumber == true && Money.csv(fening: e.amountFening).hasPrefix(amountQuery))
                || e.labels.contains { TextNormalizer.normalize($0).contains(q) }
        }
    }

    private var days: [(day: Date, entries: [Expense])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.occurredAt) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }

    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                if filtersActive {
                    Section {
                        Button("Clear filters", systemImage: "xmark.circle") {
                            categoryFilter = nil; accountFilter = nil; memberFilter = nil; labelFilter = nil
                        }
                    }
                }
                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.entries) { e in
                            ExpenseRow(expense: e, categories: categories, accounts: accounts, members: members)
                                .tag(e.id)
                                .contentShape(Rectangle())
                                .onTapGesture { if editMode == .inactive { editing = e } }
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
                            Text(group.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            Spacer()
                            Text(Money.format(fening: group.entries.reduce(0) { $0 + $1.amountFening }))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .refreshable { await sync.syncNow() }
            .overlay {
                if expenses.isEmpty {
                    ContentUnavailableView("No entries yet", systemImage: "tray",
                                           description: Text("Tap + to log your first spend."))
                } else if filtered.isEmpty {
                    ContentUnavailableView.search
                }
            }
            .searchable(text: $search, prompt: "Search item, category, label or amount")
            .navigationTitle("Entries")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) { filterMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(
                        item: CSVFile(text: CSVExport.make(expenses: expenses, categories: categories, accounts: accounts, members: members)),
                        preview: SharePreview("expenses.csv")
                    ) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if editMode == .active {
                        Menu("Set category (\(selection.count))") {
                            ForEach(categories.filter { !$0.archived }) { c in
                                Button { bulkSet(c) } label: { Label(c.name, systemImage: c.icon) }
                            }
                        }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button("Delete", role: .destructive) { bulkDelete() }
                            .disabled(selection.isEmpty)
                    }
                }
            }
            .sheet(item: $editing) { EditExpenseView(expense: $0) }
        }
        .floatingAddButton()
    }

    private var filterMenu: some View {
        Menu {
            Picker("Category", selection: $categoryFilter) {
                Text("Any category").tag(UUID?.none)
                ForEach(categories.filter { !$0.archived }) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            Picker("Account", selection: $accountFilter) {
                Text("Any account").tag(UUID?.none)
                ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            Picker("Member", selection: $memberFilter) {
                Text("Anyone").tag(UUID?.none)
                ForEach(members) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            if !allLabels.isEmpty {
                Picker("Label", selection: $labelFilter) {
                    Text("Any label").tag(String?.none)
                    ForEach(allLabels, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
        } label: {
            Image(systemName: filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityLabel("Filters")
    }

    private func bulkSet(_ category: ExpenseCategory) {
        for e in expenses where selection.contains(e.id) {
            ExpenseStore.setCategory(e, to: category, in: context)
        }
        selection.removeAll()
        editMode = .inactive
    }

    private func bulkDelete() {
        for e in expenses where selection.contains(e.id) { ExpenseStore.softDelete(e, in: context) }
        selection.removeAll()
        editMode = .inactive
    }
}
