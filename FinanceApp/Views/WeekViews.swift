import SwiftUI
import SwiftData

/// Everything in the next seven days, day by day: activities, tasks, bills and meals.
struct WeekPlanView: View {
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }) private var events: [FamilyEvent]
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted }) private var tasks: [FamilyTask]
    @Query(filter: #Predicate<PlannedPayment> { $0.active }) private var payments: [PlannedPayment]
    @Query private var bills: [BillInboxItem]
    @Query(filter: #Predicate<MealEntry> { !$0.deleted }) private var meals: [MealEntry]
    @Query private var categories: [ExpenseCategory]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query private var members: [Member]

    @State private var weeksAhead = 0

    @State private var phone = PhoneCalendars()

    private var start: Date {
        Calendar.current.date(byAdding: .day, value: 7 * weeksAhead, to: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    private var plan: WeekPlan {
        WeekPlan.build(
            from: start, events: events, tasks: tasks, payments: payments, bills: bills, meals: meals,
            phoneEvents: phone.events(from: start, to: Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start),
            budgetLeftFening: WeekPlan.budgetLeft(categories: categories, expenses: expenses),
            members: members
        )
    }

    private func days(_ plan: WeekPlan) -> [Date] {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: plan.start) }
    }

    var body: some View {
        let p = plan
        List {
            Section {
                Picker("Week", selection: $weeksAhead) {
                    Text("Next 7 days").tag(0)
                    Text("The week after").tag(1)
                }
                .pickerStyle(.segmented)
                Text(p.summary).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(days(p), id: \.self) { day in
                let list = p.entries.filter { $0.day == day }
                Section(day.formatted(.dateTime.weekday(.wide).day().month())) {
                    if list.isEmpty {
                        Text("Free").foregroundStyle(.tertiary)
                    }
                    ForEach(list) { e in
                        Label(e.text, systemImage: e.symbol)
                    }
                }
            }
        }
        .navigationTitle("Week")
        .task { phone.refreshStatus() }
    }
}

// MARK: - Meal plan

struct MealPlanView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<MealEntry> { !$0.deleted }) private var meals: [MealEntry]

    @State private var weeksAhead = 0
    @State private var editing: MealDraft?
    @State private var addedCount: Int?
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    struct MealDraft: Identifiable {
        let id = UUID()
        let day: Date
        let slot: String
        let existing: MealEntry?
    }

    private var weekStart: Date {
        let cal = Calendar.current
        let monday = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? cal.startOfDay(for: .now)
        return cal.date(byAdding: .day, value: 7 * weeksAhead, to: cal.startOfDay(for: monday)) ?? monday
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button { weeksAhead -= 1 } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(weekStart.formatted(.dateTime.day().month()) + " – " +
                         (Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart).formatted(.dateTime.day().month()))
                        .font(.headline)
                    Spacer()
                    Button { weeksAhead += 1 } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.borderless)
            }
            Section {
                Button {
                    let all = weekIngredients.joined(separator: ", ")
                    let added = HouseholdStore.addShopping(all, by: UUID(uuidString: currentMemberID), in: context)
                    addedCount = added.count
                } label: {
                    Label(addedCount == nil ? "Add this week's ingredients to the shopping list" : "Added \(addedCount ?? 0) new item\((addedCount ?? 0) == 1 ? "" : "s") to the list",
                          systemImage: addedCount == nil ? "cart.badge.plus" : "checkmark.circle.fill")
                }
                .disabled(weekIngredients.isEmpty)
            } footer: {
                Text(weekIngredients.isEmpty ? "Fill in ingredients on a meal and they can be added here in one go."
                                             : "\(weekIngredients.count) ingredients from this week's meals. Items already waiting on the list are skipped.")
            }
            ForEach(0..<7, id: \.self) { offset in
                let day = Calendar.current.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart
                Section(day.formatted(.dateTime.weekday(.wide).day())) {
                    slotRow(day, slot: "lunch", label: "Lunch")
                    slotRow(day, slot: "dinner", label: "Dinner")
                }
            }
        }
        .navigationTitle("Meals")
        .sheet(item: $editing) { MealEditor(draft: $0) }
    }

    /// Every ingredient of this week's meals, each once.
    private var weekIngredients: [String] {
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        var seen = Set<String>()
        var out: [String] = []
        for m in meals where m.dayAt >= weekStart && m.dayAt < end {
            for i in m.ingredientList where seen.insert(i.lowercased()).inserted { out.append(i) }
        }
        return out
    }

    private func entry(_ day: Date, _ slot: String) -> MealEntry? {
        let cal = Calendar.current
        return meals.first { cal.isDate($0.dayAt, inSameDayAs: day) && $0.slot == slot }
    }

    private func slotRow(_ day: Date, slot: String, label: String) -> some View {
        let e = entry(day, slot)
        return Button {
            editing = MealDraft(day: day, slot: slot, existing: e)
        } label: {
            HStack {
                Text(label).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                Text(e?.meal ?? "Add…").foregroundStyle(e == nil ? Color.accentColor : Color.primary)
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }
}

struct MealEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    let draft: MealPlanView.MealDraft

    @State private var meal = ""
    @State private var ingredients = ""
    @State private var addedToList = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What are we eating", text: $meal)
                    TextField("Ingredients to buy (comma separated)", text: $ingredients, axis: .vertical)
                } footer: {
                    Text(draft.day.formatted(.dateTime.weekday(.wide).day().month()) + " · " + (draft.slot == "lunch" ? "lunch" : "dinner"))
                }
                if !ingredients.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        Button {
                            HouseholdStore.addShopping(ingredients, by: UUID(uuidString: currentMemberID), in: context)
                            addedToList = true
                            Haptics.success()
                        } label: {
                            Label(addedToList ? "Added to the shopping list" : "Add ingredients to the shopping list",
                                  systemImage: addedToList ? "checkmark" : "cart.badge.plus")
                        }
                    }
                }
                if draft.existing != nil {
                    Section { Button("Remove this meal", role: .destructive, action: remove) }
                }
            }
            .navigationTitle("Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(meal.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                meal = draft.existing?.meal ?? ""
                ingredients = draft.existing?.ingredients ?? ""
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let target = draft.existing ?? MealEntry(dayAt: Calendar.current.startOfDay(for: draft.day), slot: draft.slot, meal: meal)
        target.meal = meal.trimmingCharacters(in: .whitespaces)
        target.ingredients = ingredients
        target.updatedAt = .now
        target.needsSync = true
        if draft.existing == nil { context.insert(target) }
        try? context.save()
        dismiss()
    }

    private func remove() {
        guard let e = draft.existing else { return }
        e.deleted = true
        e.updatedAt = .now
        e.needsSync = true
        try? context.save()
        dismiss()
    }
}
