import Foundation
import Observation

/// Supabase Auth (Sign in with Apple via id token) plus household bootstrap.
@Observable
@MainActor
final class AuthService {
    struct Session: Codable, Equatable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var userID: UUID
    }

    private struct TokenResponse: Decodable {
        struct User: Decodable { let id: UUID }
        let accessToken: String
        let refreshToken: String
        let expiresIn: Double
        let user: User
    }

    private(set) var session: Session?
    private(set) var householdID: UUID?
    private(set) var inviteCode: String?
    var lastError: String?

    private static let sessionKey = "session"
    private static let householdKey = "householdID"

    var isConfigured: Bool { SupabaseConfig.isConfigured }
    var isSignedIn: Bool { session != nil }
    var hasHousehold: Bool { householdID != nil }

    init() {
        if let json = Keychain.get(Self.sessionKey), let data = json.data(using: .utf8) {
            session = try? JSONDecoder().decode(Session.self, from: data)
        }
        householdID = AppGroup.defaults.string(forKey: Self.householdKey).flatMap(UUID.init(uuidString:))
    }

    // MARK: Sign in

    func signInWithApple(idToken: String, nonce: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "provider": "apple", "id_token": idToken, "nonce": nonce,
        ])
        let data = try await SupabaseAPI.send(
            "POST", path: "auth/v1/token",
            query: [URLQueryItem(name: "grant_type", value: "id_token")],
            body: body
        )
        try store(try SyncCoding.decoder.decode(TokenResponse.self, from: data))
        lastError = nil
    }

    func signOut() {
        session = nil
        householdID = nil
        inviteCode = nil
        Keychain.remove(Self.sessionKey)
        AppGroup.defaults.removeObject(forKey: Self.householdKey)
    }

    /// A token valid for at least the next minute, refreshing if needed.
    func validAccessToken() async throws -> String {
        guard let s = session else { throw APIError(status: 401, message: "Not signed in") }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s.accessToken }

        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": s.refreshToken])
        do {
            let data = try await SupabaseAPI.send(
                "POST", path: "auth/v1/token",
                query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                body: body
            )
            try store(try SyncCoding.decoder.decode(TokenResponse.self, from: data))
            return session?.accessToken ?? s.accessToken
        } catch let e as APIError where e.status == 400 || e.status == 401 {
            signOut() // refresh token revoked or expired
            throw e
        }
    }

    private func store(_ r: TokenResponse) throws {
        let s = Session(
            accessToken: r.accessToken, refreshToken: r.refreshToken,
            expiresAt: Date().addingTimeInterval(r.expiresIn), userID: r.user.id
        )
        session = s
        if let data = try? JSONEncoder().encode(s), let json = String(data: data, encoding: .utf8) {
            Keychain.set(json, for: Self.sessionKey)
        }
    }

    // MARK: Household

    struct MemberRow: Decodable { let id: UUID; let householdId: UUID; let name: String }

    /// The household this user already belongs to, if any (second phone, reinstall).
    func findExistingMembership() async throws -> MemberRow? {
        guard let uid = session?.userID else { return nil }
        let token = try await validAccessToken()
        let data = try await SupabaseAPI.send(
            "GET", path: "rest/v1/members",
            query: [
                URLQueryItem(name: "user_id", value: "eq.\(uid.uuidString.lowercased())"),
                URLQueryItem(name: "select", value: "id,household_id,name"),
            ],
            token: token
        )
        return try SyncCoding.decoder.decode([MemberRow].self, from: data).first
    }

    func adopt(householdID id: UUID) async {
        householdID = id
        AppGroup.defaults.set(id.uuidString, forKey: Self.householdKey)
        await refreshInviteCode()
    }

    func createHousehold(name: String, memberID: UUID, memberName: String) async throws {
        let token = try await validAccessToken()
        let body = try JSONSerialization.data(withJSONObject: [
            "p_household_name": name, "p_member_id": memberID.uuidString, "p_member_name": memberName,
        ])
        let data = try await SupabaseAPI.send("POST", path: "rest/v1/rpc/create_household", body: body, token: token)
        try await finishBootstrap(data)
    }

    func joinHousehold(code: String, memberID: UUID, memberName: String) async throws {
        let token = try await validAccessToken()
        let body = try JSONSerialization.data(withJSONObject: [
            "p_invite_code": code, "p_member_id": memberID.uuidString, "p_member_name": memberName,
        ])
        let data = try await SupabaseAPI.send("POST", path: "rest/v1/rpc/join_household", body: body, token: token)
        try await finishBootstrap(data)
    }

    private func finishBootstrap(_ data: Data) async throws {
        // The RPC returns a bare JSON string: "uuid".
        let raw = try JSONDecoder().decode(String.self, from: data)
        guard let id = UUID(uuidString: raw) else { throw APIError(status: 0, message: "Unexpected response") }
        await adopt(householdID: id)
    }

    func refreshInviteCode() async {
        guard householdID != nil, let token = try? await validAccessToken() else { return }
        let data = try? await SupabaseAPI.send(
            "GET", path: "rest/v1/households",
            query: [URLQueryItem(name: "select", value: "invite_code")],
            token: token
        )
        struct Row: Decodable { let inviteCode: String }
        if let data, let row = try? SyncCoding.decoder.decode([Row].self, from: data).first {
            inviteCode = row.inviteCode
        }
    }

    func rotateInviteCode() async {
        guard let token = try? await validAccessToken() else { return }
        _ = try? await SupabaseAPI.send("POST", path: "rest/v1/rpc/rotate_invite_code", body: Data("{}".utf8), token: token)
        await refreshInviteCode()
    }
}
