import SwiftUI
import SwiftData

/// The kinds of dated records the family keeps, and how each one looks in the app.
enum RecordKind: String, CaseIterable, Identifiable {
    case birthday, health, car, school
    var id: String { rawValue }

    var title: String {
        switch self {
        case .birthday: "Birthdays and gifts"
        case .health: "Health"
        case .car: "Car"
        case .school: "School and kindergarten"
        }
    }
    var icon: String {
        switch self {
        case .birthday: "gift.fill"
        case .health: "cross.case.fill"
        case .car: "car.fill"
        case .school: "backpack.fill"
        }
    }
    var tint: Color {
        switch self {
        case .birthday: .pink
        case .health: .red
        case .car: .blue
        case .school: .orange
        }
    }
    var titleHint: String {
        switch self {
        case .birthday: "Whose birthday or occasion"
        case .health: "e.g. Dentist check-up, vaccination"
        case .car: "e.g. Registration, service, tyres"
        case .school: "e.g. Math test, trip form, bring 10 KM"
        }
    }
    var personLabel: String {
        switch self {
        case .birthday: "Who is it for"
        case .health: "Whose"
        case .car: "Which car"
        case .school: "Which child"
        }
    }
    var dateLabel: String {
        switch self {
        case .birthday: "Date"
        case .health: "Next due"
        case .car: "Due"
        case .school: "Date"
        }
    }
    var yearlyByDefault: Bool { self == .birthday }
    var hasAmount: Bool { self == .birthday || self == .car }
    var amountLabel: String { self == .birthday ? "Gift budget" : "Cost" }
    var noteLabel: String { self == .birthday ? "Gift ideas" : "Notes" }
}

/// The entry point: each kind with how many things are coming up.
struct RecordsHubView: View {
    @Query(filter: #Predicate<FamilyRecord> { !$0.deleted && !$0.done }) private var records: [FamilyRecord]

    private func soon(_ kind: RecordKind) -> Int {
        let horizon = Calendar.current.date(byAdding: .day, value: 30, to: .now) ?? .now
        return records.filter { $0.kind == kind.rawValue && ($0.nextDue().map { $0 <= horizon } ?? false) }.count
    }

    var body: some View {
        List {
            ForEach(RecordKind.allCases) { k in
                NavigationLink { RecordsListView(kind: k) } label: {
                    HStack {
                        Image(systemName: k.icon).foregroundStyle(k.tint).frame(width: 28)
                        Text(k.title)
                        Spacer()
                        let n = soon(k)
                        if n > 0 { Chip(text: "\(n) soon", systemImage: "bell.fill", tint: k.tint) }
                    }
                }
            }
            NavigationLink { TripsView() } label: {
                Label("Trips and packing lists", systemImage: "airplane")
            }
        }
        .navigationTitle("Records")
    }
}

struct RecordsListView: View {
    @Environment(\.modelContext) private var context
    let kind: RecordKind
    @Query(filter: #Predicate<FamilyRecord> { !$0.deleted }, sort: \FamilyRecord.dueAt) private var all: [FamilyRecord]
    @State private var editing: FamilyRecord?
    @State private var adding = false

    private var items: [FamilyRecord] {
        all.filter { $0.kind == kind.rawValue }
            .sorted { ($0.nextDue() ?? .distantFuture) < ($1.nextDue() ?? .distantFuture) }
    }

    var body: some View {
        List {
            ForEach(items.filter { !$0.done }) { r in row(r) }
            let finished = items.filter(\.done)
            if !finished.isEmpty {
                Section("Done") { ForEach(finished) { r in row(r) } }
            }
            if items.isEmpty {
                Text("Nothing here yet. Tap + to add the first one.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(kind.title)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add") } }
        .sheet(isPresented: $adding) { RecordEditor(kind: kind, record: nil) }
        .sheet(item: $editing) { RecordEditor(kind: kind, record: $0) }
    }

    private func row(_ r: FamilyRecord) -> some View {
        Button { editing = r } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title).foregroundStyle(r.done ? .secondary : .primary).strikethrough(r.done)
                    HStack(spacing: 6) {
                        if !r.person.isEmpty { Text(r.person) }
                        if let d = r.nextDue() { Text(d.formatted(date: .abbreviated, time: .omitted)) }
                        if r.amountFening > 0 { Text(Money.format(fening: r.amountFening)) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let d = r.nextDue(), !r.done {
                    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: d).day ?? 0
                    Text(days < 0 ? "\(-days)d late" : (days == 0 ? "today" : "in \(days)d"))
                        .font(.caption.weight(.semibold)).foregroundStyle(days < 0 ? .red : (days <= 14 ? .orange : .secondary))
                }
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                RecordStore.complete(r, in: context)
            } label: { Label(r.repeatYearly ? "Done this year" : (r.done ? "Reopen" : "Done"), systemImage: "checkmark") }.tint(.green)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                r.deleted = true; r.updatedAt = .now; r.needsSync = true; try? context.save()
                Task { await Notifications.rescheduleRecordReminders(in: context) }
            } label: { Label("Delete", systemImage: "trash") }
        }
    }
}

