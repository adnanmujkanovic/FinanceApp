import SwiftUI
import SwiftData
import WidgetKit

enum RepeatChoice: String, CaseIterable, Identifiable {
    case none = "", day, week, month, year
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Does not repeat"
        case .day: "Days"
        case .week: "Weeks"
        case .month: "Months"
        case .year: "Years"
        }
    }
}

struct FamilyTasksView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted }, sort: \FamilyTask.title) private var tasks: [FamilyTask]

    @State private var adding = false
    @State private var starting = false
    @State private var editing: FamilyTask?
    @State private var who: String?
    @State private var people: [String] = []

    private var startOfToday: Date { Calendar.current.startOfDay(for: .now) }

    private var shown: [FamilyTask] {
        guard let who else { return tasks }
        return tasks.filter { $0.assignee == who }
    }

    private var open: [FamilyTask] { shown.filter { !$0.done } }
    private var overdue: [FamilyTask] { open.filter { ($0.dueAt ?? .distantFuture) < startOfToday }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) } }
    private var upcoming: [FamilyTask] { open.filter { $0.dueAt != nil && ($0.dueAt ?? .distantFuture) >= startOfToday }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) } }
    private var undated: [FamilyTask] { open.filter { $0.dueAt == nil } }
    private var finished: [FamilyTask] {
        shown.filter { $0.done }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }.prefix(15).map { $0 }
    }

    var body: some View {
        List {
            if !people.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("Everyone", selected: who == nil) { who = nil }
                            ForEach(people, id: \.self) { n in chip(n, selected: who == n) { who = n } }
                        }
                    }
                }
            }
            if open.isEmpty && finished.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No tasks", systemImage: "checklist")
                    } description: { Text("Car registration, dentist, school form, or a chore for the girls.") }
                }
            }
            group("Overdue", overdue, tint: .red)
            group("Coming up", upcoming)
            group("Anytime", undated)
            group("Done", finished)
        }
        .navigationTitle("Tasks")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { adding = true } label: { Label("New task", systemImage: "plus") }
                    Button { starting = true } label: { Label("Yearly basics", systemImage: "calendar.badge.checkmark") }
                } label: { Image(systemName: "plus") }.accessibilityLabel("Add task")
            }
        }
        .onAppear { people = HouseholdStore.people(in: context) }
        .sheet(isPresented: $starting) { StarterTasksSheet() }
        .sheet(isPresented: $adding, onDismiss: { people = HouseholdStore.people(in: context) }) { TaskEditor(task: nil) }
        .sheet(item: $editing, onDismiss: { people = HouseholdStore.people(in: context) }) { TaskEditor(task: $0) }
    }

    @ViewBuilder
    private func group(_ title: String, _ list: [FamilyTask], tint: Color = .secondary) -> some View {
        if !list.isEmpty {
            Section {
                ForEach(list) { t in
                    HStack(spacing: 12) {
                        Button {
                            if t.done { HouseholdStore.reopen(t) } else { HouseholdStore.complete(t, in: context) }
                            try? context.save()
                            Haptics.success()
                            Task { await Notifications.rescheduleTaskReminders(in: context) }
                        } label: {
                            Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                                .foregroundStyle(t.done ? Color.green : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).strikethrough(t.done).foregroundStyle(t.done ? Color.secondary : Color.primary)
                            HStack(spacing: 8) {
                                if !t.assignee.isEmpty { Label(t.assignee, systemImage: "person").labelStyle(.titleAndIcon) }
                                if let d = t.dueAt { Label(d.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar") }
                                if t.repeats { Image(systemName: "repeat") }
                            }
                            .font(.caption).foregroundStyle(tint)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = t }
                }
                .onDelete { idx in
                    for i in idx {
                        list[i].deleted = true
                        list[i].updatedAt = .now
                        list[i].needsSync = true
                    }
                    try? context.save()
                    Task { await Notifications.rescheduleTaskReminders(in: context) }
                }
            } header: { Text(title) }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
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

struct TaskEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let task: FamilyTask?

    @State private var title = ""
    @State private var assignee = ""
    @State private var people: [String] = []
    @State private var hasDue = false
    @State private var due = Date.now
    @State private var repeatUnit = RepeatChoice.none
    @State private var every = 1
    @State private var note = ""
    @State private var rotation: Set<String> = []
    @State private var rewardText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What (e.g. Renew car registration)", text: $title)
                    Picker("Who", selection: $assignee) {
                        Text("Anyone").tag("")
                        ForEach(people, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Someone else (a new name)", text: $assignee)
                }
                Section {
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                } footer: { if hasDue { Text("You get a reminder that morning at 09:00.") } }
                Section {
                    Picker("Repeats", selection: $repeatUnit) {
                        ForEach(RepeatChoice.allCases) { Text($0.title).tag($0) }
                    }
                    if repeatUnit != .none {
                        Stepper("Every \(every) \(repeatUnit.rawValue)\(every == 1 ? "" : "s")", value: $every, in: 1...36)
                    }
                } footer: { if repeatUnit != .none { Text("When you tick it, it moves to the next date by itself. It needs a due date.") } }
                if repeatUnit != .none {
                    Section {
                        ForEach(people, id: \.self) { name in
                            Button {
                                if rotation.contains(name) { rotation.remove(name) } else { rotation.insert(name) }
                            } label: {
                                HStack {
                                    Text(name).foregroundStyle(.primary)
                                    Spacer()
                                    if rotation.contains(name) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                        }
                    } header: { Text("Take turns") } footer: { Text("Pick two or more and each repeat goes to the next person, e.g. the girls swap the dishes every week.") }
                }
                Section {
                    TextField("Reward in KM (optional)", text: $rewardText).keyboardType(.decimalPad)
                } footer: { Text("Paid into the goal owned by whoever ticks it, e.g. pocket money.") }
                Section("Notes") { TextField("Anything to remember", text: $note, axis: .vertical) }
            }
            .navigationTitle(task == nil ? "New task" : "Edit task")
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
        people = HouseholdStore.people(in: context)
        guard let t = task else { return }
        title = t.title; assignee = t.assignee; note = t.note
        if let d = t.dueAt { hasDue = true; due = d }
        repeatUnit = RepeatChoice(rawValue: t.repeatUnit) ?? .none
        every = max(1, t.repeatEvery)
        rotation = Set(t.rotationNames)
        if t.rewardFening > 0 { rewardText = String(format: "%.2f", Double(t.rewardFening) / 100) }
    }

    private func save() {
        let target = task ?? FamilyTask(title: title)
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.assignee = assignee.trimmingCharacters(in: .whitespaces)
        target.dueAt = hasDue ? due : nil
        // A repeat needs a date to count from.
        if repeatUnit != .none && !hasDue { target.dueAt = Calendar.current.startOfDay(for: .now) }
        target.repeatUnit = repeatUnit.rawValue
        target.repeatEvery = every
        target.note = note
        // Keep the people in the order they appear in the picker; the first starts if nobody is assigned.
        let turns = people.filter { rotation.contains($0) }
        target.rotation = repeatUnit == .none ? "" : turns.joined(separator: ", ")
        if turns.count > 1 && target.assignee.isEmpty { target.assignee = turns[0] }
        let reward = Double(rewardText.replacingOccurrences(of: ",", with: ".")) ?? 0
        target.rewardFening = max(0, Int((reward * 100).rounded()))
        target.updatedAt = .now
        target.needsSync = true
        if task == nil { context.insert(target) }
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        Task { await Notifications.rescheduleTaskReminders(in: context) }
        Haptics.success()
        dismiss()
    }
}
