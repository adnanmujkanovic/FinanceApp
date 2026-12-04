import SwiftUI
import SwiftData

@MainActor
enum BillInboxStore {
    /// Logs the bill as spending (category learned from earlier payments to the same vendor) and closes it.
    static func markPaid(_ bill: BillInboxItem, accountID: UUID?, memberID: UUID?, in context: ModelContext) {
        // Joins the bank text or card receipt for the same payment if it is already here, instead of adding it twice.
        ExpenseStore.addManual(
            item: bill.vendor, amountFening: bill.amountFening,
            accountID: accountID, memberID: memberID, labels: ["bill"], in: context
        )
        bill.status = BillInboxItem.paid
        bill.updatedAt = .now
        bill.needsSync = true
        try? context.save()
    }

    static func dismiss(_ bill: BillInboxItem, in context: ModelContext) {
        bill.status = BillInboxItem.dismissed
        bill.updatedAt = .now
        bill.needsSync = true
        try? context.save()
    }

    /// Overdue first, then by due date; bills without a date last.
    static func sorted(_ bills: [BillInboxItem]) -> [BillInboxItem] {
        bills.sorted {
            switch ($0.dueAt, $1.dueAt) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return $0.vendor < $1.vendor
            }
        }
    }
}

/// One bill with its due state and the two actions.
struct BillInboxRow: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @AppStorage("lastAccountID", store: AppGroup.defaults) private var lastAccountID = ""
    let bill: BillInboxItem

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(bill.vendor).font(.body.weight(.medium))
                HStack(spacing: 6) {
                    Text(Money.format(fening: bill.amountFening)).monospacedDigit()
                    if let due = bill.dueAt {
                        Text(due.formatted(.dateTime.day().month(.abbreviated)))
                        if bill.isOverdue() { Chip(text: "Overdue", systemImage: "exclamationmark.triangle.fill", tint: .red) }
                    }
                    if bill.source == "gmail" { Image(systemName: "envelope").foregroundStyle(.secondary) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Paid") {
                BillInboxStore.markPaid(bill, accountID: UUID(uuidString: lastAccountID),
                                        memberID: UUID(uuidString: currentMemberID), in: context)
                Haptics.success()
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { BillInboxStore.dismiss(bill, in: context) } label: {
                Label("Dismiss", systemImage: "xmark")
            }
        }
    }
}

/// "Bills to pay": everything pending in the inbox, overdue ones first. Shown on Today and in Budget.
struct BillInboxSection: View {
    @Query(filter: #Predicate<BillInboxItem> { $0.status == "pending" }) private var pending: [BillInboxItem]
    var title = "Bills to pay"

    var body: some View {
        if !pending.isEmpty {
            Section {
                ForEach(BillInboxStore.sorted(pending)) { BillInboxRow(bill: $0) }
            } header: {
                HStack {
                    Text(title)
                    Spacer()
                    Text(Money.format(fening: pending.reduce(0) { $0 + $1.amountFening }))
                        .monospacedDigit()
                }
            } footer: {
                Text("Found in your email. Tap Paid once you have paid it (it is then logged as spending), or swipe to dismiss.")
            }
        }
    }
}
