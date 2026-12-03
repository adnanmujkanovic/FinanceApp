import Foundation
import Observation

/// "Catch up on the past few months": files a request that the Claude project picks up (it has the Gmail access the
/// phone does not), and shows how that request is going. The phone cannot read email or text messages itself.
@Observable
@MainActor
final class BackfillService {
    struct Summary: Decodable {
        var note: String?
        var statements: Int?
        var receipts: Int?
        var bills: Int?
        var orders: Int?
        var imported: Int?
        var heldForReview: Int?
    }

    struct Request: Decodable, Identifiable {
        let id: UUID
        let months: Int
        let status: String
        let requestedAt: Date
        let finishedAt: Date?
        let summary: Summary?
    }

    private(set) var latest: Request?
    private(set) var isWorking = false
    var lastError: String?

    private let auth: AuthService
    init(auth: AuthService) { self.auth = auth }

    var isActive: Bool { latest?.status == "requested" || latest?.status == "running" }

    func refresh() async {
        guard let hid = auth.householdID, let token = try? await auth.validAccessToken() else { return }
        let query = [
            URLQueryItem(name: "household_id", value: "eq.\(hid.uuidString.lowercased())"),
            URLQueryItem(name: "order", value: "requested_at.desc"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        guard let data = try? await SupabaseAPI.send("GET", path: "rest/v1/backfill_requests", query: query, token: token) else { return }
        latest = (try? SyncCoding.decoder.decode([Request].self, from: data))?.first
    }

    func request(months: Int, memberID: UUID?) async {
        guard let hid = auth.householdID else { lastError = "Create or join a household first."; return }
        isWorking = true
        defer { isWorking = false }
        do {
            let token = try await auth.validAccessToken()
            let body = try JSONSerialization.data(withJSONObject: [
                "household_id": hid.uuidString.lowercased(),
                "months": months,
                "requested_by": memberID.map { $0.uuidString.lowercased() as Any } ?? NSNull(),
            ])
            _ = try await SupabaseAPI.send("POST", path: "rest/v1/backfill_requests", body: body, token: token,
                                            headers: ["Prefer": "return=minimal"])
            lastError = nil
            await refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
