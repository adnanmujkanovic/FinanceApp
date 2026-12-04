import SwiftUI
import SwiftData
import WidgetKit

/// The yearly admin every family has, ready to switch on with one tap.
struct StarterTask: Identifiable {
    let id: String
    let title: String
    let icon: String
    let unit: String       // day | week | month | year
    let every: Int
    /// Month (1-12) and day the first one usually falls on.
    let month: Int
    let day: Int
    let note: String

    /// The next occurrence of that month/day, today counting as still to come.
    func firstDue(now: Date = .now, calendar: Calendar = .current) -> Date {
        let year = calendar.component(.year, from: now)
        let today = calendar.startOfDay(for: now)
        for y in [year, year + 1] {
            if let d = calendar.date(from: DateComponents(year: y, month: month, day: day)), d >= today { return d }
        }
        return today
    }

    static let all: [StarterTask] = [
        StarterTask(id: "reg", title: "Renew car registration", icon: "car.fill", unit: "year", every: 1, month: 3, day: 1, note: "Registration, technical inspection and insurance papers."),
        StarterTask(id: "tire-spring", title: "Swap to summer tires", icon: "tire", unit: "year", every: 1, month: 4, day: 1, note: ""),
        StarterTask(id: "tire-autumn", title: "Swap to winter tires", icon: "snowflake", unit: "year", every: 1, month: 11, day: 1, note: "Winter tires are required from 15 November."),
        StarterTask(id: "service", title: "Car service", icon: "wrench.and.screwdriver.fill", unit: "year", every: 1, month: 9, day: 1, note: "Oil, filters, brakes."),
        StarterTask(id: "car-ins", title: "Renew car insurance", icon: "shield.fill", unit: "year", every: 1, month: 3, day: 1, note: ""),
        StarterTask(id: "home-ins", title: "Renew home insurance", icon: "house.fill", unit: "year", every: 1, month: 6, day: 1, note: ""),
        StarterTask(id: "vaccines", title: "Kids' vaccination check", icon: "cross.case.fill", unit: "year", every: 1, month: 9, day: 1, note: "Check the vaccination booklet for both girls."),
        StarterTask(id: "dentist", title: "Dentist check-up", icon: "mouth.fill", unit: "month", every: 6, month: 1, day: 15, note: ""),
        StarterTask(id: "school", title: "School enrollment", icon: "graduationcap.fill", unit: "year", every: 1, month: 5, day: 1, note: "Papers and registration for the next school year."),
        StarterTask(id: "passports", title: "Check passports and IDs", icon: "airplane", unit: "year", every: 1, month: 1, day: 10, note: "Expiry dates for all four of us before booking trips."),
        StarterTask(id: "smoke", title: "Test smoke alarms", icon: "bell.fill", unit: "year", every: 1, month: 10, day: 1, note: "Change batteries."),
    ]
}

struct StarterTasksSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted }) private var existing: [FamilyTask]

    @State private var picked: Set<String> = []
    @State private var dates: [String: Date] = [:]

    private func alreadyThere(_ s: StarterTask) -> Bool {
        existing.contains { $0.title.lowercased() == s.title.lowercased() }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(StarterTask.all) { s in
                        let there = alreadyThere(s)
                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                if picked.contains(s.id) { picked.remove(s.id) } else { picked.insert(s.id) }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: s.icon).frame(width: 28).foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.title).foregroundStyle(.primary)
                                        Text(there ? "Already on your list" : "Repeats every \(s.every == 1 ? "" : "\(s.every) ")\(s.unit)\(s.every == 1 ? "" : "s")")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: picked.contains(s.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked.contains(s.id) ? Color.accentColor : .secondary)
                                }
                            }
                            .disabled(there)
                            if picked.contains(s.id) {
                                DatePicker("First one", selection: Binding(
                                    get: { dates[s.id] ?? s.firstDue() },
                                    set: { dates[s.id] = $0 }
                                ), displayedComponents: .date)
                                .font(.subheadline)
                            }
                        }
                    }
                } footer: { Text("Dates are the usual time of year. Change the ones that differ for you. Each one repeats by itself when you tick it.") }
            }
            .navigationTitle("Yearly basics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(picked.count)", action: add).disabled(picked.isEmpty)
                }
            }
        }
    }

    private func add() {
        for s in StarterTask.all where picked.contains(s.id) {
            let t = FamilyTask(title: s.title)
            t.dueAt = dates[s.id] ?? s.firstDue()
            t.repeatUnit = s.unit
            t.repeatEvery = s.every
            t.note = s.note
            context.insert(t)
        }
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        Task { await Notifications.rescheduleTaskReminders(in: context) }
        Haptics.success()
        dismiss()
    }
}
