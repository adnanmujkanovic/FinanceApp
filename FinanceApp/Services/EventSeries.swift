import Foundation
import SwiftData
import CryptoKit

/// Weekly repeating events. The newest event of a series carries `repeatWeekly`; this keeps adding the following
/// weeks as ordinary events (so the calendar, reminders and widgets need no special case).
/// New ids come from the series and the date, so two phones creating the same week make the same row.
@MainActor
enum EventSeries {
    static let weeksAhead = 8

    static func extend(in context: ModelContext, now: Date = .now, calendar: Calendar = .current) {
        let all = (try? context.fetch(FetchDescriptor<FamilyEvent>())) ?? []
        let existing = Set(all.map(\.id))
        let horizon = calendar.date(byAdding: .weekOfYear, value: weeksAhead, to: now) ?? now

        var groups: [UUID: [FamilyEvent]] = [:]
        for e in all where !e.deleted { groups[e.seriesID ?? e.id, default: []].append(e) }

        var created = false
        for (key, list) in groups {
            guard let last = list.max(by: { $0.startsAt < $1.startsAt }), last.repeatWeekly else { continue }
            var current = last
            while let next = calendar.date(byAdding: .day, value: 7, to: current.startsAt), next <= horizon {
                let id = derivedID(series: key, start: next)
                if existing.contains(id) { 
                    guard let found = all.first(where: { $0.id == id }) else { break }
                    current = found
                    continue
                }
                let copy = FamilyEvent(id: id, title: current.title, startsAt: next)
                if let end = current.endsAt, let shifted = calendar.date(byAdding: .day, value: 7, to: end) { copy.endsAt = shifted }
                copy.allDay = current.allDay; copy.kind = current.kind; copy.location = current.location
                copy.driverMemberID = current.driverMemberID; copy.pickupMemberID = current.pickupMemberID
                copy.attendeeIDs = current.attendeeIDs; copy.note = current.note; copy.icon = current.icon
                copy.kids = current.kids; copy.potID = current.potID
                copy.seriesID = key; copy.repeatWeekly = true
                context.insert(copy)
                // Only the newest keeps the flag, so turning it off there stops the series.
                current.repeatWeekly = false
                current.updatedAt = .now
                current.needsSync = true
                current = copy
                created = true
            }
        }
        if created {
            try? context.save()
            Task { await Notifications.rescheduleEventReminders(in: context) }
        }
    }

    /// A stable id for "this series, this start", the same on every device.
    static func derivedID(series: UUID, start: Date) -> UUID {
        let text = "\(series.uuidString)|\(Int(start.timeIntervalSince1970))"
        let bytes = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
        var b = bytes
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
