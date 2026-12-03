import SwiftUI
import SwiftData
import EventKit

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

// MARK: - Icons that say what it is

enum EventStyle {
    /// Pickable icons: (label, SF Symbol). The empty symbol means "choose from the title".
    static let choices: [(label: String, symbol: String)] = [
        ("Auto", ""), ("Volleyball", "figure.volleyball"), ("Singing", "mic.fill"), ("Swimming", "figure.pool.swim"),
        ("Football", "soccerball"), ("Basketball", "figure.basketball"), ("Tennis", "figure.tennis"),
        ("Dance", "figure.dance"), ("Music", "music.note"), ("Art", "paintpalette.fill"), ("School", "book.fill"),
        ("Martial arts", "figure.martial.arts"), ("Training", "dumbbell.fill"), ("Doctor", "cross.case.fill"),
        ("Birthday", "birthday.cake.fill"), ("Trip", "airplane"),
    ]

    private static let keywords: [(words: [String], symbol: String)] = [
        (["odbojk", "volley"], "figure.volleyball"),
        (["pjevan", "singing", "choir", "vokal", "hor "], "mic.fill"),
        (["plivan", "swim", "bazen", "pool"], "figure.pool.swim"),
        (["fudbal", "nogomet", "football", "soccer"], "soccerball"),
        (["košark", "kosark", "basket"], "figure.basketball"),
        (["tenis", "tennis"], "figure.tennis"),
        (["ples", "dance", "balet", "ballet"], "figure.dance"),
        (["muzi", "music", "klavir", "piano", "gitar", "guitar", "violin"], "music.note"),
        (["crtan", "slikan", "paint", "art "], "paintpalette.fill"),
        (["engleski", "english", "škola", "skola", "school", "tutor", "lekcij", "homework"], "book.fill"),
        (["karate", "judo", "taekwondo", "boks", "box"], "figure.martial.arts"),
        (["trening", "training", "gym", "teretana"], "dumbbell.fill"),
        (["doktor", "doctor", "zubar", "dentist", "pregled", "ljekar"], "cross.case.fill"),
        (["rođendan", "rodjendan", "birthday"], "birthday.cake.fill"),
    ]

    /// The picked icon, else one guessed from the title, else the icon of the type.
    static func symbol(title: String, kind: EventKind, picked: String) -> String {
        if !picked.isEmpty { return picked }
        let low = title.lowercased() + " "
        for k in keywords where k.words.contains(where: { low.contains($0) }) { return k.symbol }
        return kind.icon
    }
}

// MARK: - One row of the calendar, ours or from a phone calendar

struct CalItem: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date?
    let allDay: Bool
    let location: String
    let symbol: String
    let tint: Color
    let kids: [String]
    let driver: String?
    let going: [String]
    let source: String?          // name of the phone calendar it comes from; nil for our own events
    let own: FamilyEvent?

    init(own e: FamilyEvent, members: [Member]) {
        let kind = EventKind.from(e.kind)
        func name(_ id: UUID?) -> String? { id.flatMap { i in members.first { $0.id == i }?.name } }
        id = "own." + e.id.uuidString
        title = e.title
        start = e.startsAt
        end = e.endsAt
        allDay = e.allDay
        location = e.location
        symbol = EventStyle.symbol(title: e.title, kind: kind, picked: e.icon)
        tint = kind.color
        kids = e.kidNames
        driver = name(e.driverMemberID)
        going = e.attendees.compactMap { name($0) }
        source = nil
        self.own = e
    }

    init(external e: EKEvent) {
        id = "ext." + (e.eventIdentifier ?? UUID().uuidString) + "." + String(e.startDate.timeIntervalSince1970)
        title = e.title ?? "Event"
        start = e.startDate
        end = e.endDate
        allDay = e.isAllDay
        location = e.location ?? ""
        symbol = EventStyle.symbol(title: e.title ?? "", kind: .other, picked: "")
        tint = .gray
        kids = []
        driver = nil
        going = []
        source = e.calendar.title
        own = nil
    }
}

// MARK: - Phone calendars (Apple Calendar, which also holds Google calendars added in iOS Settings)

@Observable
@MainActor
final class PhoneCalendars {
    struct Cal: Identifiable {
        let id: String
        let title: String
        let source: String
    }

    private let store = EKEventStore()
    private(set) var calendars: [Cal] = []
    private(set) var granted = false
    private(set) var denied = false

