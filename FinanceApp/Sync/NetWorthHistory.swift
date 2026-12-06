import Foundation
import Observation

/// One saved point per day of what the household is worth, so the Home balance can draw a trend.
@MainActor
@Observable
final class NetWorthHistory {
    struct Point: Decodable, Identifiable {
        let asOf: String
        let totalFening: Int
        var id: String { asOf }
        var date: Date { Self.formatter.date(from: asOf) ?? .now }
        static let formatter: DateFormatter = {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            f.locale = Locale(identifier: "en_US_POSIX")
            return f
        }()
    }

    private(set) var points: [Point] = []
    private let auth: AuthService
    init(auth: AuthService) { self.auth = auth }

    /// Saves today's value (one row per day, the last write wins) and reloads the series.
    func record(_ b: HomeBalance) async {
        guard let hid = auth.householdID, let token = try? await auth.validAccessToken() else { return }
        let household = hid.uuidString.lowercased()
        let day = Point.formatter.string(from: .now)
        let row: [String: Any] = [
            "household_id": household, "as_of": day, "total_fening": b.totalWorthFening,
            "property_fening": b.propertyFening, "cash_fening": b.onHandFening, "debt_fening": b.debtFening,
            "updated_at": ISO8601DateFormatter().string(from: .now),
        ]
        if let body = try? JSONSerialization.data(withJSONObject: row) {
            _ = try? await SupabaseAPI.send(
                "POST", path: "rest/v1/networth_snapshots",
                query: [URLQueryItem(name: "on_conflict", value: "household_id,as_of")],
                body: body, token: token, headers: ["Prefer": "resolution=merge-duplicates"])
        }
        await load()
    }

    func load() async {
        guard let hid = auth.householdID, let token = try? await auth.validAccessToken() else { return }
        let query = [URLQueryItem(name: "household_id", value: "eq.\(hid.uuidString.lowercased())"),
                     URLQueryItem(name: "order", value: "as_of.asc"),
                     URLQueryItem(name: "select", value: "as_of,total_fening")]
        if let data = try? await SupabaseAPI.send("GET", path: "rest/v1/networth_snapshots", query: query, token: token),
           let rows = try? SyncCoding.decoder.decode([Point].self, from: data) {
            points = rows
        }
    }
}
