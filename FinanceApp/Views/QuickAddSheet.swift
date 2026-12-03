import SwiftUI
import SwiftData

/// Amount first, one line for the item, frequent-item chips, account chip, Save.
/// Category is not asked for: it is resolved on save and fixable from the list.
struct QuickAddPrefill: Identifiable, Equatable {
    let id = UUID()
    var item: String
    var amountFening: Int?
    var sayIt: Bool = false
}

struct QuickAddSheet: View {
    var prefill: QuickAddPrefill?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastState.self) private var toast

    @Query(filter: #Predicate<Expense> { !$0.deleted }, sort: \Expense.occurredAt, order: .reverse)
    private var expenses: [Expense]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    @AppStorage("lastAccountID", store: AppGroup.defaults) private var lastAccountID = ""
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @State private var amount = AmountEntry()
    @State private var item = ""
    @State private var accountID: UUID?
    @State private var showMore = false
    @State private var date = Date()
    @State private var note = ""
    @State private var labelsText = ""
    @State private var sayMode = false

    private var frequent: [FrequentItem] {
        FrequentItems.top(from: expenses, limit: 6, pinned: StandardItems.pinned)
    }

    var body: some View {
        if sayMode {
            SayItView(onDone: { dismiss() }, onManual: { sayMode = false })
        } else {
            manual
        }
    }

    private var manual: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Add expense").font(.headline)
                Spacer()
                Button { sayMode = true } label: { Label("Say it", systemImage: "mic.fill").font(.subheadline.weight(.semibold)) }
                    .buttonStyle(.bordered).controlSize(.small)
            }
            .padding(.horizontal).padding(.top, 16)

            // Amount
            Text("\(amount.display) KM")
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .accessibilityIdentifier("amountDisplay")

            TextField("What was it? (optional)", text: $item)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .padding(.horizontal)

            if !frequent.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(frequent) { f in
                            Button {
                                item = f.displayName
                                if amount.isEmpty { amount = amountEntry(fromFening: f.lastAmountFening) }
                            } label: {
                                Text(f.displayName)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }

            // Paid with: every account and card, scrolls sideways when there are many
            VStack(alignment: .leading, spacing: 6) {
                Text("Paid with").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(accounts) { a in
                            Button { accountID = a.id } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: a.type == .credit ? "creditcard.fill" : "banknote").font(.caption)
                                    Text(a.name).lineLimit(1)
                                }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(Capsule().fill(accountID == a.id ? Color.accentColor : Color(.secondarySystemFill)))
                                .foregroundStyle(accountID == a.id ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }

            // Date and note, always visible and readable
            VStack(spacing: 0) {
                DatePicker("Date", selection: $date).datePickerStyle(.compact).padding(.vertical, 6)
                Divider()
                TextField("Note (optional)", text: $note).padding(.vertical, 8)
                if showMore {
                    Divider()
                    TextField("Labels, comma separated", text: $labelsText).padding(.vertical, 8)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
            .padding(.horizontal)

            Spacer(minLength: 0)

            Keypad(amount: $amount)
                .padding(.horizontal)

            Button(action: save) {
                Text("Save")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(amount.isEmpty)
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .readableWidth(480)
        .onAppear {
            accountID = UUID(uuidString: lastAccountID) ?? accounts.first?.id
            if let prefill {
                if prefill.sayIt { sayMode = true }
                item = prefill.item
                if let f = prefill.amountFening { amount = amountEntry(fromFening: f) }
            }
        }
    }

    private func save() {
        let labels = labelsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let result = ExpenseStore.addManual(
            item: item,
            amountFening: amount.fening,
            accountID: accountID,
            memberID: UUID(uuidString: currentMemberID),
            occurredAt: date,
            labels: labels,
            note: note,
            in: context
        )
        if let accountID { lastAccountID = accountID.uuidString }
        Haptics.success()
        toast.show(result.expense.id, note: result.matchedExisting ? "Matched with your bank text or receipt, not added twice" : nil)
        dismiss()
    }

    private func amountEntry(fromFening fening: Int) -> AmountEntry {
        var e = AmountEntry()
        let whole = fening / 100
        let frac = fening % 100
        for ch in String(whole) { if let d = ch.wholeNumberValue { e.press(digit: d) } }
        if frac != 0 {
            e.pressComma()
            for ch in String(format: "%02d", frac) { if let d = ch.wholeNumberValue { e.press(digit: d) } }
        }
        return e
    }
}

private struct Keypad: View {
    @Binding var amount: AmountEntry

    private let rows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        [",", "0", "⌫"],
    ]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        Button { tap(key) } label: {
                            Text(key)
                                .font(.title2.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(key == "⌫" ? "Delete" : key == "," ? "Decimal comma" : key)
                    }
                }
            }
        }
    }

    private func tap(_ key: String) {
        switch key {
        case ",": amount.pressComma()
        case "⌫": amount.backspace()
        default: if let d = Int(key) { amount.press(digit: d) }
        }
    }
}
