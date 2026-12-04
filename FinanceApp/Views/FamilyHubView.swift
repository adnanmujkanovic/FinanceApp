import SwiftUI
import SwiftData

/// The home of everything the family shares: money goals, the calendar, and the AI advisor.
struct FamilyHubView: View {
    @AppStorage("hideMoney", store: AppGroup.defaults) private var hideMoney = false
    @Environment(AdvisorService.self) private var advisor
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var events: [FamilyEvent]
    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<ShoppingItem> { !$0.deleted && !$0.bought }) private var toBuy: [ShoppingItem]
    @Query(filter: #Predicate<FamilyTask> { !$0.deleted && !$0.done }) private var openTasks: [FamilyTask]
    @Query(filter: #Predicate<FamilyDocument> { !$0.deleted }) private var docs: [FamilyDocument]

    private var overdueCount: Int {
        let today = Calendar.current.startOfDay(for: .now)
        return openTasks.filter { ($0.dueAt ?? .distantFuture) < today }.count
    }

    private var expiringDocs: Int {
        docs.filter {
            switch ExpiryState.of($0.expiresAt) {
            case .soon, .expired: true
            default: false
            }
        }.count
    }

    private var upcoming: [FamilyEvent] {
        let start = Calendar.current.startOfDay(for: .now)
        return Array(events.filter { ($0.endsAt ?? $0.startsAt) >= start }.prefix(3))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !hideMoney { HomeBalanceCard() }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        tile("Shopping", icon: "cart.fill", tint: .orange,
                             detail: toBuy.isEmpty ? "Nothing to buy" : "\(toBuy.count) to buy") { ShoppingListView() }
                        tile("Tasks", icon: "checklist", tint: .blue,
                             detail: overdueCount > 0 ? "\(overdueCount) overdue" : "\(openTasks.count) open") { FamilyTasksView() }
                        tile("Week", icon: "calendar.day.timeline.left", tint: .purple, detail: "Next 7 days") { WeekPlanView() }
                        tile("Meals", icon: "fork.knife", tint: .green, detail: "Lunch and dinner") { MealPlanView() }
                        tile("Documents", icon: "folder.fill", tint: .teal,
                             detail: expiringDocs > 0 ? "\(expiringDocs) need attention" : "\(docs.count) saved") { DocumentsView() }
                        tile("Records", icon: "gift.fill", tint: .pink, detail: "Birthdays, health, car, school") { RecordsHubView() }
                        tile("Routines", icon: "checklist.checked", tint: .mint, detail: "School mornings, pickups") { RoutinesView() }
                        tile("Pocket money", icon: "face.smiling.inverse", tint: .yellow, detail: "Chores and rewards") { PocketMoneyView() }
                        if !hideMoney {
                            tile("Next 12 months", icon: "chart.bar.xaxis", tint: .indigo, detail: "Where the money goes") { ForecastView() }
                            tile("Who owes whom", icon: "arrow.left.arrow.right", tint: .pink, detail: "Shared costs") { SharedCostsView() }
                        }
                    }

                    NavigationLink { GoalsView() } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            hubTitle("Goals", icon: "target", tint: .green)
                            if pots.isEmpty {
                                Text("Save for Japan, Greece or anything else and watch it fill up.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(pots) { pot in
                                            ZStack {
                                                GoalFill(progress: GoalMath.progress(pot), tint: GoalStyle.color(pot.color), cornerRadius: 14)
                                                Image(systemName: pot.icon).foregroundStyle(Color.primary.opacity(0.7))
                                            }
                                            .frame(width: 64, height: 64)
                                        }
                                    }
                                }
                            }
                        }
                        .card()
                    }
                    .buttonStyle(.plain)

                    NavigationLink { FamilyCalendarView() } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            hubTitle("Calendar", icon: "calendar", tint: .blue)
                            if upcoming.isEmpty {
                                Text("Trips, kids' sport, who takes whom.").font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(upcoming) { e in
                                CalRow(item: CalItem(own: e, members: members))
                            }
                        }
                        .card()
                    }
                    .buttonStyle(.plain)

                    NavigationLink { AdvisorView() } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            hubTitle("Advisor", icon: "sparkles", tint: .purple)
                            Text(advisor.latest?.summary ?? "Ask Claude where the money goes, how to repay the cards and how to split your income.")
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                                .multilineTextAlignment(.leading)
                        }
                        .card()
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .readableWidth()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Family")
            .sandBackground()
            .task { await advisor.refresh() }
        }
    }

    private func hubTitle(_ title: String, icon: String, tint: Color) -> some View {
        HStack {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(tint)
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tile<Destination: View>(_ title: String, icon: String, tint: Color, detail: String,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.title2).foregroundStyle(tint)
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}
