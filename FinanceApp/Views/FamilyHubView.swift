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

                    group("Plan") {
                        tile("Week", icon: "calendar.day.timeline.left", tint: Palette.forest, detail: "Next 7 days") { WeekPlanView() }
                        tile("Meals", icon: "fork.knife", tint: Palette.forest, detail: "Lunch and dinner") { MealPlanView() }
                        tile("Calendar", icon: "calendar", tint: Palette.forest, detail: upcoming.first?.title ?? "Trips, sport, pickups") { FamilyCalendarView() }
                        tile("Routines", icon: "checklist.checked", tint: Palette.forest, detail: "School mornings, pickups") { RoutinesView() }
                    }
                    group("Kids") {
                        tile("Pocket money", icon: "face.smiling.inverse", tint: .orange, detail: "Chores and rewards") { PocketMoneyView() }
                        tile("Records", icon: "gift.fill", tint: .orange, detail: "Birthdays, health, school") { RecordsHubView() }
                    }
                    group("Home") {
                        tile("Shopping", icon: "cart.fill", tint: Palette.terracotta,
                             detail: toBuy.isEmpty ? "Nothing to buy" : "\(toBuy.count) to buy", badge: toBuy.count) { ShoppingListView() }
                        tile("Tasks", icon: "checklist", tint: Palette.terracotta,
                             detail: overdueCount > 0 ? "\(overdueCount) overdue" : "\(openTasks.count) open", badge: overdueCount) { FamilyTasksView() }
                        tile("Documents", icon: "folder.fill", tint: Palette.terracotta,
                             detail: expiringDocs > 0 ? "\(expiringDocs) need attention" : "\(docs.count) saved", badge: expiringDocs) { DocumentsView() }
                        if !hideMoney {
                            tile("Who owes whom", icon: "arrow.left.arrow.right", tint: Palette.terracotta, detail: "Shared costs") { SharedCostsView() }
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

                    NavigationLink { AdvisorView() } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            hubTitle("Advisor", icon: "sparkles", tint: .purple)
                            Text(advisor.latest?.summary ?? "Ask Claude where the money goes, how to repay the cards and how to split your income.")
                                .font(.subheadline).foregroundStyle(Palette.muted).lineLimit(6)
                                .multilineTextAlignment(.leading)
                        }
                        .card()
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .padding(.bottom, 24)
                .readableWidth()
            }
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

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.weight(.heavy)).tracking(1).foregroundStyle(Palette.muted)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                content()
            }
        }
    }

    private func tile<Destination: View>(_ title: String, icon: String, tint: Color, detail: String, badge: Int = 0,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(tint)
                        .frame(width: 36, height: 36).background(Circle().fill(tint.opacity(0.14)))
                    Spacer()
                    if badge > 0 {
                        Text("\(badge)").font(.caption.weight(.heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Palette.terracotta))
                    }
                }
                Text(title).font(.subheadline.weight(.heavy))
                Text(detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(2)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}
