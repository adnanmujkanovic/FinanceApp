import Foundation
import ActivityKit

/// The Live Activity shown on the lock screen before a kids' activity that someone drives to or collects from.
struct PickupAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var startsAt: Date
        var detail: String          // "Adnan drives · Maja brings them home"
    }
    var eventID: String
    var title: String
    var kids: String
    var symbol: String
}