    /// Calendars the family chose to show. Saved on this phone only.
    var selected: Set<String> {
        get { Set((UserDefaults.standard.string(forKey: "phoneCalendarIDs") ?? "").split(separator: "|").map(String.init)) }
        set { UserDefaults.standard.set(newValue.sorted().joined(separator: "|"), forKey: "phoneCalendarIDs") }
    }

    func refreshStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        granted = status == .fullAccess
        denied = status == .denied || status == .restricted
        if granted { loadCalendars() }
    }

    func requestAccess() async {
        let ok = (try? await store.requestFullAccessToEvents()) ?? false
        granted = ok
        denied = !ok
        if ok { loadCalendars() }
    }

    private func loadCalendars() {
        calendars = store.calendars(for: .event)
            .map { Cal(id: $0.calendarIdentifier, title: $0.title, source: $0.source.title) }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    func events(from start: Date, to end: Date) -> [CalItem] {
        guard granted else { return [] }
        let chosen = store.calendars(for: .event).filter { selected.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: chosen)
        return store.events(matching: predicate).map { CalItem(external: $0) }
    }
}

// MARK: - Calendar list

struct FamilyCalendarView: View {
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var events: [FamilyEvent]
    @Query(sort: \Member.name) private var members: [Member]
    @Environment(\.modelContext) private var context

    @State private var phone = PhoneCalendars()
    @State private var adding = false
    @State private var picking = false
    @State private var detail: CalItem?
    @State private var showPast = false
    @State private var kidFilter: String?

    private var startOfToday: Date { Calendar.current.startOfDay(for: .now) }

    private var kidNames: [String] {
        Array(Set(events.flatMap { $0.kidNames })).sorted()
    }

    private var items: [CalItem] {
        var all = events.map { CalItem(own: $0, members: members) }
        let cal = Calendar.current
        let from = showPast ? (cal.date(byAdding: .day, value: -90, to: startOfToday) ?? startOfToday) : startOfToday
        let to = showPast ? startOfToday : (cal.date(byAdding: .day, value: 365, to: startOfToday) ?? startOfToday)
        all += phone.events(from: from, to: to)
        if let kid = kidFilter { all = all.filter { $0.kids.contains(kid) } }
        let filtered = showPast
            ? all.filter { $0.start < startOfToday }
            : all.filter { ($0.end ?? $0.start) >= startOfToday }
        return filtered.sorted { showPast ? $0.start > $1.start : $0.start < $1.start }
    }

    private struct MonthGroup: Identifiable {
        let month: Date
        let items: [CalItem]
        var id: Date { month }
    }

    private func grouped(_ list: [CalItem]) -> [MonthGroup] {
        let cal = Calendar.current
        var order: [Date] = []
        var buckets: [Date: [CalItem]] = [:]
        for i in list {
            let m = cal.dateInterval(of: .month, for: i.start)?.start ?? i.start
            if buckets[m] == nil { order.append(m) }
            buckets[m, default: []].append(i)
        }
        return order.map { MonthGroup(month: $0, items: buckets[$0] ?? []) }
    }

