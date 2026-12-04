import Foundation
import Observation

/// Reads the family's investment holdings from Supabase (filled from the Revolut statement). Read-only: the phone
/// never talks to Revolut and has no live prices, so values are the ones printed on the latest statement.
@Observable
@MainActor
final class InvestmentsService {
    struct Position: Decodable, Identifiable {
        let id: UUID
        let platform: String
        let symbol: String
        let isin: String
        let name: String
        let units: Double
        let costEurCents: Int
        let valueEurCents: Int?
        let asOf: String
    }

    struct Snapshot: Decodable, Identifiable {
        let id: UUID
        let platform: String
        let label: String
        let asOf: String
        let valueEurCents: Int?
        let realizedPnlEurCents: Int?
        let dividendsEurCents: Int?
    }

    private(set) var positions: [Position] = []
    private(set) var snapshots: [Snapshot] = []
    private(set) var loaded = false

    private let auth: AuthService
    init(auth: AuthService) { self.auth = auth }

    /// The newest snapshot of each portfolio (brokerage, robo-advisor).
    var latestSnapshots: [Snapshot] {
        var seen = Set<String>()
        return snapshots.filter { seen.insert($0.platform + "/" + $0.label).inserted }
    }

    var totalValueEurCents: Int { latestSnapshots.reduce(0) { $0 + ($1.valueEurCents ?? 0) } }
    var totalCostEurCents: Int { positions.reduce(0) { $0 + $1.costEurCents } }
    var realizedEurCents: Int { latestSnapshots.reduce(0) { $0 + ($1.realizedPnlEurCents ?? 0) } }
    var statementDate: String? { latestSnapshots.map(\.asOf).max() }

    func refresh() async {
        guard let hid = auth.householdID, let token = try? await auth.validAccessToken() else { return }
        let household = URLQueryItem(name: "household_id", value: "eq.\(hid.uuidString.lowercased())")
        if let data = try? await SupabaseAPI.send(
            "GET", path: "rest/v1/investment_positions",
            query: [household, URLQueryItem(name: "order", value: "cost_eur_cents.desc")], token: token),
           let rows = try? SyncCoding.decoder.decode([Position].self, from: data) {
            positions = rows
        }
        if let data = try? await SupabaseAPI.send(
            "GET", path: "rest/v1/investment_snapshots",
            query: [household, URLQueryItem(name: "order", value: "as_of.desc")], token: token),
           let rows = try? SyncCoding.decoder.decode([Snapshot].self, from: data) {
            snapshots = rows
        }
        loaded = true
    }

    /// Adds or updates something held outside a statement (shares, a fund, a savings plan). Amounts are in euros.
    /// `valueEur` is what it is worth today; with no `costEur` the value is taken as the cost.
    func addManual(platform: String, name: String, units: Double?, costEur: Double?, valueEur: Double) async throws {
        guard let hid = auth.householdID else { throw APIError(status: 0, message: "Not signed in") }
        let token = try await auth.validAccessToken()
        let household = hid.uuidString.lowercased()
        let plat = platform.trimmingCharacters(in: .whitespaces).lowercased()
        let label = name.trimmingCharacters(in: .whitespaces)
        let today = DateFormatter()
        today.dateFormat = "yyyy-MM-dd"
        today.locale = Locale(identifier: "en_US_POSIX")
        let day = today.string(from: .now)
        let merge = ["Prefer": "resolution=merge-duplicates"]

        if let units {
            let position: [String: Any] = [
                "household_id": household, "platform": plat, "symbol": label, "isin": "manual-" + label.lowercased(),
                "name": label, "units": units, "cost_eur_cents": Int(((costEur ?? valueEur) * 100).rounded()), "as_of": day,
            ]
            _ = try await SupabaseAPI.send(
                "POST", path: "rest/v1/investment_positions",
                query: [URLQueryItem(name: "on_conflict", value: "household_id,platform,isin")],
                body: try JSONSerialization.data(withJSONObject: position), token: token, headers: merge)
        }
        let snapshot: [String: Any] = [
            "household_id": household, "platform": plat, "label": label, "as_of": day,
            "value_eur_cents": Int((valueEur * 100).rounded()),
        ]
        _ = try await SupabaseAPI.send(
            "POST", path: "rest/v1/investment_snapshots",
            query: [URLQueryItem(name: "on_conflict", value: "household_id,platform,label,as_of")],
            body: try JSONSerialization.data(withJSONObject: snapshot), token: token, headers: merge)
        await refresh()
    }
}
