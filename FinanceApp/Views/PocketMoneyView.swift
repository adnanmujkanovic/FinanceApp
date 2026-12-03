import SwiftUI
import SwiftData

/// Each child's pocket money: balance, chores that pay a reward, and a ledger of what came in and went out.
struct PocketMoneyView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted && !$0.done }, sort: \FamilyTask.title) private var tasks: [FamilyTask]
    @Query(filter: #Predicate<PocketEntry> { !$0.deleted }, sort: \PocketEntry.occurredAt, order: .reverse) private var entries: [PocketEntry]

    @State private var moving: (pot: Pot, kind: PocketKind)?
    @State private var addingChoreFor: Pot?

    private var kids: [Pot] { pots.filter { !$0.owner.isEmpty } }

    var body: some View {
        List {
            if kids.isEmpty {
                Section {
                    Text("Give each child a goal first: Budget → Savings goals → new goal, and type the child's name as the owner. That goal becomes their pocket money.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(kids) { pot in
                kidSection(pot)
            }
        }
        .navigationTitle("Pocket money")
        .sheet(isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } })) {
            if let m = moving { PocketMoveSheet(pot: m.pot, kind: m.kind) }
        }
        .sheet(item: $addingChoreFor) { ChoreSheet(pot: $0) }
    }

    @ViewBuilder private func kidSection(_ pot: Pot) -> some View {
        let chores = tasks.filter { $0.assignee.lowercased() == pot.owner.lowercased() }
        let history = entries.filter { $0.child.lowercased() == pot.owner.lowercased() }.prefix(8)
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(pot.owner).font(.headline)
                Text(Money.format(fening: pot.balanceFening))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                if pot.targetFening > 0 {
                    BudgetBar(progress: Double(pot.balanceFening) / Double(pot.targetFening), tint: .yellow)
                    Text("Saving for \(pot.name): \(Money.format(fening: pot.targetFening))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Add money") { moving = (pot, .add) }
                    Button("Spent") { moving = (pot, .spend) }
                    Button("Paid out") { moving = (pot, .payout) }
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
            if pot.monthlyContributionFening > 0 {
                Button("Pay monthly pocket money (\(Money.format(fening: pot.monthlyContributionFening)))") {
                    PocketLedger.record(pot, amount: pot.monthlyContributionFening, note: "Monthly pocket money", in: context)
                    Haptics.success()
                }
            }
        }
        Section("\(pot.owner)'s chores") {
            ForEach(chores) { t in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title)
                        if t.rewardFening > 0 {
                            Text("Earns \(Money.format(fening: t.rewardFening))").font(.caption).foregroundStyle(.green)
                        }
                    }
                    Spacer()
                    Button("Done") { HouseholdStore.complete(t, in: context); Haptics.success() }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                }
            }
            Button("Add a chore", systemImage: "plus.circle") { addingChoreFor = pot }
        }
        if !history.isEmpty {
            Section("Recent") {
                ForEach(Array(history)) { e in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.note.isEmpty ? (e.amountFening >= 0 ? "Money in" : "Money out") : e.note)
                            Text(e.occurredAt.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text((e.amountFening >= 0 ? "+" : "-") + Money.format(fening: abs(e.amountFening)))
                            .monospacedDigit().foregroundStyle(e.amountFening >= 0 ? .green : .primary)
                    }
                }
            }
        }
    }
}

enum PocketKind {
    case add, spend, payout
    var title: String { switch self { case .add: "Add money"; case .spend: "Spent"; case .payout: "Paid out in cash" } }
    var sign: Int { self == .add ? 1 : -1 }
}

@MainActor
enum PocketLedger {
    /// Changes the child's balance and writes the matching ledger line (positive = in, negative = out).
    static func record(_ pot: Pot, amount: Int, note: String, in context: ModelContext) {
        pot.balanceFening += amount
        pot.updatedAt = .now
        pot.needsSync = true
        context.insert(PocketEntry(child: pot.owner, amountFening: amount, note: note))
        try? context.save()
    }
}

struct PocketMoveSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let pot: Pot
    let kind: PocketKind

    @State private var amount = 0
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("Amount") { MoneyField(title: "0 KM", fening: $amount) }
                TextField(kind == .add ? "What for (optional)" : "What was it (optional)", text: $note)
            }
            .navigationTitle("\(kind.title): \(pot.owner)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let fallback = kind == .payout ? "Paid out in cash" : (kind == .spend ? "Spent" : "Added")
                        PocketLedger.record(pot, amount: kind.sign * amount, note: note.isEmpty ? fallback : note, in: context)
                        dismiss()
                    }.disabled(amount <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// A quick way to give one child a chore, optionally repeating every week, with a reward.
struct ChoreSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let pot: Pot

    @State private var title = ""
    @State private var reward = 0
    @State private var weekly = true

    var body: some View {
        NavigationStack {
            Form {
                TextField("Chore (e.g. Set the table)", text: $title)
                LabeledContent("Reward") { MoneyField(title: "0 KM", fening: $reward) }
                Toggle("Every week", isOn: $weekly)
            }
            .navigationTitle("New chore for \(pot.owner)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let t = FamilyTask(title: title.trimmingCharacters(in: .whitespaces))
                        t.assignee = pot.owner
                        t.rewardFening = reward
                        t.dueAt = Calendar.current.startOfDay(for: .now)
                        if weekly { t.repeatUnit = "week"; t.repeatEvery = 1 }
                        context.insert(t)
                        try? context.save()
                        dismiss()
                    }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
