import Foundation
import SwiftData
import ActivityKit

/// Starts a lock-screen Live Activity for the next kids' activity today (within 90 minutes) and ends old ones.
/// It counts down on its own, so no push server is involved.
@MainActor
enum PickupActivityManager {
    static func refresh(in context: ModelContext, now: Date = .now) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        // End finished ones.
        for a in Activity<PickupAttributes>.activities where a.content.state.startsAt < now.addingTimeInterval(-30 * 60) {
            await a.end(nil, dismissalPolicy: .immediate)
        }

        let members = (try? context.fetch(FetchDescriptor<Member>())) ?? []
        func name(_ id: UUID?) -> String? { id.flatMap { i in members.first { $0.id == i }?.name } }

        let events = ((try? context.fetch(FetchDescriptor<FamilyEvent>(predicate: #Predicate { !$0.deleted && !$0.allDay }))) ?? [])
            .filter { $0.startsAt > now && $0.startsAt < now.addingTimeInterval(90 * 60) }
            .filter { $0.driverMemberID != nil || $0.pickupMemberID != nil }
            .sorted { $0.startsAt < $1.startsAt }
        guard let e = events.first else { return }
        let id = e.id.uuidString
        if Activity<PickupAttributes>.activities.contains(where: { $0.attributes.eventID == id }) { return }

        let detail = [name(e.driverMemberID).map { "\($0) drives" }, name(e.pickupMemberID).map { "\($0) brings them home" }]
            .compactMap { $0 }.joined(separator: " · ")
        let attrs = PickupAttributes(eventID: id, title: e.title, kids: e.kidNames.joined(separator: ", "),
                                     symbol: EventStyle.symbol(title: e.title, kind: EventKind.from(e.kind), picked: e.icon))
        let state = PickupAttributes.ContentState(startsAt: e.startsAt, detail: detail)
        _ = try? Activity.request(attributes: attrs, content: .init(state: state, staleDate: e.startsAt.addingTimeInterval(30 * 60)))
    }
}
