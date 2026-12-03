import SwiftUI
import SwiftData

/// On Today: salary and rent that should have arrived by now this month and are not logged yet.
/// One tap records it, so the account balances stay right. With auto-record on, it is logged by itself on the day.
struct PaydaySection: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @AppStorage("autoRecordPayday", store: AppGroup.defaults) private var autoRecord = false

    @Query(filter: #Predicate<IncomeSource> { $0.active }, sort: \IncomeSource.dayOfMonth) private var sources: [IncomeSource]
    @Query(filter: #Predicate<Income> { !$0.deleted }) private var incomes: [Income]

    /// Sources whose day has come (or passed) this month and that are not logged yet.
    private var due: [IncomeSource] {
        let today = Calendar.current.component(.day, from: .now)
        return sources.filter { $0.dayOfMonth <= today && !IncomeBreakdown.isReceived($0, incomes: incomes, now: .now) }
    }

    var body: some View {
        Group {
            if !due.isEmpty {
                Section {
                    ForEach(due) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.subheadline.weight(.semibold))
                                Text("Expected day \(s.dayOfMonth) · \(Money.format(fening: s.amountFening))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Received") { receive(s) }
                                .buttonStyle(.borderedProminent).controlSize(.small)
                        }
                    }
                } header: { Text("Payday") } footer: {
                    Toggle("Record automatically on the day", isOn: $autoRecord).font(.footnote)
                }
            }
        }
        .task(id: due.map(\.id)) {
            guard autoRecord else { return }
            let today = Calendar.current.component(.day, from: .now)
            for s in due where s.dayOfMonth == today { receive(s, haptic: false) }
        }
    }

    private func receive(_ s: IncomeSource, haptic: Bool = true) {
        context.insert(Income(source: s.name, amountFening: s.amountFening, accountID: s.accountID,
                              memberID: s.memberID ?? UUID(uuidString: currentMemberID)))
        try? context.save()
        if haptic { Haptics.success() }
    }
}
