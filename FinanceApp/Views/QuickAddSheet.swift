import SwiftUI
import SwiftData
import PhotosUI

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
    @Environment(AuthService.self) private var auth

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
    @State private var currency = "BAM"
    @State private var rateText = ""
    @State private var photo: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var scanning = false
    @State private var scanMessage: String?

    /// Rough starting rates (KM for one unit); change them in the field. EUR is fixed by the currency board.
    private static let startRates: [String: Double] = ["SEK": 0.18, "USD": 1.70, "GBP": 2.25]
    private static let currencies = ["BAM", "EUR", "SEK", "USD", "GBP"]

    private var rate: Double {
        switch currency {
        case "BAM": return 1
        case "EUR": return Money.bamPerEuro
        default: return Double(rateText.replacingOccurrences(of: ",", with: ".")) ?? Self.startRates[currency] ?? 1
        }
    }
    private var currencyLabel: String { currency == "BAM" ? "KM" : currency }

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
        ScrollView {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { sayMode = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mic.fill").font(.title3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Say it").font(.subheadline.weight(.heavy))
                            Text("One sentence").font(.caption2).opacity(0.8)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 56)
                    .glassSurface(RoundedRectangle(cornerRadius: 18, style: .continuous), tint: Palette.forest, interactive: true)
                }
                .buttonStyle(.plain)
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { Label("Take a photo", systemImage: "camera") }
                    }
                    Button { showLibrary = true } label: { Label("Choose from photos", systemImage: "photo") }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.text.viewfinder").font(.title3).foregroundStyle(Palette.forest)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(scanning ? "Reading…" : "Receipt").font(.subheadline.weight(.heavy))
                            Text("Photo of the bill").font(.caption2).foregroundStyle(Palette.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Palette.ink).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 56)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.card))
                }
                .disabled(scanning)
                .accessibilityLabel("Scan a receipt")
                .photosPicker(isPresented: $showLibrary, selection: $photo, matching: .images)
                .fullScreenCover(isPresented: $showCamera) {
                    CameraPicker { image in
                        if let data = image.jpegData(compressionQuality: 0.8) { Task { await scan(data) } }
                    }
                    .ignoresSafeArea()
                }
            }
            .padding(.horizontal).padding(.top, 16)
            .onChange(of: photo) { _, new in
                if let new { Task { if let d = try? await new.loadTransferable(type: Data.self) { await scan(d) } else { scanMessage = "Could not open that picture." } } }
            }

            // Amount
            Text("\(amount.display) \(currencyLabel)")
                .font(.system(.largeTitle, design: .rounded, weight: .semibold)).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .accessibilityIdentifier("amountDisplay")

            VStack(spacing: 4) {
                Picker("Currency", selection: $currency) {
                    ForEach(Self.currencies, id: \.self) { Text($0 == "BAM" ? "KM" : $0).tag($0) }
                }
                .pickerStyle(.segmented).padding(.horizontal)
                if currency != "BAM" {
                    HStack(spacing: 6) {
                        if currency == "EUR" {
                            Text("1 EUR = 1,95583 KM").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("1 \(currency) =").font(.caption).foregroundStyle(.secondary)
                            TextField("\(Self.startRates[currency] ?? 1)", text: $rateText)
                                .keyboardType(.decimalPad).frame(width: 70).textFieldStyle(.roundedBorder).font(.caption)
                            Text("KM").font(.caption).foregroundStyle(.secondary)
                        }
                        if !amount.isEmpty {
                            Text("= \(Money.format(fening: Int((Double(amount.fening) * rate).rounded())))")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
                if let scanMessage { Text(scanMessage).font(.caption).foregroundStyle(.secondary) }
            }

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
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
            .padding(.horizontal)

            Keypad(amount: $amount)
                .padding(.horizontal)
        }
        .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: save) {
                Text(amount.isEmpty ? "Save" : "Save \(amount.display) \(currencyLabel)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(amount.isEmpty)
            .padding(.horizontal).padding(.vertical, 8)
            .background(Palette.sand.opacity(0.92))
        }
        .readableWidth(480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.sand.ignoresSafeArea())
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
        let converted = Int((Double(amount.fening) * rate).rounded())
        var noteText = note
        if currency != "BAM" {
            let original = "\(amount.display) \(currency)"
            noteText = noteText.isEmpty ? original : "\(noteText) (\(original))"
        }
        let result = ExpenseStore.addManual(
            item: item,
            amountFening: converted,
            accountID: accountID,
            memberID: UUID(uuidString: currentMemberID),
            occurredAt: date,
            labels: labels,
            note: noteText,
            in: context
        )
        if currency != "BAM" {
            result.expense.currency = currency
            ExpenseStore.touch(result.expense)
        }
        if let accountID { lastAccountID = accountID.uuidString }
        Haptics.success()
        toast.show(result.expense.id, note: result.matchedExisting ? "Matched with your bank text or receipt, not added twice" : nil)
        dismiss()
    }

    /// Reads the picked receipt photo and fills in the shop, the amount and the date. Everything stays editable.
    private func scan(_ data: Data) async {
        scanning = true
        scanMessage = nil
        defer { scanning = false; photo = nil }
        do {
            let r = try await ReceiptScanner.read(data, auth: auth)
            guard r.readable, let total = r.total, total > 0 else { scanMessage = "I could not read a total on that receipt."; return }
            if let m = r.merchant, !m.isEmpty { item = m }
            let code = (r.currency ?? "BAM") == "KM" ? "BAM" : (r.currency ?? "BAM")
            currency = Self.currencies.contains(code) ? code : "BAM"
            amount = amountEntry(fromFening: Int((total * 100).rounded()))
            if let s = r.summary, !s.isEmpty, note.isEmpty { note = s }
            if let d = r.date, !d.isEmpty {
                let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
                if let parsed = f.date(from: d), parsed <= .now { date = parsed }
            }
            scanMessage = "Read from the receipt. Check the amount, then save."
        } catch {
            scanMessage = "Could not read the receipt: \(error.localizedDescription)"
        }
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
                                .frame(maxWidth: .infinity, minHeight: 46)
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
