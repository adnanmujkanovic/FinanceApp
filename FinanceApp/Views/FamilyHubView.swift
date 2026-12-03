import SwiftUI
import SwiftData

/// The home of everything the family shares: money goals, the calendar, and the AI advisor.
struct FamilyHubView: View {
    @Environment(AdvisorService.self) private var advisor
    @Query(filter: #Predicate<Pot> { !$0.archived }, sort: \Pot.name) private var pots: [Pot]
    @Query(filter: #Predicate<FamilyEvent> { !$0.deleted }, sort: \FamilyEvent.startsAt) private var events: [FamilyEvent]
    @Query(sort: \Member.name) private var members: [Member]

    private var upcoming: [FamilyEvent] {
        let start = Calendar.current.startOfDay(for: .now)
        return Array(events.filter { ($0.endsAt ?? $0.startsAt) >= start }.prefix(3))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
}
