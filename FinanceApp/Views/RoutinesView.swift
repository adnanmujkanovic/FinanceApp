import SwiftUI
import SwiftData

/// Ticks for today's routines. Kept on this phone (per day), so they reset by themselves tomorrow.
enum RoutineProgress {
    private static func key(_ r: Routine, _ day: Date) -> String {
        "routine.\(r.id.uuidString).\(day.formatted(.iso8601.year().month().day()))"
    }
    static func done(_ r: Routine, on day: Date = .now) -> Set<Int> {
        Set((AppGroup.defaults.array(forKey: key(r, day)) as? [Int]) ?? [])
    }
    static func toggle(_ r: Routine, step: Int, on day: Date = .now) {
        var d = done(r, on: day)
        if d.contains(step) { d.remove(step) } else { d.insert(step) }
        AppGroup.defaults.set(Array(d), forKey: key(r, day))
    }
}

/// A Today section: the routines that run today with how far along they are.
struct RoutinesTodaySection: View {
    @Query(filter: #Predicate<Routine> { !$0.deleted }, sort: \Routine.name) private var routines: [Routine]
    @State private var opened: Routine?

    private var today: [Routine] { routines.filter { $0.runs(on: .now) && !$0.stepList.isEmpty } }

    var body: some View {
        Group {
            if !today.isEmpty {
                Section("Routines today") {
                    ForEach(today) { r in
                        Button { opened = r } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).foregroundStyle(.primary)
                                    if !r.assignee.isEmpty { Text(r.assignee).font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                let n = RoutineProgress.done(r).filter { $0 < r.stepList.count }.count
                                Text("\(n)/\(r.stepList.count)").monospacedDigit()
                                    .foregroundStyle(n == r.stepList.count ? .green : .secondary)
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $opened) { RoutineChecklistSheet(routine: $0) }
    }
}

struct RoutineChecklistSheet: View {
    @Environment(\.dismiss) private var dismiss
    let routine: Routine
    @State private var done: Set<Int> = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(routine.stepList.enumerated()), id: \.offset) { i, step in
                    Button {
                        RoutineProgress.toggle(routine, step: i)
                        done = RoutineProgress.done(routine)
                    } label: {
                        HStack {
                            Image(systemName: done.contains(i) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done.contains(i) ? .green : .secondary)
                            Text(step).foregroundStyle(.primary).strikethrough(done.contains(i))
                        }
                    }
                }
            }
            .navigationTitle(routine.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { done = RoutineProgress.done(routine) }
        }
    }
}

/// Manage the routines: add, edit, delete.
struct RoutinesView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Routine> { !$0.deleted }, sort: \Routine.name) private var routines: [Routine]
    @State private var editing: Routine?
    @State private var adding = false

    private static let dayNames = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    var body: some View {
        List {
            Section {
                ForEach(routines) { r in
                    Button { editing = r } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).foregroundStyle(.primary)
                            Text(r.weekdayNumbers.sorted().map { Self.dayNames[min(max($0, 1), 7)] }.joined(separator: " ")
                                 + " · \(r.stepList.count) steps" + (r.assignee.isEmpty ? "" : " · \(r.assignee)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { r.deleted = true; r.updatedAt = .now; r.needsSync = true; try? context.save() } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            } footer: {
                Text("A routine shows on Today on its days, with its steps to tick off. Ticks reset every day.")
            }
            if routines.isEmpty {
                Section {
                    Button("Add examples: school morning and Friday pickup") { addExamples() }
                }
            }
        }
        .navigationTitle("Routines")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add routine") } }
        .sheet(isPresented: $adding) { RoutineEditor(routine: nil) }
        .sheet(item: $editing) { RoutineEditor(routine: $0) }
    }

    private func addExamples() {
        context.insert(Routine(name: "School morning",
                               steps: "Wake up\nBreakfast\nGet dressed\nBrush teeth\nBag packed (homework, snack, water)\nShoes and jacket on",
                               weekdays: "2,3,4,5,6"))
        context.insert(Routine(name: "Friday pickup",
                               steps: "Check who picks up and when\nPack the sports bag\nSnack and water in the car",
                               weekdays: "6"))
        try? context.save()
    }
}

struct RoutineEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Member.name) private var members: [Member]
    let routine: Routine?

    @State private var name = ""
    @State private var steps = ""
    @State private var days: Set<Int> = [2, 3, 4, 5, 6]
    @State private var assignee = ""

    private static let order = [2, 3, 4, 5, 6, 7, 1]
    private static let short = [1: "Sun", 2: "Mon", 3: "Tue", 4: "Wed", 5: "Thu", 6: "Fri", 7: "Sat"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. School morning)", text: $name)
                Section("Days") {
                    HStack {
                        ForEach(Self.order, id: \.self) { d in
                            Button(Self.short[d] ?? "") {
                                if days.contains(d) { days.remove(d) } else { days.insert(d) }
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                            .tint(days.contains(d) ? .accentColor : .gray)
                        }
                    }
                }
                Section {
                    TextEditor(text: $steps).frame(minHeight: 140)
                } header: { Text("Steps, one per line") }
                TextField("Whose (optional, e.g. a daughter's name)", text: $assignee)
            }
            .navigationTitle(routine == nil ? "New routine" : "Edit routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || days.isEmpty)
                }
            }
            .onAppear {
                guard let r = routine else { return }
                name = r.name; steps = r.steps; days = r.weekdayNumbers; assignee = r.assignee
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let weekdays = days.sorted().map(String.init).joined(separator: ",")
        if let r = routine {
            r.name = n; r.steps = steps; r.weekdays = weekdays; r.assignee = assignee.trimmingCharacters(in: .whitespaces)
            r.updatedAt = .now; r.needsSync = true
        } else {
            context.insert(Routine(name: n, steps: steps, weekdays: weekdays, assignee: assignee.trimmingCharacters(in: .whitespaces)))
        }
        try? context.save()
        dismiss()
    }
}
