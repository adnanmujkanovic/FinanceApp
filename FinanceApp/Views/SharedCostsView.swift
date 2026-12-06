import SwiftUI
import SwiftData

struct SharedCostsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<SharedCost> { !$0.deleted }, sort: \SharedCost.occurredAt, order: .reverse) private var costs: [SharedCost]
    @Query(sort: \Member.name) private var members: [Member]

    @State private var adding = false
    @State private var confirmSettle = false

    private func name(_ id: UUID?) -> String { members.first { $0.id == id }?.name ?? "Someone" }
    private var open: [SharedCost] { costs.filter { !$0.settled } }

    var body: some View {
        let balances = SplitMath.balances(costs: open, members: members.map(\.id))
        let transfers = SplitMath.settleUp(balances)
        List {
            Section("Who owes whom") {
                if transfers.isEmpty {
                    Label("All square", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
                ForEach(transfers.indices, id: \.self) { i in
                    let t = transfers[i]
                    Text("\(name(t.from)) owes \(name(t.to)) \(Money.format(fening: t.fening))").font(.headline)
                }
                if !transfers.isEmpty {
                    Button("Mark everything as settled") { confirmSettle = true }
                }
            }
            Section("Shared costs") {
                if costs.isEmpty { Text("Add something one of you paid for the family, like a school trip or the plumber.").foregroundStyle(.secondary) }
                ForEach(costs) { c in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(c.title)
                            Text("\(name(c.paidBy)) paid · \(c.occurredAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Money.format(fening: c.amountFening)).monospacedDigit()
                            .foregroundStyle(c.settled ? .secondary : .primary)
                    }
                    .swipeActions {
                        Button(role: .destructive) { c.deleted = true; touch(c) } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
        }
        .navigationTitle("Shared costs")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add shared cost") } }
        .sheet(isPresented: $adding) { SharedCostEditor() }
        .confirmationDialog("Mark all open costs as settled?", isPresented: $confirmSettle, titleVisibility: .visible) {
            Button("Settled") {
                for c in open { c.settled = true; touch(c) }
                try? context.save()
            }
        }
    }

    private func touch(_ c: SharedCost) { c.updatedAt = .now; c.needsSync = true; try? context.save() }
}

struct SharedCostEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Member.name) private var members: [Member]

    @State private var title = ""
    @State private var amount = ""
    @State private var payer: UUID?
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                TextField("What was it", text: $title)
                TextField("Amount (KM)", text: $amount).keyboardType(.decimalPad)
                Picker("Paid by", selection: $payer) {
                    ForEach(members) { Text($0.name).tag(Optional($0.id)) }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }
            .navigationTitle("Shared cost")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(fening == 0 || title.isEmpty) }
            }
            .onAppear { if payer == nil { payer = members.first?.id } }
        }
    }

    private var fening: Int {
        Int(((Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0) * 100).rounded())
    }

    private func save() {
        context.insert(SharedCost(title: title.trimmingCharacters(in: .whitespaces), amountFening: fening, paidBy: payer, occurredAt: date))
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
