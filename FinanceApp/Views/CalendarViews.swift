import SwiftUI
import SwiftData

enum EventKind: String, CaseIterable, Identifiable {
    case trip, kids, family, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .trip: "Trip"
        case .kids: "Kids"
        case .family: "Family"
        case .other: "Other"
        }
    }

    var icon: String {
        switch self {
        case .trip: "airplane"
        case .kids: "figure.and.child.holdinghands"
        case .family: "house.fill"
        case .other: "calendar"
        }
    }

    var color: Color {
        switch self {
        case .trip: .blue
        case .kids: .orange
        case .family: .green
        case .other: .gray
        }
    }

    static func from(_ raw: String) -> EventKind { EventKind(rawValue: raw) ?? .other }
}

// MARK: - Calendar list

struct FamilyCalendarView: View {
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var events: [FamilyEvent]
    @Query(sort: \Member.name) private var members: [Member]
    @Environment(\.modelContext) private var context

    @State private var adding = false
    @State private var editing: FamilyEvent?
    @State private var showPast = false

    private var startOfToday: Date { Calendar.current.startOfDay(for: .now) }

    private var shown: [FamilyEvent] {
        showPast ? events.reversed().filter { $0.startsAt < startOfToday }
                 : events.filter { ($0.endsAt ?? $0.startsAt) >= startOfToday }
    }

    private struct MonthGroup: Identifiable {
        let month: Date
        let items: [FamilyEvent]
        var id: Date { month }
    }

    private var grouped: [MonthGroup] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: shown) { cal.dateInterval(of: .month, for: $0.startsAt)?.start ?? $0.startsAt }
        let months = groups.keys.sorted { showPast ? $0 > $1 : $0 < $1 }
        return months.map { MonthGroup(month: $0, items: groups[$0] ?? []) }
    }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $showPast) {
                    Text("Upcoming").tag(false)
                    Text("Past").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if shown.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(showPast ? "Nothing in the past" : "Nothing planned", systemImage: "calendar")
                    } description: {
                        Text("Trips, kids' sport, birthdays. Add who is driving and who is going.")
                    }
                }
            }
            ForEach(grouped) { group in
                Section(group.month.formatted(.dateTime.month(.wide).year())) {
                    ForEach(group.items) { e in
                        EventRow(event: e, members: members)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = e }
                    }
                    .onDelete { idx in
                        for i in idx {
                            group.items[i].deleted = true
                            group.items[i].updatedAt = .now
                            group.items[i].needsSync = true
                        }
                        try? context.save()
                    }
                }
            }
        }
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add event")
            }
        }
        .sheet(isPresented: $adding) { EventEditor(event: nil) }
        .sheet(item: $editing) { EventEditor(event: $0) }
    }
}

struct EventRow: View {
    let event: FamilyEvent
    let members: [Member]

    private func name(_ id: UUID?) -> String? {
        guard let id else { return nil }
        return members.first { $0.id == id }?.name
    }

    var body: some View {
        let kind = EventKind.from(event.kind)
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(event.startsAt.formatted(.dateTime.day())).font(.title3.weight(.bold)).monospacedDigit()
                Text(event.startsAt.formatted(.dateTime.weekday(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: kind.icon).foregroundStyle(kind.color)
                    Text(event.title).font(.body.weight(.semibold))
                }
                Text(timeText).font(.caption).foregroundStyle(.secondary)
                if !event.location.isEmpty {
                    Label(event.location, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(.secondary)
                }
                if let driver = name(event.driverMemberID) {
                    Label("\(driver) takes them", systemImage: "car").font(.caption).foregroundStyle(.secondary)
                }
                let going = event.attendees.compactMap { name($0) }
                if !going.isEmpty {
                    Label("Going: " + going.joined(separator: ", "), systemImage: "person.2").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var timeText: String {
        if event.allDay {
            if let end = event.endsAt, !Calendar.current.isDate(end, inSameDayAs: event.startsAt) {
                return event.startsAt.formatted(date: .abbreviated, time: .omitted) + " – " + end.formatted(date: .abbreviated, time: .omitted)
            }
            return "All day"
        }
        let start = event.startsAt.formatted(date: .omitted, time: .shortened)
        if let end = event.endsAt {
            if Calendar.current.isDate(end, inSameDayAs: event.startsAt) {
                return start + " – " + end.formatted(date: .omitted, time: .shortened)
            }
            return start + " – " + end.formatted(date: .abbreviated, time: .shortened)
        }
        return start
    }
}

// MARK: - Editor

struct EventEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]

    let event: FamilyEvent?

    @State private var title = ""
    @State private var kind = EventKind.other
    @State private var allDay = false
    @State private var starts = Date.now
    @State private var hasEnd = false
    @State private var ends = Date.now.addingTimeInterval(3600)
    @State private var location = ""
    @State private var driver: UUID?
    @State private var going = Set<UUID>()
    @State private var potID: UUID?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What (e.g. Greece trip, swimming)", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach(EventKind.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                    }
                    TextField("Where", text: $location)
                }
                Section {
                    Toggle("All day", isOn: $allDay)
                    DatePicker("Starts", selection: $starts, displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    Toggle("Has an end", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("Ends", selection: $ends, in: starts..., displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    }
                }
                Section("Who") {
                    Picker("Takes them", selection: $driver) {
                        Text("Nobody set").tag(UUID?.none)
                        ForEach(members) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    ForEach(members) { m in
                        Toggle(m.name + " is going", isOn: Binding(
                            get: { going.contains(m.id) },
                            set: { on in if on { going.insert(m.id) } else { going.remove(m.id) } }
                        ))
                    }
                }
                if kind == .trip && !pots.isEmpty {
                    Section {
                        Picker("Saving for it in", selection: $potID) {
                            Text("None").tag(UUID?.none)
                            ForEach(pots) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                }
                Section("Notes") { TextField("Anything to remember", text: $note, axis: .vertical) }
            }
            .navigationTitle(event == nil ? "New event" : "Edit event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let e = event else {
            if let me = UUID(uuidString: currentMemberID) { going = [me] }
            return
        }
        title = e.title; kind = EventKind.from(e.kind); allDay = e.allDay; starts = e.startsAt
        if let end = e.endsAt { hasEnd = true; ends = end }
        location = e.location; driver = e.driverMemberID; going = Set(e.attendees); potID = e.potID; note = e.note
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces)
        let target = event ?? FamilyEvent(title: t, startsAt: starts)
        target.title = t
        target.kind = kind.rawValue
        target.allDay = allDay
        target.startsAt = starts
        target.endsAt = hasEnd ? max(ends, starts) : nil
        target.location = location.trimmingCharacters(in: .whitespaces)
        target.driverMemberID = driver
        target.attendees = Array(going)
        target.potID = kind == .trip ? potID : nil
        target.note = note
        target.updatedAt = .now
        target.needsSync = true
        if event == nil { context.insert(target) }
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
