import SwiftUI
import SwiftData
import LocalAuthentication

/// What the shared tablet shows: today's plan for the whole family and nothing about money.
struct HomeDisplayView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(HomeMode.key, store: AppGroup.defaults) private var homeMode = true
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var events: [FamilyEvent]
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted && !$0.done }, sort: \FamilyTask.title) private var tasks: [FamilyTask]
    @Query(filter: #Predicate<ShoppingItem> { !$0.deleted && !$0.bought }, sort: \ShoppingItem.name) private var toBuy: [ShoppingItem]
    @Query(filter: #Predicate<MealEntry> { !$0.deleted }) private var meals: [MealEntry]
    @Query(sort: \Member.name) private var members: [Member]

    @State private var phone = PhoneCalendars()
    @State private var now = Date.now
    private let tick = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private var today: Date { Calendar.current.startOfDay(for: now) }
    private var dayAfterTomorrow: Date { Calendar.current.date(byAdding: .day, value: 2, to: today) ?? today }

    private var agenda: [CalItem] {
        var all = events.map { CalItem(own: $0, members: members) }
        all += phone.events(from: today, to: dayAfterTomorrow)
        return all
            .filter { $0.start < dayAfterTomorrow && ($0.end ?? $0.start) >= today }
            .sorted { $0.start < $1.start }
    }

    private var todays: [CalItem] { agenda.filter { Calendar.current.isDate($0.start, inSameDayAs: today) || $0.start < today } }
    private var tomorrows: [CalItem] { agenda.filter { !todays.map(\.id).contains($0.id) } }

    private var dueTasks: [FamilyTask] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        return tasks.filter { ($0.dueAt ?? .distantFuture) < end }
            .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                        Text(now.formatted(date: .omitted, time: .shortened)).font(.title3).foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16, alignment: .top)], spacing: 16) {
                        card("Today", icon: "calendar", tint: .blue) {
                            if todays.isEmpty { empty("Nothing planned") }
                            ForEach(todays) { CalRow(item: $0) }
                        }
                        card("Tomorrow", icon: "calendar.badge.clock", tint: .indigo) {
                            if tomorrows.isEmpty { empty("Nothing planned") }
                            ForEach(tomorrows) { CalRow(item: $0) }
                        }
                        card("To do today", icon: "checklist", tint: .orange) {
                            if dueTasks.isEmpty { empty("All done") }
                            ForEach(dueTasks.prefix(10)) { t in
                                Button {
                                    HouseholdStore.complete(t)
                                    try? context.save()
                                    Haptics.success()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "circle").font(.title3)
                                        Text(t.title)
                                        Spacer()
                                        if !t.assignee.isEmpty { Chip(text: t.assignee, tint: .orange) }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        card("Shopping", icon: "cart.fill", tint: .green) {
                            if toBuy.isEmpty { empty("Nothing to buy") }
                            ForEach(toBuy.prefix(12)) { item in
                                Button {
                                    item.bought = true
                                    HouseholdStore.touch(item)
                                    try? context.save()
                                    Haptics.tap()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "circle").font(.title3)
                                        Text(item.name)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        card("To eat", icon: "fork.knife", tint: .pink) {
                            mealLine("Lunch", dayOffset: 0, slot: "lunch")
                            mealLine("Dinner", dayOffset: 0, slot: "dinner")
                            Divider()
                            mealLine("Tomorrow lunch", dayOffset: 1, slot: "lunch")
                            mealLine("Tomorrow dinner", dayOffset: 1, slot: "dinner")
                        }
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        link("Week", icon: "calendar.day.timeline.left", tint: .purple) { WeekPlanView() }
                        link("Calendar", icon: "calendar", tint: .blue) { FamilyCalendarView() }
                        link("Tasks", icon: "checklist", tint: .orange) { FamilyTasksView() }
                        link("Shopping", icon: "cart.fill", tint: .green) { ShoppingListView() }
                        link("Meals", icon: "fork.knife", tint: .pink) { MealPlanView() }
                        link("Goals", icon: "target", tint: .teal) { GoalsView() }
                    }
                }
                .padding(20)
                .readableWidth(1100)
            }
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { Task { await exit() } } label: { Label("Leave home display (needs passcode)", systemImage: "lock.open") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                phone.refreshStatus()
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .onReceive(tick) { now = $0 }
            .onChange(of: scenePhase) { _, phase in if phase == .active { now = .now } }
        }
    }

    private func card<Content: View>(_ title: String, icon: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(tint)
            content()
        }
        .card()
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary)
    }

    private func mealLine(_ label: String, dayOffset: Int, slot: String) -> some View {
        let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: today) ?? today
        let meal = meals.first { Calendar.current.isDate($0.dayAt, inSameDayAs: day) && $0.slot == slot }?.meal
        return HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(meal ?? "–")
        }
        .font(.subheadline)
    }

    private func link<Destination: View>(_ title: String, icon: String, tint: Color,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
        }
        .buttonStyle(.plain)
    }

    /// Leaving home display needs the device passcode, so a child cannot switch the money screens back on.
    private func exit() async {
        let ctx = LAContext()
        var error: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Leave the home display")) ?? false
            guard ok else { return }
        }
        homeMode = false
    }
}