    var body: some View {
        let list = items
        List {
            Section {
                Picker("Show", selection: $showPast) {
                    Text("Upcoming").tag(false)
                    Text("Past").tag(true)
                }
                .pickerStyle(.segmented)
                if !kidNames.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            kidChip("Everyone", selected: kidFilter == nil) { kidFilter = nil }
                            ForEach(kidNames, id: \.self) { n in
                                kidChip(n, selected: kidFilter == n) { kidFilter = n }
                            }
                        }
                    }
                }
            }
            if list.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(showPast ? "Nothing in the past" : "Nothing planned", systemImage: "calendar")
                    } description: {
                        Text("Trips, kids' sport, birthdays. Add who is driving and who is going.")
                    }
                }
            }
            ForEach(grouped(list)) { group in
                Section(group.month.formatted(.dateTime.month(.wide).year())) {
                    ForEach(group.items) { item in
                        CalRow(item: item)
                            .contentShape(Rectangle())
                            .onTapGesture { detail = item }
                    }
                    .onDelete { idx in
                        for i in idx {
                            guard let e = group.items[i].own else { continue }
                            e.deleted = true
                            e.updatedAt = .now
                            e.needsSync = true
                        }
                        try? context.save()
                        Task { await Notifications.rescheduleEventReminders(in: context) }
                    }
                }
            }
        }
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Button { picking = true } label: { Label("Show phone calendars", systemImage: "calendar.badge.plus") }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add event")
            }
        }
        .onAppear { phone.refreshStatus() }
        .sheet(isPresented: $adding) { EventEditor(event: nil) }
        .sheet(isPresented: $picking, onDismiss: { phone.refreshStatus() }) { PhoneCalendarPicker(phone: phone) }
        .sheet(item: $detail) { EventDetailView(item: $0) }
    }

    private func kidChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(selected ? Color.accentColor : Color.secondary.opacity(0.15)))
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct CalRow: View {
    let item: CalItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(item.start.formatted(.dateTime.day())).font(.title3.weight(.bold)).monospacedDigit()
                Text(item.start.formatted(.dateTime.weekday(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 40)
            Image(systemName: item.symbol)
                .font(.title3)
                .foregroundStyle(item.tint)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.body.weight(.semibold))
                Text(timeText).font(.caption).foregroundStyle(.secondary)
                if !item.location.isEmpty {
                    Label(item.location, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(.secondary)
                }
                if !item.kids.isEmpty {
                    Label(item.kids.joined(separator: ", "), systemImage: "figure.child").font(.caption).foregroundStyle(.secondary)
                }
                if let driver = item.driver {
                    Label("\(driver) takes them", systemImage: "car").font(.caption).foregroundStyle(.secondary)
                }
                if !item.going.isEmpty {
                    Label("Going: " + item.going.joined(separator: ", "), systemImage: "person.2").font(.caption).foregroundStyle(.secondary)
                }
                if let source = item.source {
                    Label(source, systemImage: "calendar").font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var timeText: String {
        if item.allDay {
            if let end = item.end, !Calendar.current.isDate(end.addingTimeInterval(-1), inSameDayAs: item.start) {
                return item.start.formatted(date: .abbreviated, time: .omitted) + " – " + end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)
            }
            return "All day"
        }
        let start = item.start.formatted(date: .omitted, time: .shortened)
        if let end = item.end {
            if Calendar.current.isDate(end, inSameDayAs: item.start) {
                return start + " – " + end.formatted(date: .omitted, time: .shortened)
            }
            return start + " – " + end.formatted(date: .abbreviated, time: .shortened)
        }
        return start
    }
}

// MARK: - Detail with navigation

struct EventDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let item: CalItem

    @State private var editing: FamilyEvent?
    @State private var chooseMap = false

    private var encodedPlace: String {
        item.location.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: item.symbol).font(.largeTitle).foregroundStyle(item.tint).frame(width: 50)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.title3.weight(.semibold))
                            Text(item.start.formatted(date: .complete, time: item.allDay ? .omitted : .shortened))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                if !item.location.isEmpty {
                    Section {
                        Label(item.location, systemImage: "mappin.and.ellipse")
                        Button { chooseMap = true } label: {
                            Label("Navigate", systemImage: "location.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                Section {
                    if !item.kids.isEmpty { LabeledContent("For", value: item.kids.joined(separator: ", ")) }
                    if let d = item.driver { LabeledContent("Takes them", value: d) }
                    if !item.going.isEmpty { LabeledContent("Going", value: item.going.joined(separator: ", ")) }
                    if let s = item.source { LabeledContent("Calendar", value: s) }
                }
                if let note = item.own?.note, !note.isEmpty {
                    Section("Notes") { Text(note) }
                }
            }
            .navigationTitle("Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if let own = item.own {
                    ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = own } }
                }
            }
            .confirmationDialog("Navigate with", isPresented: $chooseMap, titleVisibility: .visible) {
                Button("Apple Maps") {
                    if let url = URL(string: "https://maps.apple.com/?daddr=\(encodedPlace)&dirflg=d") { openURL(url) }
                }
                Button("Google Maps") {
                    if let url = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(encodedPlace)") { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(item: $editing, onDismiss: { dismiss() }) { EventEditor(event: $0) }
        }
    }
}

// MARK: - Choose which phone calendars to show

struct PhoneCalendarPicker: View {
    @Environment(\.dismiss) private var dismiss
    let phone: PhoneCalendars
    @State private var chosen = Set<String>()

