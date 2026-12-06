import SwiftUI
import SwiftData
import WidgetKit

/// "Bought chicken, 30 marks, with Intesa" or "add chore for Zoe: tidy her room". One sentence (typed, or dictated with
/// the microphone key on the keyboard) becomes expenses, tasks and shopping items. Claude reads the sentence on the
/// server; the app shows what it understood and saves only after you press Add.
struct SayItAction: Decodable, Identifiable {
    let id = UUID()
    var kind: String
    var item: String?
    var amountKm: Double?
    var account: String?
    var category: String?
    var title: String?
    var person: String?
    var due: String?
    var chore: Bool?
    var name: String?

    enum CodingKeys: String, CodingKey {
        case kind, item, account, category, title, person, due, chore, name
        case amountKm = "amount_km"
    }
}

private struct SayItReply: Decodable {
    var actions: [SayItAction]
    var unclear: String?
}

struct SayItView: View {
    var onDone: () -> Void
    var onManual: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AuthService.self) private var auth
    @Environment(ToastState.self) private var toast
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @State private var text = ""
    @State private var actions: [SayItAction] = []
    @State private var skipped: Set<UUID> = []
    @State private var question = ""
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var people: [String] { HouseholdStore.people(in: context) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Say it").font(.title2.bold())
                Spacer()
                Button("Keypad", action: onManual).font(.subheadline)
            }

            Text("For example: \"bought chicken 30 marks with Intesa\", \"remind Danai to call the school tomorrow\" or \"we need milk and eggs\". Tap the microphone on the keyboard to talk.")
                .font(.footnote).foregroundStyle(.secondary)

            TextField("What happened?", text: $text, axis: .vertical)
                .lineLimit(2...5)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                .focused($focused)
                .submitLabel(.go)
                .onSubmit { Task { await understand() } }

            if actions.isEmpty {
                Button { Task { await understand() } } label: {
                    HStack {
                        if working { ProgressView() }
                        Text(working ? "Reading…" : "Understand").font(.headline)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(working || text.trimmingCharacters(in: .whitespaces).isEmpty)
            } else {
                VStack(spacing: 8) {
                    ForEach(actions) { a in
                        Button {
                            if skipped.contains(a.id) { skipped.remove(a.id) } else { skipped.insert(a.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: skipped.contains(a.id) ? "circle" : "checkmark.circle.fill")
                                    .foregroundStyle(skipped.contains(a.id) ? Color.secondary : Color.accentColor)
                                Image(systemName: icon(a)).frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(headline(a)).font(.body.weight(.semibold))
                                    Text(detail(a)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Button("Change") { actions = []; skipped = []; focused = true }
                        .buttonStyle(.bordered)
                    Button { save() } label: {
                        Text("Add").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(actions.allSatisfy { skipped.contains($0.id) })
                }
            }

            if !question.isEmpty { Text(question).font(.footnote).foregroundStyle(.orange) }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            Spacer(minLength: 0)
        }
        .padding(20)
        .readableWidth(480)
        .onAppear { focused = true }
    }

    // MARK: Showing what was understood

    private func icon(_ a: SayItAction) -> String {
        switch a.kind {
        case "expense": "creditcard"
        case "task": (a.chore ?? false) ? "sparkles" : "checklist"
        default: "cart"
        }
    }

    private func headline(_ a: SayItAction) -> String {
        switch a.kind {
        case "expense":
            let km = a.amountKm.map { Money.format(fening: Int(($0 * 100).rounded())) } ?? "no amount"
            return "\(a.item ?? "Spend") · \(km)"
        case "task": return a.title ?? "Task"
        default: return a.name ?? a.item ?? "Item"
        }
    }

    private func detail(_ a: SayItAction) -> String {
        switch a.kind {
        case "expense":
            let acc = match(a.account)?.name ?? "no account chosen"
            return "Paid from \(acc)"
        case "task":
            var parts = [(a.chore ?? false) ? "Chore" : "Task"]
            if let p = a.person, !p.isEmpty { parts.append("for \(p)") }
            if let d = a.due, !d.isEmpty { parts.append(d) }
            return parts.joined(separator: " · ")
        default: return "Shopping list"
        }
    }

    private func match(_ name: String?) -> Account? {
        guard let n = name?.lowercased(), !n.isEmpty else { return nil }
        return accounts.first { $0.name.lowercased() == n } ?? accounts.first { $0.name.lowercased().contains(n) || n.contains($0.name.lowercased()) }
    }

    // MARK: Asking the server

    private func understand() async {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !working else { return }
        working = true; error = nil; question = ""
        defer { working = false }
        do {
            let token = try await auth.validAccessToken()
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
            let body = try JSONSerialization.data(withJSONObject: [
                "text": said,
                "accounts": accounts.map(\.name),
                "people": people,
                "categories": categories.filter { !$0.archived }.map(\.name),
                "today": f.string(from: .now),
            ] as [String: Any])
            let data = try await SupabaseAPI.send("POST", path: "functions/v1/interpret", body: body, token: token)
            let reply = try JSONDecoder().decode(SayItReply.self, from: data)
            actions = reply.actions
            skipped = []
            if reply.actions.isEmpty { question = (reply.unclear?.isEmpty == false) ? reply.unclear! : "I did not find anything to add. Try again with an amount or a name." }
        } catch {
            self.error = "Could not read that: \(error.localizedDescription)"
        }
    }

    // MARK: Saving

    private func dueDate(_ s: String?) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        switch (s ?? "").lowercased() {
        case "": return nil
        case "today": return today
        case "tomorrow": return cal.date(byAdding: .day, value: 1, to: today)
        default:
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
            return f.date(from: s ?? "")
        }
    }

    private func save() {
        var lastExpense: UUID?
        for a in actions where !skipped.contains(a.id) {
            switch a.kind {
            case "expense":
                guard let km = a.amountKm, km > 0 else { continue }
                let r = ExpenseStore.addManual(
                    item: a.item ?? "", amountFening: Int((km * 100).rounded()), accountID: match(a.account)?.id,
                    memberID: UUID(uuidString: currentMemberID), in: context)
                lastExpense = r.expense.id
            case "task":
                guard let title = a.title, !title.isEmpty else { continue }
                let t = FamilyTask(title: title)
                let who = (a.person ?? "").trimmingCharacters(in: .whitespaces)
                t.assignee = people.first { $0.lowercased() == who.lowercased() } ?? who
                t.dueAt = dueDate(a.due) ?? ((a.chore ?? false) ? Calendar.current.startOfDay(for: .now) : nil)
                context.insert(t)
            default:
                let n = (a.name ?? a.item ?? "").trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { continue }
                context.insert(ShoppingItem(name: n, addedBy: ""))
            }
        }
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        Haptics.success()
        if let id = lastExpense { toast.show(id) }
        onDone()
    }
}
