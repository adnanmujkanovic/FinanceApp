import SwiftUI
import SwiftData

/// One glance at tonight: what is for dinner, who brings the children home, and the routines still open.
struct EveningSection: View {
    @Query(filter: #Predicate<MealEntry> { !$0.deleted }) private var meals: [MealEntry]
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var events: [FamilyEvent]
    @Query(filter: #Predicate<Routine> { !$0.deleted }) private var routines: [Routine]
    @Query(sort: \Member.name) private var members: [Member]

    private var dinner: MealEntry? {
        meals.first { Calendar.current.isDateInToday($0.dayAt) && $0.slot == "dinner" && !$0.meal.isEmpty }
    }

    /// Events today with someone bringing the children home.
    private var pickups: [FamilyEvent] {
        events.filter { Calendar.current.isDateInToday($0.startsAt) && $0.pickupMemberID != nil }
    }

    private var openRoutines: [Routine] {
        routines.filter { r in
            r.runs(on: .now) && !r.stepList.isEmpty
                && RoutineProgress.done(r).filter { $0 < r.stepList.count }.count < r.stepList.count
        }
    }

    private func name(_ id: UUID?) -> String { members.first { $0.id == id }?.name ?? "Someone" }

    var body: some View {
        if dinner != nil || !pickups.isEmpty || !openRoutines.isEmpty {
            Section("This evening") {
                if let d = dinner {
                    Label("Dinner: \(d.meal)", systemImage: "fork.knife")
                }
                ForEach(pickups) { e in
                    Label("\(name(e.pickupMemberID)) brings \(e.kidNames.isEmpty ? "the children" : e.kidNames.joined(separator: ", ")) home from \(e.title)"
                          + (e.allDay ? "" : " (\(e.startsAt.formatted(date: .omitted, time: .shortened)))"),
                          systemImage: "car.fill")
                }
                ForEach(openRoutines) { r in
                    Label("\(r.name) is not finished", systemImage: "checklist")
                }
            }
        }
    }
}