    private var sources: [String] {
        Array(Set(phone.calendars.map(\.source))).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                if !phone.granted {
                    Section {
                        Text(phone.denied
                             ? "Calendar access is off. Turn it on in iPhone Settings → Apps → Family → Calendars."
                             : "Show a calendar from your phone, for example the family Google calendar, next to your family events. The events stay in their own calendar; this app only reads them.")
                        if !phone.denied {
                            Button("Allow calendar access") { Task { await phone.requestAccess() } }
                        }
                    }
                } else if phone.calendars.isEmpty {
                    Section {
                        Text("No calendars found. To use Google Calendar: iPhone Settings → Apps → Calendar → Calendar Accounts → Add Account → Google, and turn Calendars on.")
                    }
                } else {
                    ForEach(sources, id: \.self) { source in
                        Section(source) {
                            ForEach(phone.calendars.filter { $0.source == source }) { cal in
                                Toggle(cal.title, isOn: Binding(
                                    get: { chosen.contains(cal.id) },
                                    set: { on in if on { chosen.insert(cal.id) } else { chosen.remove(cal.id) } }
                                ))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Phone calendars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { phone.selected = chosen; dismiss() }
                }
            }
            .onAppear { chosen = phone.selected }
        }
    }
}

// MARK: - Editor

struct EventEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }) private var allEvents: [FamilyEvent]

    let event: FamilyEvent?

    @State private var title = ""
    @State private var kind = EventKind.other
    @State private var icon = ""
    @State private var allDay = false
    @State private var starts = Date.now
    @State private var hasEnd = false
    @State private var ends = Date.now.addingTimeInterval(3600)
    @State private var location = ""
    @State private var kids: [String] = []
    @State private var newKid = ""
    @State private var driver: UUID?
    @State private var going = Set<UUID>()
    @State private var potID: UUID?
    @State private var note = ""

    private var knownKids: [String] {
        Array(Set(allEvents.flatMap { $0.kidNames })).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What (e.g. Volleyball, Greece trip)", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach(EventKind.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(EventStyle.choices, id: \.label) { c in
                                let symbol = c.symbol.isEmpty ? EventStyle.symbol(title: title, kind: kind, picked: "") : c.symbol
                                VStack(spacing: 2) {
                                    Image(systemName: symbol).font(.title3)
                                        .frame(width: 44, height: 44)
                                        .background(Circle().fill(icon == c.symbol ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12)))
                                    Text(c.label).font(.caption2).foregroundStyle(.secondary)
                                }
                                .onTapGesture { icon = c.symbol }
                            }
                        }
                    }
                    TextField("Where (address or place)", text: $location)
                }
                Section {
                    Toggle("All day", isOn: $allDay)
                    DatePicker("Starts", selection: $starts, displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    Toggle("Has an end", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("Ends", selection: $ends, in: starts..., displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    }
                } footer: { Text("You get a reminder one hour before.") }
                Section("For which child") {
                    ForEach(knownKids, id: \.self) { n in
                        Toggle(n, isOn: Binding(
                            get: { kids.contains(n) },
                            set: { on in if on { if !kids.contains(n) { kids.append(n) } } else { kids.removeAll { $0 == n } } }
                        ))
                    }
                    HStack {
                        TextField("Add a name (e.g. Ema)", text: $newKid)
                        Button("Add") {
                            let n = newKid.trimmingCharacters(in: .whitespaces)
                            if !n.isEmpty && !kids.contains(n) { kids.append(n) }
                            newKid = ""
                        }
                        .disabled(newKid.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(kids.filter { !knownKids.contains($0) }, id: \.self) { n in
                        Label(n, systemImage: "figure.child")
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
        title = e.title; kind = EventKind.from(e.kind); icon = e.icon; allDay = e.allDay; starts = e.startsAt
        if let end = e.endsAt { hasEnd = true; ends = end }
        location = e.location; kids = e.kidNames; driver = e.driverMemberID; going = Set(e.attendees)
        potID = e.potID; note = e.note
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces)
        let pending = newKid.trimmingCharacters(in: .whitespaces)
        if !pending.isEmpty && !kids.contains(pending) { kids.append(pending) }
        let target = event ?? FamilyEvent(title: t, startsAt: starts)
        target.title = t
        target.kind = kind.rawValue
        target.icon = icon
        target.allDay = allDay
        target.startsAt = starts
        target.endsAt = hasEnd ? max(ends, starts) : nil
        target.location = location.trimmingCharacters(in: .whitespaces)
        target.kidNames = kids
        target.driverMemberID = driver
        target.attendees = Array(going)
        target.potID = kind == .trip ? potID : nil
        target.note = note
        target.updatedAt = .now
        target.needsSync = true
        if event == nil { context.insert(target) }
        try? context.save()
        Task { await Notifications.rescheduleEventReminders(in: context) }
        Haptics.success()
        dismiss()
    }
}