@MainActor
enum RecordStore {
    /// Done for a yearly record means "this year is handled": it rolls to next year and stays open.
    static func complete(_ r: FamilyRecord, in context: ModelContext, now: Date = .now) {
        if r.repeatYearly, let due = r.nextDue(now: now), let next = Calendar.current.date(byAdding: .year, value: 1, to: due) {
            r.dueAt = next
            r.done = false
        } else {
            r.done.toggle()
        }
        r.updatedAt = .now
        r.needsSync = true
        try? context.save()
        Task { await Notifications.rescheduleRecordReminders(in: context) }
        Haptics.success()
    }
}

struct RecordEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Member.name) private var members: [Member]
    let kind: RecordKind
    let record: FamilyRecord?

    @State private var title = ""
    @State private var person = ""
    @State private var hasDate = true
    @State private var date = Date.now
    @State private var amount = 0
    @State private var note = ""
    @State private var yearly = false

    var body: some View {
        NavigationStack {
            Form {
                TextField(kind.titleHint, text: $title)
                TextField(kind.personLabel, text: $person)
                Toggle("Has a date", isOn: $hasDate)
                if hasDate { DatePicker(kind.dateLabel, selection: $date, displayedComponents: .date) }
                Toggle("Repeats every year", isOn: $yearly)
                if kind.hasAmount { LabeledContent(kind.amountLabel) { MoneyField(title: "0 KM", fening: $amount) } }
                Section(kind.noteLabel) { TextEditor(text: $note).frame(minHeight: 90) }
            }
            .navigationTitle(record == nil ? "New" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let r = record {
                    title = r.title; person = r.person; hasDate = r.dueAt != nil; date = r.dueAt ?? .now
                    amount = r.amountFening; note = r.note; yearly = r.repeatYearly
                } else {
                    yearly = kind.yearlyByDefault
                }
            }
        }
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces)
        let target = record ?? FamilyRecord(kind: kind.rawValue, title: t)
        target.title = t
        target.person = person.trimmingCharacters(in: .whitespaces)
        target.dueAt = hasDate ? date : nil
        target.repeatYearly = yearly && hasDate
        target.amountFening = amount
        target.note = note
        target.updatedAt = .now
        target.needsSync = true
        if record == nil { context.insert(target) }
        try? context.save()
        Task { await Notifications.rescheduleRecordReminders(in: context) }
        dismiss()
    }
}

/// Trips: countdown, how full the trip's savings goal is, and a packing list to tick off.
struct TripsView: View {
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted && $0.kind == "trip" }, sort: \FamilyEvent.startsAt) private var trips: [FamilyEvent]
    @Query(filter: #Predicate<Pot> { !$0.archived }) private var pots: [Pot]

    private var upcoming: [FamilyEvent] {
        let start = Calendar.current.startOfDay(for: .now)
        return trips.filter { ($0.endsAt ?? $0.startsAt) >= start }
    }

    var body: some View {
        List {
            ForEach(upcoming) { t in
                NavigationLink { TripDetailView(trip: t) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title)
                        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: t.startsAt).day ?? 0
                        Text(t.startsAt.formatted(date: .abbreviated, time: .omitted) + (days > 0 ? " · in \(days) days" : " · now"))
                            .font(.caption).foregroundStyle(.secondary)
                        if let pot = pots.first(where: { $0.id == t.potID }), pot.targetFening > 0 {
                            BudgetBar(progress: Double(pot.balanceFening) / Double(pot.targetFening), tint: .teal)
                        }
                    }
                }
            }
            if upcoming.isEmpty {
                Text("No trips coming up. Add one in the calendar with the type Trip.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Trips")
    }
}

struct TripDetailView: View {
    @Environment(\.modelContext) private var context
    let trip: FamilyEvent
    @Query(filter: #Predicate<FamilyRecord> { !$0.deleted && $0.kind == "pack" }, sort: \FamilyRecord.title) private var packing: [FamilyRecord]
    @Query(filter: #Predicate<Pot> { !$0.archived }) private var pots: [Pot]
    @State private var newItem = ""

    private var items: [FamilyRecord] { packing.filter { $0.person == trip.id.uuidString } }
    private var pot: Pot? { pots.first { $0.id == trip.potID } }

    var body: some View {
        List {
            if let pot {
                Section("Trip fund") {
                    LabeledContent(pot.name, value: Money.format(fening: pot.balanceFening)
                                   + (pot.targetFening > 0 ? " of " + Money.format(fening: pot.targetFening) : ""))
                    if pot.targetFening > 0 { BudgetBar(progress: Double(pot.balanceFening) / Double(pot.targetFening), tint: .teal) }
                }
            }
            Section {
                ForEach(items) { i in
                    Button {
                        i.done.toggle(); i.updatedAt = .now; i.needsSync = true; try? context.save()
                    } label: {
                        HStack {
                            Image(systemName: i.done ? "checkmark.circle.fill" : "circle").foregroundStyle(i.done ? .green : .secondary)
                            Text(i.title).foregroundStyle(.primary).strikethrough(i.done)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { i.deleted = true; i.updatedAt = .now; i.needsSync = true; try? context.save() } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                HStack {
                    TextField("Add to the packing list", text: $newItem).onSubmit(add)
                    Button("Add", action: add).disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: { Text("Packing list (\(items.filter(\.done).count)/\(items.count))") }
        }
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        let t = newItem.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        context.insert(FamilyRecord(kind: "pack", title: t, person: trip.id.uuidString))
        try? context.save()
        newItem = ""
    }
}
