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
    @State private var selectedID: UUID?
    @State private var kidMode = false

    private var kids: [Pot] { pots.filter { !$0.owner.isEmpty } }
    private var selected: Pot? { kids.first { $0.id == selectedID } ?? kids.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if kids.isEmpty {
                    Text("Give each child a goal first: Budget → Savings goals → new goal, and type the child's name as the owner. That goal becomes their pocket money.")
                        .foregroundStyle(Palette.muted).card()
                }
                if kids.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(kids) { k in
                                let on = k.id == selected?.id
                                Button { selectedID = k.id } label: {
                                    HStack(spacing: 6) {
                                        MemberDot(name: k.owner, size: 22)
                                        Text(k.owner).font(.subheadline.weight(on ? .heavy : .semibold))
                                    }
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                        .background(Capsule().fill(on ? Palette.ink : Palette.card))
                                        .foregroundStyle(on ? Palette.sand : Palette.ink)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if let pot = selected { kidContent(pot) }
            }
            .padding(16)
            .readableWidth()
        }
        .navigationTitle("Pocket money")
        .sandBackground()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { kidMode.toggle() } label: {
                    Label(kidMode ? "Parent view" : "Kid view", systemImage: kidMode ? "lock.open" : "face.smiling")
                }
            }
        }
        .sheet(isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } })) {
            if let m = moving { PocketMoveSheet(pot: m.pot, kind: m.kind) }
        }
        .sheet(item: $addingChoreFor) { ChoreSheet(pot: $0) }
    }

    @ViewBuilder private func kidContent(_ pot: Pot) -> some View {
        let chores = tasks.filter { $0.assignee.lowercased() == pot.owner.lowercased() }
        let history = Array(entries.filter { $0.child.lowercased() == pot.owner.lowercased() }.prefix(8))

        VStack(alignment: .leading, spacing: 8) {
            Text("\(pot.owner) has").font(.footnote.weight(.heavy)).foregroundStyle(Color.black.opacity(0.6))
            Text(Money.format(fening: pot.balanceFening))
                .font(.system(.largeTitle, design: .rounded, weight: .heavy)).foregroundStyle(Color.black.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.5)
            if pot.targetFening > 0 {
                BudgetBar(progress: Double(pot.balanceFening) / Double(pot.targetFening), tint: .black.opacity(0.75))
                Text("Saving for \(pot.name): \(Money.format(fening: pot.balanceFening)) of \(Money.format(fening: pot.targetFening))")
                    .font(.caption).foregroundStyle(Color.black.opacity(0.65))
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(red: 0.953, green: 0.788, blue: 0.412)))

        if !kidMode {
            HStack(spacing: 8) {
                actionButton("Add", .add, pot, prominent: true)
                actionButton("Spent", .spend, pot, prominent: false)
                actionButton("Paid out", .payout, pot, prominent: false)
            }
        }
        if pot.monthlyContributionFening > 0 && !kidMode {
            Button("Pay monthly pocket money (\(Money.format(fening: pot.monthlyContributionFening)))") {
                PocketLedger.record(pot, amount: pot.monthlyContributionFening, note: "Monthly pocket money", in: context)
                Haptics.success()
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(Palette.forest)
        }

        Text("Chores").font(.headline)
        VStack(spacing: 0) {
            ForEach(chores) { t in
                HStack(spacing: 12) {
                    Button { HouseholdStore.complete(t, in: context); Haptics.success() } label: {
                        Image(systemName: "circle").font(kidMode ? .largeTitle : .title2).foregroundStyle(kidMode ? MemberColor.color(for: pot.owner) : Palette.muted).frame(width: kidMode ? 60 : 44, height: kidMode ? 60 : 44)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Done: \(t.title)")
                    Text(t.title).font(kidMode ? .title3.weight(.bold) : .subheadline.weight(.semibold))
                    Spacer()
                    if t.rewardFening > 0 {
                        Text("+\(Money.format(fening: t.rewardFening))").font(.caption.weight(.heavy))
                            .foregroundStyle(Palette.forest)
                            .padding(.horizontal, 9).padding(.vertical, 3).background(Capsule().fill(Palette.forest.opacity(0.14)))
                    }
                }
                Divider()
            }
            if !kidMode {
                Button { addingChoreFor = pot } label: {
                    Label("Add a chore", systemImage: "plus.circle").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .foregroundStyle(Palette.forest)
            }
        }
        .padding(.horizontal, 14).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.card))

        if !history.isEmpty {
            Text("Recent").font(.headline)
            VStack(spacing: 0) {
                ForEach(history) { e in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.note.isEmpty ? (e.amountFening >= 0 ? "Money in" : "Money out") : e.note).font(.subheadline.weight(.semibold))
                            Text(e.occurredAt.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Text((e.amountFening >= 0 ? "+" : "-") + Money.format(fening: abs(e.amountFening)))
                            .font(.subheadline.weight(.heavy)).monospacedDigit()
                            .foregroundStyle(e.amountFening >= 0 ? Palette.forest : Palette.ink)
                    }
                    .padding(.vertical, 8)
                    Divider()
                }
            }
            .padding(.horizontal, 14).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.card))
        }
    }

    private func actionButton(_ title: String, _ kind: PocketKind, _ pot: Pot, prominent: Bool) -> some View {
        Button { moving = (pot, kind) } label: {
            Text(title).font(.subheadline.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(prominent ? Palette.forest : Palette.card))
                .foregroundStyle(prominent ? Color.white : Palette.ink)
        }
        .buttonStyle(.plain)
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
